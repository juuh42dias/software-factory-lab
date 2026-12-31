require "test_helper"

class FactoryFlowsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @project = create_project(name: "Geral", slug: "geral", color: "#6f8cff", repo_url: "https://github.com/juuh42dias/software-factory-lab")
    @leader = create_leader(@project, name: "Maestro")
    @opencode = create_opencode_agent(@project, name: "OpenCode Build")
  end

  test "tela da equipe mostra projetos e agentes e o filtro de status funciona" do
    get factory_path
    assert_response :success
    assert_select "h1", "Equipe"
    assert_select ".tree-group", 1
    assert_select ".tree-row", 2
    assert_select ".agent-name", text: "Maestro"
    assert_includes response.body, "experimental"

    worker = Agent.find_or_create_worker!(project: @project, name: "pesquisador")
    worker.update_columns(status: "working")

    get tree_factory_path(status: "working")
    assert_response :success
    assert_includes response.body, "Servente de Pedreiro"
    assert_not_includes response.body, "OpenCode Build"
    assert_includes response.body, 'data-live="true"'
  end

  test "cria, edita e lista tarefas com critérios de aceite" do
    get new_task_path
    assert_response :success

    assert_difference -> { Task.count }, 1 do
      post tasks_path, params: { task: { project_id: @project.id, title: "Lista de desejos", description: "Adicionar wishlist", acceptance_criteria: "Não duplicar itens\nIsolar por usuário", priority: "high" } }
    end
    task = Task.order(:id).last
    assert_redirected_to task_path(task)
    follow_redirect!
    assert_response :success
    assert_select "h1", "Lista de desejos"
    assert_includes response.body, "Não duplicar itens"
    assert_equal "task_created", task.events.last.event_type

    get tasks_path
    assert_response :success
    assert_select ".task-card", 1

    patch task_path(task), params: { task: { title: "Lista de desejos v2" } }
    assert_redirected_to task_path(task)
    assert_equal "Lista de desejos v2", task.reload.title
  end

  test "despacha execução supervisionada em simulação, aguarda concluir e permite aceite humano" do
    task = create_task(@project, title: "Landing do café", status: "changes_requested", review_notes: "Incluir chamada para ação")

    perform_enqueued_jobs only: RunJob do
      post task_runs_path(task), params: { agent_id: @leader.id, mode: "mock", extra: "Seja objetivo" }
    end
    run = task.runs.sole
    assert_redirected_to run_path(run)

    run.reload
    assert_equal "completed", run.status
    assert_equal "testing", task.reload.status, "execução concluída entra na fase de testes (Q.A.)"
    assert_equal "done", @leader.reload.status
    assert_includes run.objective, "Incluir chamada para ação"
    assert_equal 3, run.run_agents.count
    assert run.events.where(event_type: "subagent_restart_scheduled").exists?

    follow_redirect!
    assert_response :success
    assert_includes response.body, "Resultado entregue"
    assert_includes response.body, "Servente de Pedreiro"

    get task_path(task)
    assert_response :success
    assert_select "#revisao .status-chip", text: /Em testes/
    assert_includes response.body, "Fase de testes (Q.A.)"

    # Sem Fiscal no projeto, a prova (execução + checks verdes) libera para Revisão.
    check = task.checks.create!(name: "Testes", command: "true", status: "passed", exit_code: 0)
    assert Runs::Qa.advance_if_ready!(task)
    assert_equal "in_review", task.reload.status
    check.destroy!

    get task_path(task)
    assert_response :success
    assert_select "#revisao .status-chip", text: /Em revisão/

    post review_task_path(task), params: { decision: "request_changes", reviewer: "Ana", notes: "" }
    assert_redirected_to task_path(task, anchor: "revisao")
    assert_equal "in_review", task.reload.status
    follow_redirect!
    assert_includes response.body, "Descreva o motivo"

    post review_task_path(task), params: { decision: "approve", reviewer: "Ana", notes: "Critérios atendidos" }
    assert_redirected_to task_path(task)
    assert_equal "approved", task.reload.status
    assert_equal "Ana", task.reviewer
    assert_equal "review_approved", task.events.order(:id).last.event_type

    # Deploy manual (projeto sem comando de deploy) leva a tarefa para Concluído.
    post deploy_task_path(task)
    assert_redirected_to task_path(task)
    assert_equal "deployed", task.reload.status
    assert_equal "deployed", task.deploy_status
    assert_not_nil task.deployed_at
    assert_equal "deploy_succeeded", task.events.order(:id).last.event_type
  end

  test "execução OpenCode pode ser despachada pela página do agente com tarefa rápida" do
    assert_enqueued_with(job: RunJob) do
      post agent_runs_path(@opencode), params: { objective: "Responder OK sem ferramentas", mode: "real" }
    end

    task = Task.order(:id).last
    run = task.runs.sole
    assert_redirected_to run_path(run)
    assert_equal "queued", run.status
    assert_equal "opencode", run.engine
    assert_equal "opencode", run.provider
    assert_equal "OpenCode Build", run.agent.name
    assert_equal "Responder OK sem ferramentas", task.description
    assert_includes run.objective, "pode ler/editar arquivos e rodar comandos"
    assert_equal 1, run.events.where(event_type: "run_queued").count
  end

  test "despacho bloqueia execução concorrente e agente ausente" do
    task = create_task(@project)
    create_run(task, @leader, status: "running", provider: "mock")

    post task_runs_path(task), params: { agent_id: @leader.id, mode: "mock" }
    assert_redirected_to task_path(task)
    assert_equal 1, task.runs.count
    follow_redirect!
    assert_includes response.body, "Já existe uma execução em andamento"

    other_project = create_project
    open_task = create_task(other_project)
    post task_runs_path(open_task), params: { agent_id: @leader.id, mode: "mock" }
    follow_redirect!
    assert_includes response.body, "não pertence ao projeto"
  end

  test "checks podem ser adicionados e executados gerando evidência" do
    task = create_task(@project)
    assert_difference -> { task.checks.count }, 1 do
      post task_checks_path(task), params: { check: { name: "Testes", command: "echo testes ok" } }
    end
    check = task.checks.sole
    assert_equal "pending", check.status
    assert_equal "check_added", task.events.order(:id).last.event_type

    with_temp_dir do |dir|
      Setting.set("workspace_root", dir)
      begin
        perform_enqueued_jobs only: CheckExecutionJob do
          post run_task_check_path(task, check)
        end
      ensure
        Setting.reset!("workspace_root")
      end
    end
    assert_redirected_to task_path(task, anchor: "checks")
    check.reload
    assert_equal "passed", check.status
    assert_includes check.output, "testes ok"

    delete task_check_path(task, check)
    assert_redirected_to task_path(task, anchor: "checks")
    assert_equal 0, task.checks.count
  end

  test "página de execução, painel parcial, interrupção de run na fila e retry" do
    task = create_task(@project)
    run = create_run(task, @leader, provider: "mock", status: "queued")

    get run_path(run)
    assert_response :success
    assert_select "h1", "Execução ##{run.id}"

    get panel_run_path(run)
    assert_response :success
    assert_includes response.body, 'data-live="true"'

    post interrupt_run_path(run)
    assert_redirected_to run_path(run)
    assert_equal "cancelled", run.reload.status
    assert_equal "open", task.reload.status

    post resume_run_path(run)
    follow_redirect!
    assert_includes response.body, "não pode ser retomada"

    post retry_run_path(run)
    new_run = Run.order(:id).last
    assert_not_equal run.id, new_run.id
    assert_redirected_to run_path(new_run)
    assert_equal "queued", new_run.status
  end

  test "adiciona agente OpenCode ao projeto e atualiza projeto e agente" do
    stub_method(OpenCode::ServerManager, :client, ->(*) { raise OpenCode::ServerManager::Error, "servidor desligado no teste" }) do
      get new_agent_path
      assert_response :success
      assert_select "select[name='agent[opencode_agent]'] option", minimum: 4

      assert_difference -> { @project.agents.count }, 1 do
        post project_agents_path(@project), params: { agent: { project_id: @project.id, name: "", opencode_agent: "plan", model: "opencode/big-pickle" } }
      end
    end
    agent = @project.agents.order(:id).last
    assert_equal "OpenCode · plan", agent.name
    assert_equal "opencode/big-pickle", agent.model
    assert_redirected_to agent_path(agent)
    follow_redirect!
    assert_includes response.body, "OpenCode · plan"

    patch agent_path(agent), params: { agent: { name: "Planejador", model: "deepseek-v4.1-flash-free" } }
    assert_equal "Planejador", agent.reload.name
    assert_equal "opencode/deepseek-v4.1-flash-free", agent.model
  end

  test "projeto exibe painel GitHub, salva repositório e importa issues" do
    get project_path(@project)
    assert_response :success
    assert_includes response.body, "GitHub · backlog"
    assert_includes response.body, "juuh42dias/software-factory-lab"

    patch project_path(@project), params: { project: { repo_url: "https://github.com/juuh42dias/outro-repo", description: "Coordenação" } }
    assert_redirected_to project_path(@project)
    assert_equal "juuh42dias/outro-repo", @project.reload.github_repo

    patch project_path(@project), params: { project: { repo_url: "https://gitlab.com/x/y" } }
    assert_response :unprocessable_entity
    assert_includes response.body, "GitHub"

    fake_result = Github::IssueImport::Result.new(project: @project, created: 2, updated: 1, unchanged: 0, closed: 0)
    stub_method(Github::IssueImport, :call, ->(*) { fake_result }) do
      post import_issues_project_path(@project)
    end
    assert_redirected_to project_path(@project)
    follow_redirect!
    assert_includes response.body, "2 nova(s), 1 atualizada(s)"

    stub_method(Github::IssueImport, :call, ->(*) { raise Github::IssueImport::Error, "gh offline" }) do
      post import_issues_tasks_path
    end
    follow_redirect!
    assert_includes response.body, "gh offline"
  end

  test "ajustes exibe configuração, salva valores e testa conexão" do
    stub_method(OpenCode::ServerManager, :status, ->(*) { { running: false, home: "/tmp/opencode-teste" } }) do
      get settings_path
    end
    assert_response :success
    assert_includes response.body, "OPENCODE_API_KEY_SELF_AGENT"
    assert_includes response.body, "experimental"
    assert_not_includes response.body, "oc_sk_", "a interface não deve exibir nenhum trecho da chave"

    patch settings_path, params: { settings: { supervised_max_restarts: "5", supervised_model: "glm-5.3-flash", supervised_provider: "mock", supervised_timeout: "300", capabilities: [ "", "web_search" ] } }
    assert_redirected_to settings_path
    assert_equal 5, Setting.get("supervised_max_restarts")
    assert_equal "glm-5.3-flash", Setting.get("supervised_model")
    assert_equal "mock", Setting.get("supervised_provider")
    assert_equal [ "web_search" ], Setting.get("supervised_capabilities")

    patch settings_path, params: { settings: { max_active_runs: "4", opencode_allow_shell: "1" } }
    assert_redirected_to settings_path
    assert_equal 4, Setting.get("max_active_runs")
    assert_equal true, Setting.boolean("opencode_allow_shell")

    patch settings_path, params: { settings: { max_active_runs: "0", opencode_allow_shell: "0" } }
    assert_response :unprocessable_entity
    assert_includes response.body, "pelo menos 1"
    assert_equal 4, Setting.get("max_active_runs")
    assert_equal true, Setting.boolean("opencode_allow_shell")

    patch settings_path, params: { settings: { supervised_base_url: "ftp://invalida" } }
    assert_response :unprocessable_entity
    assert_includes response.body, "precisa começar com http"

    patch settings_path, params: { settings: { supervised_base_url: "https://evil.example/v1" } }
    assert_response :unprocessable_entity
    assert_includes response.body, "política de segurança"
    assert_equal "https://opencode.ai/inference/go/openai/v1", Setting.get("supervised_base_url")

    patch settings_path, params: { settings: { workspace_root: "/" } }
    assert_response :unprocessable_entity
    assert_includes response.body, "raiz do sistema"

    stub_method(OpenCode::Inference, :list_models, ->(*) { [ "deepseek-v4.1-flash", "glm-5.3-flash", "gpt-5.6-luna" ] }) do
      post test_connection_settings_path, params: { base_url: "https://opencode.ai/inference/go/openai/v1" }
    end
    assert_redirected_to settings_path
    follow_redirect!
    assert_includes response.body, "Conexão com o OpenCode OK"
    assert_includes response.body, "3 modelos disponíveis"

    stub_method(OpenCode::Inference, :list_models, ->(*) { raise "não deveria consultar host fora da allowlist" }) do
      post test_connection_settings_path, params: { base_url: "https://evil.example/v1" }
    end
    follow_redirect!
    assert_includes response.body, "não permitida pela política de segurança"
  ensure
    %w[supervised_max_restarts supervised_model supervised_provider supervised_timeout supervised_capabilities supervised_base_url
       max_active_runs opencode_allow_shell workspace_root].each { |key| Setting.reset!(key) }
  end

  test "envia cabeçalhos de segurança: CSP com nonce, Permissions-Policy e padrões do Rails" do
    get root_path
    assert_response :success

    csp = response.headers["Content-Security-Policy"].to_s
    assert_includes csp, "default-src 'self'"
    assert_includes csp, "object-src 'none'"
    assert_includes csp, "frame-ancestors 'none'"
    assert_includes csp, "base-uri 'self'"
    assert_includes csp, "form-action 'self'"
    script_src = csp.split(";").map(&:strip).find { |directive| directive.start_with?("script-src") }.to_s
    assert_includes script_src, "'nonce-"
    assert_not_includes script_src, "unsafe-inline"
    assert_not_includes csp, "unsafe-eval"
    assert_match(/<script[^>]+nonce="[^"]+"/, response.body)

    assert_includes response.headers["Permissions-Policy"], "camera=()"
    assert_equal "SAMEORIGIN", response.headers["X-Frame-Options"]
    assert_equal "nosniff", response.headers["X-Content-Type-Options"]
    assert_equal "strict-origin-when-cross-origin", response.headers["Referrer-Policy"]
  end

  test "exige HTTP Basic quando FACTORY_AUTH_USER e FACTORY_AUTH_PASSWORD estão definidos" do
    with_env("FACTORY_AUTH_USER" => "ana", "FACTORY_AUTH_PASSWORD" => "senha-forte-de-teste") do
      get root_path
      assert_response :unauthorized
      assert_includes response.headers["WWW-Authenticate"].to_s, "Basic"

      bad = ActionController::HttpAuthentication::Basic.encode_credentials("ana", "errada")
      get root_path, headers: { "Authorization" => bad }
      assert_response :unauthorized

      good = ActionController::HttpAuthentication::Basic.encode_credentials("ana", "senha-forte-de-teste")
      get root_path, headers: { "Authorization" => good }
      assert_response :success
    end

    get root_path
    assert_response :success
  end

  test "painel e páginas de agente renderizam com dados reais" do
    task = create_task(@project, status: "in_review")
    run = create_run(task, @leader, provider: "mock", status: "completed", result: "Plano pronto", started_at: 2.seconds.ago, finished_at: Time.current, duration_ms: 2000)
    run.run_agents.create!(agent: @leader, name: "Maestro", role: "supervisor", status: "completed")
    run.events.create!(project: @project, task: task, source: "factory", event_type: "run_completed", summary: "Execução concluída", occurred_at: Time.current)

    get agent_path(@leader)
    assert_response :success
    assert_includes response.body, "Plano pronto"
    assert_includes response.body, "Iniciar execução"

    get dashboard_path
    assert_response :success
    assert_select "h1", "Painel"
    assert_includes response.body, "Funil da fábrica"
    assert_includes response.body, "100%"
  end

  test "ajustes exibem e salvam Q.A. e timeout de deploy" do
    stub_method(OpenCode::ServerManager, :status, ->(*) { { running: false, home: "/tmp/opencode-teste" } }) do
      get settings_path
    end
    assert_response :success
    assert_includes response.body, "Testes (Q.A.) e deploy"
    assert_includes response.body, "Critérios de Q.A."

    patch settings_path, params: { settings: { qa_enabled: "0", qa_criteria: "- Cético\n- Sem inventar testes", deploy_timeout: "900" } }
    assert_redirected_to settings_path
    assert_equal false, Setting.boolean("qa_enabled")
    assert_equal "- Cético\n- Sem inventar testes", Setting.get("qa_criteria")
    assert_equal 900, Setting.get("deploy_timeout")

    patch settings_path, params: { settings: { deploy_timeout: "0" } }
    assert_response :unprocessable_entity
    assert_includes response.body, "timeout do deploy precisa estar entre 1 e 7200"
    assert_equal 900, Setting.get("deploy_timeout")
  ensure
    %w[qa_enabled qa_criteria deploy_timeout].each { |key| Setting.reset!(key) }
  end

  test "ajustes exibem e salvam auto-approve, critérios de revisão e merge de PR" do
    stub_method(OpenCode::ServerManager, :status, ->(*) { { running: false, home: "/tmp/opencode-teste" } }) do
      get settings_path
    end
    assert_response :success
    assert_includes response.body, "Revisão automática e merge de PR"
    assert_includes response.body, "Auto-approve pela revisão do Mestre de Obras"
    assert_includes response.body, "Critérios de revisão"

    patch settings_path, params: { settings: {
      auto_approve_enabled: "1", review_criteria: "- Critério A\n- Critério B",
      pr_merge_on_approve: "0", pr_merge_method: "squash"
    } }
    assert_redirected_to settings_path
    assert_equal true, Setting.boolean("auto_approve_enabled")
    assert_equal "- Critério A\n- Critério B", Setting.get("review_criteria")
    assert_equal false, Setting.boolean("pr_merge_on_approve")
    assert_equal "squash", Setting.get("pr_merge_method")

    patch settings_path, params: { settings: { pr_merge_method: "fast-forward" } }
    assert_response :unprocessable_entity
    assert_includes response.body, "Método de merge inválido"
    assert_equal "squash", Setting.get("pr_merge_method")
  ensure
    %w[auto_approve_enabled review_criteria pr_merge_on_approve pr_merge_method].each { |key| Setting.reset!(key) }
  end
test "ajustes com erro preservam os valores digitados e recusam workspace dentro do repositório" do
    patch settings_path, params: { settings: {
      deploy_timeout: "0", default_reviewer: "Revisor Preservado", qa_criteria: "- critério preservado"
    } }
    assert_response :unprocessable_entity
    assert_select ".settings-errors"
    assert_select "input[name='settings[default_reviewer]'][value='Revisor Preservado']"
    assert_select "textarea[name='settings[qa_criteria]']", text: /critério preservado/
    assert_not_equal 0, Setting.get("deploy_timeout").to_i

    patch settings_path, params: { settings: { workspace_root: Rails.root.join("tmp").to_s } }
    assert_response :unprocessable_entity
    assert_includes response.body, "fora do repositório da Fábrica Lab"
    assert_equal "", Setting.get("workspace_root").to_s
  ensure
    %w[deploy_timeout default_reviewer qa_criteria workspace_root].each { |key| Setting.reset!(key) }
  end
end
