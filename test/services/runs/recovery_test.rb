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
end
