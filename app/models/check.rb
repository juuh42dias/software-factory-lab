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
  def passed? = status == "passed"
  def failed? = %w[failed error].include?(status)
end
