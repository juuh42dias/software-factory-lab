# Garante no banco que uma tarefa não pode estar aguardando vaga em dois lotes
# ao mesmo tempo (proteção extra contra cliques concorrentes em "Executar todos").
class AddUniqueWaitingRunBatchItemIndex < ActiveRecord::Migration[8.1]
  def change
    add_index :run_batch_items, :task_id, unique: true, where: "status = 'waiting'",
              name: "index_run_batch_items_on_waiting_task_id"
  end
end
