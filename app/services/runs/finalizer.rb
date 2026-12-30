module Runs
  # Centraliza as transições de estado de uma execução (run) e seus efeitos
  # na tarefa e no roster de agentes. Todos os métodos são idempotentes.
  class Finalizer
    class << self
      def start!(run)
        run.with_lock do
          run.reload
          return false if run.terminal? || run.status == "running"

          run.update!(status: "running", started_at: run.started_at || Time.current)
          run.task.update!(status: "running", agent_id: run.agent_id) unless run.task.status == "running"
          run.agent.update_columns(status: "working", last_active_at: Time.current)
          log_event(run, "run_started", summary: "Execução ##{run.id} iniciada por #{run.agent.display_name} (#{run.engine_label})")
        end
        true
      end

      def complete!(run, result:, usage: nil)
        finalized = false
        run.with_lock do
          run.reload
          return false if %w[completed cancelled interrupted].include?(run.status)

          now = Time.current
          run.update!(
            status: "completed", result: result.to_s, error: nil, finished_at: now,
            duration_ms: elapsed_ms(run, now), usage: normalize_usage(run, usage)
          )
          run.task.update!(status: "in_review", agent_id: run.agent_id)
          refresh_agents!(run)
          log_event(run, "run_completed", summary: "Execução concluída — aguardando revisão humana")
          finalized = true
        end
        Runs::BatchPump.pump! if finalized
        finalized
      end

      def fail!(run, error:)
        finalized = false
        run.with_lock do
          run.reload
          return false if run.terminal?

          now = Time.current
          run.update!(status: "failed", error: error.to_s, finished_at: now, duration_ms: elapsed_ms(run, now))
          revert_task_to_queue!(run)
          run.run_agents.where(status: %w[pending running waiting]).update_all(status: "interrupted", finished_at: now, updated_at: now)
          refresh_agents!(run)
          log_event(run, "run_failed", summary: "Execução falhou: #{error.to_s.truncate(140)}", payload: { "error" => error.to_s.truncate(1000) })
          finalized = true
        end
        Runs::BatchPump.pump! if finalized
        finalized
      end

      def interrupt!(run, reason:)
        finalized = false
        run.with_lock do
          run.reload
          return false if run.terminal?

          now = Time.current
          run.update!(status: "interrupted", error: reason.to_s, finished_at: now, duration_ms: elapsed_ms(run, now))
          revert_task_to_queue!(run)
          run.run_agents.where(status: %w[pending running waiting]).update_all(status: "interrupted", finished_at: now, updated_at: now)
          refresh_agents!(run)
          log_event(run, "run_interrupted", summary: reason.to_s.truncate(160), payload: { "reason" => reason.to_s })
          finalized = true
        end
        Runs::BatchPump.pump! if finalized
        finalized
      end

      def cancel!(run, reason:)
        finalized = false
        run.with_lock do
          run.reload
          return false if run.terminal?

          now = Time.current
          run.update!(status: "cancelled", error: reason.to_s, finished_at: now, duration_ms: elapsed_ms(run, now))
          revert_task_to_queue!(run)
          refresh_agents!(run)
          log_event(run, "run_cancelled", summary: reason.to_s.truncate(160))
          finalized = true
        end
        Runs::BatchPump.pump! if finalized
        finalized
      end

      def refresh_agents!(run)
        agents = [ run.agent ] + run.run_agents.includes(:agent).map(&:agent)
        agents.compact.uniq(&:id).each do |agent|
          agent.update_columns(status: roster_status(agent, run), last_active_at: Time.current)
        end
      end

      def roster_status(agent, run)
        return "working" if agent.runs.where(status: %w[queued running]).where.not(id: run.id).exists?

        case run.status
        when "completed" then "done"
        when "failed" then "failed"
        when "interrupted" then "interrupted"
        when "cancelled" then "idle"
        else "working"
        end
      end

      def log_event(run, type, summary:, payload: {})
        Event.record!(
          project_id: run.project_id, task_id: run.task_id, run_id: run.id,
          source: "factory", event_type: type, summary: summary, payload: payload,
          occurred_at: Time.current
        )
      end

      private

      def revert_task_to_queue!(run)
        task = run.task
        return unless task.status == "running"
        return if task.active_runs.where.not(id: run.id).exists?

        task.update_columns(status: "open", updated_at: Time.current)
      end

      def elapsed_ms(run, now)
        return nil unless run.started_at

        ((now - run.started_at) * 1000).round
      end

      def normalize_usage(run, usage)
        (run.usage || {}).merge(usage.is_a?(Hash) ? usage : {})
      end
    end
  end
end
