require "open3"

module Deploys
  # Executa o comando de deploy do projeto no workspace, como a pessoa configurou
  # (via bash -lc, ambiente mínimo sem segredos do Rails, timeout e grupo de
  # processos próprio). Guarda a saída como evidência do deploy.
  class Runner
    MAX_OUTPUT_BYTES = 40_000

    Output = Struct.new(:success, :output, :exit_code, :duration_ms, keyword_init: true) do
      def success? = success
    end

    def self.call(task) = new(task).call

    def initialize(task)
      @project = task.project
      @command = @project.deploy_command.to_s.strip
      @workspace = @project.workspace_dir
      @timeout = Setting.get("deploy_timeout").to_i.clamp(1, 7200)
    end

    def call
      return Output.new(success: false, output: "Projeto sem comando de deploy configurado.", exit_code: nil, duration_ms: 0) if @command.empty?

      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      env = Factory::ChildEnv.base("CI" => "1")
      output = +""
      status = nil
      timed_out = false
      FileUtils.mkdir_p(@workspace)

      Open3.popen2e(env, "bash", "-lc", @command, chdir: @workspace, pgroup: true, unsetenv_others: true) do |stdin, stream, wait|
        stdin.close
        reader = Thread.new do
          stream.each_line { |line| output << line if output.bytesize < MAX_OUTPUT_BYTES }
        rescue IOError
          nil
        end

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
        reader.join(1)
      end

      text = output.scrub("?").strip
      text = "Tempo limite de #{@timeout}s excedido.\n#{text}" if timed_out
      text = "#{text}\n…(saída truncada)" if output.bytesize >= MAX_OUTPUT_BYTES
      duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
      Output.new(success: !timed_out && status&.success? || false, output: text, exit_code: status&.exitstatus, duration_ms: duration_ms)
    rescue StandardError => e
      Output.new(success: false, output: "Falha ao executar o deploy: #{e.class}: #{e.message}", exit_code: nil, duration_ms: nil)
    end

    private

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
