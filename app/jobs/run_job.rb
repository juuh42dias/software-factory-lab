# Executa (ou retoma/acompanha) uma Run. O modo padrão é "start";
# "resume" retoma uma execução supervisionada interrompida; "watch" apenas
# acompanha um processo/sessão já existente (usado pela recuperação).
class RunJob < ApplicationJob
  queue_as :default

  def perform(run_id, mode = "start")
    run = Run.find_by(id: run_id)
    return unless run

    case run.engine
    when "supervised"
      executor = Runs::SupervisedExecutor.new(run)
      case mode.to_s
      when "resume" then executor.resume!
      when "watch" then executor.watch!
      else executor.start!
      end
    when "opencode"
      executor = Runs::OpenCodeExecutor.new(run)
      mode.to_s == "watch" ? executor.watch! : executor.start!
    end
  end
end
