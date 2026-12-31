require "test_helper"

class Github::PullRequestMergeTest < ActiveSupport::TestCase
  setup do
    @project = create_project(name: "Obra", repo_url: "https://github.com/org/repo")
    @task = create_task(@project, title: "Entrega com PR", pr_url: "https://github.com/org/repo/pull/7", pr_state: "open")
  end

  teardown do
    %w[pr_merge_on_approve pr_merge_method].each { |key| Setting.reset!(key) }
  end

  def ok(stdout = "")
    Factory::Command::Result.new(stdout: stdout, stderr: "", exit_code: 0, timed_out: false, error: nil)
  end

  def fail_with(message)
    Factory::Command::Result.new(stdout: "", stderr: message, exit_code: 1, timed_out: false, error: nil)
  end

  test "aprova a revisão e faz merge do PR aberto com o método configurado" do
    Setting.set("pr_merge_method", "squash")
    calls = []
    runner = lambda do |argv|
      calls << argv
      argv[2] == "view" ? ok('{"state":"OPEN"}') : ok("")
    end

    result = Github::PullRequestMerge.call(@task, runner: runner)

    assert result.merged?
    assert_equal :merged, result.status
    assert_equal [ %w[gh pr view https://github.com/org/repo/pull/7 --json state],
                   %w[gh pr review https://github.com/org/repo/pull/7 --approve],
                   %w[gh pr merge https://github.com/org/repo/pull/7 --squash] ], calls
    assert_equal "merged", @task.reload.pr_state
    event = @task.events.order(:id).last
    assert_equal "pr_merged", event.event_type
    assert_includes event.summary, "squash"
    assert_nil result.approval_warning
  end

  test "falha ao aprovar o próprio PR não impede o merge e vira aviso" do
    calls = []
    runner = lambda do |argv|
      calls << argv
      case argv[2]
      when "view" then ok('{"state":"OPEN"}')
      when "review" then fail_with("Can not approve your own pull request")
      else ok("")
      end
    end

    result = Github::PullRequestMerge.call(@task, runner: runner)

    assert result.merged?
    assert_includes result.approval_warning, "approve your own pull request"
    assert_includes result.message, "PR mergeado (merge)"
    assert_equal 3, calls.size
    assert_equal "merged", @task.reload.pr_state
  end

  test "PR já mergeado ou fechado não chama merge" do
    calls = []
    merged_runner = ->(argv) { calls << argv; ok('{"state":"MERGED"}') }
    result = Github::PullRequestMerge.call(@task, runner: merged_runner)
    assert_equal :already_merged, result.status
    assert_equal [ %w[gh pr view https://github.com/org/repo/pull/7 --json state] ], calls
    assert_equal "merged", @task.reload.pr_state

    fechado = create_task(@project, title: "Fechado", pr_url: "https://github.com/org/repo/pull/8")
    calls.clear
    closed_runner = ->(argv) { calls << argv; ok('{"state":"CLOSED"}') }
    error = assert_raises(Github::PullRequestMerge::Error) { Github::PullRequestMerge.call(fechado, runner: closed_runner) }
    assert_includes error.message, "fechado"
    assert_equal 1, calls.size
  end

  test "erro no merge sobe com a mensagem do gh e não marca o PR como mergeado" do
    runner = lambda do |argv|
      case argv[2]
      when "view" then ok('{"state":"OPEN"}')
      when "review" then ok("")
      else fail_with("Pull request is not mergeable: checks must pass")
      end
    end
    error = assert_raises(Github::PullRequestMerge::Error) { Github::PullRequestMerge.call(@task, runner: runner) }
    assert_includes error.message, "checks must pass"
    assert_equal "open", @task.reload.pr_state
  end

  test "recusa PR de repositório diferente do projeto sem chamar o gh" do
    outro = create_project(name: "Outro", repo_url: "https://github.com/outro/projeto")
    tarefa = create_task(outro, title: "PR trocado")
    tarefa.update_columns(pr_url: "https://github.com/org/repo/pull/7")
    chamou = false
    runner = ->(_argv) { chamou = true; ok('{"state":"OPEN"}') }
    error = assert_raises(Github::PullRequestMerge::Error) { Github::PullRequestMerge.call(tarefa, runner: runner) }
    assert_includes error.message, "não pertence ao repositório do projeto"
    assert_not chamou
  end

  test "merge_after_approval respeita a configuração e o vínculo de PR" do
    sem_pr = create_task(@project, title: "Sem PR")
    assert_equal [ true, nil ], Github::PullRequestMerge.merge_after_approval(sem_pr)

    Setting.set("pr_merge_on_approve", false)
    com_pr = create_task(@project, title: "Com PR", pr_url: "https://github.com/org/repo/pull/7")
    assert_equal [ true, nil ], Github::PullRequestMerge.merge_after_approval(com_pr)

    Setting.set("pr_merge_on_approve", true)
    stub_method(Github::PullRequestMerge, :call, ->(*) { raise Github::PullRequestMerge::Error, "gh offline" }) do
      ok_result, message = Github::PullRequestMerge.merge_after_approval(com_pr)
      assert_not ok_result
      assert_includes message, "gh offline"
    end
  end
end
