module Factory
  # Objetivo da fase de testes (Testing): o Fiscal de Obras (Q.A.) revisa a
  # entrega com ceticismo, pode criar/ajustar testes e responde VEREDITO/PARECER.
  class QaPrompt
    MAX_RESULT_CHARS = 3_000
    MAX_DIFF_CHARS = 14_000
    MAX_CHECK_OUTPUT_CHARS = 600
    MAX_RULE_CHARS = 1_200

    def self.build(task, reviewed_run:, agent:, criteria: nil, diff: nil)
      new(task, reviewed_run: reviewed_run, agent: agent, criteria: criteria, diff: diff).build
    end

    def initialize(task, reviewed_run:, agent:, criteria: nil, diff: nil)
      @task = task
      @work_run = reviewed_run
      @agent = agent
      @criteria = criteria.presence || Setting.qa_criteria
      @diff = diff
    end

    def build
      lines = []
      lines << "Fase de testes (Q.A.) — #{@agent.name} (Fiscal de Obras)"
      lines << "Aja como um Q.A. cético e crítico: tente quebrar a entrega, encontre defeitos e lacunas de teste e avalie com evidências. Você pode criar/ajustar arquivos de teste no workspace, mas não altere código de produção."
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
      lines << "Execução revisada: ##{@work_run.id} · agente #{@work_run.agent&.name || '—'} · #{@work_run.engine_label} · status #{@work_run.status_label}"
      lines << "Resultado entregue pela execução:"
      lines << (@work_run.result.to_s.strip.presence || "(sem resultado)").truncate(MAX_RESULT_CHARS, omission: "…")
      lines.concat(checks_lines)
      lines.concat(diff_lines)

      rules = @task.project.crew_rules
      if rules.any?
        lines << ""
        lines << "Acordos da obra (critérios do projeto):"
        rules.each do |rule|
          lines << "#{rule[:title]}:"
          lines << rule[:text].to_s.strip.truncate(MAX_RULE_CHARS, omission: "…")
        end
      end

      agent_rules = Factory::AgentRules.prompt_block(agent: @agent)
      if agent_rules.present?
        lines << ""
        lines << agent_rules
      end

      lines << ""
      lines << "Critérios de Q.A. configuráveis (Ajustes):"
      lines << @criteria.to_s.strip
      lines << ""
      lines << "Formato obrigatório da resposta (em português, sem rodeios):"
      lines << "- Liste o que foi testado/verificado, os defeitos encontrados e os testes que você adicionou ou ajustou."
      lines << "- Só aprove quando os critérios de aceite tiverem evidência/teste convincente e não houver defeitos relevantes em aberto."
      lines << "- Termine com exatamente estas duas linhas:"
      lines << "VEREDITO: APROVAR | SOLICITAR_MUDANCAS | REJEITAR"
      lines << "PARECER: <2 a 6 frases objetivas: o que testou, defeitos, testes adicionados e o que falta>"
      lines.join("\n")
    end

    private

    def checks_lines
      return [] if @task.checks.empty?

      lines = [ "", "Checks da fábrica (já executados):" ]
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
