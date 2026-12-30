class TasksController < ApplicationController
  before_action :set_task, only: %i[show panel edit update destroy review sync_pr run_checks move publish_issue]

  def index
    @status_filter = params[:status].presence
    @counts = Task::STATUSES.index_with { |status| Task.where(status: status).count }
    @counts["all"] = Task.count
    scope = Task.includes(:project, :agent, :checks).recent
    scope = scope.where(status: @status_filter) if @status_filter.present? && Task::STATUSES.include?(@status_filter)
    @tasks = scope.to_a
  end

  def show
    load_panel_data
    @agents = runnable_agents(@project)
    @changes = Workspace::Diff.call(@project)
  end

  def panel
    load_panel_data
    render partial: "tasks/live", layout: false,
           locals: { task: @task, runs: @runs, latest_run: @latest_run, run_agents: @run_agents, events: @events, checks: @checks }
  end

  def new
    @task = Task.new(project_id: params[:project_id], priority: "normal")
    load_form_options
  end

  def create
    @task = Task.new(task_params)
    @task.status = "open"
    if @task.save
      @task.events.create!(source: "factory", event_type: "task_created", summary: "Tarefa criada: #{@task.title}", occurred_at: Time.current)
      if params[:origem] == "quadro"
        redirect_to board_path(project: params[:filtro].presence), notice: "Tarefa adicionada em Planejado."
      else
        redirect_to task_path(@task), notice: "Tarefa criada. Dispare uma execução para colocá-la na fábrica."
      end
    else
      load_form_options
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    load_form_options
  end

  def update
    if @task.update(task_params)
      @task.events.create!(source: "factory", event_type: "task_updated", summary: "Tarefa atualizada", occurred_at: Time.current)
      redirect_to task_path(@task), notice: "Tarefa atualizada."
    else
      load_form_options
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    project = @task.project
    @task.destroy!
    redirect_to project_path(project), notice: "Tarefa removida."
  end

  def review
    Factory::TaskReview.call(
      task: @task, decision: params[:decision], reviewer: params[:reviewer].presence || default_reviewer, notes: params[:notes]
    )
    redirect_to task_path(@task), notice: "Decisão registrada: #{@task.status_label}."
  rescue Factory::TaskReview::Error => e
    redirect_to task_path(@task), alert: e.message
  end

  def sync_pr
    Github::PullRequestSync.call(@task)
    redirect_to task_path(@task), notice: "Pull request sincronizado."
  rescue Github::PullRequestSync::Error => e
    redirect_to task_path(@task), alert: "Não foi possível sincronizar o PR: #{e.message}"
  end

  def import_issues
    projects = Project.ordered.select { |project| project.github_repo.present? }
    if projects.empty?
      redirect_to import_target, alert: "Nenhum projeto tem repositório GitHub configurado. Edite um projeto e informe https://github.com/dono/repo."
      return
    end

    parts = []
    errors = []
    projects.each do |project|
      result = Github::IssueImport.call(project)
      parts << "GitHub · #{project.name}: #{result.created} nova(s), #{result.updated} atualizada(s), #{result.unchanged} sem mudança(s), #{result.closed} fechada(s)"
    rescue Github::IssueImport::Error => e
      errors << "#{project.name}: #{e.message}"
    end

    if errors.any?
      redirect_to import_target, alert: errors.to_sentence
    else
      redirect_to import_target, notice: parts.join(" · ")
    end
  end

  # Movimentação manual pelo Quadro (decisões humanas de revisão ou volta para a fila).
  def move
    Factory::TaskMove.call(task: @task, to: params[:to], reviewer: params[:reviewer], notes: params[:notes])
    redirect_to board_path(project: params[:filtro].presence),
                notice: "#{@task.title.truncate(48)} está agora em #{@task.reload.status_label}."
  rescue Factory::TaskMove::Error, Factory::TaskReview::Error => e
    redirect_to board_path(project: params[:filtro].presence), alert: e.message
  end

  # Publica a tarefa local como issue no GitHub do projeto (gh issue create).
  def publish_issue
    url = Github::IssuePublish.call(@task)
    redirect_to task_path(@task), notice: "Issue criada no GitHub: #{url.sub('https://github.com/', '')}."
  rescue Github::IssuePublish::Error => e
    redirect_to task_path(@task), alert: "Não foi possível publicar a issue: #{e.message}"
  end

  def run_checks
    checks = @task.checks.to_a
    if checks.empty?
      redirect_to task_path(@task, anchor: "checks"), alert: "Adicione ao menos um check antes de rodar a verificação."
      return
    end

    checks.each do |check|
      check.update!(status: "queued", output: nil, exit_code: nil, ran_at: nil, duration_ms: nil)
      CheckExecutionJob.perform_later(check.id)
    end
    redirect_to task_path(@task, anchor: "checks"), notice: "#{checks.size} check(s) enfileirado(s) no workspace do projeto."
  end

  private

  def set_task
    @task = Task.includes(:project, :agent).find(params[:id])
  end

  def import_target
    params[:origem] == "quadro" ? board_path(project: params[:filtro].presence) : tasks_path
  end

  def load_panel_data
    @project = @task.project
    @runs = @task.runs.includes(:agent).recent.to_a
    @latest_run = @runs.first
    @run_agents = @latest_run ? @latest_run.run_agents.includes(:agent).order(:id).to_a : []
    @events = @task.events.includes(:run_agent, :run).chronological.to_a
    @checks = @task.checks.to_a
  end

  def runnable_agents(project)
    project.agents.ordered.select { |agent| agent.leader? || agent.role == "opencode" }
  end

  def load_form_options
    @projects = Project.ordered
    @agents = Agent.ordered.to_a
  end

  def task_params
    params.require(:task).permit(:project_id, :agent_id, :title, :description, :acceptance_criteria, :priority, :branch, :base_revision, :pr_url)
  end
end
