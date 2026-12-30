module Workspace
  # Lê as mudanças não commitadas do workspace do projeto com `git diff`
  # (somente leitura) para a revisão humana na tarefa. Combina alterações de
  # arquivos rastreados (staged + unstaged contra HEAD) com a lista de arquivos
  # novos ainda não rastreados. Nunca executa nada que altere o repositório.
  class Diff
    MAX_OUTPUT_BYTES = 60_000
    MAX_DIFF_BYTES = 36_000
    MAX_FILES = 40
    MAX_UNTRACKED = 30
    TIMEOUT = 10

    FileChange = Struct.new(:path, :additions, :deletions, :binary, :lines, :truncated, keyword_init: true) do
      def changes? = additions.positive? || deletions.positive?
    end

    Result = Struct.new(:available, :files, :untracked, :additions, :deletions, :truncated, :error, keyword_init: true) do
      def available? = available
      def any? = files.any? || untracked.any?
      def clean? = !any?
    end

    def self.call(project, workspace_dir: nil)
      new(project, workspace_dir: workspace_dir).call
    end

    def initialize(project, workspace_dir: nil)
      @project = project
      @path = File.expand_path(workspace_dir || project.workspace_dir)
    end

    def call
      return unavailable unless File.directory?(@path) && File.exist?(File.join(@path, ".git"))

      raw = raw_diff
      unless raw.success?
        return empty_result(error: first_line(raw.error.presence || raw.stderr) || "git diff falhou")
      end

      output = raw.stdout.to_s
      files, output_truncated = parse(output)
      files, truncated = display_truncate(files, output_truncated || output.bytesize >= MAX_OUTPUT_BYTES)
      Result.new(
        available: true, files: files, untracked: list_untracked,
        additions: files.sum(&:additions), deletions: files.sum(&:deletions),
        truncated: truncated, error: nil
      )
    rescue StandardError => e
      empty_result(error: "#{e.class}: #{e.message}")
    end

    private

    def unavailable
      Result.new(available: false, files: [], untracked: [], additions: 0, deletions: 0, truncated: false, error: nil)
    end

    def empty_result(error:)
      Result.new(available: true, files: [], untracked: [], additions: 0, deletions: 0, truncated: false, error: error)
    end

    def raw_diff
      diff = run_git("diff", "HEAD", "--no-color", "--no-ext-diff", "--unified=3", "--find-renames")
      return diff if diff.success?

      # Repositório sem HEAD (primeiro commit ainda não feito): mostra o que está
      # no índice/working tree contra o índice vazio.
      run_git("diff", "--no-color", "--no-ext-diff", "--unified=3")
    end

    def list_untracked
      result = run_git("ls-files", "--others", "--exclude-standard")
      return [] unless result.success?

      result.stdout.to_s.lines.map(&:strip).reject(&:empty?).first(MAX_UNTRACKED)
    end

    def run_git(*args)
      Factory::Command.run("git", "-C", @path, "-c", "core.quotepath=false", *args,
                           timeout: TIMEOUT, max_output_bytes: MAX_OUTPUT_BYTES)
    end

    def first_line(text)
      text.to_s.lines.map(&:strip).reject(&:empty?).first.to_s.truncate(180).presence
    end

    def parse(raw)
      files = []
      current = nil

      raw.each_line(chomp: true) do |line|
        if line.start_with?("diff --git ")
          current = FileChange.new(path: nil, additions: 0, deletions: 0, binary: false, lines: [], truncated: false)
          files << current
          next
        end
        next unless current

        case line
        when /\Aindex [0-9a-f]+\.\./
          next
        when /\A--- /
          current.path ||= path_from_header(line, "--- ")
        when /\A\+\+\+ /
          current.path = path_from_header(line, "+++ ") || current.path
        when /\A@@/
          current.lines << [ :hunk, line ]
        when /\A\+/
          current.additions += 1
          current.lines << [ :add, line ]
        when /\A-/
          current.deletions += 1
          current.lines << [ :del, line ]
        else
          if line.start_with?("Binary files ")
            current.binary = true
            current.lines << [ :meta, line ]
          elsif meta_line?(line)
            current.lines << [ :meta, line ]
          elsif line.start_with?(" ")
            current.lines << [ :context, line ]
          end
        end
      end

      files.reject! { |file| file.lines.empty? && !file.binary && file.additions.zero? && file.deletions.zero? }
      files.each { |file| file.path = file.path.presence || "(arquivo)" }
      [ files, false ]
    end

    def meta_line?(line)
      line.start_with?(
        "new file", "deleted file", "rename from", "rename to", "copy from", "copy to",
        "similarity index", "dissimilarity index", "old mode", "new mode"
      )
    end

    def path_from_header(line, prefix)
      raw_path = line.delete_prefix(prefix).sub(/\t.*\z/, "").strip
      return nil if raw_path == "/dev/null"

      raw_path.delete_prefix("a/").delete_prefix("b/").gsub(/\A"|"\z/, "")
    end

    # Mantém o diff legível: no máximo MAX_FILES arquivos e MAX_DIFF_BYTES de
    # linhas; o excedente é marcado como truncado em vez de virar uma página gigante.
    def display_truncate(files, already_truncated)
      truncated = already_truncated
      if files.size > MAX_FILES
        files = files.first(MAX_FILES)
        truncated = true
      end

      budget = MAX_DIFF_BYTES
      files.each do |file|
        kept = []
        file.lines.each do |line|
          cost = line[1].bytesize + 1
          if cost <= budget
            kept << line
            budget -= cost
          else
            file.truncated = true
            truncated = true
            break
          end
        end
        file.lines = kept
      end
      [ files, truncated ]
    end
  end
end
