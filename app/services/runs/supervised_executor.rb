require "rbconfig"
require "fileutils"

module Runs
  # Executa uma Run do tipo "supervised" usando o runtime `supervised-agents`
  # (gem externa, Actor Model + SQLite) como processo filho.
  #
  # O Rails nunca escreve no SQLite do runtime: ele apenas lê snapshots (WAL)
  # e espelha agentes/eventos no PostgreSQL para a interface. Arquivos legados
  # da v0.1 são migrados para o schema v0.2 (`supervised_agents_*`) antes de
  # um resume pelo CLI novo.
  class SupervisedExecutor
    POLL_INTERVAL = (ENV["FACTORY_POLL_INTERVAL"] || 0.6).to_f
    BASE_DIR = Rails.root.join("storage", "supervised", "runs")

    def initialize(run, process_control: ProcessControl.new, poll_interval: POLL_INTERVAL, clock: -> { Time.current })
      @run = run
      @process_control = process_control
      @poll_interval = poll_interval
      @now = clock
      @run_agents_by_store_id = {}
      @last_event_id = nil
      @pid = nil
      @pending_interrupt_reason = nil
      @resuming = false
    end

    def start!
      @run.reload
      return @run if @run.terminal?

      if (problem = configuration_problem)
        Finalizer.fail!(@run, error: problem)
        return @run.reload
      end

      path = @run.store_path.presence || BASE_DIR.join("run-#{@run.id}.sqlite3").to_s
      @run.update_columns(store_path: path)
      @run.store_path = path
      return @run.reload unless Finalizer.start!(@run)

      launch(:run)
      monitor!
      @run.reload
    end

    def resume!
      @run.reload
      unless @run.store_run_id.present? && File.exist?(@run.store_path.to_s)
        Finalizer.fail!(@run, error: "Não há checkpoint para retomar: o banco SQLite da execução não foi encontrado.") unless @run.terminal?
        return @run.reload
      end
      return @run.reload if %w[completed cancelled].include?(@run.status)

      if (problem = configuration_problem)
        Finalizer.fail!(@run, error: problem)
        return @run.reload
      end

      @run.with_lock do
        @run.reload
        @run.update!(status: "running", finished_at: nil, error: nil, exit_status: nil)
        Finalizer.log_event(@run, "run_resumed", summary: "Execução retomada do último checkpoint")
      end
      @run.agent.update_columns(status: "working", last_active_at: @now.call)
      # Run de Q.A./revisão não muda o status da tarefa: ela continua em
      # Testando/Revisão enquanto o job é retomado.
      @run.task.update_columns(status: "running", updated_at: @now.call) if @run.work?

      begin
        SupervisedStore.migrate_legacy!(@run.store_path)
      rescue SupervisedStore::MigrationError => e
        Finalizer.fail!(@run, error: "Não foi possível atualizar o checkpoint SQLite legado da execução: #{e.message}")
        return @run.reload
      end

      # Enquanto o CLI reabre o run no SQLite, o store ainda pode reportar "interrupted"
      # do encerramento anterior; não podemos confundir isso com uma nova interrupção.
      @resuming = true
      launch(:resume)
      monitor!
      @run.reload
    end

    # Usado pela recuperação quando o job original se perdeu (ex.: restart do servidor).
    def watch!
      @run.reload

      if @run.pid.present? && @process_control.alive?(@run.pid)
        # Run terminal (interrompida, falha, cancelada ou concluída) com
        # processo ainda vivo: encerra o órfão em vez de deixá-lo rodando.
        if @run.terminal?
          terminate_orphan_process!(@run.pid)
          return @run.reload
        end

        Finalizer.start!(@run) unless @run.status == "running"
        @pid = @run.pid
        monitor!
      elsif @run.terminal? && @run.status != "interrupted"
        return @run
      else
        sync!
        return @run.reload if @run.terminal?

        data = read_store
        store_status = data && data.dig(:run, "status")
        if store_status.present? || @run.store_run_id.present?
          reason = case store_status
          when "interrupted" then "Execução interrompida (progresso preservado no SQLite). Use Retomar para continuar do último checkpoint."
          when "halted" then "Execução pausada (halted) no runtime supervisionado. Use Retomar para continuar do último checkpoint."
          when "completed", "failed", "cancelled" then "Estado final encontrado no runtime."
          else "O processo do runtime encerrou inesperadamente. Use Retomar para continuar do último checkpoint."
          end
          Finalizer.interrupt!(@run, reason: reason)
        else
          Finalizer.fail!(@run, error: "O runtime supervisionado não chegou a iniciar.")
        end
      end
      @run.reload
    end

    # Sincroniza o snapshot do SQLite com o PostgreSQL. Devolve true se a Run ficou terminal.
    def sync!
      secure_store_files!
      data = read_store
      return @run.reload.terminal? unless data

      store_run = data[:run]
      if @run.store_run_id != store_run["id"]
        @run.update_columns(store_run_id: store_run["id"])
        @run.store_run_id = store_run["id"]
      end

      sync_agents!(data[:agents])
      sync_events!(data[:events])
      @run.touch
      return false if @run.reload.terminal?

      store_status = store_run["status"]
      if @resuming
        if store_status == "running"
          @resuming = false
        elsif %w[completed failed cancelled].include?(store_status)
          # O CLI retomou e já terminou antes do primeiro poll: processa o
          # estado normalmente em vez de tratar como falha de retomada.
          @resuming = false
        else
          return false
        end
      end

      case store_status
      when "completed"
        Finalizer.complete!(@run, result: store_run["result"].to_s)
        true
      when "failed"
        Finalizer.fail!(@run, error: store_run["error"].presence || "A execução falhou no runtime supervisionado.")
        true
      when "interrupted"
        Finalizer.interrupt!(@run, reason: @pending_interrupt_reason || "Execução interrompida (progresso preservado no SQLite). Use Retomar para continuar do último checkpoint.")
        true
      when "halted"
        reason = store_run["halt_reason"].presence ||
                 @pending_interrupt_reason ||
                 "Execução pausada (halted) no runtime supervisionado. Use Retomar para continuar do último checkpoint."
        Finalizer.interrupt!(@run, reason: reason)
        true
      when "cancelled"
        Finalizer.cancel!(@run, reason: cancel_reason(data[:events]))
        true
      else
        false
      end
    end

    private

    def terminate_orphan_process!(pid)
      @process_control.terminate(pid, signal: "TERM")
      15.times do
        break unless @process_control.alive?(pid)

        sleep 0.2
      end
      @process_control.terminate(pid, signal: "KILL") if @process_control.alive?(pid)
    end

    def monitor!
      deadline = @now.call + timeout_seconds
      @pid = @run.pid

      loop do
        return if sync!

        unless @run.reload.active?
          return
        end

        result = @process_control.check(@pid)
        if result.state != :running
          @run.update_columns(exit_status: result.exit_status) if result.exit_status
          3.times do
            return if sync!
            sleep 0.15
          end
          handle_process_exit(result.exit_status)
          return
        end

        if @now.call >= deadline
          enforce_timeout!
          return
        end

        sleep @poll_interval
      end
    end

    def enforce_timeout!
      @pending_interrupt_reason = "Tempo limite de execução atingido (#{timeout_seconds}s). O progresso já commitado foi preservado."
      @process_control.terminate(@pid, signal: "TERM")
      give_up_at = @now.call + 5
      loop do
        break if @process_control.check(@pid).state != :running || @now.call >= give_up_at

        sleep 0.15
      end
      @process_control.terminate(@pid, signal: "KILL") if @process_control.check(@pid).state == :running
      sync!
      Finalizer.interrupt!(@run, reason: @pending_interrupt_reason) unless @run.reload.terminal?
    end

    def handle_process_exit(exit_status)
      @run.update_columns(exit_status: exit_status) if exit_status
      2.times do
        return if sync!
        return if @run.reload.terminal?

        sleep 0.1
      end

      if @resuming
        @resuming = false
        tail = log_tail
        reason = "O runtime não retomou a execução (código #{exit_status.inspect})."
        reason += " Últimas linhas do log: #{tail.truncate(300)}" if tail.present?
        Finalizer.interrupt!(@run, reason: "#{reason} Use Retomar para tentar de novo.") unless @run.reload.terminal?
        return
      end

      tail = log_tail
      reason = "O processo do runtime terminou sem concluir (código #{exit_status.inspect})."
      reason += " Últimas linhas do log: #{tail.truncate(400)}" if tail.present?

      if @run.store_run_id.present? || read_store.present?
        Finalizer.interrupt!(@run, reason: "#{reason} Use Retomar para continuar do último checkpoint.")
      else
        Finalizer.fail!(@run, error: reason)
      end
    end

    def launch(mode)
      # Ambiente mínimo: o CLI recebe só o necessário (inclusive OPENAI_API_KEY quando
      # for o provedor openai); nenhum outro segredo do processo Rails é herdado.
      env = Factory::ChildEnv.base
      env["OPENAI_API_KEY"] = OpenCode::Inference.api_key if @run.provider == "openai"

      FileUtils.mkdir_p(File.dirname(store_path))
      File.chmod(0o700, File.dirname(store_path))
      cmd = [ RbConfig.ruby, "-rbundler/setup", gem_bin, *cli_args(mode) ]
      @pid = @process_control.spawn(env, cmd, chdir: Rails.root.to_s, log_path: log_path)
      @run.update_columns(pid: @pid)
      @run.pid = @pid
      Rails.logger.info("[Run #{@run.id}] supervised-agents iniciado (pid #{@pid}, modo #{mode})")
    end

    # Garante que os artefatos locais da execução (SQLite + log) não fiquem legíveis por outros usuários.
    def secure_store_files!
      [ store_path, "#{store_path}-wal", "#{store_path}-shm", log_path ].each do |file|
        File.chmod(0o600, file) if File.exist?(file)
      end
    rescue SystemCallError
      nil
    end

    def cli_args(mode)
      args = [ mode == :resume ? "resume" : "run" ]
      args << @run.store_run_id if mode == :resume
      args += [ "--db", store_path, "--timeout", (timeout_seconds + 20).to_s, "--json" ]

      if mode == :run
        args.insert(1, @run.objective)
        if @run.provider == "mock"
          args += [ "--provider", "mock", "--scenario", scenario, "--latency-ms", latency_ms.to_s ]
        else
          args += [ "--provider", "openai", "--base-url", gateway_base_url,
                    "--model", @run.model.presence || Setting.get("supervised_model") ]
        end
        args += [ "--max-restarts", max_restarts.to_s, "--max-steps", max_steps.to_s,
                  "--base-backoff-ms", "200", "--max-backoff-ms", "1500",
                  "--idempotency-key", "factory-run-#{@run.id}", "--on-conflict", "skip" ]
        Array(@run.config["capabilities"]).each { |capability| args += [ "--capability", capability.to_s ] }
      end
      args
    end

    def sync_agents!(store_agents)
      store_agents.each do |store_agent|
        is_root = store_agent["role"] == "supervisor"
        roster = is_root ? @run.agent : Agent.find_or_create_worker!(project: @run.project, name: store_agent["name"])
        next unless roster

        # O runtime v0.2 tem status "cancelled" para agentes; o espelho da
        # fábrica usa "interrupted" (RunAgent não tem status cancelled).
        raw_status = store_agent["status"].to_s
        status = raw_status == "cancelled" ? "interrupted" : raw_status
        finished_at = %w[completed failed].include?(status) ? parse_time(store_agent["updated_at"]) : nil

        ra = RunAgent.find_or_initialize_by(run_id: @run.id, store_agent_id: store_agent["id"])
        ra.assign_attributes(
          agent_id: roster.id,
          parent_store_agent_id: store_agent["parent_id"],
          name: roster.name,
          role: is_root ? "supervisor" : "subagent",
          status: status,
          task: store_agent["task"],
          result: store_agent["result"],
          error: store_agent["error"],
          generation: store_agent["generation"].to_i.nonzero? || 1,
          restart_count: store_agent["restart_count"].to_i,
          step: store_agent["context_step"].to_i,
          started_at: parse_time(store_agent["created_at"]),
          finished_at: finished_at
        )
        ra.save! if ra.new_record? || ra.changed?
        @run_agents_by_store_id[store_agent["id"]] ||= ra

        display_status = Agent::RUNTIME_STATUS_MAP.fetch(status, "waiting")
        if roster.status != display_status
          roster.update_columns(status: display_status, last_active_at: @now.call)
        end
      end
    end

    def sync_events!(store_events)
      last_id = @last_event_id ||= initial_last_event_id
      store_events.each do |store_event|
        id = store_event["id"].to_i
        next if id <= last_id

        # Eventos de ciclo de vida já são registrados pela própria fábrica
        # (Finalizer); halt/cancel do runtime viram run_interrupted
        # ou run_cancelled da fábrica com o motivo preservado.
        if %w[run_created agent_created run_completed run_failed run_cancelled run_halted].include?(store_event["type"].to_s)
          @last_event_id = id
          next
        end

        ra = store_event["agent_id"] ? @run_agents_by_store_id[store_event["agent_id"]] : nil
        Event.create!(
          project_id: @run.project_id,
          task_id: @run.task_id,
          run_id: @run.id,
          run_agent_id: ra&.id,
          source: "supervised",
          store_event_id: "s:#{id}",
          event_type: store_event["type"].to_s,
          agent_name: ra&.name || (store_event["agent_id"] ? "agente" : nil),
          summary: Event::LABELS[store_event["type"].to_s],
          payload: parse_payload(store_event["payload"]),
          occurred_at: parse_time(store_event["created_at"]) || @now.call
        )
        @last_event_id = id
      rescue ActiveRecord::RecordNotUnique
        @last_event_id = id
      end
    end

    def initial_last_event_id
      Event.where(run_id: @run.id).where("store_event_id LIKE 's:%'").pluck(:store_event_id)
           .filter_map { |value| value[/\As:(\d+)\z/, 1]&.to_i }.max || 0
    end

    def read_store
      SupervisedStore.new(store_path).read
    end

    def cancel_reason(store_events)
      event = Array(store_events).reverse.find { |item| item["type"].to_s == "run_cancelled" }
      payload = parse_payload(event && event["payload"])
      payload["reason"].to_s.presence || "Execução cancelada no runtime supervisionado."
    end

    def store_path
      @run.store_path.presence || BASE_DIR.join("run-#{@run.id}.sqlite3").to_s
    end

    def log_path
      File.join(File.dirname(store_path), "run-#{@run.id}.log")
    end

    def log_tail
      return "" unless File.exist?(log_path)

      File.readlines(log_path).last(6).join.strip
    rescue StandardError
      ""
    end

    def gem_bin
      @gem_bin ||= Gem.bin_path("supervised_agents", "supervised-agents")
    end

    def gateway_base_url
      @run.base_url.presence || Setting.get("supervised_base_url")
    end

    # Valida credencial e URL base antes de qualquer spawn: a chave só pode ser
    # enviada a um endpoint permitido pela allowlist (evita SSRF/exfiltração).
    def configuration_problem
      return nil unless @run.provider == "openai"
      unless OpenCode::Inference.configured?
        return "OPENCODE_API_KEY_SELF_AGENT não está definida no ambiente. Use a simulação (mock) ou configure a chave."
      end
      unless OpenCode::Inference.allowed_base_url?(gateway_base_url)
        return "A URL base do gateway (#{gateway_base_url.to_s.inspect}) não é permitida pela política de segurança. " \
               "Use HTTPS em opencode.ai ou libere o host em #{OpenCode::Inference::EXTRA_HOSTS_ENV}."
      end

      nil
    end

    def timeout_seconds
      (@run.config["timeout"].presence || Setting.get("supervised_timeout")).to_i.clamp(30, 7200)
    end

    def max_restarts
      (@run.config["max_restarts"].presence || Setting.get("supervised_max_restarts")).to_i.clamp(0, 20)
    end

    def max_steps
      (@run.config["max_steps"].presence || Setting.get("supervised_max_steps")).to_i.clamp(1, 50)
    end

    def scenario
      @run.config["scenario"].presence || "demo"
    end

    def latency_ms
      (@run.config["latency_ms"].presence || 350).to_i.clamp(0, 60_000)
    end

    def parse_time(value)
      return nil if value.blank?
      return Time.zone.at(value.to_f / 1000.0) if value.is_a?(Numeric) || value.to_s.match?(/\A\d+\z/)

      Time.zone.parse(value.to_s)
    rescue ArgumentError
      nil
    end

    def parse_payload(value)
      parsed = value.is_a?(String) ? JSON.parse(value) : value
      parsed.is_a?(Hash) ? parsed : {}
    rescue JSON::ParserError
      {}
    end
  end
end
