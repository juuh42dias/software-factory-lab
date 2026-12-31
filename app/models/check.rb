class Check < ApplicationRecord
  STATUSES = %w[pending queued running passed failed error].freeze

  STATUS_LABELS = {
    "pending" => "Não executado",
    "queued" => "Na fila",
    "running" => "Executando",
    "passed" => "Passou",
    "failed" => "Falhou",
    "error" => "Erro"
  }.freeze

  belongs_to :task
  has_one :project, through: :task

  validates :name, presence: true, length: { maximum: 80 }
  validates :command, presence: true, length: { maximum: 500 }
  validates :status, inclusion: { in: STATUSES }

  scope :live, -> { where(status: %w[queued running]) }

  def status_label = STATUS_LABELS.fetch(status, status)
  def live? = %w[queued running].include?(status)

  # Reserva o check para execução (pending/passed/failed -> queued) sob lock.
  # Devolve false se já existe execução em andamento, evitando jobs duplicados.
  def enqueue!
    with_lock do
      reload
      return false if live?

      update!(status: "queued", output: nil, exit_code: nil, ran_at: nil, duration_ms: nil, revision: nil)
      true
    end
  end
  def passed? = status == "passed"
  def failed? = %w[failed error].include?(status)
end
