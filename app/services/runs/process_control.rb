module Runs
  # Abstrai Process.spawn / waitpid / sinais para que os executores possam ser testados.
  class ProcessControl
    Result = Struct.new(:state, :exit_status, keyword_init: true)

    def initialize
      @children = {}
    end

    # O processo filho recebe somente o ambiente montado pelo chamador
    # (ver Factory::ChildEnv); nada do processo Rails é herdado por padrão.
    def spawn(env, cmd, chdir:, log_path:)
      FileUtils.mkdir_p(File.dirname(log_path))
      FileUtils.touch(log_path)
      File.chmod(0o600, log_path)
      pid = Process.spawn(env, *cmd, chdir: chdir, in: File::NULL, out: [ log_path, "a" ], err: [ log_path, "a" ],
                          pgroup: true, unsetenv_others: true)
      @children[pid] = true
      pid
    end

    # :running, :exited (com exit_status quando somos o pai) ou :gone (processo de outro dono)
    def check(pid)
      return Result.new(state: :gone) if pid.to_i <= 0

      if @children[pid]
        reaped = Process.waitpid(pid, Process::WNOHANG)
        return Result.new(state: :running) if reaped.nil?

        @children.delete(pid)
        Result.new(state: :exited, exit_status: $?.exitstatus)
      else
        Result.new(state: alive?(pid) ? :running : :gone)
      end
    rescue Errno::ECHILD
      @children.delete(pid)
      Result.new(state: :exited)
    end

    def alive?(pid)
      return false if pid.to_i <= 0

      Process.kill(0, pid)
      true
    rescue Errno::ESRCH, Errno::EPERM
      false
    end

    def terminate(pid, signal: "TERM")
      return false if pid.to_i <= 0

      begin
        Process.kill(signal, -pid)
      rescue Errno::ESRCH, Errno::EPERM
        begin
          Process.kill(signal, pid)
        rescue Errno::ESRCH, Errno::EPERM
          return false
        end
      end
      true
    end
  end
end
