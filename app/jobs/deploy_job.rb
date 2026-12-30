# Executa o comando de deploy configurado no projeto para uma tarefa aprovada.
class DeployJob < ApplicationJob
  queue_as :default

  def perform(task_id)
    Deploys.perform!(Task.find_by(id: task_id))
  end
end
