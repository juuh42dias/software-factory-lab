require "fileutils"

module Workspace
  # Clona ou atualiza o workspace de um projeto usando git CLI (e gh CLI para GitHub).
  # Os comandos rodam sem shell, com ambiente mínimo e timeout.
  class GitSync
    class Error < StandardError; end

    Result = Struct.new(:action, :path, :tool, :output, keyword_init: true) do
      def summary
        case action
        when "clone" then "Repositório clonado em #{path}."
        when "pull" then "Workspace atualizado com git pull em #{path}."
        end
      end
    end

    COMMAND_TIMEOUT = 180

    def self.clone(project, runner: nil, gh_available: nil)
      new(project, runner: runner, gh_available: gh_available).clone
    end

    def self.pull(project, runner: nil)
      new(project, runner: runner).pull
    end

    def initialize(project, runner: nil, gh_available: nil)
      @project = project
      @runner = runner || method(:run_command)
      @gh_available = gh_available
    end

    def clone
      repo = @project.github_repo
      raise Error, "Configure um repositório GitHub no projeto antes de clonar." if repo.blank?

      dest = File.expand_path(@project.workspace_dir)
      existed = File.exist?(dest)
      if existed && !(File.directory?(dest) && Dir.empty?(dest))
        raise Error, "A pasta #{dest} não está vazia. Escolha outra pasta vazia ou use Atualizar (git pull)."
      end

      FileUtils.mkdir_p(File.dirname(dest))
      result, tool = clone_with_fallback(repo, dest, existed)
      raise Error, "Não foi possível clonar #{repo}: #{failure_text(result)}" unless result.success?

      Event.record!(
        project_id: @project.id, event_type: "workspace_cloned",
        summary: "Repositório #{repo} clonado em #{dest} (#{tool})",
        payload: { "repository" => repo, "path" => dest, "tool" => tool }
      )
      Result.new(action: "clone", path: dest, tool: tool, output: result.output)
    end

    def pull
      dest = File.expand_path(@project.workspace_dir)
      raise Error, "O workspace #{dest} ainda não existe. Clone o repositório primeiro." unless File.directory?(dest)
      raise Error, "A pasta #{dest} não é um repositório Git." unless File.exist?(File.join(dest, ".git"))

      result = @runner.call([ "git", "-C", dest, "pull", "--ff-only" ], env: git_env)
      raise Error, "git pull falhou em #{dest}: #{failure_text(result)}" unless result.success?

      line = result.output.lines.map(&:strip).reject(&:empty?).last.to_s.truncate(120)
      Event.record!(
        project_id: @project.id, event_type: "workspace_pulled",
        summary: "Workspace atualizado com git pull#{line.present? ? ": #{line}" : ''}",
        payload: { "path" => dest, "output" => result.output.to_s.truncate(500) }
      )
      Result.new(action: "pull", path: dest, tool: "git", output: result.output)
    end

    private

    def clone_with_fallback(repo, dest, existed)
      github_repo = repo.match?(%r{\A[\w.-]+/[\w.-]+\z})
      if github_repo && gh_available?
        gh_result = @runner.call([ "gh", "repo", "clone", repo, dest ], env: git_env)
        return [ gh_result, "gh" ] if gh_result.success?

        cleanup_failed_clone(dest, existed)
        git_result = @runner.call([ "git", "clone", "--quiet", "https://github.com/#{repo}.git", dest ], env: git_env)
        return [ git_result, "git" ] if git_result.success?

        combined = [ gh_result.output, git_result.output ].map(&:to_s).reject(&:blank?).join("\n")
        return [ Factory::Command::Result.new(stdout: "", stderr: combined, exit_code: git_result.exit_code, error: git_result.error), "git" ]
      end

      [ @runner.call([ "git", "clone", "--quiet", clone_url(repo), dest ], env: git_env), "git" ]
    end

    # Se o clone via gh falhou e a pasta não existia antes, remove o que tiver sobrado
    # para que o fallback com git clone possa usar o mesmo destino.
    def cleanup_failed_clone(dest, existed)
      FileUtils.rm_rf(dest) if !existed && File.exist?(dest)
    end

    def clone_url(repo)
      repo.match?(%r{\A[\w.-]+/[\w.-]+\z}) ? "https://github.com/#{repo}.git" : @project.repo_url.to_s
    end

    def gh_available?
      return @gh_available unless @gh_available.nil?

      @gh_available = Factory::Command.run("gh", "--version", timeout: 8).success?
    end

    def git_env
      { "SSH_AUTH_SOCK" => ENV["SSH_AUTH_SOCK"], "GIT_SSH_COMMAND" => "ssh -o BatchMode=yes" }.compact
    end

    def run_command(argv, env: {})
      Factory::Command.run(*argv, env: env, timeout: COMMAND_TIMEOUT)
    end

    def failure_text(result)
      result.error.presence || result.output.to_s.lines.map(&:strip).reject(&:empty?).last(4).join(" ").truncate(320).presence ||
        "código #{result.exit_code}"
    end
  end
end
