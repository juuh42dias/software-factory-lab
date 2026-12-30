module Factory
  # Objetivo da revisão automática: o líder do projeto (Mestre de Obras) avalia
  # a entrega de outro agente com os critérios configuráveis em Ajustes e as
  # evidências (resultado, checks, diff, PR), respondendo com VEREDITO/PARECER.
  class ReviewPrompt
    MAX_RESULT_CHARS = 4_000
    MAX_DIFF_CHARS = 14_000
    MAX_CHECK_OUTPUT_CHARS = 600
    MAX_RULE_CHARS = 1_200

    def self.build(task, reviewed_run:, reviewer:, criteria: nil, diff: nil)
      new(task, reviewed_run: reviewed_run, reviewer: reviewer, criteria: criteria, diff: diff).build
    end

    def initialize(task, reviewed_run:, reviewer:, criteria: nil, diff: nil)
      @task = task
      @work_run = reviewed_run
      @reviewer = reviewer
      @criteria = criteria.presence || Setting.review_criteria
      @diff = diff
    end

    def build
      lines = []
      lines << "Revisão automática — #{@reviewer.name} (revisor)"
      lines << "Avalie a entrega abaixo com rigor de engenharia de software e dê o seu veredito. Você não deve editar arquivos nem executar comandos: decida com base nas evidências fornecidas."
      lines << ""
      lines << "Tarefa: #{@task.title}"
      if @task.description.present?
        lines << ""
        lines << @task.description.to_s.strip
      end
      if @task.criteria_list.any?
        lines << ""
        lines << "Critérios de aceite:"
        @task.criteria_list.each { |criterion| lines << "- #{criterion}" }
      end

      lines << ""
      lines << "Execução revisada: ##{@work_run.id} · agente #{@work_run.agent&.name || '—'} · #{@work_run.engine_label} · modelo #{@work_run.model_label} · status #{@work_run.status_label}"
      lines << "Resultado entregue:"
      lines << (@work_run.result.to_s.strip.presence || "(sem resultado)").truncate(MAX_RESULT_CHARS, omission: "…")
      lines.concat(checks_lines)
      lines.concat(diff_lines)
      if @task.pr_url.present?
        lines << ""
        lines << "Pull request: #{@task.pr_url} (estado: #{@task.pr_state.presence || 'não sincronizado'})"
      end

      rules = @task.project.crew_rules
      if rules.any?
        lines << ""
        lines << "Acordos da obra (critérios do projeto):"
        rules.each do |rule|
          lines << "#{rule[:title]}:"
          lines << rule[:text].to_s.strip.truncate(MAX_RULE_CHARS, omission: "…")
        end
      end

      agent_rules = Factory::AgentRules.prompt_block(agent: @reviewer)
      if agent_rules.present?
        lines << ""
        lines << agent_rules
      end

      lines << ""
      lines << "Critérios de revisão configuráveis (Ajustes):"
      lines << @criteria.to_s.strip
      lines << ""
      lines << "Formato obrigatório da resposta (em português, sem rodeios):"
      lines << "- Avalie cada critério de forma objetiva e cite evidências concretas do resultado, dos checks e do diff."
      lines << "- Só aprove se a entrega atende aos critérios de aceite e às boas práticas, sem riscos relevantes em aberto."
      lines << "- Termine com exatamente estas duas linhas:"
      lines << "VEREDITO: APROVAR | SOLICITAR_MUDANCAS | REJEITAR"
      lines << "PARECER: <2 a 5 frases com o que foi verificado, riscos e o que falta, se houver>"
      lines.join("\n")
    end

    private

    def checks_lines
      return [] if @task.checks.empty?

      lines = [ "", "Checks da fábrica:" ]
      @task.checks.each do |check|
        code = check.exit_code.nil? ? "sem código de saída" : "código #{check.exit_code}"
        lines << "- #{check.name}: #{check.status_label} (#{code}) · #{check.command}"
        output = check.output.to_s.strip
        lines << "  saída: #{output.truncate(MAX_CHECK_OUTPUT_CHARS, omission: '…')}" if output.present?
      end
      lines
    end

    def diff_lines
      diff = @diff || Workspace::Diff.call(@task.project)
      return [] unless diff.available?
      return [ "", "Diff do workspace: nenhuma mudança não commitada." ] unless diff.any?

      lines = [ "", "Diff do workspace (git diff, não commitado): #{diff.files.size} arquivo(s) · +#{diff.additions} −#{diff.deletions}" ]
      text = diff.files.map do |file|
        header = "### #{file.path} (+#{file.additions} −#{file.deletions})"
        body = file.lines.map { |_, line| line }.join("\n")
        body.present? ? "#{header}\n#{body}" : header
      end.join("\n\n")
      lines << text.truncate(MAX_DIFF_CHARS, omission: "… (diff truncado)")
      lines << "Novos arquivos não rastreados: #{diff.untracked.join(', ')}" if diff.untracked.any?
      lines
    end
  end
end
