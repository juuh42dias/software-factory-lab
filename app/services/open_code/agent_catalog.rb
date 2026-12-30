require "fileutils"

module OpenCode
  # Provisiona o XDG isolado do servidor OpenCode da fábrica com os agentes da
  # equipe de obra (config/opencode/agents/*.md) e disponibiliza por symlink as
  # skills locais do usuário (ex.: impeccable), sem misturar a configuração
  # pessoal do OpenCode com as sessões da fábrica.
  module AgentCatalog
    AGENTS_SOURCE = Rails.root.join("config", "opencode", "agents")
    SKILLS = %w[impeccable].freeze
    SKILLS_DIR_ENV = "FACTORY_OPENCODE_SKILLS_DIR"

    module_function

    # Copia os agentes versionados para <home>/config/opencode/agents e cria
    # links simbólicos para as skills encontradas em skills_source.
    # Devolve { agents: [...], skills: [...] } com o que foi instalado.
    def install!(home: OpenCode::ServerManager.home, skills_source: default_skills_source)
      config_dir = File.join(home.to_s, "config", "opencode")
      {
        agents: install_agents!(config_dir),
        skills: install_skills!(config_dir, skills_source)
      }
    end

    def install_agents!(config_dir)
      source = AGENTS_SOURCE.to_s
      return [] unless File.directory?(source)

      dest_dir = File.join(config_dir, "agents")
      FileUtils.mkdir_p(dest_dir)
      File.chmod(0o700, dest_dir)

      Dir.glob(File.join(source, "*.md")).sort.map do |file|
        dest = File.join(dest_dir, File.basename(file))
        FileUtils.cp(file, dest)
        File.chmod(0o600, dest)
        File.basename(file, ".md")
      end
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

    def agent_ids
      return [] unless File.directory?(AGENTS_SOURCE.to_s)

      Dir.glob(File.join(AGENTS_SOURCE.to_s, "*.md")).map { |file| File.basename(file, ".md") }.sort
    end
  end
end
