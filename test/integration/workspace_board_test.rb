require "test_helper"

class WorkspaceBoardTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @project = create_project(name: "Café Gelado", slug: "cafe-gelado", repo_url: "https://github.com/juuh42dias/mini-cafe-gelado")
    @leader = create_leader(@project, name: "Vitrine")
  end

  test "trabalho mostra as cinco estações, prova separa Provando de Precisa de você e permite adicionar tarefa e importar issues" do
    planned_task = create_task(@project, title: "Ajustar rodapé")
    create_task(@project, title: "Construindo agora", status: "running")
    create_task(@project, title: "Sem prova ainda", status: "in_review")
    ready_task = create_task(@project, title: "Pronta para decidir", status: "in_review")
    create_run(ready_task, @leader, status: "completed", result: "Feito", started_at: 1.minute.ago, finished_at: Time.current, duration_ms: 1000)
    ready_task.checks.create!(name: "Testes", command: "bin/rails test", status: "passed", exit_code: 0)
    create_task(@project, title: "Já entregue", status: "approved", reviewer: "Ana", reviewed_at: Time.current)

    get root_path
    assert_response :success
    assert_select "h1", "Trabalho"
    assert_select ".board-col", 5
    assert_select ".board-col[data-column='planned'] .board-card", 1
    assert_select ".board-col[data-column='building'] .board-card", 1
    assert_select ".board-col[data-column='proving'] .board-card", 1
    assert_select ".board-col[data-column='needs_you'] .board-card[draggable='true']", 1
    assert_select ".board-col[data-column='delivered'] .board-card", 1
    assert_select "a.board-card-title", text: ready_task.title
    assert_includes response.body, "1 entrega pronta para o seu aceite"
    assert_select "dialog.board-dialog"
    assert_select "form.board-add-form"
    assert_includes response.body, planned_task.title

    get board_path(project: @project.slug)
    assert_response :success
    assert_select ".board-card", 5

    assert_difference -> { Task.count }, 1 do
      post tasks_path, params: { task: { project_id: @project.id, title: "Nova pelo trabalho", priority: "high" }, origem: "quadro", filtro: @project.slug }
    end
    assert_redirected_to board_path(project: @project.slug)
    follow_redirect!
    assert_response :success
    assert_includes response.body, "Tarefa adicionada em Planejado."
    assert_includes response.body, "Nova pelo trabalho"
    assert_select ".board-col[data-column='planned'] .board-card", 2

    fake_result = Github::IssueImport::Result.new(project: @project, created: 1, updated: 0, unchanged: 0, closed: 0)
    stub_method(Github::IssueImport, :call, ->(*) { fake_result }) do
      post import_issues_tasks_path(origem: "quadro", filtro: @project.slug)
    end
    assert_redirected_to board_path(project: @project.slug)
    follow_redirect!
    assert_includes response.body, "1 nova(s)"

    # prova falha devolve a tarefa para "Provando" e tira de "Precisa de você"
    ready_task.checks.first.update!(status: "failed", exit_code: 1)
    get root_path
    assert_response :success
    assert_select ".board-col[data-column='proving'] .board-card", 2
    assert_select ".board-col[data-column='needs_you'] .board-card", 0
    assert_includes response.body, "Prova falhou"
  end

  test "mover pelo quadro aprova e devolve com notas; transições inválidas viram aviso" do
    review = create_task(@project, title: "Landing do café", status: "in_review")

    post move_task_path(review), params: { to: "approved", reviewer: "Ana", filtro: @project.slug }
    assert_redirected_to board_path(project: @project.slug)
    assert_equal "approved", review.reload.status
    follow_redirect!
    assert_includes response.body, "está agora em Aprovada"

    review2 = create_task(@project, title: "Outra entrega", status: "in_review")
    post move_task_path(review2), params: { to: "changes_requested", notes: "", filtro: @project.slug }
    assert_redirected_to board_path(project: @project.slug)
    follow_redirect!
    assert_includes response.body, "Descreva o motivo"
    assert_equal "in_review", review2.reload.status

    post move_task_path(review2), params: { to: "changes_requested", reviewer: "Ana", notes: "Faltou teste", filtro: @project.slug }
    assert_redirected_to board_path(project: @project.slug)
    assert_equal "changes_requested", review2.reload.status
    assert_equal "Faltou teste", review2.review_notes

    open_task = create_task(@project, title: "Na fila")
    post move_task_path(open_task), params: { to: "running", filtro: @project.slug }
    follow_redirect!
    assert_includes response.body, "Dispare uma execução"
    assert_equal "open", open_task.reload.status
  end

  test "diretórios lista apenas raízes permitidas e bloqueia fora delas" do
    with_temp_dir do |root|
      FileUtils.mkdir_p(File.join(root, "portal"))
      with_env("FACTORY_BROWSE_ROOTS" => root) do
        get directories_path
        assert_response :success
        body = JSON.parse(response.body)
        assert_equal [ File.realpath(root) ], body["entries"].map { |entry| entry["path"] }
        assert_nil body["path"]

        get directories_path(path: File.join(File.realpath(root), "portal"))
        assert_response :success
        body = JSON.parse(response.body)
        assert_equal File.join(File.realpath(root), "portal"), body["path"]

        get directories_path(path: "/etc")
        assert_response :forbidden
        assert_includes JSON.parse(response.body)["error"], "fora das raízes permitidas"
      end
    end
  end

  test "novo projeto escolhe pasta local e salva workspace" do
    get new_project_path
    assert_response :success
    assert_select "h1", "Novo projeto"
    assert_select "dialog.dir-dialog"
    assert_select "form[data-controller='directory-picker']"
    assert_select "input[name='project[workspace_path]'][data-directory-picker-target='input']"

    with_temp_dir do |dir|
      assert_difference -> { Project.count }, 1 do
        post projects_path, params: {
          project: { name: "Portal do Cliente", description: "Área do cliente", icon: "globe", color: "#6f8cff",
                     workspace_path: dir, repo_url: "https://github.com/juuh42dias/portal" }
        }
      end
      project = Project.order(:id).last
      assert_redirected_to project_path(project)
      assert_equal dir, project.workspace_path
      follow_redirect!
      assert_response :success
      assert_includes response.body, "Workspace local"
      assert_includes response.body, "Portal do Cliente"
      assert_select "form[action='#{clone_repo_project_path(project)}']"
    end

    assert_no_difference -> { Project.count } do
      post projects_path, params: { project: { name: "" } }
    end
    assert_response :unprocessable_entity
    assert_includes response.body, "Não foi possível salvar o projeto."
  end

  test "projeto clona, atualiza e exporta issues usando os serviços" do
    clone_result = Workspace::GitSync::Result.new(action: "clone", path: "/tmp/cafe-gelado", tool: "gh", output: "")
    stub_method(Workspace::GitSync, :clone, ->(*) { clone_result }) do
      post clone_repo_project_path(@project)
    end
    assert_redirected_to project_path(@project)
    follow_redirect!
    assert_includes response.body, "Repositório clonado em /tmp/cafe-gelado."

    pull_result = Workspace::GitSync::Result.new(action: "pull", path: "/tmp/cafe-gelado", tool: "git", output: "Already up to date.")
    stub_method(Workspace::GitSync, :pull, ->(*) { pull_result }) do
      post pull_repo_project_path(@project)
    end
    follow_redirect!
    assert_includes response.body, "Workspace atualizado com git pull"

    stub_method(Workspace::GitSync, :clone, ->(*) { raise Workspace::GitSync::Error, "pasta ocupada" }) do
      post clone_repo_project_path(@project)
    end
    follow_redirect!
    assert_includes response.body, "pasta ocupada"

    export = Github::IssueExport::Result.new(project: @project, issues: [ { "number" => 1, "title" => "Busca" } ], exported_at: Time.current)
    stub_method(Github::IssueExport, :call, ->(*) { export }) do
      get export_issues_project_path(@project)
    end
    assert_response :success
    assert_equal "application/json", response.media_type
    assert_includes response.headers["Content-Disposition"], "attachment"
    assert_includes response.headers["Content-Disposition"], "issues-cafe-gelado-"
    assert_equal 1, JSON.parse(response.body)["count"]

    stub_method(Github::IssueExport, :call, ->(*) { raise Github::IssueExport::Error, "gh offline" }) do
      get export_issues_project_path(@project)
    end
    assert_redirected_to project_path(@project)
    follow_redirect!
    assert_includes response.body, "gh offline"
  end

  test "publica tarefa como issue no GitHub e mostra o vínculo" do
    task = create_task(@project, title: "Filtro vegano", description: "Filtrar itens")
    get task_path(task)
    assert_response :success
    assert_includes response.body, "Publicar como issue no GitHub"
    assert_select "form[action='#{publish_issue_task_path(task)}']"

    url = "https://github.com/juuh42dias/mini-cafe-gelado/issues/9"
    stub_method(Github::IssuePublish, :call, ->(*) { url }) do
      post publish_issue_task_path(task)
    end
    assert_redirected_to task_path(task)
    follow_redirect!
    assert_includes response.body, "Issue criada no GitHub"
    assert_includes response.body, "juuh42dias/mini-cafe-gelado/issues/9"

    linked = create_task(@project, title: "Já vinculada", github_issue_number: 4,
                         github_issue_url: "https://github.com/juuh42dias/mini-cafe-gelado/issues/4", github_issue_state: "open")
    get task_path(linked)
    assert_response :success
    assert_includes response.body, "Issue #4"
    assert_not_includes response.body, "Publicar como issue no GitHub"

    stub_method(Github::IssuePublish, :call, ->(*) { raise Github::IssuePublish::Error, "sem permissão" }) do
      post publish_issue_task_path(task)
    end
    follow_redirect!
    assert_includes response.body, "sem permissão"
  end

  test "projeto exibe e salva os acordos da obra" do
    get project_path(@project)
    assert_response :success
    assert_includes response.body, "Acordos da obra"
    assert_includes response.body, "Princípios de design"

    patch project_path(@project), params: {
      project: {
        design_principles: "Menos passos vencem mais configurações.",
        project_goals: "Checkout funciona em 390px.",
        empirical_research: "Medir antes de escolher."
      }
    }
    assert_redirected_to project_path(@project)
    @project.reload
    assert_equal "Menos passos vencem mais configurações.", @project.design_principles
    follow_redirect!
    assert_includes response.body, "Checkout funciona em 390px."
    assert_includes response.body, "Medir antes de escolher."
  end

  test "tarefa em revisão mostra decisão e prova antes do pedido" do
    task = create_task(@project, title: "Revisar prova", status: "in_review")
    create_run(task, @leader, status: "completed", result: "Resultado entregue", started_at: 2.minutes.ago, finished_at: Time.current, duration_ms: 1000)
    task.checks.create!(name: "Testes", command: "bin/rails test", status: "passed", exit_code: 0)

    get task_path(task)
    assert_response :success
    assert_select ".task-live-stack.is-reviewing"
    assert_select ".proof-item.is-ok", 2
    assert_includes response.body, "Prova antes da decisão"
    assert_select ".task-proof-pill.is-ready"
    assert_operator response.body.index("Decisão humana"), :<, response.body.index("Pedido")
  end

  test "página do projeto lê commit real com acentos sem erro de encoding" do
    with_temp_dir do |dir|
      git = ->(*args, env: {}) { system(env, "git", "-C", dir, *args, out: File::NULL, err: File::NULL) }
      assert git.call("init", "-q")
      File.write(File.join(dir, "README.md"), "oi\n")
      assert git.call("add", "README.md")
      identity = { "GIT_AUTHOR_NAME" => "Teste", "GIT_AUTHOR_EMAIL" => "teste@example.com",
                   "GIT_COMMITTER_NAME" => "Teste", "GIT_COMMITTER_EMAIL" => "teste@example.com" }
      assert git.call("commit", "-q", "-m", "Corrige o rodapé e a ação", env: identity)
      project = create_project(name: "Café com acento", workspace_path: dir)

      get project_path(project)
      assert_response :success
      assert_includes response.body, "Corrige o rodapé e a ação"
      assert_includes response.body, "main"
    end
  end

  test "trabalho executa todos os agentes em lote e mostra o progresso enquanto o lote anda" do
    Setting.set("max_active_runs", 2)
    pintor = create_opencode_agent(@project, name: "Pintor", opencode_agent: "pintor", slug: "pintor", position: 10)
    3.times { |i| create_task(@project, title: "Fila #{i}") }

    with_env("OPENCODE_API_KEY_SELF_AGENT" => "oc_sk_teste") do
      get root_path
      assert_response :success
      assert_select "form[action='#{execute_all_board_path}'] button", text: /Executar todos \(3\)/

      post execute_all_board_path, params: { project: @project.slug }
      assert_response :see_other
      assert_redirected_to board_path(project: @project.slug)
      follow_redirect!
      assert_response :success

      batch = RunBatch.last
      assert_equal [ @leader.id, pintor.id, @leader.id ], batch.items.map(&:agent_id)
      assert_equal [ "dispatched", "dispatched", "waiting" ], batch.items.map(&:status)
      assert_equal 2, Run.count
      assert_includes response.body, "Executar todos: 3 tarefas de Café Gelado distribuídas entre 2 agentes (Vitrine e Pintor)."
      assert_includes response.body, "2 iniciadas agora e 1 aguardando vaga"
      assert_select ".board-batch", count: 1
      assert_select ".board-batch", text: /Lote ##{batch.id}/
      assert_select ".board-batch", text: /2 em execução/
      assert_select ".board-batch", text: /1 aguardando vaga/
      assert_select "form[action='#{execute_all_board_path}']", count: 0
    end
  ensure
    Setting.reset!("max_active_runs")
  end

  test "executar todos sem equipe avisa e não cria lote" do
    sem_equipe = create_project(name: "Sem equipe")
    create_task(sem_equipe, title: "Órfã")

    assert_no_difference -> { RunBatch.count } do
      post execute_all_board_path, params: { project: sem_equipe.slug }
    end
    assert_redirected_to board_path(project: sem_equipe.slug)
    follow_redirect!
    assert_includes response.body, "sem equipe de agentes"
    assert_select ".board-batch", count: 0
  end

  test "tarefa em revisão mostra as mudanças do workspace via git diff" do
    with_temp_dir do |dir|
      git = ->(*args, env: {}) { system(env, "git", "-C", dir, *args, out: File::NULL, err: File::NULL) }
      assert git.call("init", "-q")
      File.write(File.join(dir, "app.txt"), "linha um\nlinha dois\n")
      assert git.call("add", "app.txt")
      identity = { "GIT_AUTHOR_NAME" => "Teste", "GIT_AUTHOR_EMAIL" => "teste@example.com",
                   "GIT_COMMITTER_NAME" => "Teste", "GIT_COMMITTER_EMAIL" => "teste@example.com" }
      assert git.call("commit", "-q", "-m", "Base", env: identity)
      File.write(File.join(dir, "app.txt"), "linha um\nlinha nova <script>alert(1)</script>\n")
      File.write(File.join(dir, "novo.txt"), "novo\n")

      project = create_project(name: "Com diff", workspace_path: dir)
      task = create_task(project, title: "Revisar diff", status: "in_review")
      create_run(task, create_leader(project), status: "completed", result: "Feito", started_at: 1.minute.ago, finished_at: Time.current, duration_ms: 1000)

      get task_path(task)
      assert_response :success
      assert_select ".changes-panel", count: 1
      assert_select ".changes-panel .panel-title", text: "Mudanças no workspace"
      assert_includes response.body, "app.txt"
      assert_includes response.body, "&lt;script&gt;alert(1)&lt;/script&gt;"
      assert_not_includes response.body, "<script>alert(1)</script>"
      assert_includes response.body, "novo.txt"
      assert_select ".diff-line.diff-add", text: /linha nova/
      assert_select ".diff-line.diff-del", text: /linha dois/
    end
  end
end
