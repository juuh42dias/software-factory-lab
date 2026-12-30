class BoardController < ApplicationController
  # Trabalho: a esteira da fábrica em cinco estações (inspirada no board de
  # Lauren Tan) — Planejado → Construindo → Provando → Precisa de você → Entregue.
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
    @latest_runs = tasks.index_with { |task| task.runs.max_by { |run| [ run.created_at.to_f, run.id ] } }
    @github_projects = @projects.select { |project| project.github_repo.present? }
    @task = Task.new(project_id: @selected_project&.id, priority: "normal")
  end
end
