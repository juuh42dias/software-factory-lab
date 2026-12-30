# Lote de "Executar todos": agrupa tarefas em Planejado distribuídas entre os
# agentes da equipe. Os itens aguardam vaga e são despachados por Runs::BatchPump
# conforme o teto de execuções ativas permite.
class RunBatch < ApplicationRecord
  belongs_to :project, optional: true
  has_many :items, -> { order(:position, :id) }, class_name: "RunBatchItem", dependent: :destroy, inverse_of: :run_batch

  validates :total_count, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
end
