module Runs
  # Varredura leve de recuperação: Runs ativas cujo job não atualiza o registro
  # há algum tempo (ex.: restart do servidor) ganham um job de "watch" que
  # reconcileia o estado com o SQLite/sessão OpenCode ou marca como interrompida.
  class Recovery
    STALE_AFTER = 25.seconds
    SWEEP_INTERVAL = 10.seconds

    class << self
      def sweep!(force: false)
        now = Time.current
        return if !force && @last_sweep_at.present? && @last_sweep_at > SWEEP_INTERVAL.ago

        @last_sweep_at = now
        Run.where(status: %w[queued running]).where("updated_at < ?", STALE_AFTER.ago).find_each do |run|
          RunJob.perform_later(run.id, "watch")
          run.touch
        end
        Runs::BatchPump.pump!
        Deploys.recover_stale!
        recover_stale_checks!
      rescue StandardError => e
        Rails.logger.warn("[Recovery] #{e.class}: #{e.message}")
      end

      def reset_throttle!
        @last_sweep_at = nil
      end

      # Check preso em queued/running (ex.: job perdido num restart) vira erro
      # após timeout + folga, liberando a tarefa para decisão/reenfileiramento.
      def recover_stale_checks!(now = Time.current)
        timeout = Setting.get("check_timeout").to_i.clamp(1, 3600)
        cutoff = now - (timeout + 60).seconds
        recovered = 0

        Check.live.where("updated_at < ?", cutoff).find_each do |check|
          claimed = check.with_lock do
            check.reload
            next false unless check.live?

            message = "Execução do check não concluiu dentro do tempo esperado (job perdido ou interrompido). " \
                      "Rode o check novamente."
            check.update_columns(status: "error", output: message, ran_at: now, updated_at: now)
            Event.record!(
              project_id: check.task.project_id, task_id: check.task_id, source: "factory", event_type: "check_error",
              summary: "Check “#{check.name}”: erro (execução não concluiu a tempo)",
              payload: { "check_id" => check.id, "stale" => true }, occurred_at: now
            )
            true
          end
          next unless claimed

          recovered += 1
          task = check.task.reload
          Runs::Qa.advance_if_ready!(task)
          Runs::Qa.schedule!(task) if task.testing? && !task.checks_live?
        end
        recovered
      end
    end
  end
end
