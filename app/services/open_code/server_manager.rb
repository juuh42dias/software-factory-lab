require "fileutils"
require "json"
require "securerandom"
require "socket"
require "pathname"

module OpenCode
  # Gerencia um servidor OpenCode dedicado da fábrica (processo `opencode serve`),
  # isolado do OpenCode pessoal do usuário via diretórios XDG próprios.
  #
  # A chave OPENCODE_API_KEY_SELF_AGENT é injetada como OPENCODE_API_KEY no processo
  # do servidor — é ela que habilita os modelos do provedor "opencode".
  class ServerManager
    class Error < StandardError; end

    LOCK = Mutex.new
    HEALTH_ATTEMPTS = 50
    HEALTH_INTERVAL = 0.4

    class << self
      def home
        Pathname(ENV["OPENCODE_FACTORY_HOME"].presence || Rails.root.join("storage", "opencode").to_s)
      end

      def state_file = home.join("server.json")
      def log_file = home.join("server.log")

      def binary
        ENV["OPENCODE_BIN"].presence || discover_binary || raise(Error, "binário `opencode` não encontrado no PATH. Defina OPENCODE_BIN ou instale o OpenCode.")
      end

      def discover_binary
        candidates = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { |dir| File.join(dir, "opencode") }
        candidates << File.expand_path("~/.opencode/bin/opencode")
        candidates.find { |path| File.file?(path) && File.executable?(path) }
      end

      def state
        return nil unless state_file.exist?

        JSON.parse(state_file.read)
      rescue JSON::ParserError, Errno::ENOENT
        nil
      end

      def client_for(current_state = state)
        return nil unless current_state

        Client.new(base_url: current_state["url"], password: current_state["password"])
      end

      def healthy?(current_state = state)
        return false unless current_state.is_a?(Hash) && current_state["url"].present? && current_state["password"].present?

        client_for(current_state).info.is_a?(Hash)
      rescue Client::Error, StandardError
        false
      end

      def status
        current_state = state
        if healthy?(current_state)
          info = client_for(current_state).info
          {
            running: true,
            url: current_state["url"],
            pid: current_state["pid"],
            directory: current_state["directory"],
            version: info["version"],
            home: home.to_s
          }
        else
          { running: false, home: home.to_s, url: current_state && current_state["url"] }
        end
      rescue Client::Error
        { running: false, home: home.to_s }
      end

      # Garante um servidor saudável e devolve um Client conectado a ele.
      def client
        LOCK.synchronize do
          current_state = state
          return client_for(current_state) if healthy?(current_state)

          start_locked!
        end
      end

      def ensure_running!
        client
      end

      def stop!
        LOCK.synchronize do
          current_state = state
          terminate_state(current_state) if current_state
          state_file.delete if state_file.exist?
        end
        true
      end

      def restart!
        stop!
        client
      end

      def log_tail(lines = 12)
        return "" unless log_file.exist?

        log_file.readlines.last(lines).join.strip
      rescue StandardError
        ""
      end

      private

      def start_locked!
        FileUtils.mkdir_p(home.to_s)
        File.chmod(0o700, home.to_s)
        %w[config data state cache].each do |dir|
          path = home.join(dir).to_s
          FileUtils.mkdir_p(path)
          File.chmod(0o700, path)
        end

        AgentCatalog.install!(home: home)

        workspace = Setting.workspace_root
        ensure_directory(workspace)

        port = free_port
        password = SecureRandom.hex(24)
        url = "http://127.0.0.1:#{port}"

        # Ambiente mínimo: não herda segredos do processo Rails (chave de IA com outro
        # nome, tokens do gh, credenciais de banco etc.). Só o necessário chega ao servidor.
        child_env = Factory::ChildEnv.base(
          "XDG_CONFIG_HOME" => home.join("config").to_s,
          "XDG_DATA_HOME" => home.join("data").to_s,
          "XDG_STATE_HOME" => home.join("state").to_s,
          "XDG_CACHE_HOME" => home.join("cache").to_s,
          "OPENCODE_PASSWORD" => password,
          "OPENCODE_DISABLE_AUTOUPDATE" => "true"
        )
        api_key = ENV["OPENCODE_API_KEY_SELF_AGENT"].to_s
        child_env["OPENCODE_API_KEY"] = api_key unless api_key.empty?

        log_path = log_file.to_s
        FileUtils.touch(log_path)
        File.chmod(0o600, log_path)
        pid = Process.spawn(child_env, binary, "serve", "--hostname", "127.0.0.1", "--port", port.to_s,
                            chdir: workspace, in: File::NULL, out: [ log_path, "a" ], err: [ log_path, "a" ],
                            pgroup: true, unsetenv_others: true)
        candidate = {
          "pid" => pid, "port" => port, "url" => url, "password" => password,
          "directory" => workspace, "started_at" => Time.current.iso8601
        }
        write_state(candidate)

        HEALTH_ATTEMPTS.times do
          if healthy?(candidate)
            check = Client.new(base_url: url, password: password)
            candidate["version"] = check.info["version"] if check.info.is_a?(Hash)
            write_state(candidate)
            return check
          end
          break if process_gone?(pid)

          sleep HEALTH_INTERVAL
        end

        terminate_state(candidate)
        state_file.delete if state_file.exist?
        raise Error, "O servidor OpenCode não respondeu em #{url}. Últimas linhas do log:\n#{log_tail(6).presence || '(log vazio)'}"
      rescue Errno::ENOENT => e
        raise Error, "Não foi possível executar o OpenCode (#{e.message}). Verifique OPENCODE_BIN."
      end

      def ensure_directory(path)
        expanded = File.expand_path(path.to_s)
        FileUtils.mkdir_p(expanded)
        expanded
      end

      def write_state(data)
        state_file.write(JSON.pretty_generate(data))
        File.chmod(0o600, state_file.to_s)
      end

      def free_port
        server = TCPServer.new("127.0.0.1", 0)
        server.addr[1]
      ensure
        server&.close
      end

      def process_gone?(pid)
        !Process.waitpid(pid, Process::WNOHANG).nil?
      rescue Errno::ECHILD
        !process_alive?(pid)
      end

      def process_alive?(pid)
        return false if pid.to_i <= 0

        Process.kill(0, pid)
        true
      rescue Errno::ESRCH, Errno::EPERM
        false
      end

      def terminate_state(current_state)
        pid = current_state["pid"].to_i
        return if pid <= 0

        signal_group(pid, "TERM")
        20.times do
          break unless process_alive?(pid)

          sleep 0.15
        end
        signal_group(pid, "KILL") if process_alive?(pid)
        begin
          Process.waitpid(pid, Process::WNOHANG)
        rescue Errno::ECHILD
          nil
        end
      end

      def signal_group(pid, signal)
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
end
