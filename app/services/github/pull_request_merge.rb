require "json"

module Github
  # Ao aprovar uma tarefa com pull request aberto, aprova a revisão e faz o merge
  # pelo gh CLI usando o método configurado em Ajustes (merge, squash ou rebase).
  # A decisão continua humana (ou do revisor automático); o gh só executa o merge
  # que a pessoa pediu ao aprovar. Nunca usa shell e respeita as regras do GitHub
  # (checks obrigatórios, conflitos, branch protegida).
  class PullRequestMerge
    class Error < StandardError; end

    PR_URL_PATTERN = %r{\Ahttps://github\.com/([\w.-]+)/([\w.-]+)/pull/\d+/?\z}

    Result = Struct.new(:status, :message, :approval_warning, keyword_init: true) do
      def merged? = %i[merged already_merged].include?(status)
    end

    def self.call(task, runner: nil)
      new(task, runner: runner).call
    end

    # Usado pela aprovação humana (controller) e pelo auto-approve: devolve
    # [ok, mensagem] sem levantar exceção, para virar flash/evento.
    def self.merge_after_approval(task)
      return [ true, nil ] unless Setting.pr_merge_on_approve?
      return [ true, nil ] if task.pr_url.blank?

      result = call(task)
      [ true, "#{result.message}." ]
    rescue Error => e
      [ false, "PR não foi mergeado: #{e.message}." ]
    end

    def initialize(task, runner: nil)
      @task = task
      @runner = runner || method(:run_gh)
    end

    def call
      url = @task.pr_url.to_s.strip
      raise Error, "a tarefa não tem pull request vinculado" if url.empty?

      match = PR_URL_PATTERN.match(url)
      raise Error, "a URL do pull request precisa ser do GitHub" unless match

      repo = @task.project&.github_repo.to_s
      if repo.blank? || !"#{match[1]}/#{match[2]}".casecmp?(repo)
        raise Error, "o pull request não pertence ao repositório do projeto (#{repo.presence || 'repositório não configurado'})"
      end

      state = pr_state(url)
      if state == "MERGED"
        @task.update_columns(pr_state: "merged", updated_at: Time.current) unless @task.pr_state.to_s.include?("merged")
        return Result.new(status: :already_merged, message: "o PR já estava mergeado")
      end
      raise Error, "o pull request está fechado (não aberto); não há merge a fazer" if state == "CLOSED"

      approval_warning = approve(url)
      merge(url)
      @task.update_columns(pr_state: "merged", updated_at: Time.current)
      record_event(url, approval_warning)
      message = if approval_warning.present?
        "PR mergeado (#{method_name}); #{approval_warning}"
      else
        "PR aprovado e mergeado (#{method_name})"
      end
      Result.new(status: :merged, message: message, approval_warning: approval_warning)
    end

    private

    def method_name = Setting.pr_merge_method

    def pr_state(url)
      data = JSON.parse(gh!("pr", "view", url, "--json", "state"))
      data["state"].to_s.upcase
    rescue JSON::ParserError
      raise Error, "resposta inesperada do gh CLI"
    end

    # Aprovar o próprio PR é recusado pelo GitHub; isso não impede o merge.
    # Registramos como aviso em vez de falhar a aprovação.
    def approve(url)
      result = @runner.call([ "gh", "pr", "review", url, "--approve" ])
      return nil if result.success?

      detail = first_line(result.output)
      detail.present? ? "aprovação no GitHub não aplicada (#{detail})" : "aprovação no GitHub não aplicada"
    end

    def merge(url)
      result = @runner.call([ "gh", "pr", "merge", url, "--#{method_name}" ])
      return if result.success?

      detail = first_line(result.output)
      raise Error, "gh pr merge falhou (#{method_name}): #{detail.presence || 'sem detalhes'}"
    end

    def gh!(*args)
      result = @runner.call([ "gh", *args ])
      raise Error, first_line(result.output).presence || "gh falhou (código #{result.exit_code})" unless result.success?

      result.stdout
    end

    def first_line(text)
      text.to_s.lines.map(&:strip).reject(&:empty?).first.to_s.truncate(200)
    end

    def run_gh(argv)
      Factory::Command.run(*argv, timeout: 60)
    end

    def record_event(url, approval_warning)
      Event.record!(
        project_id: @task.project_id, task_id: @task.id, source: "factory", event_type: "pr_merged",
        summary: "Pull request mergeado (#{method_name}) na aprovação da tarefa",
        payload: { "pr_url" => url, "method" => method_name, "approval_warning" => approval_warning },
        occurred_at: Time.current
      )
    end
  end
end
