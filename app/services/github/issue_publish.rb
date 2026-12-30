require "open3"

module Github
  # Publica uma tarefa local como issue no repositório GitHub do projeto usando gh CLI.
  # Título, descrição e critérios de aceite viram o corpo da issue; o vínculo fica na tarefa.
  class IssuePublish
    class Error < StandardError; end

    MAX_BODY = 60_000

    def self.call(task, gh: nil)
      new(task, gh: gh).call
    end

    def initialize(task, gh: nil)
      @task = task
      @gh = gh || method(:run_gh)
    end

    def call
      project = @task.project
      repo = project.github_repo
      raise Error, "O projeto #{project.name} não tem um repositório GitHub configurado." if repo.blank?
      raise Error, "Esta tarefa já está vinculada à issue ##{@task.github_issue_number}." if @task.github_issue_number.present?

      args = [ "issue", "create", "--repo", repo, "--title", @task.title, "--body", build_body ]
      stdout, stderr, status = @gh.call(args)
      raise Error, stderr.to_s.strip.presence || "gh issue create falhou (código #{status.exitstatus})." unless status.success?

      url = stdout.to_s.lines.map(&:strip).find { |line| line.match?(%r{\Ahttps://github\.com/\S+/issues/\d+\z}) }
      raise Error, "gh não retornou a URL da issue criada." if url.blank?

      number = url[%r{/issues/(\d+)\z}, 1].to_i
      @task.update!(github_issue_number: number, github_issue_url: url, github_issue_state: "open")
      Event.record!(
        project_id: project.id, task_id: @task.id, source: "factory", event_type: "github_issue_created",
        summary: "Issue ##{number} criada no GitHub a partir da tarefa",
        payload: { "github_issue_number" => number, "github_issue_url" => url },
        occurred_at: Time.current
      )
      url
    rescue Errno::ENOENT
      raise Error, "gh CLI não encontrado no PATH desta máquina."
    end

    private

    def build_body
      parts = []
      description = @task.description.to_s.strip
      parts << description if description.present?
      criteria = @task.criteria_list.map { |criterion| "- [ ] #{criterion}" }.join("\n")
      parts << "## Critérios de aceite\n#{criteria}" if criteria.present?
      parts << "---\nPublicada pela Fábrica Lab (tarefa ##{@task.id})."
      parts.join("\n\n").truncate(MAX_BODY)
    end

    def run_gh(args)
      Open3.capture3(Factory::ChildEnv.base, "gh", *args, unsetenv_others: true)
    end
  end
end
