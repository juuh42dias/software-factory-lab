class RunAgent < ApplicationRecord
  ROLES = %w[supervisor subagent opencode].freeze
  STATUSES = %w[pending running waiting completed failed interrupted].freeze

  ROLE_LABELS = {
    "supervisor" => "Líder",
    "subagent" => "Subagente",
    "opencode" => "OpenCode"
  }.freeze

  STATUS_LABELS = {
    "pending" => "Pendente",
    "running" => "Trabalhando",
    "waiting" => "Aguardando",
    "completed" => "Concluído",
    "failed" => "Falhou",
    "interrupted" => "Interrompido"
  }.freeze

  belongs_to :run
  belongs_to :agent, optional: true
  has_many :events, dependent: :nullify

  validates :name, presence: true
  validates :role, inclusion: { in: ROLES }
  validates :status, inclusion: { in: STATUSES }

  def role_label = ROLE_LABELS.fetch(role, role)
  def status_label = STATUS_LABELS.fetch(status, status)
  def leader? = %w[supervisor opencode].include?(role)
  def active? = %w[pending running waiting].include?(status)
end
