require "test_helper"

class WorkspaceBoardTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @project = create_project(name: "Café Gelado", slug: "cafe-gelado", repo_url: "https://github.com/juuh42dias/mini-cafe-gelado")
    @leader = create_leader(@project, name: "Vitrine")
  end

  test "quadro mostra colunas, cartões e permite adicionar tarefa e importar issues" do
    open_task = create_task(@project, title: "Ajustar rodapé")
    review_task = create_task(@project, title: "Criar depoimentos", status: "in_review")
    approved_task = create_task(@project, title: "Busca no cardápio", status: "approved")

    get board_path
    assert_response :success
    assert_select "h1", "Quadro"
    assert_select ".board-col", 5
    assert_select ".board-col[data-column='open'] .board-card", 1
    assert_select ".board-col[data-column='in_review'] .board-card[draggable='true']", 1
    assert_select ".board-col[data-column='approved'] .board-card", 1
    assert_select "a.board-card-title", text: review_task.title
    assert_includes response.body, open_task.title
    assert_includes response.body, approved_task.title
    assert_select "dialog.board-dialog"
    assert_select "form.board-add-form"

    get board_path(project: @project.slug)
    assert_response :success
    assert_select ".board-card", 3

    assert_difference -> { Task.count }, 1 do
      post tasks_path, params: { task: { project_id: @project.id, title: "Nova pelo quadro", priority: "high" }, origem: "quadro", filtro: @project.slug }
    end
    assert_redirected_to board_path(project: @project.slug)
    follow_redirect!
    assert_response :success
    assert_includes response.body, "Tarefa adicionada em Aberta."
    assert_includes response.body, "Nova pelo quadro"

    fake_result = Github::IssueImport::Result.new(project: @project, created: 1, updated: 0, unchanged: 0, closed: 0)
    stub_method(Github::IssueImport, :call, ->(*) { fake_result }) do
      post import_issues_tasks_path(origem: "quadro", filtro: @project.slug)
    end
    assert_redirected_to board_path(project: @project.slug)
    follow_redirect!
    assert_includes response.body, "1 nova(s)"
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
end
