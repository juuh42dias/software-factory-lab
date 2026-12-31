class TasksController < ApplicationController
  before_action :set_task, only: %i[show panel edit update destroy review sync_pr run_checks move publish_issue deploy advance]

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
        redirect_to board_path(project: params[:filtro].presence), notice: "Tarefa adicionada em A fazer."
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
    decision = params[:decision].to_s
    Factory::TaskReview.call(
      task: @task, decision: decision, reviewer: params[:reviewer].presence || default_reviewer, notes: params[:notes]
    )
    message = "Decisão registrada: #{@task.status_label}."
    ok = true
    if decision == "approve"
      ok, pr_message = Github::PullRequestMerge.merge_after_approval(@task.reload)
      message = [ message, pr_message.presence ].compact.join(" ")
    else
      # Devolver/rejeitar durante Testando interrompe o Q.A. ativo para não
      # deixar uma Run editando o workspace nem bloquear a próxima execução.
      @task.runs.qa.where(status: %w[queued running]).find_each { |run| Runs::Interrupter.new(run).call }
    end
    redirect_to task_path(@task), (ok ? :notice : :alert) => message
  rescue Factory::TaskReview::Error => e
    redirect_to task_path(@task, anchor: "revisao"), alert: e.message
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
    message = "#{@task.title.truncate(48)} está agora em #{@task.reload.status_label}."
    ok = true
    if @task.status == "approved"
      ok, pr_message = Github::PullRequestMerge.merge_after_approval(@task)
      message = [ message, pr_message.presence ].compact.join(" ")
    end
    redirect_to board_path(project: params[:filtro].presence), (ok ? :notice : :alert) => message
  rescue Factory::TaskMove::Error, Factory::TaskReview::Error => e
    redirect_to board_path(project: params[:filtro].presence), alert: e.message
  end

  # Inicia o deploy de uma tarefa aprovada (coluna Deploy): roda o comando do
  # projeto se configurado, senão registra o deploy manual e move para Concluído.
  def deploy
    outcome = Deploys.start!(@task)
    message = if outcome == :started
      "Deploy iniciado para “#{@task.title.truncate(48)}”."
    else
      "“#{@task.title.truncate(48)}” marcada como implantada em produção."
    end
    redirect_to deploy_target, notice: message
  rescue Deploys::Error => e
    redirect_to deploy_target, alert: e.message
  end

  # Ação humana na fase de testes: envia para Revisão sem esperar pelo Q.A.
  def advance
    Runs::Qa.force_review!(@task, reviewer: default_reviewer)
    redirect_to task_path(@task, anchor: "revisao"), notice: "Tarefa enviada para revisão."
  rescue Runs::Qa::Error => e
    redirect_to task_path(@task, anchor: "revisao"), alert: e.message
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

    queued = 0
    checks.each do |check|
      next unless check.enqueue!

      CheckExecutionJob.perform_later(check.id)
      queued += 1
    end
    if queued.zero?
      redirect_to task_path(@task, anchor: "checks"), alert: "Todos os checks já estão em execução."
    else
      redirect_to task_path(@task, anchor: "checks"), notice: "#{queued} check(s) enfileirado(s) no workspace do projeto."
    end
  end

  private

  def set_task
    @task = Task.includes(:project, :agent).find(params[:id])
  end

  def import_target
    params[:origem] == "quadro" ? board_path(project: params[:filtro].presence) : tasks_path
  end

  def deploy_target
    params[:origem] == "quadro" ? board_path(project: params[:filtro].presence) : task_path(@task)
  end

  def load_panel_data
    @project = @task.project
    @runs = @task.runs.work.includes(:agent).recent.to_a
    @latest_run = @runs.first
    @run_agents = @latest_run ? @latest_run.run_agents.includes(:agent).order(:id).to_a : []
    @events = @task.events.includes(:run_agent, :run).chronological.to_a
    @checks = @task.checks.to_a
  end

  # Agentes que constroem: líder e OpenCode, sem o Fiscal de Obras (Q.A.).
  def runnable_agents(project)
    project.agents.ordered.select do |agent|
      (agent.leader? || agent.role == "opencode") && agent.opencode_agent.to_s != Runs::Qa::QA_AGENT_ID
    end
  end

  def load_form_options
    @projects = Project.ordered
    @agents = Agent.ordered.to_a
  end

  def task_params
    params.require(:task).permit(:project_id, :agent_id, :title, :description, :acceptance_criteria, :priority, :branch, :base_revision, :pr_url)
  end
end
