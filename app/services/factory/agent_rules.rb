module Factory
  # AGENTS.md da fábrica: um global (config/agents/AGENTS.md) e um específico
  # por agente (config/agents/<id>/AGENTS.md). Os dois entram nos prompts de
  # trabalho e de revisão; o AgentCatalog instala os mesmos arquivos no XDG
  # isolado do servidor OpenCode (AGENTS.md global + agents/<id>.md).
  module AgentRules
    ROOT = Rails.root.join("config", "agents")
    GLOBAL_FILE = ROOT.join("AGENTS.md")
    LEADER_KEY = "mestre-de-obras".freeze
    MAX_CHARS = 6_000

    module_function

    # Líder (Mestre de Obras/Encarregado) → "mestre-de-obras"; agentes OpenCode
    # usam o próprio id (arquiteto, engenheiro, pintor, pedreiro, servente...).
    def agent_key(agent)
      return nil if agent.nil?
      return LEADER_KEY if agent.leader?

      agent.opencode_agent.to_s.presence
    end

    def global_text
      read(GLOBAL_FILE)
    end

    def agent_text(agent)
      key = agent_key(agent)
      return nil if key.blank?

      read(ROOT.join(key, "AGENTS.md"))
    end

    # Bloco pronto para entrar no objetivo enviado ao agente (ou revisor).
    def prompt_block(agent: nil)
      blocks = []
      global = global_text
      blocks << "AGENTS.md global (regras para todos os agentes):\n#{global}" if global.present?
      specific = agent_text(agent)
      if specific.present?
        name = agent&.name.presence || agent_key(agent)
        blocks << "AGENTS.md do agente — #{name} (#{agent_key(agent)}):\n#{specific}"
      end
      blocks.join("\n\n")
    end

    # Lê o markdown e remove o frontmatter YAML (usado pelo OpenCode como
    # definição do agente) antes de injetar no prompt.
    def read(path)
      return nil unless File.file?(path.to_s)

      text = File.read(path, encoding: "UTF-8").sub(/\A---\s*\n.*?\n---\s*\n/m, "").strip
      return nil if text.empty?

      text.truncate(MAX_CHARS, omission: "…")
    end
  end
end
