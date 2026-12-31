require "test_helper"

class Runs::DispatcherTest < ActiveSupport::TestCase
  setup do
    @project = create_project
    @leader = create_leader(@project, name: "Vitrine")
    @opencode = create_opencode_agent(@project)
  end

  test "cria tarefa rápida e run mock a partir de um objetivo livre" do
    assert_enqueued_jobs 1, only: RunJob do
      result = Runs::Dispatcher.dispatch!(agent: @leader, objective: "Planejar o lançamento do café gelado", mode: "mock")
      @dispatched_run = result.run
      assert_equal "Planejar o lançamento do café gelado", result.task.title
      assert_equal "Planejar o lançamento do café gelado", result.task.description
      assert_equal "open", result.task.status
    end

    run = @dispatched_run.reload
    assert_equal "queued", run.status
    assert_equal "supervised", run.engine
    assert_equal "mock", run.provider
    assert_equal "simulação", run.model
    assert_equal @leader.id, run.agent_id
    assert_equal 3, run.config["max_restarts"]
    assert_equal 10, run.config["max_steps"]
    assert_includes run.objective, "Planejar o lançamento do café gelado"
    assert_includes run.objective, "sem acesso a shell ou arquivos"
    assert_equal 1, run.task.events.where(event_type: "run_queued").count
  end

  test "exige chave de IA para runs reais da equipe supervisionada" do
    task = create_task(@project)
    with_env("OPENCODE_API_KEY_SELF_AGENT" => nil) do
      error = assert_raises(Runs::Dispatcher::Error) do
        Runs::Dispatcher.dispatch!(agent: @leader, task: task, mode: "real")
      end
      assert_includes error.message, "OPENCODE_API_KEY_SELF_AGENT"
    end
    assert_equal 0, task.runs.count
  end

  test "monta run supervisionado real com o gateway OpenCode e a configuração vigente" do
    task = create_task(@project, acceptance_criteria: "Critério A\nCritério B")
    with_env("OPENCODE_API_KEY_SELF_AGENT" => "oc_sk_teste") do
      result = Runs::Dispatcher.dispatch!(agent: @leader, task: task, mode: "real", extra: "Foque em testes")
      run = result.run
      assert_equal "openai", run.provider
      assert_equal Setting.get("supervised_model"), run.model
      assert_equal Setting.get("supervised_base_url"), run.base_url
      assert_equal "queued", run.status
      assert_includes run.objective, "Critério A"
      assert_includes run.objective, "Instruções adicionais:\nFoque em testes"
    end
  end

  test "monta run OpenCode com agente e modelo do roster" do
    task = create_task(@project)
    result = Runs::Dispatcher.dispatch!(agent: @opencode, task: task)
    run = result.run
    assert_equal "opencode", run.engine
    assert_equal "opencode", run.provider
    assert_equal "opencode/deepseek-v4.1-flash-free", run.model
    assert_equal "build", run.config["opencode_agent"]
    assert_includes run.objective, "pode ler/editar arquivos e rodar comandos"
  end

  test "impede duas execuções simultâneas na mesma tarefa" do
    task = create_task(@project)
    Runs::Dispatcher.dispatch!(agent: @leader, task: task, mode: "mock")
    error = assert_raises(Runs::Dispatcher::Error) do
      Runs::Dispatcher.dispatch!(agent: @opencode, task: task)
    end
    assert_includes error.message, "em andamento"
  end

  test "subagente do roster dispara pelo líder do projeto" do
    worker = Agent.find_or_create_worker!(project: @project, name: "pesquisador")
    result = Runs::Dispatcher.dispatch!(agent: worker, task: create_task(@project), mode: "mock")
    assert_equal @leader.id, result.run.agent_id
  end

  test "recusa agente de outro projeto e objetivo vazio" do
    other = create_project
    foreign = create_leader(other)
    task = create_task(@project)
    error = assert_raises(Runs::Dispatcher::Error) { Runs::Dispatcher.dispatch!(agent: foreign, task: task, mode: "mock") }
    assert_includes error.message, "não pertence ao projeto"

    error = assert_raises(Runs::Dispatcher::Error) { Runs::Dispatcher.dispatch!(agent: @leader, objective: "  ", mode: "mock") }
    assert_includes error.message, "Descreva o objetivo"
  end

  test "inclui feedback da última revisão no próximo objetivo" do
    task = create_task(@project, status: "changes_requested", review_notes: "Detalhar o estado vazio")
    result = Runs::Dispatcher.dispatch!(agent: @leader, task: task, mode: "mock")
    assert_includes result.run.objective, "Feedback da última revisão (humana ou Q.A.)"
    assert_includes result.run.objective, "Detalhar o estado vazio"
  end
  test "respeita o teto global de execuções ativas" do
    Setting.set("max_active_runs", 1)
    create_run(create_task(@project), @leader, status: "running", provider: "mock")

    error = assert_raises(Runs::Dispatcher::Error) do
      Runs::Dispatcher.dispatch!(agent: @leader, task: create_task(@project), mode: "mock")
    end
    assert_includes error.message, "Limite de 1"
  ensure
    Setting.reset!("max_active_runs")
  end

  test "recusa URL base fora da allowlist no despacho real" do
    Setting.set("supervised_base_url", "https://evil.example/v1")
    with_env("OPENCODE_API_KEY_SELF_AGENT" => "oc_sk_teste") do
      error = assert_raises(Runs::Dispatcher::Error) do
        Runs::Dispatcher.dispatch!(agent: @leader, task: create_task(@project), mode: "real")
      end
      assert_includes error.message, "política de segurança"
    end
  ensure
    Setting.reset!("supervised_base_url")
  end
test "recusa nova execução de trabalho quando a tarefa não está em A fazer" do
    %w[testing in_review approved deployed].each do |status|
      task = create_task(@project, title: "Tarefa #{status}", status: status)
      error = assert_raises(Runs::Dispatcher::Error) { Runs::Dispatcher.dispatch!(agent: @opencode, task: task) }
      assert_includes error.message, "não aceita uma nova execução"
      assert_equal 0, task.runs.count
    end

    retrabalho = create_task(@project, title: "Devolvida", status: "changes_requested")
    assert_difference -> { retrabalho.runs.count }, 1 do
      Runs::Dispatcher.dispatch!(agent: @opencode, task: retrabalho)
    end
  end
end
