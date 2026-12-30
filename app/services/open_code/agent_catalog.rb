require "fileutils"

module OpenCode
  # Provisiona o XDG isolado do servidor OpenCode da fábrica com as regras e os
  # agentes da equipe de obra versionados em config/agents/: o AGENTS.md global
  # vira config/opencode/AGENTS.md e cada config/agents/<id>/AGENTS.md vira
  # config/opencode/agent/<id>.md (diretório singular lido pelo OpenCode v2).
  # Também disponibiliza por symlink as skills
  # locais do usuário (ex.: impeccable), sem misturar a configuração pessoal do
  # OpenCode com as sessões da fábrica.
  module AgentCatalog
    AGENTS_SOURCE = Rails.root.join("config", "agents")
    GLOBAL_RULES = "AGENTS.md".freeze
    SKILLS = %w[impeccable].freeze
    SKILLS_DIR_ENV = "FACTORY_OPENCODE_SKILLS_DIR"

    module_function

    # Copia as regras globais, os agentes por pasta e cria links simbólicos para
    # as skills encontradas em skills_source.
    # Devolve { agents: [...], global: true/false, skills: [...] }.
    def install!(home: OpenCode::ServerManager.home, skills_source: default_skills_source, source: AGENTS_SOURCE)
      config_dir = File.join(home.to_s, "config", "opencode")
      {
        agents: install_agents!(config_dir, source: source),
        global: install_global!(config_dir, source: source),
        skills: install_skills!(config_dir, skills_source)
      }
    end

    def install_agents!(config_dir, source: AGENTS_SOURCE)
      ids = agent_ids(source: source)
      return [] if ids.empty?

      dest_dir = File.join(config_dir, "agent")
      FileUtils.mkdir_p(dest_dir)
      File.chmod(0o700, dest_dir)
      # O catálogo anterior gravava em "agents/" (plural), que o OpenCode v2 ignora.
      legacy_dir = File.join(config_dir, "agents")
      FileUtils.rm_rf(legacy_dir) if File.directory?(legacy_dir)

      ids.map do |id|
        dest = File.join(dest_dir, "#{id}.md")
        FileUtils.cp(File.join(source.to_s, id, GLOBAL_RULES), dest)
        File.chmod(0o600, dest)
        id
      end
    end

    def install_global!(config_dir, source: AGENTS_SOURCE)
      file = File.join(source.to_s, GLOBAL_RULES)
      return false unless File.file?(file)

      FileUtils.mkdir_p(config_dir)
      File.chmod(0o700, config_dir)
      dest = File.join(config_dir, GLOBAL_RULES)
      FileUtils.cp(file, dest)
      File.chmod(0o600, dest)
      true
    end

    def install_skills!(config_dir, skills_source)
      return [] if skills_source.blank? || !File.directory?(skills_source.to_s)

      dest_dir = File.join(config_dir, "skills")
      FileUtils.mkdir_p(dest_dir)
      File.chmod(0o700, dest_dir)

      SKILLS.filter_map do |name|
        source = File.join(skills_source.to_s, name)
        next unless File.directory?(source)

        link = File.join(dest_dir, name)
        File.unlink(link) if File.symlink?(link)
        File.symlink(source, link) unless File.exist?(link)
        name
      end
    end

    def default_skills_source
      ENV[SKILLS_DIR_ENV].presence || File.expand_path("~/.config/opencode/skills")
    end

    def agent_ids(source: AGENTS_SOURCE)
      Dir.glob(File.join(source.to_s, "*", GLOBAL_RULES)).map { |file| File.basename(File.dirname(file)) }.sort
    end
  end
end
