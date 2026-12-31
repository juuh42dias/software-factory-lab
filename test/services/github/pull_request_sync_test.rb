require "test_helper"

class Github::PullRequestSyncTest < ActiveSupport::TestCase
  FakeStatus = Struct.new(:exitstatus) do
    def success? = exitstatus.zero?
  end

  setup do
    @project = create_project(repo_url: "https://github.com/juuh42dias/mini-cafe-gelado")
    @task = create_task(@project)
  end

  test "rejeita URLs que não sejam pull requests do GitHub sem chamar o gh" do
    called = false
    stub_method(Open3, :capture3, ->(*_args) { called = true; [ "", "", FakeStatus.new(1) ] }) do
      [ nil, "", "http://github.com/dono/repo/pull/1", "https://github.com/dono/repo/pull/1 --web",
        "https://github.com/dono/repo/issues/1", "https://evil.example/pull/1" ].each do |url|
        @task.pr_url = url
        error = assert_raises(Github::PullRequestSync::Error) { Github::PullRequestSync.call(@task) }
        assert_match(/pull request/i, error.message)
      end
    end
    assert_not called, "nenhuma validação inválida deve chamar o gh CLI"
  end

  test "sincroniza estado, checks e registra evento para um PR válido" do
    url = "https://github.com/juuh42dias/mini-cafe-gelado/pull/5"
    @task.update_columns(pr_url: url)
    payload = {
      "state" => "OPEN", "reviewDecision" => "APPROVED", "url" => url,
      "statusCheckRollup" => [
        { "name" => "ci", "conclusion" => "SUCCESS" },
        { "context" => "deploy", "state" => "PENDING" }
      ]
    }
    seen_args = nil
    stub_method(Open3, :capture3, ->(*args) { seen_args = args; [ payload.to_json, "", FakeStatus.new(0) ] }) do
      Github::PullRequestSync.call(@task)
    end

    assert_equal "gh", seen_args.first
    assert_includes seen_args, url
    assert_equal "open · approved", @task.reload.pr_state
    assert_equal [
      { "name" => "ci", "status" => "success" },
      { "name" => "deploy", "status" => "pending" }
    ], @task.pr_checks
    event = @task.events.order(:id).last
    assert_equal "pr_synced", event.event_type
    assert_includes event.summary, "1/2 checks ok"
  end
end
