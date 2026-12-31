require "test_helper"

class Runs::RecoveryTest < ActiveSupport::TestCase
  setup do
    @project = create_project
    @leader = create_leader(@project)
    @task = create_task(@project)
    Runs::Recovery.reset_throttle!
  end

  test "enfileira watch para runs ativas com updated_at antigo" do
    stale = create_run(@task, @leader, status: "running", provider: "mock")
    stale.update_columns(updated_at: 2.minutes.ago)
    fresh = create_run(create_task(@project), @leader, status: "running", provider: "mock")

    assert_enqueued_jobs 1, only: RunJob do
      Runs::Recovery.sweep!(force: true)
    end
    assert_enqueued_with(job: RunJob, args: [ stale.id, "watch" ])
    assert_not enqueued_jobs.any? { |job| job["arguments"].first == fresh.id }
  end

  test "watch em run supervisionada sem processo marca como interrompida para permitir retomar" do
    with_temp_dir do |dir|
      run = create_run(@task, @leader, status: "running", provider: "mock", store_path: File.join(dir, "run.sqlite3"), store_run_id: "run_x", pid: 999_999)
      run.update_columns(updated_at: 1.minute.ago)

      Runs::SupervisedExecutor.new(run, poll_interval: 0.05).watch!
      run.reload
      assert_equal "interrupted", run.status
      assert_includes run.error, "Retomar"
      assert_equal "open", @task.reload.status
    end
  end

  test "watch em run OpenCode sem sessão falha com mensagem clara" do
    run = create_run(@task, create_opencode_agent(@project), engine: "opencode", provider: "opencode", status: "running")
    run.update_columns(updated_at: 1.minute.ago)

    Runs::OpenCodeExecutor.new(run).watch!
    run.reload
    assert_equal "failed", run.status
    assert_includes run.error, "sessão OpenCode não foi criada"
    assert_equal "open", @task.reload.status
  end

  test "varredura também libera item de lote que aguardava vaga" do
    Setting.set("max_active_runs", 1)
    create_opencode_agent(@project, name: "Arquiteto", opencode_agent: "arquiteto", slug: "arquiteto")
    primeira = create_task(@project, title: "Primeira")
    segunda = create_task(@project, title: "Segunda")

    with_env("OPENCODE_API_KEY_SELF_AGENT" => "oc_sk_teste") do
      batch = Runs::Batch.run!(tasks: [ primeira, segunda ], project: @project).batch
      assert_equal [ "dispatched", "waiting" ], batch.items.map(&:status)

      # Simula execução que terminou sem passar pelo Finalizer (ex.: restart no meio).
      batch.items.first.run.update_columns(status: "completed", finished_at: Time.current)

      assert_enqueued_jobs 1, only: RunJob do
        Runs::Recovery.sweep!(force: true)
      end
      assert_equal [ "dispatched", "dispatched" ], batch.items.reload.map(&:status)
    end
  ensure
    Setting.reset!("max_active_runs")
  end
test "varredura de recuperação marca deploy preso como falho para permitir retomar" do
    task = create_task(@project, title: "Deploy preso", status: "approved", reviewer: "Ana",
                       reviewed_at: Time.current, deploy_status: "running")
    task.update_columns(updated_at: 2.hours.ago)

    assert_equal 1, Deploys.recover_stale!
    task.reload
    assert_equal "failed", task.deploy_status
    assert_equal "approved", task.status
    assert_includes task.deploy_output, "não terminou dentro do tempo esperado"
  end

  test "varredura marca check preso em running como erro e registra evento" do
    task = create_task(@project, title: "Check preso", status: "testing")
    check = task.checks.create!(name: "Longo", command: "sleep 999", status: "running")
    check.update_columns(updated_at: 2.hours.ago)

    assert_equal 1, Runs::Recovery.recover_stale_checks!

    check.reload
    assert_equal "error", check.status
    assert_includes check.output, "não concluiu dentro do tempo esperado"
    event = task.events.order(:id).last
    assert_equal "check_error", event.event_type
    assert_equal true, event.payload["stale"]
  end
end
