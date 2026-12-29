require "test_helper"

class Github::IssueImportTest < ActiveSupport::TestCase
  FakeStatus = Struct.new(:exitstatus) do
    def success? = exitstatus.zero?
  end

  setup do
    @project = create_project(repo_url: "https://github.com/juuh42dias/software-factory-lab")
    @leader = create_leader(@project, name: "Maestro")
  end

  def fake_gh(issues, status: 0, stderr: "")
    lambda do |args|
      @last_args = args
      [ issues.to_json, stderr, FakeStatus.new(status) ]
    end
  end

  def issue(overrides = {})
    {
      "number" => 12, "title" => "Exportar relatório de execuções",
      "body" => "Quero baixar um CSV com todas as execuções.\n\n- [ ] Exportar CSV com cabeçalho\n- [x] Incluir colunas de tempo\n- [ ] Funcionar sem filtro",
      "url" => "https://github.com/juuh42dias/software-factory-lab/issues/12",
      "state" => "OPEN", "labels" => [ { "name" => "enhancement" }, { "name" => "priority:high" } ]
    }.merge(overrides)
  end

  test "importa issues abertas como tarefas do backlog e é idempotente" do
    result = Github::IssueImport.call(@project, gh: fake_gh([ issue ]))

    assert_equal [ 1, 0, 0, 0 ], [ result.created, result.updated, result.unchanged, result.closed ]
    assert_equal "issue", @last_args[0]
    assert_includes @last_args, "juuh42dias/software-factory-lab"
    assert_includes result.summary, "1 nova(s)"

    task = @project.tasks.from_github.sole
    assert_equal 12, task.github_issue_number
    assert_equal "Exportar relatório de execuções", task.title
    assert_equal "open", task.status
    assert_equal "high", task.priority
    assert_equal @leader.id, task.agent_id
    assert_equal "https://github.com/juuh42dias/software-factory-lab/issues/12", task.github_issue_url
    assert_equal "open", task.github_issue_state
    assert_includes task.description, "Quero baixar um CSV"
    assert_includes task.description, "Labels: enhancement, priority:high"
    assert_includes task.description, "Importada da issue #12"
    assert_equal [ "Exportar CSV com cabeçalho", "Funcionar sem filtro" ], task.criteria_list
    assert_equal "task_created", task.events.last.event_type
    assert_includes task.events.last.summary, "#12"

    second = Github::IssueImport.call(@project, gh: fake_gh([ issue ]))
    assert_equal [ 0, 0, 1, 0 ], [ second.created, second.updated, second.unchanged, second.closed ]
    assert_equal 1, @project.tasks.from_github.count
  end

  test "atualiza tarefa aberta quando a issue muda e não mexe em tarefa em revisão" do
    Github::IssueImport.call(@project, gh: fake_gh([ issue ]))
    tasks = @project.tasks.from_github
    open_task = tasks.first
    review_task = create_task(@project, title: "Em revisão", status: "in_review", github_issue_number: 99, github_issue_state: "open", github_issue_url: "https://github.com/x/y/issues/99")

    changed = issue("body" => "Corpo atualizado da issue.")
    review_issue = issue("number" => 99, "title" => "Título novo no GitHub", "url" => review_task.github_issue_url, "body" => "Outro corpo", "labels" => [])
    result = Github::IssueImport.call(@project, gh: fake_gh([ changed, review_issue ]))

    assert_equal [ 0, 1, 1, 0 ], [ result.created, result.updated, result.unchanged, result.closed ]
    assert_includes open_task.reload.description, "Corpo atualizado da issue."
    assert_includes open_task.events.last.summary, "sincronizada com a issue #12"
    assert_equal "Em revisão", review_task.reload.title
    assert_equal "in_review", review_task.status
  end

  test "marca tarefa quando a issue é fechada no GitHub sem mudar o aceite" do
    Github::IssueImport.call(@project, gh: fake_gh([ issue, issue("number" => 13, "title" => "Outra", "url" => "https://github.com/juuh42dias/software-factory-lab/issues/13") ]))
    task = @project.tasks.find_by(github_issue_number: 13)
    task.update!(status: "in_review")

    result = Github::IssueImport.call(@project, gh: fake_gh([ issue ]))

    assert_equal 1, result.closed
    assert_equal "closed", task.reload.github_issue_state
    assert_equal "in_review", task.status
    closed_event = task.events.order(:id).last
    assert_equal "github_issue_closed", closed_event.event_type
    assert_includes closed_event.summary, "#13"
  end

  test "erros claros quando falta repositório ou o gh falha" do
    project_without_repo = create_project
    error = assert_raises(Github::IssueImport::Error) { Github::IssueImport.call(project_without_repo, gh: fake_gh([])) }
    assert_includes error.message, "não tem um repositório GitHub configurado"

    error = assert_raises(Github::IssueImport::Error) do
      Github::IssueImport.call(@project, gh: fake_gh([], status: 1, stderr: "HTTP 404: Not Found"))
    end
    assert_includes error.message, "HTTP 404"
  end
end
