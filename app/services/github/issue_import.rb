require "open3"
require "json"

module Github
  # Carrega issues abertas de um repositório GitHub como tarefas (backlog) do projeto.
  # Usa o gh CLI autenticado na máquina; o vínculo é estável por (projeto, número da issue),
  # então sincronizar de novo não duplica tarefas.
  class IssueImport
    class Error < StandardError; end

    Result = Struct.new(:project, :created, :updated, :unchanged, :closed, keyword_init: true) do
      def imported = created + updated

      def summary
        "GitHub · #{project.name}: #{created} nova(s), #{updated} atualizada(s), #{unchanged} sem mudança(s), #{closed} fechada(s) no GitHub."
      end
    end

    DEFAULT_LIMIT = 30

    def self.call(project, limit: DEFAULT_LIMIT, gh: nil)
      new(project, limit: limit, gh: gh).call
    end

    def initialize(project, limit: DEFAULT_LIMIT, gh: nil)
      @project = project
      @limit = limit
      @gh = gh || method(:run_gh)
    end

    def call
      repo = @project.github_repo
      raise Error, "O projeto #{@project.name} não tem um repositório GitHub configurado. Edite o projeto e informe https://github.com/dono/repo." if repo.blank?

      issues = fetch_issues(repo)
      result = Result.new(project: @project, created: 0, updated: 0, unchanged: 0, closed: 0)

      issues.each { |issue| import_issue!(issue, result) }
      mark_closed_issues!(issues, result)
      result
    end

    private

    def import_issue!(issue, result)
      task = @project.tasks.find_or_initialize_by(github_issue_number: issue["number"])
      attributes = {
        title: issue["title"].to_s.truncate(140),
        description: build_description(issue),
        github_issue_url: issue["url"],
        github_issue_state: "open",
        priority: priority_for(issue)
      }
      criteria = criteria_for(issue)
      attributes[:acceptance_criteria] = criteria if criteria.present?

      if task.new_record?
        task.assign_attributes(attributes.merge(status: "open", agent: @project.leader))
        task.save!
        task.events.create!(
          source: "factory", event_type: "task_created",
          summary: "Tarefa importada da issue ##{issue['number']} do GitHub",
          payload: { "github_issue_number" => issue["number"], "github_issue_url" => issue["url"] },
          occurred_at: Time.current
        )
        result.created += 1
      elsif task.status == "open" && attributes.any? { |key, value| task.public_send(key) != value }
        task.update!(attributes)
        task.events.create!(
          source: "factory", event_type: "task_updated",
          summary: "Tarefa sincronizada com a issue ##{issue['number']} do GitHub",
          payload: { "github_issue_number" => issue["number"], "github_issue_url" => issue["url"] },
          occurred_at: Time.current
        )
        result.updated += 1
      else
        # Registra o fechamento/reabertura no GitHub mesmo quando a tarefa está em andamento.
        if task.github_issue_state != "open"
          task.update_columns(github_issue_state: "open", updated_at: Time.current)
          result.updated += 1
        else
          result.unchanged += 1
        end
      end
    rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
      result.unchanged += 1
    end

    # Issues que já foram importadas e não aparecem mais entre as abertas foram fechadas no GitHub.
    # O status da tarefa não muda sozinho: quem decide o aceite é uma pessoa.
    def mark_closed_issues!(open_issues, result)
      open_numbers = open_issues.map { |issue| issue["number"].to_i }
      scope = @project.tasks.from_github.where.not(github_issue_state: "closed")
      scope = scope.where.not(github_issue_number: open_numbers) if open_numbers.any?

      scope.find_each do |task|
        task.update_columns(github_issue_state: "closed", updated_at: Time.current)
        task.events.create!(
          source: "factory", event_type: "github_issue_closed",
          summary: "Issue ##{task.github_issue_number} foi fechada no GitHub (o status da tarefa não muda sozinho)",
          payload: { "github_issue_number" => task.github_issue_number, "github_issue_url" => task.github_issue_url },
          occurred_at: Time.current
        )
        result.closed += 1
      end
    end

    def fetch_issues(repo)
      stdout, stderr, status = @gh.call(
        [ "issue", "list", "--repo", repo, "--state", "open", "--limit", @limit.to_s,
          "--json", "number,title,body,url,labels,state" ]
      )
      unless status.success?
        message = stderr.to_s.strip
        raise Error, message.presence || "gh issue list falhou (código #{status.exitstatus})."
      end

      parsed = JSON.parse(stdout)
      raise Error, "Resposta inesperada do gh CLI." unless parsed.is_a?(Array)

      parsed
    rescue JSON::ParserError
      raise Error, "Resposta inesperada do gh CLI."
    rescue Errno::ENOENT
      raise Error, "gh CLI não encontrado no PATH desta máquina."
    end

    def run_gh(args)
      Open3.capture3("gh", *args)
    end

    def build_description(issue)
      parts = []
      body = issue["body"].to_s.strip
      parts << body if body.present?
      labels = Array(issue["labels"]).filter_map { |label| label.is_a?(Hash) ? label["name"] : label.to_s }.reject(&:blank?)
      parts << "Labels: #{labels.join(', ')}" if labels.any?
      parts << "Importada da issue ##{issue['number']} do GitHub: #{issue['url']}"
      parts.join("\n\n")
    end

    # Critérios de aceite saem das caixas de seleção não marcadas do corpo da issue (- [ ] ...).
    def criteria_for(issue)
      lines = issue["body"].to_s.lines.filter_map do |line|
        match = line.match(/\A\s*[-*]\s*\[\s\]\s*(.+?)\s*\z/)
        match && match[1]
      end
      lines.any? ? lines.join("\n") : nil
    end

    def priority_for(issue)
      labels = Array(issue["labels"]).filter_map { |label| label.is_a?(Hash) ? label["name"].to_s : label.to_s }.map(&:downcase)
      return "high" if labels.any? { |label| label.match?(/high|urgent|urgente|prioridade alta|p1/) }
      return "low" if labels.any? { |label| label.match?(/low|baixa|p3/) }

      "normal"
    end
  end
end
