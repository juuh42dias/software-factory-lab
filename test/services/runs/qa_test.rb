require "test_helper"

class Runs::QaTest < ActiveSupport::TestCase
  setup do
    @project = create_project(name: "Obra")
    @leader = create_leader(@project, name: "Mestre de Obras")
    @autor = create_opencode_agent(@project, name: "Pedreiro", opencode_agent: "pedreiro", slug: "pedreiro", position: 10)
    @fiscal = create_fiscal_agent(@project)
    @task = create_task(@project, title: "Entregar cupom", status: "testing", agent: @autor)
  end

  def work_run(task = @task)
    create_run(task, @autor, engine: "opencode", provider: "opencode", status: "completed", result: "Cupom implementado.")
  end

  def qa_run_for(work, result: nil, status: "completed", task: @task)
    create_run(task, @fiscal, engine: "opencode", provider: "opencode", status: status, kind: "qa",
                               reviewed_run_id: work.id, result: result)
  end

  test "finalizar execução de trabalho coloca a tarefa em testes e agenda o Q.A. quando há Fiscal" do
    task = create_task(@project, status: "running", agent: @autor)
    run = create_run(task, @autor, engine: "opencode", provider: "opencode", status: "running")

    assert_enqueued_with(job: QaJob, args: [ task.id ]) do
      assert Runs::Finalizer.complete!(run, result: "Feito")
    end

    assert_equal "testing", task.reload.status
    assert_includes task.events.pluck(:event_type), "run_completed"
  end

  test "QaJob enfileira uma Run de Q.A. com o Fiscal sem trocar o responsável da tarefa" do
    work = work_run
    assert_enqueued_with(job: QaJob, args: [ @task.id ]) do
      assert Runs::Qa.schedule!(@task)
    end
    QaJob.perform_now(@task.id)

    qa = @task.runs.qa.sole
    assert_equal "qa", qa.kind
    assert_equal @fiscal.id, qa.agent_id
    assert_equal work.id, qa.reviewed_run_id
    assert_includes qa.objective, "Fase de testes (Q.A.)"
    assert_equal @autor.id, @task.reload.agent_id
    assert_equal "testing", @task.status
    assert_includes @task.events.pluck(:event_type), "qa_queued"
    refute Runs::Qa.eligible_for_qa?(@task.reload)
    assert_not Runs::Qa.schedule!(@task.reload), "não deve duplicar Q.A. para a mesma execução"
  end

  test "veredito APROVAR reexecuta os checks e só avança para Revisão quando todos passam" do
    work = work_run
    check = @task.checks.create!(name: "Testes", command: "bin/rails test", status: "passed", exit_code: 0)
    qa = qa_run_for(work, result: "Testei os casos de borda.\nVEREDITO: APROVAR\nPARECER: Critérios cobertos e sem defeitos relevantes.")

    assert_enqueued_jobs 1, only: CheckExecutionJob do
      Runs::Qa.apply!(qa)
    end
    assert_equal "approve", qa.reload.verdict
    assert_includes qa.verdict_notes, "Critérios cobertos"
    assert_equal "queued", check.reload.status
    assert_equal "testing", @task.reload.status, "checks reexecutando ainda não liberam a revisão"
    assert_includes @task.events.pluck(:event_type), "qa_approved"
    assert_includes @task.events.pluck(:event_type), "qa_checks_rerun"

    check.update!(status: "passed", exit_code: 0)
    assert Runs::Qa.advance_if_ready!(@task)

    assert_equal "in_review", @task.reload.status
    assert_includes @task.events.pluck(:event_type), "qa_passed"
  end

  test "vereditos SOLICITAR_MUDANCAS e REJEITAR devolvem a tarefa com o parecer do Q.A." do
    work = work_run
    qa = qa_run_for(work, result: "VEREDITO: SOLICITAR_MUDANCAS\nPARECER: Falta teste para cupom expirado.")
    Runs::Qa.apply!(qa)

    @task.reload
    assert_equal "changes_requested", @task.status
    assert_equal "Fiscal de Obras (Q.A.)", @task.reviewer
    assert_equal "Falta teste para cupom expirado.", @task.review_notes
    assert_includes @task.events.pluck(:event_type), "qa_changes_requested"

    other = create_task(@project, title: "Outra entrega", status: "testing", agent: @autor)
    other_work = work_run(other)
    rejected = qa_run_for(other_work, result: "VEREDITO: REJEITAR\nPARECER: Abordagem inadequada.", task: other)
    Runs::Qa.apply!(rejected)

    other.reload
    assert_equal "rejected", other.status
    assert_equal "Abordagem inadequada.", other.review_notes
    assert_includes other.events.pluck(:event_type), "qa_rejected"
  end

  test "sem veredito claro mantém a tarefa em testes e registra inconclusivo" do
    work = work_run
    check = @task.checks.create!(name: "Testes", command: "true", status: "passed", exit_code: 0)
    qa = qa_run_for(work, result: "Achei a entrega interessante, mas não concluí.")

    Runs::Qa.apply!(qa)

    assert_equal "inconclusive", qa.reload.verdict
    assert_equal "testing", @task.reload.status
    assert_equal "passed", check.reload.status, "sem aprovação do Q.A. não reexecuta checks"
    assert_includes @task.events.pluck(:event_type), "qa_inconclusive"
  end

  test "falha do Q.A. registra evento e mantém a tarefa em testes para decisão humana" do
    work = work_run
    qa = qa_run_for(work, status: "failed", result: nil)
    qa.update_columns(error: "sessão caiu")

    Runs::Qa.failed!(qa)

    assert_equal "testing", @task.reload.status
    event = @task.events.order(:id).last
    assert_equal "qa_failed", event.event_type
    assert_includes event.summary, "sessão caiu"
  end

  test "envio manual para Revisão exige prova pronta e nenhuma execução ativa" do
    work = work_run
    error = assert_raises(Runs::Qa::Error) { Runs::Qa.force_review!(@task) }
    assert_includes error.message, "Sem prova pronta"

    check = @task.checks.create!(name: "Testes", command: "true", status: "passed", exit_code: 0)
    qa = qa_run_for(work, status: "running")
    error = assert_raises(Runs::Qa::Error) { Runs::Qa.force_review!(@task) }
    assert_includes error.message, "execução ativa"

    qa.update_columns(status: "completed", result: "VEREDITO: APROVAR\nPARECER: ok", verdict: "approve")
    assert Runs::Qa.force_review!(@task, reviewer: "Ana")

    assert_equal "in_review", @task.reload.status
    assert_equal "passed", check.reload.status
    event = @task.events.order(:id).last
    assert_equal "qa_passed", event.event_type
    assert_equal true, event.payload["manual"]

    error = assert_raises(Runs::Qa::Error) { Runs::Qa.force_review!(@task) }
    assert_includes error.message, "em testes"
  end

  test "sem Fiscal ou com Q.A. desligado, a prova pronta libera a Revisão sozinha" do
    sem_fiscal = create_project(name: "Sem Q.A.")
    task = create_task(sem_fiscal, status: "testing")
    create_run(task, create_leader(sem_fiscal), status: "completed", result: "Feito")
    task.checks.create!(name: "Testes", command: "true", status: "passed", exit_code: 0)

    assert Runs::Qa.schedule!(task)
    assert_equal "in_review", task.reload.status

    Setting.set("qa_enabled", false)
    outro = create_task(@project, title: "Com Q.A. desligado", status: "testing", agent: @autor)
    create_run(outro, @autor, engine: "opencode", provider: "opencode", status: "completed", result: "Feito")
    outro.checks.create!(name: "Testes", command: "true", status: "passed", exit_code: 0)

    assert Runs::Qa.schedule!(outro)
    assert_equal "in_review", outro.reload.status
  ensure
    Setting.reset!("qa_enabled")
  end

  test "QaJob devolve a vaga quando o teto de execuções está cheio" do
    work = work_run
    Setting.set("max_active_runs", 1)
    create_run(create_task(@project, title: "Outra"), @leader, status: "running")

    QaJob.perform_now(@task.id)

    job = enqueued_jobs.reverse.find { |enqueued| enqueued["job_class"] == "QaJob" }
    assert job, "esperava o QaJob reagendado depois do teto cheio"
    assert_equal [ @task.id ], job["arguments"]
    assert_in_delta 20, job["scheduled_at"].to_time - Time.current, 3
    assert_equal 0, @task.runs.qa.where(reviewed_run_id: work.id).count
    assert_equal "testing", @task.reload.status
  ensure
    Setting.reset!("max_active_runs")
  end
test "Q.A. que aprovou execução antiga não libera uma execução de trabalho nova" do
    work_old = work_run
    qa_old = qa_run_for(work_old, result: "VEREDITO: APROVAR\nPARECER: ok")
    Runs::Qa.apply!(qa_old)
    check = @task.checks.create!(name: "Testes", command: "true", status: "passed", exit_code: 0)
    assert Runs::Qa.advance_if_ready!(@task.reload)
    assert_equal "in_review", @task.reload.status

    # Nova execução de trabalho conclui; o Q.A. antigo não vale para ela.
    @task.update_columns(status: "testing")
    work_new = create_run(@task, @autor, engine: "opencode", provider: "opencode", status: "completed", result: "Nova versão.")
    assert_operator work_new.id, :>, work_old.id
    assert_not Runs::Qa.qa_approved_for_latest_work?(@task.reload)
    assert_not Runs::Qa.advance_if_ready!(@task.reload)
    assert_equal "testing", @task.reload.status
  end

  test "concluir nova execução de trabalho invalida checks antigos" do
    task = create_task(@project, title: "Nova rodada", status: "running", agent: @autor)
    task.checks.create!(name: "Testes", command: "bin/rails test", status: "passed", exit_code: 0, output: "ok", revision: "abc1234")
    run = create_run(task, @autor, engine: "opencode", provider: "opencode", status: "running")

    assert_enqueued_with(job: CheckExecutionJob, args: [ task.checks.sole.id ]) do
      assert Runs::Finalizer.complete!(run, result: "Nova implementação")
    end

    check = task.checks.sole.reload
    assert_equal "queued", check.status
    assert_nil check.exit_code
    assert_nil check.output
    assert_nil check.revision
  end
end
