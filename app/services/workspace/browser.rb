module Workspace
  # Lista pastas locais permitidas para o seletor de projetos (somente leitura).
  # As raízes vêm de FACTORY_BROWSE_ROOTS (separadas por ":"); sem a variável,
  # usa pastas usuais de código na home (~/projects, ~/code, ~/src…).
  class Browser
    class NotAllowed < StandardError; end

    ROOTS_ENV = "FACTORY_BROWSE_ROOTS"
    DEFAULT_DIR_NAMES = %w[projects Projects code Code src Developer dev workspace].freeze

    Entry = Struct.new(:name, :path, :git, :repository, keyword_init: true) do
      def as_json(*)
        { name: name, path: path, git: git, repository: repository }
      end
    end

    Listing = Struct.new(:path, :parent, :crumbs, :entries, :repository, keyword_init: true) do
      def as_json(*)
        {
          path: path,
          parent: parent,
          crumbs: crumbs,
          entries: entries.map(&:as_json),
          repository: repository
        }
      end
    end

    class << self
      def roots
        configured = ENV[ROOTS_ENV].to_s.split(File::PATH_SEPARATOR).map(&:strip).reject(&:blank?)
        candidates = configured.any? ? configured : default_roots
        candidates.filter_map { |candidate| real_directory(candidate) }.uniq
      end

      def list(path: nil)
        roots_list = roots
        raise NotAllowed, "Nenhuma pasta raiz disponível. Configure #{ROOTS_ENV} com pastas existentes." if roots_list.empty?

        return root_listing(roots_list) if path.blank?

        real = real_directory(path)
        raise NotAllowed, "Pasta não encontrada: #{path}" if real.nil?

        root = roots_list.find { |candidate| inside?(real, candidate) }
        raise NotAllowed, "Pasta fora das raízes permitidas (#{ROOTS_ENV})." if root.nil?

        Listing.new(
          path: real,
          parent: parent_for(real, root),
          crumbs: crumbs_for(real, root),
          entries: entries_for(real),
          repository: repository_for(real)
        )
      end

      # "dono/repo" quando a pasta é um repositório Git com origin no GitHub.
      def repository_for(dir)
        git_dir = File.join(dir, ".git")
        return nil unless File.directory?(git_dir)

        config = File.read(File.join(git_dir, "config"), 65_536)
        section = config[/\[remote "origin"\](.*?)(?:\n\[|\z)/m, 1]
        url = section&.match(/^\s*url\s*=\s*(.+?)\s*$/)&.[](1)
        github_repository_from(url)
      rescue SystemCallError
        nil
      end

      private

      def root_listing(roots_list)
        entries = roots_list.map { |root| entry_for(root) }
        Listing.new(path: nil, parent: nil, crumbs: [], entries: entries, repository: nil)
      end

      def default_roots
        home = File.expand_path("~")
        existing = DEFAULT_DIR_NAMES.map { |name| File.join(home, name) }.select { |path| File.directory?(path) }
        existing.any? ? existing : [ home ]
      end

      def real_directory(path)
        expanded = File.expand_path(path.to_s)
        return nil unless File.directory?(expanded)

        File.realpath(expanded)
      rescue SystemCallError
        nil
      end

      def inside?(path, root)
        path == root || path.start_with?("#{root.chomp('/')}/")
      end

      def parent_for(real, root)
        return nil if real == root

        parent = File.dirname(real)
        inside?(parent, root) ? parent : nil
      end

      def crumbs_for(real, root)
        base = root == "/" ? "/" : File.basename(root)
        crumbs = [ { name: base, path: root } ]
        current = root
        real.delete_prefix(root).split("/").reject(&:blank?).each do |segment|
          current = File.join(current, segment)
          crumbs << { name: segment, path: current }
        end
        crumbs
      end

      def entries_for(real)
        Dir.children(real).filter_map do |name|
          next if name.start_with?(".")

          child_real = real_directory(File.join(real, name))
          next if child_real.nil? || !inside?(child_real, real)

          entry_for(child_real, name: name)
        end.sort_by { |entry| entry.name.downcase }
      rescue SystemCallError
        []
      end

      def entry_for(path, name: nil)
        Entry.new(
          name: name || File.basename(path),
          path: path,
          git: File.directory?(File.join(path, ".git")),
          repository: repository_for(path)
        )
      end

      def github_repository_from(url)
        value = url.to_s.strip
        return nil if value.empty?

        if (match = value.match(%r{\A(?:git@github\.com:|(?:https?|ssh)://(?:[^@/\s]+@)?github\.com/)([\w.-]+)/([\w.-]+?)(?:\.git)?/?\z}i))
          "#{match[1]}/#{match[2]}".sub(/\.git\z/i, "")
        elsif value.match?(%r{\A[\w.-]+/[\w.-]+\z})
          value.sub(/\.git\z/, "")
        end
      end
    end
  end
end
