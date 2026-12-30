class DashboardController < ApplicationController
  FLOW_STAGES = %w[open running in_review approved].freeze

  def show
    @metrics = Factory::Metrics.new
    @flow = FLOW_STAGES.map do |status|
      tasks = Task.where(status: status).includes(:project, :agent).order(updated_at: :desc).limit(4).to_a
      { status: status, tasks: tasks, total: @metrics.tasks_by_status[status].to_i }
    end
    @review_tasks = Task.where(status: "in_review").includes(:project, :agent).order(updated_at: :desc).limit(4).to_a
    @active_runs = Run.where(status: %w[queued running]).includes(:agent, :task).order(created_at: :desc).limit(3).to_a
    @returned = @metrics.tasks_by_status["changes_requested"].to_i
    @rejected = @metrics.tasks_by_status["rejected"].to_i
  end
end
