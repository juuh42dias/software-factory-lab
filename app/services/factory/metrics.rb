module Factory
  # Métricas agregadas para o Painel. Tudo é calculado a partir do PostgreSQL.
  class Metrics
    REVIEW_EVENTS = {
      "review_approved" => "approved",
      "review_changes_requested" => "changes_requested",
      "review_rejected" => "rejected"
    }.freeze

    attr_reader :projects_count, :agents_count, :tasks_total, :tasks_by_status, :runs_total, :runs_active,
                :runs_completed, :runs_failed, :runs_interrupted, :runs_cancelled, :success_rate,
                :avg_duration_ms, :restarts_total, :agents_by_status, :review_counts, :approval_rate,
                :checks_counts, :tokens_total, :cost_total, :events_recent, :runs_by_day, :runs_by_engine

    def initialize
      @projects_count = Project.count
      @agents_count = Agent.count
      @tasks_total = Task.count
      @tasks_by_status = Task::STATUSES.index_with { |status| Task.where(status: status).count }

      runs = Run.all
      @runs_total = runs.count
      @runs_active = runs.where(status: %w[queued running]).count
      @runs_completed = runs.where(status: "completed").count
      @runs_failed = runs.where(status: "failed").count
      @runs_interrupted = runs.where(status: "interrupted").count
      @runs_cancelled = runs.where(status: "cancelled").count
      finished = @runs_completed + @runs_failed + @runs_interrupted
      @success_rate = finished.positive? ? (@runs_completed.to_f / finished * 100).round : nil
      @avg_duration_ms = runs.where(status: "completed").where.not(duration_ms: nil).average(:duration_ms)&.to_i

      @runs_by_engine = runs.group(:engine).count
      @restarts_total = RunAgent.sum(:restart_count).to_i
      @agents_by_status = Agent::STATUSES.index_with { |status| Agent.where(status: status).count }

      @review_counts = REVIEW_EVENTS.values.index_with { |key| 0 }
      Event.where(event_type: REVIEW_EVENTS.keys).group(:event_type).count.each do |type, count|
        @review_counts[REVIEW_EVENTS.fetch(type)] = count
      end
      decisions = @review_counts.values.sum
      @approval_rate = decisions.positive? ? (@review_counts["approved"].to_f / decisions * 100).round : nil

      @checks_counts = Check::STATUSES.index_with { |status| Check.where(status: status).count }
      compute_usage!(runs)
      @events_recent = Event.recent_first.limit(12).includes(:project, :task, :run).to_a
      compute_runs_by_day!(runs)
    end

    def active_agents
      @agents_by_status["working"].to_i + @agents_by_status["waiting"].to_i
    end

    def checks_passed
      @checks_counts["passed"].to_i
    end

    def checks_total
      @checks_counts.values.sum
    end

    def checks_ok_rate
      checks_total.positive? ? (checks_passed.to_f / checks_total * 100).round : nil
    end

    def reviews_total
      @review_counts.values.sum
    end

    def avg_duration_seconds
      @avg_duration_ms ? (@avg_duration_ms / 1000.0).round(1) : nil
    end

    private

    def compute_usage!(runs)
      @tokens_total = 0
      @cost_total = 0.0
      runs.where.not(usage: {}).pluck(:usage).each do |usage|
        next unless usage.is_a?(Hash)

        tokens = usage["tokens"]
        if tokens.is_a?(Hash)
          @tokens_total += tokens["input"].to_i + tokens["output"].to_i
        end
        @cost_total += usage["cost"].to_f
      end
      @cost_total = @cost_total.round(4)
    end

    def compute_runs_by_day!(runs)
      days = (6.days.ago.to_date..Date.current).to_a
      counts = runs.where(created_at: 6.days.ago.beginning_of_day..Time.current).pluck(:created_at).group_by { |time| time.in_time_zone.to_date }.transform_values(&:size)
      @runs_by_day = days.index_with { |day| counts.fetch(day, 0) }
    end
  end
end
