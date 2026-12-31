require "test_helper"

class Factory::ProofTest < ActiveSupport::TestCase
  setup do
    @project = create_project(repo_url: "https://github.com/org/repo")
    @task = create_task(@project, status: "in_review")
  end

  def completed_run(task = @task, result: "Feito", at: Time.current)
    create_run(task, nil, status: "completed", result: result, started_at: at - 10.seconds, finished_at: at, duration_ms: 10_000, provider: "mock")
  end

  test "sem execução e sem checks não está pronta e aponta a execução como bloqueio" do
    proof = Factory::Proof.for(@task)

    assert_not proof.ready?
    assert_equal "execution", proof.blocking_item.key
    assert_equal "Nenhuma execução registrada", proof.summary
  end

  test "execução concluída sem checks fica em prova por falta de checks" do
    completed_run
    proof = Factory::Proof.for(@task.reload)

    assert_not proof.ready?
    assert_equal "checks", proof.blocking_item.key
    assert_equal "Nenhum check definido", proof.summary
    execution = proof.items.find { |item| item.key == "execution" }
    assert_equal :ok, execution.status
    assert_includes execution.detail, "Execução #"
  end

  test "checks pendentes, falhos e passados definem o estado da prova" do
    completed_run
    check = @task.checks.create!(name: "Testes", command: "bin/rails test", status: "pending")

    proof = Factory::Proof.for(@task.reload)
    assert_not proof.ready?
    assert_equal :pending, proof.blocking_item.status
    assert_includes proof.summary, "não rodados"

    check.update!(status: "queued")
    assert_includes Factory::Proof.for(@task.reload).summary, "rodando"

    check.update!(status: "failed", exit_code: 1)
    assert_equal :failed, Factory::Proof.for(@task.reload).blocking_item.status

    check.update!(status: "passed", exit_code: 0)
    proof = Factory::Proof.for(@task.reload)
    assert proof.ready?
    assert_equal "1/1 checks ok · execução ok", proof.summary
  end

  test "pull request é evidência opcional e não bloqueia a prova" do
    completed_run
    @task.checks.create!(name: "Testes", command: "bin/rails test", status: "passed")
    @task.update!(pr_url: "https://github.com/org/repo/pull/7", pr_state: "open")

    proof = Factory::Proof.for(@task.reload)
    assert proof.ready?
    pr = proof.items.find { |item| item.key == "pull_request" }
    assert_equal :info, pr.status
    assert_equal "PR open", pr.detail
  end

  test "considera a execução mais recente e resultado vazio como falta de prova" do
    completed_run(result: "Ok", at: 2.minutes.ago)
    create_run(@task, nil, status: "failed", error: "boom")
    proof = Factory::Proof.for(@task.reload)
    assert_not proof.ready?
    assert_equal :failed, proof.blocking_item.status

    other = create_task(@project, status: "in_review")
    completed_run(other, result: "")
    assert_includes Factory::Proof.for(other.reload).blocking_item.detail, "sem resultado"
  end

  test "ignora runs de revisão automática e de Q.A. na prova" do
    run = completed_run
    @task.checks.create!(name: "Testes", command: "bin/rails test", status: "passed", exit_code: 0)
    create_run(@task, nil, kind: "review", reviewed_run_id: run.id, status: "failed", result: "", engine: "supervised", provider: "mock")
    create_run(@task, nil, kind: "qa", reviewed_run_id: run.id, status: "failed", result: "", engine: "supervised", provider: "mock")

    proof = Factory::Proof.for(@task.reload)

    assert proof.ready?
    assert_equal "1/1 checks ok · execução ok", proof.summary
    assert_equal run.id, proof.items.find { |item| item.key == "execution" }.detail[/Execução #(\d+)/, 1].to_i
  end
end
