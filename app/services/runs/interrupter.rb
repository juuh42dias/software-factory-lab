module Runs
  # Interrompe uma execução em andamento (SIGTERM no runtime supervisionado ou
  # POST /interrupt na sessão OpenCode). Cancelar é diferente de interromper:
  # uma Run na fila é cancelada; uma Run rodando é interrompida e pode ser retomada.
  class Interrupter
    def initialize(run, process_control: ProcessControl.new)
      @run = run
      @process_control = process_control
    end

    def call
      @run.reload
      return false if @run.terminal?

      if @run.opencode?
        interrupt_opencode!
      else
        interrupt_supervised!
      end
      true
    end

    private

    def interrupt_opencode!
      if @run.opencode_session_id.blank?
        Finalizer.cancel!(@run, reason: "Cancelada antes de iniciar a sessão OpenCode.")
        return
      end

      client = OpenCode::ServerManager.client
      client.interrupt(@run.opencode_session_id)
    rescue OpenCode::Client::Error, OpenCode::ServerManager::Error => e
      Finalizer.interrupt!(@run, reason: "Interrupção solicitada, mas o servidor OpenCode não respondeu: #{e.message}")
    end

    def interrupt_supervised!
      if @run.pid.present? && @process_control.alive?(@run.pid)
        @process_control.terminate(@run.pid, signal: "TERM")
        15.times do
          break if @run.reload.terminal?

          sleep 0.2
        end
        SupervisedExecutor.new(@run).watch! unless @run.reload.terminal?
      elsif @run.status == "queued"
        Finalizer.cancel!(@run, reason: "Cancelada antes de iniciar.")
      else
        SupervisedExecutor.new(@run).watch!
      end
    end
  end
end
