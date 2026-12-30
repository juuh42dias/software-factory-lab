class Run < ApplicationRecord
  ENGINES = %w[supervised opencode].freeze
  STATUSES = %w[queued running completed failed interrupted cancelled].freeze
  KINDS = %w[work qa review].freeze
  VERDICTS = %w[approve request_changes reject inconclusive].freeze

  STATUS_LABELS = {
    "queued" => "Na fila",
    "running" => "Em execução",
    "completed" => "Concluída",
    "failed" => "Falhou",
    "interrupted" => "Interrompida",
    "cancelled" => "Cancelada"
  }.freeze

  ENGINE_LABELS = {
    "supervised" => "Equipe supervisionada",
    "opencode" => "Sessão OpenCode"
  }.freeze

  belongs_to :task
  belongs_to :project
  belongs_to :agent
  belongs_to :reviewed_run, class_name: "Run", optional: true
  has_many :run_agents, dependent: :destroy
  has_many :events, -> { order(:occurred_at, :id) }, dependent: :destroy
  has_many :run_batch_items, dependent: :nullify

  validates :engine, inclusion: { in: ENGINES }
  validates :status, inclusion: { in: STATUSES }
  validates :kind, inclusion: { in: KINDS }
  validates :objective, presence: true

  scope :recent, -> { order(created_at: :desc) }
  scope :work, -> { where(kind: "work") }
  scope :qa, -> { where(kind: "qa") }
  scope :review, -> { where(kind: "review") }

  def supervised? = engine == "supervised"
  def opencode? = engine == "opencode"
  def review? = kind == "review"
  def qa? = kind == "qa"
  def work? = kind == "work"
  def mock? = supervised? && provider == "mock"

  def active? = %w[queued running].include?(status)
  def terminal? = %w[completed failed interrupted cancelled].include?(status)

  def resumable?
    supervised? && status == "interrupted" && store_path.present? && store_run_id.present? && File.exist?(store_path.to_s)
  end

  def status_label = STATUS_LABELS.fetch(status, status)
  def engine_label = ENGINE_LABELS.fetch(engine, engine)

  def provider_label
    case provider
    when "mock" then "Simulação (mock)"
    when "opencode" then "OpenCode"
    else "OpenCode Go"
    end
  end

  def model_label
    model.presence || (opencode? ? Setting.get("opencode_model") : Setting.get("supervised_model"))
  end

  def duration_ms
    return self[:duration_ms] if self[:duration_ms].present?
    return nil unless started_at

    ((finished_at || Time.current) - started_at).then { |seconds| (seconds * 1000).round }
  end

  def root_run_agent = run_agents.find { |ra| ra.role == "supervisor" } || run_agents.find { |ra| ra.role == "opencode" }
  def subagent_run_agents = run_agents.select { |ra| ra.role == "subagent" }.sort_by { |ra| [ ra.try(:id) || 0 ] }

  def tokens_total
    usage.to_h.dig("tokens", "input").to_i + usage.to_h.dig("tokens", "output").to_i
  end
end
