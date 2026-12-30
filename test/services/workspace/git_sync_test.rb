require "test_helper"

class Workspace::GitSyncTest < ActiveSupport::TestCase
  setup do
    @project = create_project(slug: "beta", repo_url: "https://github.com/juuh42dias/beta")
  end

  def result(exit_code: 0, stdout: "", stderr: "", timed_out: false, error: nil)
    Factory::Command::Result.new(stdout: stdout, stderr: stderr, exit_code: exit_code, timed_out: timed_out, error: error)
  end

  test "clone usa gh repo clone para GitHub quando disponível e registra evento" do
    calls = []
    runner = lambda do |argv, env: {}|
      calls << argv
      result(stdout: "cloning into beta")
    end

    with_temp_dir do |dir|
      @project.update!(workspace_path: File.join(dir, "beta"))
      sync = Workspace::GitSync.new(@project, runner: runner, gh_available: true)
      res = sync.clone

      assert_equal "gh", res.tool
      assert_equal [ "gh", "repo", "clone", "juuh42dias/beta", File.join(dir, "beta") ], calls.sole
      assert_includes res.summary, "Repositório clonado em"
      event = Event.order(:id).last
      assert_equal "workspace_cloned", event.event_type
      assert_equal @project.id, event.project_id
      assert_includes event.summary, "juuh42dias/beta"
    end
  end

  test "clone cai para git clone quando gh falha e usa git quando gh não está disponível" do
    calls = []
    gh_fails = lambda do |argv, env: {}|
      calls << argv
      argv.first == "gh" ? result(exit_code: 1, stderr: "gh: not logged in") : result(stdout: "ok")
    end

    with_temp_dir do |dir|
      @project.update!(workspace_path: File.join(dir, "beta"))
      res = Workspace::GitSync.new(@project, runner: gh_fails, gh_available: true).clone
      assert_equal "git", res.tool
      assert_equal 2, calls.size
      assert_equal [ "git", "clone", "--quiet", "https://github.com/juuh42dias/beta.git", File.join(dir, "beta") ], calls.last
    end

    calls.clear
    with_temp_dir do |dir|
      @project.update!(workspace_path: File.join(dir, "beta"))
      Workspace::GitSync.new(@project, runner: gh_fails, gh_available: false).clone
      assert_equal 1, calls.size
      assert_equal "git", calls.first.first
    end
  end

  test "clone recusa pasta não vazia, projeto sem repositório e propaga erro" do
    assert_raises(Workspace::GitSync::Error) { Workspace::GitSync.clone(create_project) }

    with_temp_dir do |dir|
      dest = File.join(dir, "beta")
      FileUtils.mkdir_p(dest)
      File.write(File.join(dest, "README.md"), "oi")
      @project.update!(workspace_path: dest)
      error = assert_raises(Workspace::GitSync::Error) { Workspace::GitSync.new(@project, runner: ->(*, **) { result }, gh_available: false).clone }
      assert_includes error.message, "não está vazia"
    end

    failing = ->(argv, env: {}) { result(exit_code: 128, stderr: "fatal: repository not found") }
    with_temp_dir do |dir|
      @project.update!(workspace_path: File.join(dir, "beta"))
      error = assert_raises(Workspace::GitSync::Error) { Workspace::GitSync.new(@project, runner: failing, gh_available: false).clone }
      assert_includes error.message, "repository not found"
    end
  end

  test "pull roda git pull --ff-only e registra evento" do
    calls = []
    runner = lambda do |argv, env: {}|
      calls << argv
      result(stdout: "Already up to date.\n")
    end

    with_temp_dir do |dir|
      FileUtils.mkdir_p(File.join(dir, ".git"))
      @project.update!(workspace_path: dir)
      res = Workspace::GitSync.pull(@project, runner: runner)

      assert_equal [ "git", "-C", dir, "pull", "--ff-only" ], calls.sole
      assert_includes res.summary, "git pull"
      event = Event.order(:id).last
      assert_equal "workspace_pulled", event.event_type
      assert_includes event.summary, "Already up to date."
    end
  end

  test "pull explica quando o workspace não existe, não é git ou o comando falha" do
    with_temp_dir do |dir|
      @project.update!(workspace_path: File.join(dir, "nao-existe"))
      assert_includes assert_raises(Workspace::GitSync::Error) { Workspace::GitSync.pull(@project) }.message, "ainda não existe"

      @project.update!(workspace_path: dir)
      assert_includes assert_raises(Workspace::GitSync::Error) { Workspace::GitSync.pull(@project) }.message, "não é um repositório Git"

      FileUtils.mkdir_p(File.join(dir, ".git"))
      failing = ->(argv, env: {}) { result(exit_code: 1, stderr: "fatal: Not possible to fast-forward") }
      error = assert_raises(Workspace::GitSync::Error) { Workspace::GitSync.pull(@project, runner: failing) }
      assert_includes error.message, "Not possible to fast-forward"
    end
  end
end
