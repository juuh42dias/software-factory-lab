module Workspace
  # Estado do workspace local de um projeto: existe? é repositório Git? qual branch/commit?
  class Inspector
    Status = Struct.new(:path, :exists, :git, :empty, :branch, :revision, :commit_subject, :dirty, keyword_init: true) do
      def exists? = exists
      def git? = git
      def empty? = empty
      def dirty? = dirty

      # Pode receber um clone: pasta inexistente ou vazia (sem .git).
      def clonable? = !exists? || (empty? && !git?)
    end

    def self.call(project, runner: nil)
      new(project, runner: runner).call
    end

    def initialize(project, runner: nil)
      @project = project
      @runner = runner
    end

    def call
      @path = File.expand_path(@project.workspace_dir)
      unless File.directory?(@path)
        return Status.new(path: @path, exists: false, git: false, empty: false, dirty: false)
      end

      empty = Dir.empty?(@path)
      unless File.exist?(File.join(@path, ".git"))
        return Status.new(path: @path, exists: true, git: false, empty: empty, dirty: false)
      end

      status = git_success("status", "--porcelain")
      Status.new(
        path: @path,
        exists: true,
        git: true,
        empty: empty,
        branch: git_line("rev-parse", "--abbrev-ref", "HEAD"),
        revision: git_line("rev-parse", "--short", "HEAD"),
        commit_subject: git_line("log", "-1", "--format=%s"),
        dirty: status.present?
      )
    rescue SystemCallError
      Status.new(path: File.expand_path(@project.workspace_dir), exists: false, git: false, empty: false, dirty: false)
    end

    private

    def run_git(args)
      if @runner
        @runner.call(args)
      else
        Factory::Command.run("git", "-C", @path, *args, timeout: 8)
      end
    end

    def git_line(*args)
      result = run_git(args)
      return nil unless result.success?

      result.stdout.to_s.dup.force_encoding(Encoding::UTF_8).scrub("?").strip.presence
    end

    def git_success(*args)
      result = run_git(args)
      result.success? ? result.stdout : nil
    end
  end
end
