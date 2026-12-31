require "open3"
require "json"

module Github
  # Sincroniza estado de um pull request usando o gh CLI autenticado na máquina.
  # É opcional: a fábrica continua funcionando sem gh; o merge continua sendo humano.
  class PullRequestSync
    class Error < StandardError; end

    FIELDS = "state,title,reviewDecision,statusCheckRollup,url,mergeable".freeze
    # Mesma validação aplicada em Task#pr_url: só pulls do GitHub por HTTPS.
    PR_URL_PATTERN = %r{\Ahttps://github\.com/([\w.-]+)/([\w.-]+)/pull/\d+/?\z}

    def self.call(task)
      new(task).call
    end

    def initialize(task)
      @task = task
    end

    def call
      url = @task.pr_url.to_s.strip
      raise Error, "Informe a URL do pull request antes de sincronizar." if url.empty?

      match = PR_URL_PATTERN.match(url)
      raise Error, "A URL do pull request precisa ser do GitHub (https://github.com/dono/repo/pull/123)." unless match

      repo = @task.project&.github_repo.to_s
      if repo.blank? || !"#{match[1]}/#{match[2]}".casecmp?(repo)
        raise Error, "O pull request não pertence ao repositório do projeto (#{repo.presence || 'repositório não configurado'})."
      end

      data = JSON.parse(run_gh(url))
      state = data["state"].to_s.downcase.presence
      review = data["reviewDecision"].to_s.downcase.presence
      push_state = [ state, review ].compact.join(" · ").presence
      checks = Array(data["statusCheckRollup"]).map do |item|
        { "name" => (item["name"] || item["context"]).to_s, "status" => (item["conclusion"] || item["state"] || item["status"]).to_s.downcase }
      end

      @task.update!(pr_state: push_state, pr_checks: checks)
      Event.record!(
        project_id: @task.project_id, task_id: @task.id, source: "factory", event_type: "pr_synced",
        summary: "Pull request sincronizado: #{push_state.presence || 'sem estado'} (#{checks_summary(checks)})",
        payload: { "pr_url" => url, "state" => push_state, "checks" => checks, "mergeable" => data["mergeable"] },
        occurred_at: Time.current
      )
      @task
    rescue JSON::ParserError
      raise Error, "Resposta inesperada do gh CLI."
    end

    private

    def checks_summary(checks)
      return "sem checks" if checks.empty?

      ok = checks.count { |check| %w[success neutral skipped].include?(check["status"]) }
      "#{ok}/#{checks.size} checks ok"
    end

    def run_gh(url)
      stdout, stderr, status = Open3.capture3("gh", "pr", "view", url, "--json", FIELDS)
      unless status.success?
        message = stderr.to_s.strip
        raise Error, message.presence || "gh pr view falhou (código #{status.exitstatus})."
      end
      stdout
    rescue Errno::ENOENT
      raise Error, "gh CLI não encontrado no PATH desta máquina."
    end
  end
end
