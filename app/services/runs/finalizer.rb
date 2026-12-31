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
          unless run.review? || run.qa?
            run.task.update!(status: "running", agent_id: run.agent_id) unless run.task.status == "running"
          end
          run.agent.update_columns(status: "working", last_active_at: Time.current)
          label = if run.review?
            "Revisão automática"
          elsif run.qa?
            "Q.A."
          else
            "Execução"
          end
          log_event(run, "run_started", summary: "#{label} ##{run.id} iniciada por #{run.agent.display_name} (#{run.engine_label})")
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
          unless run.review? || run.qa?
            run.task.update!(status: "testing", agent_id: run.agent_id)
            # Evidências de checks de execuções anteriores não valem para o novo
            # diff: voltam a pendente e serão reexecutadas pelo Q.A./pessoa.
            run.task.checks.update_all(
              status: "pending", exit_code: nil, output: nil, ran_at: nil, duration_ms: nil, revision: nil, updated_at: now
            )
          end
          refresh_agents!(run)
          if run.review?
            log_event(run, "run_completed", summary: "Revisão automática concluída — interpretando veredito")
          elsif run.qa?
            log_event(run, "run_completed", summary: "Q.A. concluído — interpretando parecer")
          else
            log_event(run, "run_completed", summary: "Execução concluída — tarefa em testes (Q.A.)")
          end
          finalized = true
        end
        after_finalized!(run) if finalized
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
        after_finalized!(run) if finalized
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
        after_finalized!(run) if finalized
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
        after_finalized!(run) if finalized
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

      # Efeitos depois de uma transição terminal (fora do lock): libera a próxima
      # vaga de lote, interpreta o veredito de revisão ou agenda a revisão
      # automática quando uma execução de trabalho deixa a prova pronta.
      def after_finalized!(run)
        Runs::BatchPump.pump!
        if run.review?
          run.status == "completed" ? Runs::AutoReview.apply!(run) : Runs::AutoReview.review_failed!(run)
        elsif run.qa?
          run.status == "completed" ? Runs::Qa.apply!(run) : Runs::Qa.failed!(run)
        elsif run.status == "completed"
          after_work_completed!(run)
        end
      rescue StandardError => e
        Rails.logger.warn("[Finalizer] pós-finalização da run ##{run.id}: #{e.class}: #{e.message}")
      end

      # Execução de trabalho concluída: os checks já foram invalidados dentro do
      # lock. Se existem checks, eles rodam primeiro; o Q.A. é agendado quando
      # os checks terminam (CheckExecutionJob), já com a saída deles em mãos.
      def after_work_completed!(run)
        task = run.task.reload
        return unless task.testing?

        checks = task.checks.to_a
        if checks.any?
          checks.each do |check|
            CheckExecutionJob.perform_later(check.id) if check.enqueue!
          end
        else
          Runs::Qa.schedule!(task)
        end
      end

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
