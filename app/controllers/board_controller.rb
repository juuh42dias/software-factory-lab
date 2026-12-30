class BoardController < ApplicationController
  # Colunas do quadro: cada estágio real da máquina de estados, com "Devolvidas"
  # agrupando mudanças solicitadas e rejeitadas (ambas voltam para a fila).
  COLUMNS = [
    { key: "open", label: "Aberta", statuses: %w[open], tone: "idle" },
    { key: "running", label: "Em execução", statuses: %w[running], tone: "working" },
    { key: "in_review", label: "Em revisão", statuses: %w[in_review], tone: "review" },
    { key: "approved", label: "Aprovada", statuses: %w[approved], tone: "done" },
    { key: "returned", label: "Devolvidas", statuses: %w[changes_requested rejected], tone: "warning" }
  ].freeze

  def index
    @projects = Project.ordered.to_a
    @selected_project = @projects.find { |project| project.slug == params[:project].presence }
    @project_filter = @selected_project&.slug

    scope = Task.includes(:project, :agent, :checks, :runs).recent
    scope = scope.where(project_id: @selected_project.id) if @selected_project
    tasks = scope.to_a

    @columns = COLUMNS.map do |column|
      column.merge(tasks: tasks.select { |task| column[:statuses].include?(task.status) })
    end
    @total = tasks.size
    @github_projects = @projects.select { |project| project.github_repo.present? }
    @task = Task.new(project_id: @selected_project&.id, priority: "normal")
  end
end
