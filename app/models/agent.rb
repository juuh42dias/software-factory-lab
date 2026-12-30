class Agent < ApplicationRecord
  ROLES = %w[leader worker opencode].freeze
  ENGINES = %w[supervised opencode].freeze
  STATUSES = %w[idle working waiting done failed interrupted].freeze

  ROLE_LABELS = {
    "leader" => "Líder",
    "worker" => "Subagente",
    "opencode" => "Agente OpenCode"
  }.freeze

  # Equipe de obra: nomes de subagentes gerados pelo runtime (ex.: cenário mock)
  # traduzidos para os papéis da equipe. Especialistas (arquiteto, engenheiro,
  # pintor, pedreiro) reutilizam o agente OpenCode do projeto; os demais viram
  # Servente de Pedreiro. O slug original é preservado para o runtime reencontrar
  # o mesmo agente entre execuções.
  CREW_TITLE_ALIASES = {
    "arquiteto" => "Arquiteto",
    "engenheiro" => "Engenheiro",
    "pintor" => "Pintor",
    "pedreiro" => "Pedreiro",
    "construtor" => "Pedreiro",
    "servente" => "Servente de Pedreiro",
    "servente_de_pedreiro" => "Servente de Pedreiro",
    "pesquisador" => "Servente de Pedreiro",
    "redator" => "Servente de Pedreiro",
    "especificador" => "Servente de Pedreiro",
    "revisor" => "Servente de Pedreiro"
  }.freeze

  ENGINE_LABELS = {
    "supervised" => "Equipe supervisionada",
    "opencode" => "OpenCode"
  }.freeze

  STATUS_LABELS = {
    "idle" => "Ocioso",
    "working" => "Trabalhando",
    "waiting" => "Aguardando",
    "done" => "Concluído",
    "failed" => "Falhou",
    "interrupted" => "Interrompido"
  }.freeze

  # Traduz o status do runtime (supervised/opencode) para o status do roster.
  RUNTIME_STATUS_MAP = {
    "pending" => "waiting",
    "running" => "working",
    "waiting" => "waiting",
    "completed" => "done",
    "failed" => "failed",
    "interrupted" => "interrupted",
    "cancelled" => "interrupted"
  }.freeze

  belongs_to :project
  has_many :runs, dependent: :destroy
  has_many :run_agents, dependent: :nullify
  has_many :tasks, dependent: :nullify
  has_many :run_batch_items, dependent: :destroy

  before_validation :ensure_slug

  validates :name, presence: true, length: { maximum: 80 }
  validates :slug, presence: true, uniqueness: { scope: :project_id }
  validates :role, inclusion: { in: ROLES }
  validates :engine, inclusion: { in: ENGINES }
  validates :status, inclusion: { in: STATUSES }
  validate :opencode_agent_required_for_opencode_engine

  scope :ordered, -> { order(Arel.sql("CASE WHEN role = 'leader' THEN 0 WHEN role = 'opencode' THEN 2 ELSE 1 END"), :position, :id) }

  def leader? = role == "leader"
  def opencode? = engine == "opencode"
  def supervised? = engine == "supervised"
  def working_or_waiting? = %w[working waiting].include?(status)

  def display_name
    leader? ? "#{name} · líder" : name
  end

  def role_label = ROLE_LABELS.fetch(role, role)
  def engine_label = ENGINE_LABELS.fetch(engine, engine)
  def status_label = STATUS_LABELS.fetch(status, status)

  def model_label
    model.presence || (opencode? ? Setting.get("opencode_model") : Setting.get("supervised_model"))
  end

  def latest_run = runs.order(created_at: :desc).first

  # Cria ou atualiza um subagente do roster a partir do nome escolhido pelo supervisor.
  # O slug é normalizado (sem acentos, minúsculo, [a-z0-9_-]) para que o mesmo
  # subagente seja reutilizado entre execuções do projeto.
  def self.find_or_create_worker!(project:, name:)
    normalized = I18n.transliterate(name.to_s.strip.downcase).gsub(/[^a-z0-9]+/, "_").gsub(/\A_+|_+\z/, "")
    normalized = "agente" if normalized.empty?
    slug = normalized[0, 48]
    agent = find_by(project: project, slug: slug)
    return agent if agent

    mapped = CREW_TITLE_ALIASES[slug]
    if mapped == "Servente de Pedreiro"
      helper = find_by(project: project, name: mapped, role: "worker")
      return helper if helper
    end

    display = mapped || titleize_worker_name(name, slug)
    create!(project: project, name: display, slug: slug, role: "worker", engine: "supervised")
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
    find_by(project: project, slug: slug)
  end

  def self.titleize_worker_name(name, slug)
    display = name.to_s.strip.gsub(/[_-]+/, " ").gsub(/[^\p{Alnum}\s]+\z/, "")
    display = display.split.map { |word| word[0] ? word[0].upcase + word[1..] : word }.join(" ")
    display.presence || slug.tr("_", " ").capitalize
  end
  private_class_method :titleize_worker_name

  private

  def ensure_slug
    self.slug = name.to_s.parameterize(separator: "_").presence if slug.blank?
  end

  def opencode_agent_required_for_opencode_engine
    errors.add(:opencode_agent, "é obrigatório para agentes OpenCode") if opencode? && opencode_agent.blank?
  end
end
