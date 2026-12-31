class RunsController < ApplicationController
  before_action :set_run, only: %i[show panel interrupt resume retry]

  def show
    @task = @run.task
    @project = @run.project
    @run_agents = @run.run_agents.includes(:agent).order(:id).to_a
    @events = @run.events.includes(:run_agent).chronological.to_a
  end

  def panel
    @run_agents = @run.run_agents.includes(:agent).order(:id).to_a
    @events = @run.events.includes(:run_agent).chronological.to_a
    render partial: "runs/panel_body", layout: false,
           locals: { run: @run, run_agents: @run_agents, events: @events, full: true, show_link: false, limit: nil }
  end

  def create
    agent = Agent.find(params[:agent_id])
    task = params[:task_id].present? ? Task.find(params[:task_id]) : nil
    objective = params[:objective].to_s.strip.presence
    extra = params[:extra].to_s.strip.presence

    # No formulário do agente, o texto vira instrução extra quando há tarefa selecionada.
    if task.present? && objective.present? && extra.blank?
      extra = objective
      objective = nil
    end

    result = Runs::Dispatcher.dispatch!(
      agent: agent, task: task, objective: objective, extra: extra,
      mode: params[:mode].presence, model: params[:model].presence
    )
    redirect_to run_path(result.run), notice: "Execução ##{result.run.id} enfileirada para “#{result.task.title}”."
  rescue Runs::Dispatcher::Error, ActiveRecord::RecordNotFound => e
    target = task ? task_path(task) : (agent ? agent_path(agent) : factory_path)
    redirect_to target, alert: e.message
  end

  def interrupt
    if @run.terminal?
      redirect_to run_path(@run), notice: "Essa execução já foi encerrada (status: #{@run.status_label})."
      return
    end

    Runs::Interrupter.new(@run).call
    redirect_to run_path(@run), notice: notice_for_interrupt
  rescue StandardError => e
    redirect_to run_path(@run), alert: "Não foi possível interromper: #{e.message}"
  end

  def resume
    unless @run.resumable?
      redirect_to run_path(@run), alert: "Esta execução não pode ser retomada (status: #{@run.status_label})."
      return
    end

    @run.with_lock do
      @run.reload
      unless @run.resumable?
        redirect_to run_path(@run), alert: "Esta execução não pode ser retomada."
        return
      end
      @run.update!(status: "running", error: nil, finished_at: nil, exit_status: nil)
      Runs::Finalizer.log_event(@run, "run_resumed", summary: "Execução retomada do último checkpoint")
    end
    RunJob.perform_later(@run.id, "resume")
    redirect_to run_path(@run), notice: "Retomando a execução a partir do último checkpoint do SQLite…"
  end

  def retry
    if @run.review? || @run.qa?
      redirect_to run_path(@run), alert: "Execuções de revisão/Q.A. não são reexecutadas por aqui: decida na tarefa."
      return
    end
    unless @run.task.accepts_new_work?
      redirect_to run_path(@run), alert: "A tarefa está em “#{@run.task.status_label}” e não aceita uma nova execução agora. Devolva-a para A fazer primeiro."
      return
    end

    mode = @run.mock? ? "mock" : "real"
    result = Runs::Dispatcher.dispatch!(
      agent: @run.agent, task: @run.task, mode: mode,
      model: (@run.mock? ? nil : @run.model)
    )
    redirect_to run_path(result.run), notice: "Nova execução ##{result.run.id} enfileirada."
  rescue Runs::Dispatcher::Error => e
    redirect_to run_path(@run), alert: e.message
  end

  private

  def set_run
    @run = Run.includes(:task, :project, :agent).find(params[:id])
  end

  def notice_for_interrupt
    return "Execução interrompida. O progresso já commitado foi preservado — você pode retomar." if @run.reload.status == "interrupted"
    return "Execução cancelada." if @run.status == "cancelled"
    return "Execução encerrada." if @run.terminal?

    "Interrupção solicitada. A execução será finalizada em instantes."
  end
end
