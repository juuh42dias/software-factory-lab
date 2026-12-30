class DashboardController < ApplicationController
  def show
    @metrics = Factory::Metrics.new
    tasks = Task.includes(:project, :agent, :checks, :runs).order(updated_at: :desc).to_a

    @stations = Factory::Stations.for(tasks, limit: 3)
    @station_counts = @stations.index_by { |station| station[:key] }.transform_values { |station| station[:total] }

    in_review = tasks.select { |task| task.status == "in_review" }
    ready = in_review.select { |task| Factory::Proof.for(task).ready? }
    @review_tasks = ready.first(4)
    @review_total = ready.size
    @review_missing_proof = in_review.size - ready.size

    @active_runs = Run.where(status: %w[queued running]).includes(:agent, :task).order(created_at: :desc).limit(3).to_a
    @returned = @metrics.tasks_by_status["changes_requested"].to_i
    @rejected = @metrics.tasks_by_status["rejected"].to_i
  end
end
