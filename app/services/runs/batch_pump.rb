module Runs
  # Inicia os próximos itens de um lote respeitando o mesmo teto global de
  # execuções ativas de Runs::Dispatcher. É chamado:
  #   - ao criar o lote (Runs::Batch);
  #   - quando uma execução termina (Runs::Finalizer), liberando a próxima vaga;
  #   - na varredura de recuperação (Runs::Recovery), como rede de segurança
  #     após reinícios do servidor.
  # O advisory lock de sessão serializa pumps concorrentes sem segurar uma
  # transação aberta em volta do enfileiramento dos jobs.
  class BatchPump
    LOCK_KEY = 4_817_230

    class << self
      def pump!
        return 0 unless RunBatchItem.waiting.exists?

        locked = acquire_lock
        started = 0
        begin
          loop do
            break unless capacity_available?

            item = next_item
            break unless item

            case dispatch(item)
            when :capacity then break
            when :started then started += 1
            end
          end
        ensure
          release_lock if locked
        end
        started
      rescue StandardError => e
        Rails.logger.warn("[BatchPump] #{e.class}: #{e.message}")
        0
      end

      private

      def dispatch(item)
        task = item.task.reload
        unless Factory::Stations::PLANNED_STATUSES.include?(task.status)
          skip!(item, "Tarefa saiu do Planejado (#{task.status_label}).")
          return :skipped
        end

        result = Runs::Dispatcher.dispatch!(agent: item.agent, task: task)
        item.update_columns(status: "dispatched", run_id: result.run.id, note: nil, updated_at: Time.current)
        :started
      rescue Runs::Dispatcher::CapacityError
        :capacity
      rescue Runs::Dispatcher::Error => e
        skip!(item, e.message)
        :skipped
      end

      def skip!(item, note)
        item.update_columns(status: "skipped", note: note.to_s.truncate(250), updated_at: Time.current)
      end

      def next_item
        RunBatchItem.waiting.includes(:task, :agent).order(:run_batch_id, :position, :id).first
      end

      def capacity_available?
        max = Setting.get("max_active_runs").to_i
        return true if max <= 0

        Run.where(status: %w[queued running]).count < max
      end

      def acquire_lock
        connection = ActiveRecord::Base.connection
        return false unless connection.adapter_name.match?(/postg/i)

        connection.execute("SELECT pg_advisory_lock(#{LOCK_KEY})")
        true
      end

      def release_lock
        ActiveRecord::Base.connection.execute("SELECT pg_advisory_unlock(#{LOCK_KEY})")
      rescue StandardError
        nil
      end
    end
  end
end
