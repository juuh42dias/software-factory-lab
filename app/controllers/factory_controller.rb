class FactoryController < ApplicationController
  def show
    load_tree
    @recent_tasks = Task.includes(:project).order(updated_at: :desc).limit(5).to_a
    @active_runs = Run.where(status: %w[queued running]).includes(:agent, :task).order(created_at: :desc).limit(3).to_a
  end

  def tree
    load_tree
    render partial: "factory/tree", layout: false
  end

  private

  STATUS_FILTERS = {
    "working" => %w[working waiting],
    "done" => %w[done],
    "failed" => %w[failed],
    "idle" => %w[idle interrupted]
  }.freeze

  def load_tree
    @project_filter = params[:project].presence
    @status_filter = params[:status].presence
    @projects = Project.ordered.to_a

    @groups = @projects.filter_map do |project|
      next if @project_filter.present? && project.slug != @project_filter

      agents = project.agents.select { |agent| matches_status?(agent) }
      next if agents.empty? && (@status_filter.present? || @project_filter.present?)

      { project: project, agents: agents }
    end
    @total_agents = @groups.sum { |group| group[:agents].size }
    @live = Agent.where(status: %w[working waiting]).exists? || Run.where(status: %w[queued running]).exists?
  end

  def matches_status?(agent)
    return true if @status_filter.blank?

    allowed = STATUS_FILTERS[@status_filter]
    allowed.nil? || allowed.include?(agent.status)
  end
end
