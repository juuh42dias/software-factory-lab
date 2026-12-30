require "open3"

module Factory
  # Executa comandos externos (git, gh) sem shell: argv direto, ambiente mínimo
  # sem herdar segredos do processo Rails, timeout e grupo de processos próprio.
  class Command
    Result = Struct.new(:stdout, :stderr, :exit_code, :timed_out, :error, keyword_init: true) do
      def success? = error.nil? && !timed_out && exit_code.to_i.zero?

      def output
        [ stdout, stderr ].map { |part| part.to_s.strip }.reject(&:empty?).join("\n")
      end
    end

    DEFAULT_TIMEOUT = 60
    MAX_OUTPUT_BYTES = 32_000

    def self.run(*argv, chdir: nil, env: {}, timeout: DEFAULT_TIMEOUT, max_output_bytes: MAX_OUTPUT_BYTES)
      new(argv, chdir: chdir, env: env, timeout: timeout, max_output_bytes: max_output_bytes).call
    end

    def initialize(argv, chdir: nil, env: {}, timeout: DEFAULT_TIMEOUT, max_output_bytes: MAX_OUTPUT_BYTES)
      @argv = Array(argv).flatten.map(&:to_s).reject(&:empty?)
      @chdir = chdir
      @env = env.to_h.transform_keys(&:to_s)
      @timeout = timeout.to_i.positive? ? timeout.to_i : DEFAULT_TIMEOUT
      @max_output_bytes = max_output_bytes.to_i.positive? ? max_output_bytes.to_i : MAX_OUTPUT_BYTES
    end

    def call
      return failure("Nenhum comando informado.") if @argv.empty?

      options = { pgroup: true, unsetenv_others: true }
      options[:chdir] = @chdir if @chdir.present? && File.directory?(@chdir)

      env = Factory::ChildEnv.base({
        "CI" => "1",
        "GIT_TERMINAL_PROMPT" => "0",
        "GH_PROMPT_DISABLED" => "1",
        "GCM_INTERACTIVE" => "never"
      }.merge(@env))

      stdout = +""
      stderr = +""
      status = nil
      timed_out = false

      Open3.popen3(env, *@argv, **options) do |stdin, out, err, wait|
        stdin.close
        out_reader = Thread.new { drain(out, stdout) }
        err_reader = Thread.new { drain(err, stderr) }

        if wait.join(@timeout)
          status = wait.value
        else
          timed_out = true
          kill_group(wait.pid, "TERM")
          unless wait.join(3)
            kill_group(wait.pid, "KILL")
            wait.join(2)
          end
          status = wait.value if wait.status
        end

        out_reader.join(1)
        err_reader.join(1)
      end

      Result.new(stdout: utf8(stdout), stderr: utf8(stderr), exit_code: status&.exitstatus, timed_out: timed_out)
    rescue Errno::ENOENT
      failure("Comando não encontrado: #{@argv.first}")
    rescue SystemCallError => e
      failure("Falha ao executar #{@argv.first}: #{e.message}")
    end

    private

    def failure(message)
      Result.new(stdout: "", stderr: "", error: message)
    end

    # A saída dos filhos chega em bytes (ASCII-8BIT). Convertemos para UTF-8 com
    # substituição para que acentos (ex.: assunto de commit, nomes de arquivo)
    # possam ser combinados com strings UTF-8 das views sem CompatibilityError.
    def utf8(buffer)
      buffer.force_encoding(Encoding::UTF_8).scrub("?")
    end

    def drain(io, buffer)
      loop do
        chunk = io.readpartial(4096)
        remaining = @max_output_bytes - buffer.bytesize
        buffer << chunk.byteslice(0, remaining) if remaining.positive?
      end
    rescue EOFError, IOError
      nil
    ensure
      begin
        io.close
      rescue IOError
        nil
      end
    end

    def kill_group(pid, signal)
      Process.kill(signal, -pid)
    rescue Errno::ESRCH, Errno::EPERM
      begin
        Process.kill(signal, pid)
      rescue Errno::ESRCH, Errno::EPERM
        nil
      end
    end
  end
end
