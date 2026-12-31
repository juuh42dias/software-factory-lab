class Task < ApplicationRecord
  STATUSES = %w[open running testing in_review changes_requested approved deployed rejected].freeze
  PRIORITIES = %w[low normal high].freeze

  STATUS_LABELS = {
    "open" => "A fazer",
    "running" => "Em execução",
    "testing" => "Em testes",
    "in_review" => "Em revisão",
    "changes_requested" => "Mudanças solicitadas",
    "approved" => "Aprovada para deploy",
    "deployed" => "Implantada",
    "rejected" => "Rejeitada"
  }.freeze

  PRIORITY_LABELS = {
    "low" => "Baixa",
    "normal" => "Normal",
    "high" => "Alta"
  }.freeze

  # Transições de status permitidas para a máquina de estados da tarefa.
  TRANSITIONS = {
    "open" => %w[running],
    "running" => %w[testing open],
    "testing" => %w[in_review running changes_requested rejected],
    "in_review" => %w[changes_requested approved rejected],
    "changes_requested" => %w[running],
    "approved" => %w[deployed],
    "deployed" => [],
    "rejected" => %w[running]
  }.freeze

  belongs_to :project
  belongs_to :agent, optional: true
  has_many :runs, dependent: :destroy
  has_many :checks, -> { order(:id) }, dependent: :destroy
  has_many :events, dependent: :destroy
  has_many :run_batch_items, dependent: :destroy

  validates :title, presence: true, length: { maximum: 140 }
  validates :status, inclusion: { in: STATUSES }
  validates :priority, inclusion: { in: PRIORITIES }
  validates :github_issue_number, uniqueness: { scope: :project_id }, allow_nil: true
  validate :agent_belongs_to_project
  validate :pr_url_must_be_github

  scope :recent, -> { order(updated_at: :desc) }
  scope :from_github, -> { where.not(github_issue_number: nil) }

  def status_label = STATUS_LABELS.fetch(status, status)
  def priority_label = PRIORITY_LABELS.fetch(priority, priority)
  def open? = status == "open" || status == "changes_requested" || status == "rejected"
  def accepts_new_work? = open?
  def github? = github_issue_number.present?
  def github_issue_closed? = github_issue_state == "closed"

  def criteria_list
    acceptance_criteria.to_s.lines.map(&:strip).reject(&:empty?).map { |line| line.sub(/\A[-*•]\s*/, "").sub(/\A\[\s*\]\s*/, "") }
  end

  def latest_run = runs.work.order(created_at: :desc, id: :desc).first
  def latest_review_run = runs.review.order(created_at: :desc, id: :desc).first
  def latest_qa_run = runs.qa.order(created_at: :desc, id: :desc).first
  def testing? = status == "testing"
  def deployed? = status == "deployed"
  def active_runs = runs.where(status: %w[queued running])
  def active_run? = active_runs.exists?

  def checks_live?
    checks.where(status: %w[queued running]).exists?
  end

  def checks_summary
    total = checks.size
    return nil if total.zero?

    passed = checks.count { |c| c.status == "passed" }
    "#{passed}/#{total} checks ok"
  end

  def can_transition_to?(new_status)
    TRANSITIONS.fetch(status, []).include?(new_status)
  end

  def transition_to!(new_status)
    return false unless can_transition_to?(new_status)

    update!(status: new_status)
    true
  end

  private

  def agent_belongs_to_project
    return if agent.blank? || project.blank?
    return if agent.project_id == project_id

    errors.add(:agent, "precisa pertencer ao mesmo projeto da tarefa")
  end

  def pr_url_must_be_github
    return if pr_url.blank?

    match = pr_url.match(%r{\Ahttps://github\.com/([\w.-]+)/([\w.-]+)/pull/\d+/?\z})
    unless match
      errors.add(:pr_url, "deve ser a URL de um pull request do GitHub (https://github.com/dono/repo/pull/123)")
      return
    end

    repo = project&.github_repo.to_s
    if repo.blank?
      errors.add(:pr_url, "não pode ser vinculado sem um repositório GitHub configurado no projeto")
    elsif !"#{match[1]}/#{match[2]}".casecmp?(repo)
      errors.add(:pr_url, "deve ser um pull request do repositório do projeto (#{repo})")
    end
  end
end
