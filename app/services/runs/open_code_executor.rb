require "fileutils"

module Runs
  # Executa uma Run do tipo "opencode": cria uma sessão em um servidor OpenCode
  # dedicado da fábrica (autenticado com OPENCODE_API_KEY_SELF_AGENT), envia o
  # objetivo como prompt e espelha mensagens/ferramentas como eventos da Run.
  class OpenCodeExecutor
    POLL_INTERVAL = (ENV["OPENCODE_POLL_INTERVAL"] || 1.0).to_f

    def initialize(run, client: nil, poll_interval: POLL_INTERVAL, sleeper: ->(seconds) { sleep(seconds) }, clock: -> { Time.current })
      @run = run
      @client = client
      @poll_interval = poll_interval
      @sleeper = sleeper
      @now = clock
      @run_agent = nil
    end

    def start!
      @run.reload
      return @run if @run.terminal?
      return @run unless Finalizer.start!(@run)

      client = @client || OpenCode::ServerManager.client
      model = parse_model(effective_model)
      agent_id = effective_agent_id
      directory = @run.workspace_path.presence || @run.project.workspace_dir
      FileUtils.mkdir_p(directory)

      session = client.create_session(
        title: "Fábrica · #{@run.task.title}".truncate(90),
        agent: agent_id,
        model: model,
        directory: directory,
        permissions: session_permissions,
        metadata: { "factory_run_id" => @run.id }
      )
      @run.update_columns(
        opencode_session_id: session["id"],
        model: "#{model[:providerID]}/#{model[:id]}",
        workspace_path: directory
      )
      @run.opencode_session_id = session["id"]
      @run.model = "#{model[:providerID]}/#{model[:id]}"

      @run_agent = ensure_run_agent!(status: "running")
      upsert_event(
        "session:#{session['id']}", "session_started",
        summary: "Sessão OpenCode criada",
        payload: { "session_id" => session["id"], "agent" => agent_id, "model" => "#{model[:providerID]}/#{model[:id]}", "directory" => directory },
        occurred_at: @now.call
      )
      client.prompt(session["id"], text: @run.objective)

      sync!(client)
      monitor!(client)
      @run.reload
    rescue OpenCode::Client::Error, OpenCode::ServerManager::Error => e
      Finalizer.fail!(@run, error: e.message)
      @run.reload
    rescue StandardError => e
      Rails.logger.error("[Run #{@run.id}] OpenCode falhou: #{e.class}: #{e.message}\n#{Array(e.backtrace).first(6).join("\n")}")
      Finalizer.fail!(@run, error: "Erro inesperado na sessão OpenCode: #{e.class}: #{e.message}")
      @run.reload
    end

    # Retoma o acompanhamento de uma sessão já existente (recuperação após restart).
    def watch!
      @run.reload
      return @run if @run.terminal? && @run.status != "interrupted"

      if @run.opencode_session_id.blank?
        Finalizer.fail!(@run, error: "A sessão OpenCode não foi criada antes da interrupção do processo.") unless @run.terminal?
        return @run.reload
      end

      client = @client || OpenCode::ServerManager.client
      @run_agent = ensure_run_agent!(status: "running")
      monitor!(client)
      @run.reload
    rescue OpenCode::Client::Error, OpenCode::ServerManager::Error => e
      Finalizer.fail!(@run, error: e.message)
      @run.reload
    end

    # Espelha as mensagens da sessão e finaliza quando encontra a mensagem "idle".
    # Devolve true se a Run ficou terminal.
    def sync!(client)
      raw = client.messages(@run.opencode_session_id)
      messages = Array(raw).reverse
      @run.touch

      assistant_texts = []
      assistant_count = 0
      idle_message = nil

      messages.each do |message|
        case message["type"]
        when "user"
          upsert_event(
            "msg:#{message['id']}", "prompt_sent",
            text: message["text"].to_s,
            summary: "Prompt enviado",
            occurred_at: time_from_ms(message.dig("time", "created"))
          )
        when "assistant"
          assistant_count += 1
          record_assistant_message(message, assistant_texts)
        when "idle"
          idle_message = message
        end
      end

      if @run_agent && assistant_count.positive?
        update_run_agent(step: assistant_count, result: assistant_texts.last.presence, status: "running")
      end

      return false unless idle_message

      finalize_from_idle!(client, idle_message, assistant_texts.last, assistant_count)
      true
    end

    private

    def monitor!(client)
      deadline = (@run.started_at || @now.call) + timeout_seconds
      loop do
        return if sync!(client)

        if @now.call >= deadline
          begin
            client.interrupt(@run.opencode_session_id)
          rescue OpenCode::Client::Error
            nil
          end
          Finalizer.interrupt!(@run, reason: "Tempo limite da sessão OpenCode atingido (#{timeout_seconds}s).")
          return
        end

        reject_pending_permissions!(client)
        @sleeper.call(@poll_interval)
      end
    end

    def record_assistant_message(message, assistant_texts)
      base_time = time_from_ms(message.dig("time", "created"))
      texts = []
      tool_index = 0

      Array(message["content"]).each do |part|
        case part["type"]
        when "text"
          texts << part["text"].to_s
        when "tool"
          tool_index += 1
          state = part["state"] || {}
          upsert_event(
            "msg:#{message['id']}:tool:#{part['id']}", "tool_called",
            summary: "Ferramenta: #{part['name']}",
            payload: {
              "name" => part["name"], "status" => state["status"],
              "input" => summarize_tool_input(state["input"]),
              "output" => extract_tool_output(state).truncate(4000),
              "tool_call_id" => part["id"]
            },
            text: summarize_tool_input(state["input"]),
            occurred_at: base_time + (tool_index * 0.001)
          )
        end
      end

      text = texts.join("\n\n").strip
      return if text.empty?

      assistant_texts << text
      upsert_event(
        "msg:#{message['id']}:text", "assistant_message",
        text: text,
        summary: "Resposta do agente",
        payload: { "message_id" => message["id"], "model" => message["model"], "finish" => message["finish"] },
        occurred_at: base_time + 0.002
      )
    end

    def finalize_from_idle!(client, idle, last_text, step)
      outcome = idle["outcome"].to_s.presence || "failed"
      error = idle["error"]
      error_message = error.is_a?(Hash) ? (error["message"] || error["name"] || error.to_json) : error.to_s.presence

      session = begin
        client.session(@run.opencode_session_id)
      rescue OpenCode::Client::Error
        {}
      end
      usage = { "tokens" => session["tokens"], "cost" => session["cost"] }.compact

      upsert_event(
        "idle:#{idle['id']}", "session_idle",
        summary: "Sessão ociosa (#{outcome})",
        payload: { "outcome" => outcome, "error" => error_message }.compact,
        occurred_at: time_from_ms(idle.dig("time", "created"))
      )

      agent_status = case outcome
      when "succeeded" then "completed"
      when "interrupted" then "interrupted"
      else "failed"
      end
      update_run_agent(step: step, result: last_text.presence, status: agent_status, error: error_message, finished_at: @now.call)

      case outcome
      when "succeeded"
        Finalizer.complete!(@run, result: last_text.to_s, usage: usage)
      when "interrupted"
        Finalizer.interrupt!(@run, reason: "Sessão OpenCode interrompida.")
      else
        Finalizer.fail!(@run, error: error_message.presence || "A sessão OpenCode terminou com falha (resultado: #{outcome}).")
      end
    end

    # A sessão nasce com permissões restritas (OpenCode::Permissions). Se ainda assim
    # uma ação cair em "ask", não há aprovador humano online durante a execução:
    # negamos por padrão e registramos o evento, em vez de aprovar automaticamente.
    def reject_pending_permissions!(client)
      requests = client.permissions(@run.opencode_session_id)
      return if requests.blank?

      requests.each do |request|
        next unless request.is_a?(Hash) && request["id"].present?

        client.reply_permission(
          @run.opencode_session_id, request["id"],
          decision: "reject",
          message: "Aprovação automática desabilitada na Fábrica Lab: a ação não está nas permissões da sessão."
        )
        upsert_event(
          "perm:#{request['id']}", "permission_rejected",
          summary: "Permissão negada (sem aprovador humano): #{request['action']} #{Array(request['resources']).join(', ')}".truncate(140),
          payload: { "id" => request["id"], "action" => request["action"], "resources" => request["resources"] },
          occurred_at: @now.call
        )
      end
    rescue OpenCode::Client::Error => e
      Rails.logger.warn("[Run #{@run.id}] falha ao tratar permissões: #{e.message}")
    end

    def session_permissions
      OpenCode::Permissions.for(
        allow_shell: ActiveModel::Type::Boolean.new.cast(Setting.get("opencode_allow_shell")),
        allow_subagents: @run.agent.opencode_agent == "pedreiro"
      )
    end

    def ensure_run_agent!(status: "running")
      ra = RunAgent.find_or_initialize_by(run_id: @run.id, role: "opencode")
      ra.assign_attributes(agent_id: @run.agent_id, name: @run.agent.name)
      ra.status = status if ra.new_record? || ra.status == "pending"
      ra.started_at ||= @run.started_at || @now.call
      ra.save! if ra.new_record? || ra.changed?
      ra
    end

    def update_run_agent(attrs)
      @run_agent ||= ensure_run_agent!
      @run_agent.assign_attributes(attrs)
      @run_agent.save! if @run_agent.changed?
    end

    def upsert_event(store_event_id, event_type, text: nil, summary: nil, payload: {}, occurred_at: nil)
      event = Event.find_or_initialize_by(run_id: @run.id, store_event_id: store_event_id)
      event.assign_attributes(
        project_id: @run.project_id, task_id: @run.task_id, run_agent_id: @run_agent&.id,
        source: "opencode", event_type: event_type, agent_name: @run.agent.name,
        text: text, summary: summary || Event::LABELS[event_type], payload: payload,
        occurred_at: occurred_at || @now.call
      )
      event.save! if event.new_record? || event.changed?
      event
    rescue ActiveRecord::RecordNotUnique
      Event.find_by(run_id: @run.id, store_event_id: store_event_id)
    end

    def effective_model
      @run.model.presence || @run.agent.model.presence || Setting.get("opencode_model")
    end

    def effective_agent_id
      @run.config["opencode_agent"].presence || @run.agent.opencode_agent.presence || Setting.get("opencode_agent")
    end

    def parse_model(value)
      provider, model_id = value.to_s.strip.split("/", 2)
      if model_id.present?
        { providerID: provider, id: model_id }
      else
        { providerID: "opencode", id: provider }
      end
    end

    def timeout_seconds
      (@run.config["timeout"].presence || Setting.get("opencode_timeout")).to_i.clamp(30, 7200)
    end

    def time_from_ms(value)
      value.present? ? Time.zone.at(value.to_i / 1000.0) : @now.call
    end

    def summarize_tool_input(input)
      return "" if input.blank?

      if input.is_a?(Hash)
        value = input["command"] || input["filePath"] || input["file_path"] || input["path"] || input["pattern"] ||
                input["query"] || input["url"] || input["description"]
        value.present? ? value.to_s.truncate(400) : input.to_json.truncate(400)
      else
        input.to_s.truncate(400)
      end
    end

    def extract_tool_output(state)
      Array(state["content"]).filter_map do |item|
        next unless item.is_a?(Hash)

        item["text"].presence || item["content"].presence
      end.join("\n").presence || state["error"].to_s.presence || ""
    end
  end
end
