require "test_helper"

class Github::IssuePublishTest < ActiveSupport::TestCase
  FakeStatus = Struct.new(:exitstatus) do
    def success? = exitstatus.zero?
  end

  setup do
    @project = create_project(slug: "cafe", repo_url: "https://github.com/juuh42dias/mini-cafe-gelado")
    @task = create_task(@project, title: "Adicionar filtro vegano", description: "Filtrar itens por tag `vegano`.", acceptance_criteria: "Filtro na barra\nEstado vazio")
  end

  def fake_gh(stdout, status: 0, stderr: "")
    lambda do |args|
      @last_args = args
      [ stdout, stderr, FakeStatus.new(status) ]
    end
  end

  test "cria a issue com título, descrição e critérios e vincula à tarefa" do
    url = "https://github.com/juuh42dias/mini-cafe-gelado/issues/7"
    result = Github::IssuePublish.call(@task, gh: fake_gh("#{url}\n"))

    assert_equal url, result
    assert_equal [ "issue", "create", "--repo", "juuh42dias/mini-cafe-gelado", "--title", "Adicionar filtro vegano" ], @last_args.first(6)
    assert_equal "--body", @last_args[6]
    body = @last_args[@last_args.index("--body") + 1]
    assert_includes body, "Filtrar itens por tag `vegano`."
    assert_includes body, "- [ ] Filtro na barra"
    assert_includes body, "- [ ] Estado vazio"
    assert_includes body, "Publicada pela Fábrica Lab (tarefa ##{@task.id})."

    @task.reload
    assert_equal 7, @task.github_issue_number
    assert_equal url, @task.github_issue_url
    assert_equal "open", @task.github_issue_state
    event = @task.events.order(:id).last
    assert_equal "github_issue_created", event.event_type
    assert_includes event.summary, "#7"
  end

  test "recusa projeto sem repositório, tarefa já vinculada e falha do gh" do
    error = assert_raises(Github::IssuePublish::Error) { Github::IssuePublish.call(create_task(create_project), gh: fake_gh("")) }
    assert_includes error.message, "não tem um repositório GitHub"

    linked = create_task(@project, github_issue_number: 3, github_issue_url: "https://github.com/juuh42dias/mini-cafe-gelado/issues/3")
    error = assert_raises(Github::IssuePublish::Error) { Github::IssuePublish.call(linked, gh: fake_gh("")) }
    assert_includes error.message, "já está vinculada à issue #3"

    error = assert_raises(Github::IssuePublish::Error) { Github::IssuePublish.call(@task, gh: fake_gh("", status: 1, stderr: "gh: HTTP 401")) }
    assert_includes error.message, "HTTP 401"

    error = assert_raises(Github::IssuePublish::Error) { Github::IssuePublish.call(@task, gh: fake_gh("sem url\n")) }
    assert_includes error.message, "não retornou a URL"
    assert_nil @task.reload.github_issue_number
  end
end
