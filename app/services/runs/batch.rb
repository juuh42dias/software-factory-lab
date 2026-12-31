module Runs
  # "Executar todos": distribui as tarefas em A fazer de um projeto (ou de
  # todos os projetos) entre os agentes da equipe, em rodízio, e cria um lote.
  # O BatchPump inicia as primeiras até o teto de execuções ativas e libera as
  # próximas conforme as atuais terminam — o lote anda sozinho até o fim.
  class Batch
    LOCK_KEY = 4_817_232

    Result = Struct.new(:batch, :skipped_without_crew, keyword_init: true) do
      def total = batch ? batch.items.count : 0
    end

    def self.run!(tasks:, project: nil)
      new(tasks: tasks, project: project).run!
    end

    def initialize(tasks:, project: nil)
      @tasks = Array(tasks)
      @project = project
    end

    def run!
      pairs = []
      skipped_without_crew = 0
      batch = nil

      # Dois cliques simultâneos em "Executar todos" não podem criar lotes
      # duplicados para as mesmas tarefas: elegibilidade + criação sob lock.
      RunBatch.transaction do
        lock_batch!
        eligible_tasks.group_by(&:project_id).each do |project_id, tasks|
          executors = dispatchable_agents(Project.find(project_id))
          if executors.empty?
            skipped_without_crew += tasks.size
            next
          end

          tasks.each_with_index do |task, index|
            pairs << [ task, executors[index % executors.size] ]
          end
        end

        batch = create_batch!(pairs)
      end

      Runs::BatchPump.pump! if batch
      Result.new(batch: batch, skipped_without_crew: skipped_without_crew)
    end

    private

    def lock_batch!
      connection = ActiveRecord::Base.connection
      return unless connection.adapter_name.match?(/postg/i)

      connection.execute("SELECT pg_advisory_xact_lock(#{LOCK_KEY})")
    end

    # Só tarefas em A fazer, sem execução ativa e que ainda não estão na fila
    # de outro lote (evita desdobrar o mesmo backlog em dois cliques seguidos).
    def eligible_tasks
      queued_in_batch = RunBatchItem.waiting.where(task_id: @tasks.map(&:id)).pluck(:task_id).to_set
      @tasks.select do |task|
        Factory::Stations::PLANNED_STATUSES.include?(task.status) &&
          !task.active_runs.exists? &&
          !queued_in_batch.include?(task.id)
      end
    end

    # Mesmo critério do formulário Executar: líderes e agentes OpenCode.
    # Subagentes do roster (Servente de Pedreiro) não abrem Runs próprias e o
    # Fiscal de Obras (Q.A.) não constrói — ele atua na estação Testando.
    def dispatchable_agents(project)
      project.agents.ordered.reject { |agent| agent.opencode_agent.to_s == Runs::Qa::QA_AGENT_ID }.select do |agent|
        agent.leader? || agent.role == "opencode"
      end
    end

    def create_batch!(pairs)
      return nil if pairs.empty?

      RunBatch.transaction do
        batch = RunBatch.create!(project: @project, total_count: pairs.size)
        pairs.each_with_index do |(task, agent), index|
          batch.items.create!(task: task, agent: agent, position: index, status: "waiting")
        end
        batch
      end
    end
  end
end
