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
      rescue StandardError => e
        Rails.logger.warn("[Recovery] #{e.class}: #{e.message}")
      end

      def reset_throttle!
        @last_sweep_at = nil
      end
    end
  end
end
