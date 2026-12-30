module Runs
  # Cria uma Run para uma tarefa (ou cria uma tarefa rápida a partir de um
  # objetivo livre) e enfileira o RunJob correspondente.
  class Dispatcher
    class Error < StandardError; end
    # Teto global de execuções ativas: o BatchPump usa este erro para parar o
    # lote sem marcar o item como pulado (ele continua aguardando vaga).
    class CapacityError < Error; end

    Result = Struct.new(:task, :run, keyword_init: true)

    def self.dispatch!(agent:, task: nil, objective: nil, mode: nil, model: nil, extra: nil, title: nil, enqueue: true)
      new(agent: agent, task: task, objective: objective, mode: mode, model: model, extra: extra, title: title, enqueue: enqueue).call
    end

    def initialize(agent:, task: nil, objective: nil, mode: nil, model: nil, extra: nil, title: nil, enqueue: true)
      @agent = agent
      @task = task
      @objective = objective
      @mode = mode
      @model = model
      @extra = extra
      @title = title
      @enqueue = enqueue
    end

    def call
      raise Error, "Agente inválido." unless @agent.is_a?(Agent) && @agent.project.present?

      # Subagentes do roster não abrem Runs próprias: a execução pertence ao líder do projeto.
      @runner = @agent.role == "worker" ? (@agent.project.leader || @agent) : @agent
      if @task.present? && @task.project_id != @agent.project_id
        raise Error, "O agente #{@agent.name} não pertence ao projeto da tarefa."
      end

      run = nil
      task = @task
      created_task = false

      ActiveRecord::Base.transaction do
        ensure_capacity!

        if task.nil?
          task = create_quick_task!
          created_task = true
        else
          task.lock!
          raise Error, "Já existe uma execução em andamento para esta tarefa. Aguarde ou interrompa a execução atual." if task.active_runs.exists?
        end

        run = Run.create!(build_run_attributes(task))
        task.update!(agent_id: @runner.id)
        if created_task
          task.events.create!(source: "factory", event_type: "task_created", summary: "Tarefa criada: #{task.title}", occurred_at: Time.current)
        end
        Event.record!(
          project_id: task.project_id, task_id: task.id, run_id: run.id, source: "factory",
          event_type: "run_queued", summary: "Execução ##{run.id} enfileirada (#{run.engine_label} · #{run.provider_label})",
          payload: { "engine" => run.engine, "provider" => run.provider, "model" => run.model }, occurred_at: Time.current
        )
      end

      RunJob.perform_later(run.id, "start") if @enqueue
      Result.new(task: task, run: run)
    end

    private

    # Teto global de execuções simultâneas para conter consumo de IA e comandos (LLM10).
    def ensure_capacity!
      max = Setting.get("max_active_runs").to_i
      return if max <= 0

      active = Run.where(status: %w[queued running]).count
      raise CapacityError, "Limite de #{max} execuções ativas simultâneas atingido. Aguarde uma terminar ou interrompa uma execução." if active >= max
    end

    def create_quick_task!
      text = @objective.to_s.strip
      raise Error, "Descreva o objetivo da execução." if text.empty?

      title = @title.presence || text.lines.first.to_s.strip
      Task.create!(
        project: @agent.project, agent: @runner,
        title: title.truncate(120), description: text, status: "open", priority: "normal"
      )
    end

    def build_run_attributes(task)
      engine = @runner.opencode? ? "opencode" : "supervised"
      objective = Factory::TaskPrompt.build(task, extra: @extra, engine: engine)
      engine == "opencode" ? opencode_attributes(task, objective) : supervised_attributes(task, objective)
    end

    def supervised_attributes(task, objective)
      provider = @mode.to_s == "mock" ? "mock" : "openai"
      base_url = provider == "openai" ? Setting.get("supervised_base_url") : nil
      if provider == "openai"
        raise Error, "OPENCODE_API_KEY_SELF_AGENT não está definida no ambiente. Use o modo Simulação ou configure a chave." unless OpenCode::Inference.configured?
        unless OpenCode::Inference.allowed_base_url?(base_url)
          raise Error, "A URL base do gateway não é permitida pela política de segurança. Use HTTPS em opencode.ai ou libere o host em #{OpenCode::Inference::EXTRA_HOSTS_ENV}."
        end
      end

      model = provider == "mock" ? "simulação" : (@model.presence || Setting.get("supervised_model"))
      {
        task: task, project: task.project, agent: @runner, engine: "supervised",
        status: "queued", objective: objective, provider: provider, model: model,
        base_url: base_url,
        workspace_path: task.project.workspace_dir,
        config: {
          "max_restarts" => Setting.get("supervised_max_restarts").to_i,
          "max_steps" => Setting.get("supervised_max_steps").to_i,
          "timeout" => Setting.get("supervised_timeout").to_i,
          "capabilities" => Array(Setting.get("supervised_capabilities")),
          "scenario" => "demo",
          "latency_ms" => 350
        }
      }
    end

    def opencode_attributes(task, objective)
      model = @model.presence || @runner.model.presence || Setting.get("opencode_model")
      {
        task: task, project: task.project, agent: @runner, engine: "opencode",
        status: "queued", objective: objective, provider: "opencode", model: model,
        workspace_path: task.project.workspace_dir,
        config: {
          "opencode_agent" => @runner.opencode_agent.presence || Setting.get("opencode_agent"),
          "timeout" => Setting.get("opencode_timeout").to_i
        }
      }
    end
  end
end
