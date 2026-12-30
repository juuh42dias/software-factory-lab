require "test_helper"

class Github::IssueExportTest < ActiveSupport::TestCase
  FakeStatus = Struct.new(:exitstatus) do
    def success? = exitstatus.zero?
  end

  setup do
    @project = create_project(slug: "cafe", name: "Café Gelado", repo_url: "https://github.com/juuh42dias/mini-cafe-gelado")
  end

  def fake_gh(stdout, status: 0, stderr: "")
    lambda do |args|
      @last_args = args
      [ stdout, stderr, FakeStatus.new(status) ]
    end
  end

  test "exporta todas as issues do repositório com metadados e payload" do
    issues = [
      { "number" => 1, "title" => "Busca no cardápio", "state" => "OPEN", "labels" => [] },
      { "number" => 2, "title" => "Selo mais pedido", "state" => "CLOSED", "labels" => [ { "name" => "enhancement" } ] }
    ]
    result = Github::IssueExport.call(@project, gh: fake_gh(issues.to_json))

    assert_equal "issue", @last_args[0]
    assert_includes @last_args, "list"
    assert_includes @last_args, "juuh42dias/mini-cafe-gelado"
    assert_equal "all", @last_args[@last_args.index("--state") + 1]
    assert_equal "200", @last_args[@last_args.index("--limit") + 1]
    assert_equal Github::IssueExport::FIELDS, @last_args[@last_args.index("--json") + 1]
    assert_includes @last_args.last, "closedAt"

    assert_equal 2, result.issues.size
    assert_equal 2, result.payload["count"]
    assert_equal "juuh42dias/mini-cafe-gelado", result.payload["repository"]
    assert_equal "Café Gelado", result.payload.dig("project", "name")
    assert_match(/\Aissues-cafe-\d{8}-\d{4}\.json\z/, result.filename)
    parsed = JSON.parse(result.to_json)
    assert_equal "Busca no cardápio", parsed["issues"].first["title"]
  end

  test "explica erro quando falta repositório, gh falha ou resposta é inesperada" do
    error = assert_raises(Github::IssueExport::Error) { Github::IssueExport.call(create_project, gh: fake_gh("[]")) }
    assert_includes error.message, "não tem um repositório GitHub"

    error = assert_raises(Github::IssueExport::Error) { Github::IssueExport.call(@project, gh: fake_gh("", status: 1, stderr: "HTTP 404")) }
    assert_includes error.message, "HTTP 404"

    error = assert_raises(Github::IssueExport::Error) { Github::IssueExport.call(@project, gh: fake_gh("não é json")) }
    assert_includes error.message, "Resposta inesperada"

    error = assert_raises(Github::IssueExport::Error) { Github::IssueExport.call(@project, gh: fake_gh('{"message":"x"}')) }
    assert_includes error.message, "Resposta inesperada"
  end
end
