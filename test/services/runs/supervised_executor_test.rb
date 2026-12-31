require "test_helper"

class Runs::SupervisedExecutorTest < ActiveSupport::TestCase
  setup do
    @project = create_project
    @leader = create_leader(@project, name: "Vitrine")
    @task = create_task(@project)
  end

  test "executa o runtime supervisionado (mock), espelha agentes e eventos e conclui a tarefa para testes" do
    with_temp_dir do |dir|
      run = create_run(
        @task, @leader,
        provider: "mock", model: "simulação", store_path: File.join(dir, "run.sqlite3"),
        config: { "latency_ms" => 5, "timeout" => 60, "max_restarts" => 3, "max_steps" => 8 }
      )

      finished = Runs::SupervisedExecutor.new(run, poll_interval: 0.08).start!.reload

      assert_equal "completed", finished.status
      assert_equal "testing", @task.reload.status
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
      assert_equal "testing", @task.reload.status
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

  test "halt cooperativo no runtime vira execução interrompida retomável" do
    with_temp_dir do |dir|
      run = create_run(
        @task, @leader,
        provider: "mock", model: "simulação", store_path: File.join(dir, "run.sqlite3"),
        config: { "latency_ms" => 650, "timeout" => 90, "max_restarts" => 3, "max_steps" => 8 }
      )
      executor = Runs::SupervisedExecutor.new(run, poll_interval: 0.08)
      thread = Thread.new { executor.start! }

      60.times do
        break if run.reload.store_run_id.present? && run.events.where(event_type: "llm_requested").exists?

        sleep 0.1
      end
      SupervisedAgents::Store.open(run.store_path, migrate: false) do |store|
        stored = store.list_runs.first
        store.halt_run!(stored[:id], reason: "pausa de teste")
      end
      thread.join(30)
      assert_not thread.alive?, "executor deveria encerrar após o halt"

      run.reload
      assert_equal "interrupted", run.status, "halt é mapeado para interrompida (retomável)"
      assert_includes run.error, "pausa de teste"
      assert_equal "open", @task.reload.status
      assert run.resumable?
      assert_includes run.events.pluck(:event_type), "run_interrupted"
      assert_not_includes run.events.pluck(:event_type), "run_halted", "evento de ciclo de vida do runtime não é duplicado"

      resumed = Runs::SupervisedExecutor.new(run, poll_interval: 0.08).resume!.reload
      assert_equal "completed", resumed.status
      assert_equal "testing", @task.reload.status
    end
  end

  test "cancel cooperativo no runtime vira execução cancelada terminal e espelha agentes sem erro" do
    with_temp_dir do |dir|
      run = create_run(
        @task, @leader,
        provider: "mock", model: "simulação", store_path: File.join(dir, "run.sqlite3"),
        config: { "latency_ms" => 650, "timeout" => 90, "max_restarts" => 3, "max_steps" => 8 }
      )
      executor = Runs::SupervisedExecutor.new(run, poll_interval: 0.08)
      thread = Thread.new { executor.start! }

      60.times do
        break if run.reload.store_run_id.present? && run.events.where(event_type: "llm_requested").exists?

        sleep 0.1
      end
      SupervisedAgents::Store.open(run.store_path, migrate: false) do |store|
        stored = store.list_runs.first
        store.cancel_run!(stored[:id], reason: "cancelada de teste")
      end
      thread.join(30)
      assert_not thread.alive?, "executor deveria encerrar após o cancel"

      run.reload
      assert_equal "cancelled", run.status
      assert_includes run.error, "cancelada de teste"
      assert_equal "open", @task.reload.status
      assert_not run.resumable?
      assert_includes run.events.pluck(:event_type), "run_cancelled"
      assert_not_includes run.events.pluck(:event_type), "run_halted"
      assert run.run_agents.exists?, "agentes do runtime devem ser espelhados no cancelamento"
      assert_not_includes run.run_agents.pluck(:status), "cancelled", "RunAgent não tem status cancelled"
      assert_includes run.run_agents.pluck(:status), "interrupted"
    end
  end

  test "migra banco SQLite legado da v0.1 antes de retomar um checkpoint" do
    with_temp_dir do |dir|
      run = create_run(
        @task, @leader,
        provider: "mock", model: "simulação", store_path: File.join(dir, "run.sqlite3"),
        config: { "latency_ms" => 650, "timeout" => 90, "max_restarts" => 3, "max_steps" => 8 }
      )
      executor = Runs::SupervisedExecutor.new(run, poll_interval: 0.08)
      thread = Thread.new { executor.start! }
      40.times do
        break if run.reload.pid.present? && run.events.where(event_type: "llm_requested").exists?

        sleep 0.1
      end
      Runs::Interrupter.new(run).call
      thread.join(30)
      assert_equal "interrupted", run.reload.status

      # Emula um arquivo criado pela v0.1 (tabelas sem prefixo).
      db = SQLite3::Database.new(run.store_path)
      db.execute("DROP INDEX IF EXISTS idx_supervised_agents_runs_idempotency_live")
      db.execute("DROP INDEX IF EXISTS idx_supervised_agents_events_run")
      db.execute("DROP INDEX IF EXISTS idx_supervised_agents_agents_run")
      db.execute("DROP INDEX IF EXISTS idx_supervised_agents_runs_status")
      db.execute("ALTER TABLE supervised_agents_runs RENAME TO runs")
      db.execute("ALTER TABLE supervised_agents_agents RENAME TO agents")
      db.execute("ALTER TABLE supervised_agents_contexts RENAME TO contexts")
      db.execute("ALTER TABLE supervised_agents_events RENAME TO events")
      db.close

      legacy = Runs::SupervisedStore.new(run.store_path).read
      assert legacy && legacy[:run]["id"] == run.store_run_id, "leitor deve entender o schema legado antes da migração"

      resumed = Runs::SupervisedExecutor.new(run, poll_interval: 0.08).resume!.reload
      assert_equal "completed", resumed.status
      assert_equal "testing", @task.reload.status

      table_names = SQLite3::Database.new(run.store_path).execute("SELECT name FROM sqlite_master WHERE type = 'table'").flatten
      assert_includes table_names, "supervised_agents_runs"
      assert_not_includes table_names, "runs"
      assert_equal false, Runs::SupervisedStore.migrate_legacy!(run.store_path), "migração legada deve ser idempotente"
    end
  end
test "retomar uma run de revisão não muda o status da tarefa para running" do
    with_temp_dir do |dir|
      task = create_task(@project, title: "Revisão", status: "in_review")
      path = File.join(dir, "review.sqlite3")
      SQLite3::Database.new(path).close
      run = create_run(task, @leader, kind: "review", status: "interrupted", store_path: path, store_run_id: "run_review", provider: "mock")

      executor = Runs::SupervisedExecutor.new(run)
      executor.define_singleton_method(:launch) { |_mode| nil }
      executor.define_singleton_method(:monitor!) { nil }
      executor.resume!

      assert_equal "running", run.reload.status
      assert_equal "in_review", task.reload.status, "tarefa deve continuar em Revisão durante o resume"
      assert_equal "working", @leader.reload.status
    end
  end

  test "watch encerra processo órfão de run terminal (inclusive failed/completed) e não deixa rodando" do
    with_temp_dir do |dir|
      alive = true
      signals = []
      control = Object.new
      control.define_singleton_method(:alive?) { |_pid| alive }
      control.define_singleton_method(:terminate) do |_pid, signal:|
        signals << signal
        alive = false if signal == "TERM"
      end
      run = create_run(@task, @leader, status: "failed", error: "já falhou", engine: "supervised", provider: "mock",
                       pid: 999_001, store_path: File.join(dir, "run.sqlite3"), store_run_id: "run_x")

      result = Runs::SupervisedExecutor.new(run, process_control: control).watch!

      assert_equal [ "TERM" ], signals
      assert_equal "failed", result.reload.status
    end
  end

  test "resume processa conclusão do CLI que chega antes do primeiro poll" do
    task = create_task(@project, title: "Retomada rápida", status: "running")
    run = create_run(task, @leader, status: "running", engine: "supervised", provider: "mock",
                     store_path: "/tmp/nao-usado.sqlite3", store_run_id: "run_x")
    executor = Runs::SupervisedExecutor.new(run)
    executor.instance_variable_set(:@resuming, true)
    fake = { run: { "id" => "run_x", "status" => "completed", "result" => "Concluiu rápido" }, agents: [], events: [] }
    executor.define_singleton_method(:secure_store_files!) { }
    executor.define_singleton_method(:read_store) { fake }
    executor.define_singleton_method(:sync_agents!) { |_agents| nil }
    executor.define_singleton_method(:sync_events!) { |_events| nil }

    assert executor.sync!
    assert_equal "completed", run.reload.status
    assert_equal "testing", task.reload.status
  end
end
