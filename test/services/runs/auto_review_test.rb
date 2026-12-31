require "test_helper"

class Runs::AutoReviewTest < ActiveSupport::TestCase
  setup do
    @project = create_project(name: "Obra", repo_url: "https://github.com/org/repo")
    @leader = create_leader(@project, name: "Mestre de Obras")
    @pintor = create_opencode_agent(@project, name: "Pintor", opencode_agent: "pintor", slug: "pintor")
    @task = create_task(@project, title: "Entregar botão", status: "in_review")
    @work = create_run(@task, @pintor, status: "completed", result: "Feito", engine: "opencode", provider: "opencode")
    @task.checks.create!(name: "Testes", command: "bin/rails test", status: "passed", exit_code: 0)
  end

  teardown do
    %w[auto_approve_enabled pr_merge_on_approve review_criteria].each { |key| Setting.reset!(key) }
  end

  def review_run(result:, status: "completed")
    create_run(@task, @leader, kind: "review", reviewed_run_id: @work.id, status: status, result: result)
  end

  test "interpreta veredito e parecer em texto simples ou com markdown" do
    parsed = Runs::AutoReview.parse("Analisei o diff e os testes.\n\nVEREDITO: APROVAR\nPARECER: Entrega correta e testada; sem riscos.")
    assert_equal "approve", parsed[:decision]
    assert_includes parsed[:notes], "Entrega correta"

    assert_equal "request_changes", Runs::AutoReview.parse("**VEREDITO:** SOLICITAR_MUDANCAS\n**PARECER:** Faltam testes de borda.")[:decision]
    assert_equal "reject", Runs::AutoReview.parse("VEREDITO: REJEITAR\nPARECER: Abordagem inadequada.")[:decision]
    assert_equal "approve", Runs::AutoReview.parse("veredito: approve\nparecer: ok")[:decision]
    assert_nil Runs::AutoReview.parse("Plano de lançamento concluído pelo supervisor.")[:decision]
  end

  test "schedule! só agenda com auto-approve ligado, prova pronta e sem revisão anterior para a mesma execução" do
    assert_not Runs::AutoReview.schedule!(@task)

    Setting.set("auto_approve_enabled", true)
    assert_enqueued_jobs 1, only: AutoReviewJob do
      assert Runs::AutoReview.schedule!(@task)
    end

    review_run(result: "VEREDITO: APROVAR\nPARECER: ok")
    assert_not Runs::AutoReview.schedule!(@task), "já existe revisão para a última execução"
    assert_not Runs::AutoReview.eligible?(@task)
  end

  test "apply! aprova a tarefa quando o veredito é aprovar e tenta o merge do PR se configurado" do
    review = review_run(result: "VEREDITO: APROVAR\nPARECER: Tudo certo, coberto por testes.")
    @task.update!(pr_url: "https://github.com/org/repo/pull/7", pr_state: "open")
    called = []
    stub_method(Github::PullRequestMerge, :merge_after_approval, ->(task) { called << task.id; [ true, "PR aprovado e mergeado (merge)." ] }) do
      Runs::AutoReview.apply!(review)
    end

    @task.reload
    assert_equal "approved", @task.status
    assert_equal "Mestre de Obras (revisor automático)", @task.reviewer
    assert_includes @task.review_notes, "Tudo certo"
    assert_equal "approve", review.reload.verdict
    assert_equal "Tudo certo, coberto por testes.", review.verdict_notes
    assert_equal [ @task.id ], called
    assert @task.events.where(event_type: "auto_review_approved").exists?
    assert @task.events.where(event_type: "review_approved").exists?
  end

  test "apply! não aprova quando o veredito pede mudanças ou é inconclusivo e registra o parecer" do
    review = review_run(result: "VEREDITO: SOLICITAR_MUDANCAS\nPARECER: Faltam testes de borda.")
    Runs::AutoReview.apply!(review)
    assert_equal "in_review", @task.reload.status
    assert_equal "request_changes", review.reload.verdict
    assert_equal "Faltam testes de borda.", review.verdict_notes
    assert @task.events.where(event_type: "auto_review_not_approved").exists?

    inconclusiva = review_run(result: "Texto sem formato")
    Runs::AutoReview.apply!(inconclusiva)
    assert_equal "in_review", @task.reload.status
    assert_equal "inconclusive", inconclusiva.reload.verdict
    assert @task.events.where(event_type: "auto_review_inconclusive").exists?
  end

  test "apply! ignora revisão quando a tarefa já saiu de revisão" do
    review = review_run(result: "VEREDITO: APROVAR\nPARECER: ok")
    @task.update!(status: "approved", reviewer: "Ana", reviewed_at: Time.current)
    assert_no_difference -> { @task.events.count } do
      Runs::AutoReview.apply!(review)
    end
    assert_equal "Ana", @task.reload.reviewer
  end

  test "fluxo: prova pronta agenda revisão; job cria a run de revisão; veredito aprovar aprova a tarefa" do
    Setting.set("auto_approve_enabled", true)
    task = create_task(@project, title: "Nova entrega", status: "running")
    task.checks.create!(name: "Testes", command: "true", status: "passed", exit_code: 0)
    work = create_run(task, @pintor, status: "running", engine: "opencode", provider: "opencode")

    # Concluir uma execução de trabalho invalida checks antigos; a prova só
    # fecha depois de rodar os checks de novo, e aí a revisão é agendada.
    Runs::Finalizer.complete!(work, result: "Implementado")
    assert_equal "testing", task.reload.status
    assert_equal "queued", task.checks.sole.status, "check antigo é invalidado e reenfileirado"

    task.checks.sole.update!(status: "passed", exit_code: 0)
    assert_enqueued_jobs 1, only: AutoReviewJob do
      assert Runs::Qa.advance_if_ready!(task.reload)
    end
    assert_equal "in_review", task.reload.status

    with_env("OPENCODE_API_KEY_SELF_AGENT" => "oc_sk_teste") do
      assert_enqueued_jobs 1, only: RunJob do
        AutoReviewJob.perform_now(task.id)
      end
    end
    review = task.runs.review.sole
    assert_equal "review", review.kind
    assert_equal @leader.id, review.agent_id
    assert_equal work.id, review.reviewed_run_id
    assert_equal "queued", review.status
    assert_includes review.objective, "Revisão automática"
    assert_includes review.objective, "Critérios de revisão configuráveis"
    assert_equal "in_review", task.reload.status, "a revisão enfileirada não muda o status da tarefa"

    assert Runs::Finalizer.complete!(review, result: "VEREDITO: APROVAR\nPARECER: Entrega aprovada.")
    assert_equal "approved", task.reload.status
    assert_equal "Mestre de Obras (revisor automático)", task.reviewer
  end
end
