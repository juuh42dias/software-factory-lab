# Agenda a Run de revisão automática (Mestre de Obras) para uma tarefa cuja
# prova acabou de ficar pronta. Se o teto de execuções ativas estiver cheio,
# tenta de novo em alguns segundos; se a chave/capacidade falhar, registra o
# motivo na linha do tempo e deixa a decisão com uma pessoa.
class AutoReviewJob < ApplicationJob
  queue_as :default
  RETRY_DELAY = 20.seconds

  def perform(task_id)
    task = Task.find_by(id: task_id)
    return unless task
    return unless Runs::AutoReview.enabled?
    return unless Runs::AutoReview.eligible?(task)

    work_run = Runs::AutoReview.latest_work_run(task)
    return unless work_run

    Runs::Dispatcher.dispatch!(agent: task.project.leader, task: task, kind: "review", reviewed_run_id: work_run.id)
  rescue Runs::Dispatcher::CapacityError
    self.class.set(wait: RETRY_DELAY).perform_later(task_id) if Task.exists?(task_id) && Runs::AutoReview.enabled?
  rescue Runs::Dispatcher::Error => e
    # Se outra revisão acabou de ser enfileirada, o Dispatcher recusa por execução
    # ativa — não é erro; só registra quando nenhuma revisão existe para a tarefa.
    already_reviewing = task && task.runs.review.where(status: %w[queued running]).exists?
    Runs::AutoReview.record_skip!(task, e.message) if task && !already_reviewing
  end
end
