module Checks
  # Executa um Check (comando shell) no workspace do projeto da tarefa,
  # com timeout e captura de saída/exit code como evidência de verificação.
  class Runner
    Output = Struct.new(:status, :exit_code, :output, :duration_ms, :revision, keyword_init: true)

    def self.call(check, workspace_dir: nil, timeout: nil)
      new(check, workspace_dir: workspace_dir, timeout: timeout).call
    end

    def initialize(check, workspace_dir: nil, timeout: nil)
      @check = check
      @workspace_dir = workspace_dir || check.task.project.workspace_dir
      @timeout = (timeout || Setting.get("check_timeout").to_i).clamp(1, 3600)
    end

    def call
      FileUtils.mkdir_p(@workspace_dir)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      revision = current_revision
      output, exit_code, timed_out = run_command
      duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round

      status = if timed_out then "error"
      elsif exit_code.zero? then "passed"
      elsif exit_code.nil? then "error"
      else "failed"
      end
      output = "Tempo limite de #{@timeout}s excedido.\n#{output}".strip if timed_out

      Output.new(status: status, exit_code: exit_code, output: output, duration_ms: duration_ms, revision: revision)
    end

    private

    def run_command
      output = +""
      status = nil
      timed_out = false
      limit = 40_000

      # Ambiente mínimo: sem herdar segredos do processo Rails; CI=1 evita prompts interativos.
      env = Factory::ChildEnv.base("CI" => "1")
      Open3.popen2e(env, "bash", "-lc", @check.command, chdir: @workspace_dir, pgroup: true, unsetenv_others: true) do |stdin, stream, wait_thr|
        stdin.close
        reader = Thread.new do
          stream.each_line do |line|
            output << line if output.bytesize < limit
          end
        rescue IOError
          nil
        end

        if wait_thr.join(@timeout)
          status = wait_thr.value
        else
          timed_out = true
          kill_group(wait_thr.pid, "TERM")
          unless wait_thr.join(3)
            kill_group(wait_thr.pid, "KILL")
            wait_thr.join(2)
          end
          status = wait_thr.value if wait_thr.status
        end
        reader.join(1)
      end

      output = output.scrub("?")
      output << "\n…(saída truncada)" if output.bytesize >= limit
      [ output.strip, status&.exitstatus, timed_out ]
    rescue StandardError => e
      [ "Falha ao executar o comando: #{e.class}: #{e.message}", nil, false ]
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

    def current_revision
      return nil unless File.directory?(File.join(@workspace_dir, ".git"))

      out, status = Open3.capture2("git", "-C", @workspace_dir, "rev-parse", "--short", "HEAD", err: File::NULL)
      status.success? ? out.strip.presence : nil
    rescue StandardError
      nil
    end
  end
end
