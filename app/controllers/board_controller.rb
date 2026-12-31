class BoardController < ApplicationController
  # Trabalho: o fluxo kanban da fábrica em seis estações — A fazer → Fazendo →
  # Testando (Q.A.) → Revisão → Deploy → Concluído.
  def index
    @projects = Project.ordered.to_a
    @selected_project = @projects.find { |project| project.slug == params[:project].presence }
    @project_filter = @selected_project&.slug

    scope = Task.includes(:project, :agent, :checks, :runs).recent
    scope = scope.where(project_id: @selected_project.id) if @selected_project
    tasks = scope.to_a

    @stations = Factory::Stations.for(tasks, limit: 6)
    @counts = @stations.index_by { |station| station[:key] }.transform_values { |station| station[:total] }
    @total = tasks.size
    @proofs = tasks.index_with { |task| Factory::Proof.for(task) }
    @latest_runs = tasks.index_with { |task| task.runs.select(&:work?).max_by { |run| [ run.created_at.to_f, run.id ] } }
    @latest_qa_runs = tasks.index_with { |task| task.runs.select(&:qa?).max_by { |run| [ run.created_at.to_f, run.id ] } }
    @active_task_ids = tasks.select { |task| task.runs.any? { |run| run.active? } }.map(&:id).to_set
    @github_projects = @projects.select { |project| project.github_repo.present? }
    @task = Task.new(project_id: @selected_project&.id, priority: "normal")

    @queued_batch_task_ids = RunBatchItem.waiting.pluck(:task_id).to_set
    @executors_by_project = @projects.to_h { |project| [ project.id, batch_executors(project) ] }
    @executable_count = tasks.count { |task| batch_eligible?(task) }
    @batch_without_crew = tasks.count { |task| batch_planned?(task) && @executors_by_project[task.project_id].empty? }
    @batch_confirm = batch_confirm_message
    @active_batch = active_batch_for(@selected_project)
    @batch_progress = batch_progress(@active_batch) if @active_batch
  end

  # "Executar todos": distribui as tarefas em A fazer do escopo atual (projeto
  # filtrado ou todos os projetos) em rodízio entre os agentes da equipe e cria um
  # lote. O BatchPump inicia até o teto de execuções ativas e libera as próximas
  # conforme as atuais terminam — o lote anda sozinho até o fim.
  def execute_all
    project = params[:project].present? ? Project.find_by!(slug: params[:project]) : nil
    tasks = Task.where(status: Factory::Stations::PLANNED_STATUSES)
                .where.not(id: Run.where(status: %w[queued running]).select(:task_id))
                .where.not(id: RunBatchItem.waiting.select(:task_id))
                .order(:id)
    tasks = tasks.where(project_id: project.id) if project

    result = Runs::Batch.run!(tasks: tasks.to_a, project: project)
    type, message = batch_flash(result, project)
    redirect_to board_path(project: project&.slug), **{ type => message }, status: :see_other
  rescue ActiveRecord::RecordNotFound
    redirect_to board_path, alert: "Projeto não encontrado.", status: :see_other
  end

  private

  def batch_planned?(task)
    Factory::Stations::PLANNED_STATUSES.include?(task.status)
  end

  # O Fiscal de Obras (Q.A.) não constrói: ele testa e revisa na estação Testando.
  def batch_executors(project)
    project.agents.ordered.select do |agent|
      (agent.leader? || agent.role == "opencode") && agent.opencode_agent.to_s != Runs::Qa::QA_AGENT_ID
    end
  end

  def batch_eligible?(task)
    batch_planned?(task) &&
      task.runs.none?(&:active?) &&
      !@queued_batch_task_ids.include?(task.id) &&
      @executors_by_project[task.project_id].present?
  end

  def batch_confirm_message
    count = @executable_count
    return "" if count.zero?

    scope_label = @selected_project ? @selected_project.name : "todos os projetos"
    max_active = Setting.get("max_active_runs").to_i
    pace = if max_active.positive?
      "O teto de #{max_active} execuções simultâneas libera as próximas conforme as atuais terminam."
    else
      "As execuções começam imediatamente."
    end
    skipped = if @batch_without_crew.positive?
      " #{@batch_without_crew} #{@batch_without_crew == 1 ? 'tarefa' : 'tarefas'} de projetos sem equipe ficam de fora."
    else
      ""
    end
    "Executar todos os agentes? Serão despachadas #{count} #{count == 1 ? 'tarefa em A fazer' : 'tarefas em A fazer'} de #{scope_label}, distribuídas em rodízio entre os agentes da equipe. São execuções reais com IA e consomem tokens. #{pace}#{skipped}"
  end

  def active_batch_for(project)
    batches = RunBatch.where(id: RunBatchItem.waiting.select(:run_batch_id)).order(id: :desc)
    if project
      batches = batches.where(id: RunBatchItem.joins(:task).where(tasks: { project_id: project.id }).select(:run_batch_id))
    end
    batches.first
  end

  def batch_progress(batch)
    items = batch.items
    total = items.count
    waiting = items.where(status: "waiting").count
    skipped = items.where(status: "skipped").count
    dispatched_runs = Run.where(id: items.where(status: "dispatched").select(:run_id))
    active = dispatched_runs.where(status: %w[queued running]).count
    completed = dispatched_runs.where(status: "completed").count
    failed = dispatched_runs.where(status: %w[failed interrupted cancelled]).count
    { total: total, waiting: waiting, skipped: skipped, active: active, done: completed, failed: failed }
  end

  def batch_flash(result, project)
    batch = result.batch
    scope_label = project ? project.name : "todos os projetos"

    if batch.nil?
      return [ :alert, "Nenhuma execução iniciada: os projetos das tarefas em A fazer estão sem equipe de agentes." ] if result.skipped_without_crew.positive?

      return [ :alert, "Nenhuma tarefa em A fazer para executar." ]
    end

    items = batch.items
    total = items.count
    dispatched = items.where(status: "dispatched").count
    waiting = items.where(status: "waiting").count
    skipped = items.where(status: "skipped").count
    agents = items.includes(:agent).map(&:agent).uniq(&:id)
    names = agents.map(&:name)
    names_text = names.size <= 1 ? names.first.to_s : "#{names[0..-2].join(', ')} e #{names.last}"
    noun = ->(count, one, many) { count == 1 ? one : many }

    message = +"Executar todos: #{total} #{noun.call(total, 'tarefa', 'tarefas')} de #{scope_label} " \
              "#{noun.call(total, 'distribuída', 'distribuídas')} entre #{agents.size} #{noun.call(agents.size, 'agente', 'agentes')} " \
              "(#{names_text})."
    if result.skipped_without_crew.positive?
      message << " #{result.skipped_without_crew} #{noun.call(result.skipped_without_crew, 'tarefa ficou', 'tarefas ficaram')} de fora por projeto sem equipe."
    end

    notes = items.where(status: "skipped").where.not(note: nil).pluck(:note).uniq
    if dispatched.zero?
      message << " Nenhuma execução iniciada: #{notes.first || 'motivo desconhecido'}."
      return [ :alert, message ]
    end

    if waiting.positive?
      message << " #{dispatched} #{noun.call(dispatched, 'iniciada', 'iniciadas')} agora e #{waiting} aguardando vaga"
      max_active = Setting.get("max_active_runs").to_i
      message << " (teto de #{max_active} execuções simultâneas; o lote libera as próximas conforme terminam)" if max_active.positive?
      message << "."
    else
      message << " Já iniciadas."
    end
    if skipped.positive?
      message << " #{skipped} #{noun.call(skipped, 'não pôde', 'não puderam')} ser #{noun.call(skipped, 'despachada', 'despachadas')}: #{notes.first || 'erro no despacho'}."
    end
    [ :notice, message ]
  end
end
