require "test_helper"

class Checks::RunnerTest < ActiveSupport::TestCase
  setup do
    @project = create_project
    @task = create_task(@project)
  end

  test "registra saída, código de saída e revisão de um comando bem-sucedido" do
    check = @task.checks.create!(name: "Echo", command: "echo 'olá checks'")
    with_temp_dir do |dir|
      output = Checks::Runner.call(check, workspace_dir: dir)
      assert_equal "passed", output.status
      assert_equal 0, output.exit_code
      assert_includes output.output, "olá checks"
      assert_operator output.duration_ms, :>=, 0
      assert_nil output.revision
    end
  end

  test "marca falha com o código de saída do comando" do
    check = @task.checks.create!(name: "Falha", command: "echo erro na saída; exit 3")
    with_temp_dir do |dir|
      output = Checks::Runner.call(check, workspace_dir: dir)
      assert_equal "failed", output.status
      assert_equal 3, output.exit_code
      assert_includes output.output, "erro na saída"
    end
  end

  test "encerra comando demorado e marca erro por timeout" do
    check = @task.checks.create!(name: "Lento", command: "sleep 10")
    with_temp_dir do |dir|
      output = Checks::Runner.call(check, workspace_dir: dir, timeout: 1)
      assert_equal "error", output.status
      assert_includes output.output, "Tempo limite de 1s excedido"
    end
  end

  test "captura a revisão curta quando o workspace é um repositório git" do
    check = @task.checks.create!(name: "Git", command: "echo ok")
    with_temp_dir do |dir|
      system("git", "init", "-q", dir, exception: true)
      system("git", "-C", dir, "-c", "user.email=t@example.com", "-c", "user.name=T", "commit", "-q", "--allow-empty", "-m", "init", exception: true)
      output = Checks::Runner.call(check, workspace_dir: dir)
      assert_equal "passed", output.status
      assert_match(/\A[0-9a-f]{7,}\z/, output.revision)
    end
  end

  test "job de check persiste evidência e registra evento na tarefa" do
    check = @task.checks.create!(name: "Job ok", command: "echo evidência", status: "queued")
    with_temp_dir do |dir|
      Setting.set("workspace_root", dir)
      begin
        CheckExecutionJob.perform_now(check.id)
      ensure
        Setting.reset!("workspace_root")
      end
    end

    check.reload
    assert_equal "passed", check.status
    assert_equal 0, check.exit_code
    assert_includes check.output, "evidência"
    assert_not_nil check.ran_at
    event = @task.events.order(:id).last
    assert_equal "check_passed", event.event_type
    assert_includes event.summary, "Job ok"
  end
test "enqueue! reserva o check uma vez e job duplicado não executa duas vezes" do
    check = @task.checks.create!(name: "Uma vez", command: "echo uma vez", status: "pending")
    assert check.enqueue!
    assert_equal "queued", check.reload.status
    assert_not check.enqueue!, "check já enfileirado não deve ser enfileirado de novo"

    with_temp_dir do |dir|
      Setting.set("workspace_root", dir)
      begin
        CheckExecutionJob.perform_now(check.id)
        assert_equal "passed", check.reload.status
        assert_equal 1, @task.events.where(event_type: "check_passed").count

        # Job duplicado/retardatário não reexecuta check já finalizado.
        CheckExecutionJob.perform_now(check.id)
        assert_equal 1, @task.events.where(event_type: "check_passed").count
      ensure
        Setting.reset!("workspace_root")
      end
    end
  end
end
