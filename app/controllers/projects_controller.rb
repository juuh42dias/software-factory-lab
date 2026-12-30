class ProjectsController < ApplicationController
  before_action :set_project, only: %i[show edit update import_issues export_issues clone_repo pull_repo]

  def show
    @agents = @project.agents.ordered.to_a
    @tasks = @project.tasks.includes(:agent, :checks).recent.limit(12).to_a
    @runs = @project.runs.includes(:agent, :task).recent.limit(8).to_a
    @github_tasks_count = @project.tasks.from_github.count
    @workspace = Workspace::Inspector.call(@project)
  end

  def new
    @project = Project.new(icon: "folder", color: Project::COLORS.first)
  end

  def create
    @project = Project.new(project_params)
    if @project.save
      redirect_to project_path(@project), notice: "Projeto criado. Escolha uma pasta local ou clone o repositório para começar."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @project.update(project_params)
      redirect_to project_path(@project), notice: "Projeto atualizado."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def import_issues
    result = Github::IssueImport.call(@project)
    redirect_to project_path(@project), notice: result.summary
  rescue Github::IssueImport::Error => e
    redirect_to project_path(@project), alert: "Não foi possível importar as issues: #{e.message}"
  end

  # Download JSON com todas as issues do repositório (abertas e fechadas) via gh CLI.
  def export_issues
    result = Github::IssueExport.call(@project)
    send_data result.to_json, filename: result.filename, type: "application/json; charset=utf-8", disposition: "attachment"
  rescue Github::IssueExport::Error => e
    redirect_to project_path(@project), alert: "Não foi possível exportar as issues: #{e.message}"
  end

  # Clona o repositório do projeto para o workspace usando gh CLI (GitHub) ou git CLI.
  def clone_repo
    result = Workspace::GitSync.clone(@project)
    redirect_to project_path(@project), notice: result.summary
  rescue Workspace::GitSync::Error => e
    redirect_to project_path(@project), alert: "Não foi possível clonar o repositório: #{e.message}"
  end

  # Atualiza o workspace existente com git pull --ff-only.
  def pull_repo
    result = Workspace::GitSync.pull(@project)
    redirect_to project_path(@project), notice: result.summary
  rescue Workspace::GitSync::Error => e
    redirect_to project_path(@project), alert: "Não foi possível atualizar o workspace: #{e.message}"
  end

  private

  def set_project
    @project = Project.find_by!(slug: params[:slug])
  end

  def project_params
    params.require(:project).permit(:name, :description, :icon, :color, :workspace_path, :repo_url, :position,
                                    :design_principles, :project_goals, :empirical_research, :deploy_command)
  end
end
