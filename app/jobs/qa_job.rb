# Agenda a Run de Q.A. (Fiscal de Obras) para uma tarefa que acabou de entrar
# em testes. Se o teto de execuções ativas estiver cheio, tenta de novo em
# alguns segundos; sem Fiscal ou com Q.A. desligado, a prova sozinha libera a
# tarefa para revisão.
class QaJob < ApplicationJob
  queue_as :default
  RETRY_DELAY = 20.seconds

  def perform(task_id)
    task = Task.find_by(id: task_id)
    return unless task
    return unless task.status == "testing"

    agent = Runs::Qa.qa_agent(task)
    return Runs::Qa.advance_if_ready!(task) unless Runs::Qa.enabled? && agent

    work_run = Runs::Qa.latest_work_run(task)
    return unless work_run
    return Runs::Qa.advance_if_ready!(task) if task.runs.qa.where(reviewed_run_id: work_run.id).exists?

    Runs::Dispatcher.dispatch!(agent: agent, task: task, kind: "qa", reviewed_run_id: work_run.id)
  rescue Runs::Dispatcher::CapacityError
    self.class.set(wait: RETRY_DELAY).perform_later(task_id) if Task.exists?(task_id) && Runs::Qa.enabled?
  rescue Runs::Dispatcher::Error => e
    already_reviewing = task && task.runs.qa.where(status: %w[queued running]).exists?
    Runs::Qa.record_skip!(task, e.message) if task && !already_reviewing
  end
end
