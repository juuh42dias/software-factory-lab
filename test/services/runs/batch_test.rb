require "test_helper"

class Runs::BatchTest < ActiveSupport::TestCase
  setup do
    @project = create_project(name: "Obra")
    @leader = create_leader(@project, name: "Mestre de Obras")
    @arquiteto = create_opencode_agent(@project, name: "Arquiteto", opencode_agent: "arquiteto", slug: "arquiteto", position: 10)
    @pintor = create_opencode_agent(@project, name: "Pintor", opencode_agent: "pintor", slug: "pintor", position: 11)
    @servente = create_opencode_agent(@project, name: "Servente de Pedreiro", opencode_agent: "servente-de-pedreiro", slug: "servente_de_pedreiro", role: "worker", position: 5)
    @fiscal = create_opencode_agent(@project, name: "Fiscal de Obras", opencode_agent: "fiscal", slug: "fiscal_de_obras", position: 14)
    Setting.set("max_active_runs", 3)
  end

  teardown do
    Setting.reset!("max_active_runs")
  end

  test "distribui as tarefas em A fazer em rodízio entre líder e agentes OpenCode, sem subagente nem Fiscal (Q.A.)" do
    tasks = 5.times.map { |i| create_task(@project, title: "Fila #{i}") }

    with_env("OPENCODE_API_KEY_SELF_AGENT" => "oc_sk_teste") do
      result = Runs::Batch.run!(tasks: tasks, project: @project)
      batch = result.batch

      assert batch.present?
      assert_equal 5, batch.total_count
      assert_equal [ @leader.id, @arquiteto.id, @pintor.id, @leader.id, @arquiteto.id ], batch.items.map(&:agent_id)
      assert_not_includes batch.items.map(&:agent_id), @servente.id
      assert_not_includes batch.items.map(&:agent_id), @fiscal.id
      assert_equal 0, result.skipped_without_crew
    end
  end

  test "ignora tarefas fora de A fazer ou com execução ativa e conta projetos sem equipe" do
    prontas = 2.times.map { |i| create_task(@project, title: "Pronta #{i}") }
    rodando = create_task(@project, title: "Rodando")
    create_run(rodando, @leader, status: "running")
    entregue = create_task(@project, title: "Entregue", status: "approved")
    sem_equipe = create_project(name: "Sem equipe")
    orfa = create_task(sem_equipe, title: "Órfã")

    with_env("OPENCODE_API_KEY_SELF_AGENT" => "oc_sk_teste") do
      result = Runs::Batch.run!(tasks: [ *prontas, rodando, entregue, orfa ], project: nil)
      batch = result.batch

      assert_equal 2, batch.items.count
      assert_equal prontas.map(&:id), batch.items.map(&:task_id)
      assert_equal 1, result.skipped_without_crew
      assert_nil orfa.reload.agent_id
      assert_equal 1, rodando.runs.count
    end
  end

  test "inicia até o teto, segura o restante e libera a próxima vaga quando uma execução termina" do
    Setting.set("max_active_runs", 2)
    tasks = 4.times.map { |i| create_task(@project, title: "Fila #{i}") }

    with_env("OPENCODE_API_KEY_SELF_AGENT" => "oc_sk_teste") do
      batch = Runs::Batch.run!(tasks: tasks, project: @project).batch

      assert_equal [ "dispatched", "dispatched", "waiting", "waiting" ], batch.items.map(&:status)
      assert_equal 2, Run.where(task_id: tasks.map(&:id)).count
      first_run = batch.items.first.run
      assert_equal "queued", first_run.status

      assert_enqueued_jobs 1, only: RunJob do
        assert Runs::Finalizer.complete!(first_run, result: "Feito")
      end

      items = batch.items.reload
      assert_equal [ "dispatched", "dispatched", "dispatched", "waiting" ], items.map(&:status)
      assert_equal 3, Run.where(task_id: tasks.map(&:id)).count
      assert_not_nil items.third.run
    end
  end

  test "não duplica tarefas que já estão aguardando em outro lote e pula item que saiu de A fazer" do
    Setting.set("max_active_runs", 1)
    tasks = 3.times.map { |i| create_task(@project, title: "Fila #{i}") }

    with_env("OPENCODE_API_KEY_SELF_AGENT" => "oc_sk_teste") do
      first = Runs::Batch.run!(tasks: tasks, project: @project)
      assert_equal [ "dispatched", "waiting", "waiting" ], first.batch.items.map(&:status)

      second = Runs::Batch.run!(tasks: tasks, project: @project)
      assert_nil second.batch

      waiting_item = first.batch.items.reload.second
      waiting_item.task.update!(status: "approved", reviewer: "Ana", reviewed_at: Time.current)

      assert_enqueued_jobs 1, only: RunJob do
        assert Runs::Finalizer.complete!(first.batch.items.reload.first.run, result: "ok")
      end

      items = first.batch.items.reload.index_by(&:task_id)
      assert_equal "skipped", items[waiting_item.task_id].status
      assert_includes items[waiting_item.task_id].note, "saiu de A fazer"
      assert_equal "dispatched", items[tasks.last.id].status
    end
  end

  test "pula o item com erro de despacho e continua os próximos" do
    tasks = 2.times.map { |i| create_task(@project, title: "Fila #{i}") }

    with_env("OPENCODE_API_KEY_SELF_AGENT" => nil) do
      batch = Runs::Batch.run!(tasks: tasks, project: @project).batch
      items = batch.items.reload

      # 1ª tarefa vai para o líder (supervisionado real): sem chave, é pulada.
      assert_equal "skipped", items.first.status
      assert_includes items.first.note, "OPENCODE_API_KEY_SELF_AGENT"
      # 2ª vai para o Arquiteto (OpenCode): não precisa da chave no despacho.
      assert_equal "dispatched", items.second.status
      assert_equal @arquiteto.id, items.second.agent_id
    end
  end
end
