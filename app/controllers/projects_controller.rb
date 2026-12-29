class ProjectsController < ApplicationController
  before_action :set_project, only: %i[show edit update import_issues]

  def show
    @agents = @project.agents.ordered.to_a
    @tasks = @project.tasks.includes(:agent, :checks).recent.limit(12).to_a
    @runs = @project.runs.includes(:agent, :task).recent.limit(8).to_a
    @github_tasks_count = @project.tasks.from_github.count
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

  private

  def set_project
    @project = Project.find_by!(slug: params[:slug])
  end

  def project_params
    params.require(:project).permit(:name, :description, :icon, :color, :workspace_path, :repo_url, :position)
  end
end
