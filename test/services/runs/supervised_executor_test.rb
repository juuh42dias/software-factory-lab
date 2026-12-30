require "test_helper"

class Runs::SupervisedExecutorTest < ActiveSupport::TestCase
  setup do
    @project = create_project
    @leader = create_leader(@project, name: "Vitrine")
    @task = create_task(@project)
  end

  test "executa o runtime supervisionado (mock), espelha agentes e eventos e conclui a tarefa para revisão" do
    with_temp_dir do |dir|
      run = create_run(
        @task, @leader,
        provider: "mock", model: "simulação", store_path: File.join(dir, "run.sqlite3"),
        config: { "latency_ms" => 5, "timeout" => 60, "max_restarts" => 3, "max_steps" => 8 }
      )

      finished = Runs::SupervisedExecutor.new(run, poll_interval: 0.08).start!.reload

      assert_equal "completed", finished.status
      assert_equal "in_review", @task.reload.status
      assert_equal "done", @leader.reload.status
      assert_equal @leader.id, @task.agent_id
      assert_operator finished.duration_ms, :>, 0
      assert_equal "run_", finished.store_run_id[0, 4]
      assert File.exist?(finished.store_path), "banco SQLite do runtime deve existir"

      agents = finished.run_agents.order(:id).pluck(:name, :role, :status, :generation, :restart_count)
      assert_equal [
        [ "Vitrine", "supervisor", "completed", 1, 0 ],
        [ "Servente de Pedreiro", "subagent", "completed", 2, 1 ],
        [ "Servente de Pedreiro", "subagent", "completed", 1, 0 ]
      ], agents

      types = finished.events.pluck(:event_type)
      assert_includes types, "run_started"
      assert_includes types, "supervisor_spawned"
      assert_includes types, "subagent_crashed"
      assert_includes types, "subagent_restart_scheduled"
      assert_includes types, "subagent_completed"
      assert_includes types, "run_completed"
      assert_equal 1, types.count("run_completed"), "evento de conclusão da fábrica não pode duplicar o do runtime"
      assert_not_includes types, "run_created", "eventos de ciclo de vida do runtime são registrados só pela fábrica"

      servente = @project.agents.find_by(slug: "pesquisador")
      assert_equal "done", servente.status
      assert_equal "worker", servente.role
      assert_equal "Servente de Pedreiro", servente.name
      assert_equal 1, @project.agents.where(role: "worker").count

      store_events = finished.events.where(source: "supervised")
      assert store_events.any?
      assert store_events.all? { |event| event.store_event_id.to_s.start_with?("s:") }
      crashed = store_events.find_by(event_type: "subagent_crashed")
      assert_equal "Servente de Pedreiro", crashed.agent_name
      assert crashed.payload["reason"].present?
    end
  end

  test "interrompe com SIGTERM, preserva checkpoint e retoma até concluir" do
    with_temp_dir do |dir|
      run = create_run(
        @task, @leader,
        provider: "mock", model: "simulação", store_path: File.join(dir, "run.sqlite3"),
        config: { "latency_ms" => 650, "timeout" => 90, "max_restarts" => 3, "max_steps" => 8 }
      )
      executor = Runs::SupervisedExecutor.new(run, poll_interval: 0.08)
      thread = Thread.new { executor.start! }

      # espera o runtime iniciar o processamento antes de interromper
      40.times do
        break if run.reload.pid.present? && run.events.where(event_type: "llm_requested").exists?

        sleep 0.1
      end
      Runs::Interrupter.new(run).call
      thread.join(30)
      assert_not thread.alive?, "executor deveria encerrar após a interrupção"

      run.reload
      assert_equal "interrupted", run.status
      assert_equal "open", @task.reload.status
      assert run.resumable?
      assert_includes run.events.pluck(:event_type), "run_interrupted"
      assert File.exist?(run.store_path)

      resumed = Runs::SupervisedExecutor.new(run, poll_interval: 0.08).resume!.reload
      assert_equal "completed", resumed.status
      assert_equal "in_review", @task.reload.status
      assert_includes resumed.events.pluck(:event_type), "run_resumed"
    end
  end

  test "falha com mensagem clara quando a chave de IA não está configurada" do
    with_env("OPENCODE_API_KEY_SELF_AGENT" => nil) do
      run = create_run(@task, @leader, provider: "openai", model: "deepseek-v4.1-flash", config: { "timeout" => 60 })

      finished = Runs::SupervisedExecutor.new(run, poll_interval: 0.05).start!.reload

      assert_equal "failed", finished.status
      assert_includes finished.error, "OPENCODE_API_KEY_SELF_AGENT"
      assert_equal "open", @task.reload.status
      assert_equal "failed", @leader.reload.status
      assert_nil finished.pid
    end
  end
  test "recusa URL base fora da allowlist antes de iniciar o processo" do
    with_env("OPENCODE_API_KEY_SELF_AGENT" => "oc_sk_teste") do
      run = create_run(@task, @leader, provider: "openai", model: "deepseek-v4.1-flash",
                       base_url: "https://evil.example/v1", config: { "timeout" => 60 })

      finished = Runs::SupervisedExecutor.new(run, poll_interval: 0.05).start!.reload

      assert_equal "failed", finished.status
      assert_includes finished.error, "política de segurança"
      assert_nil finished.pid
      assert_equal "open", @task.reload.status
    end
  end
end
