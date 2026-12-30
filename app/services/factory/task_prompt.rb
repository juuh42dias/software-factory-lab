module Factory
  # Monta o objetivo enviado ao agente a partir da tarefa, do motor escolhido e
  # de instruções adicionais. O texto muda conforme o agente tenha ou não
  # ferramentas de workspace.
  class TaskPrompt
    def self.build(task, extra: nil, engine: nil, agent: nil)
      new(task, extra: extra, engine: engine, agent: agent).build
    end

    def initialize(task, extra: nil, engine: nil, agent: nil)
      @task = task
      @extra = extra
      @engine = engine.presence || inferred_engine
      @agent = agent || task.agent
    end

    def build
      lines = [ "Tarefa: #{@task.title}" ]
      if @task.description.present?
        lines << ""
        lines << @task.description.to_s.strip
      end
      if @task.criteria_list.any?
        lines << ""
        lines << "Critérios de aceite:"
        @task.criteria_list.each { |criterion| lines << "- #{criterion}" }
      end
      if @task.review_notes.present? && %w[changes_requested rejected].include?(@task.status)
        lines << ""
        lines << "Feedback da última revisão (humana ou Q.A.) (incorpore ou explique por que não se aplica):"
        lines << @task.review_notes.to_s.strip
      end
      rules = @task.project.crew_rules
      if rules.any?
        lines << ""
        lines << "Acordos da obra (siga sempre):"
        rules.each do |rule|
          lines << "#{rule[:title]}:"
          lines << rule[:text].to_s.strip.truncate(1500)
        end
      end
      agent_rules = Factory::AgentRules.prompt_block(agent: @agent)
      if agent_rules.present?
        lines << ""
        lines << agent_rules
      end
      lines << ""
      lines << "Contexto: projeto #{@task.project.name} (workspace: #{@task.project.workspace_dir})."
      lines << ""
      lines.concat(guidance_lines)
      if @extra.present?
        lines << ""
        lines << "Instruções adicionais:"
        lines << @extra.to_s.strip
      end
      lines.join("\n")
    end

    private

    def inferred_engine
      @task.agent&.engine || @task.project.leader&.engine || "supervised"
    end

    def guidance_lines
      if @engine == "opencode"
        [
          "Orientações:",
          "- Você está no workspace do projeto e pode ler/editar arquivos e rodar comandos.",
          "- Siga o papel do agente desta execução: Engenheiro (engenharia backend), Arquiteto (engenharia front+back), Pintor (frontend/design; use a skill impeccable) ou Pedreiro (dev full-stack sênior; pode delegar apoio ao subagente servente-de-pedreiro).",
          "- Entregue um resultado objetivo, citando o que foi feito e as evidências (arquivos, comandos, testes).",
          "- Não invente resultados de testes ou de ferramentas.",
          "- Se faltar informação para concluir, diga explicitamente o que está bloqueando."
        ]
      else
        [
          "Orientações:",
          "- Você coordena a equipe supervisionada como mestre de obras, com subagentes sem acesso a shell ou arquivos: o resultado desta execução é um plano, análise ou especificação estruturada.",
          "- Delegue partes independentes a subagentes com `delegate(name, task)` e consolide com `finish(answer)`.",
          "- Quando fizer sentido, peça análises usando os nomes estáveis `arquiteto` (front+back), `engenheiro` (backend), `pintor` (frontend/design) ou `servente` (apoio).",
          "- Não prometa implementação que dependa de ferramentas que a equipe não tem; se a tarefa exigir edição de código, produza o plano detalhado e indique que a execução no workspace deve ser feita por um agente OpenCode (Pedreiro).",
          "- Não invente resultados: use apenas o que vier dos subagentes."
        ]
      end
    end
  end
end
