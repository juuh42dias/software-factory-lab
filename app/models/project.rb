class Project < ApplicationRecord
  ICONS = {
    "folder" => "Pasta",
    "sparkles" => "Centelha",
    "layout" => "Interface",
    "cart" => "Loja",
    "rocket" => "Foguete",
    "bot" => "Robô",
    "layers" => "Camadas",
    "book" => "Livro",
    "globe" => "Web",
    "heart" => "Coração",
    "terminal" => "Terminal",
    "box" => "Caixa"
  }.freeze

  COLORS = %w[#8b93a7 #6f8cff #ff9f4a #5fe3a1 #ff6b8b #b48cff #4fc3f7 #ffd166].freeze

  has_many :agents, -> { ordered }, dependent: :destroy, inverse_of: :project
  has_many :tasks, dependent: :destroy
  has_many :runs, dependent: :destroy
  has_many :events, dependent: :destroy

  before_validation :ensure_slug

  validates :name, presence: true, length: { maximum: 60 }
  validates :slug, presence: true, uniqueness: true, format: { with: /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/ }
  validates :icon, inclusion: { in: ICONS.keys }
  validates :color, format: { with: /\A#[0-9a-fA-F]{6}\z/ }
  validate :workspace_path_must_be_absolute_or_blank
  validate :repo_url_must_be_github

  scope :ordered, -> { order(:position, :id) }

  def to_param = slug

  def leader = agents.find { |agent| agent.leader? } || agents.find_by(role: "leader")

  def workspace_dir(root = Setting.workspace_root)
    if workspace_path.present?
      File.expand_path(workspace_path)
    else
      File.join(File.expand_path(root), slug)
    end
  end

  def repo_url=(value)
    super(value.to_s.strip.presence)
  end

  # "dono/repo" extraído de repo_url (aceita URL do GitHub ou o formato curto).
  def github_repo
    url = repo_url.to_s.strip
    return nil if url.empty?

    if (match = url.match(%r{\A(?:https?://)?(?:www\.)?github\.com/([^/\s]+)/([^/\s#?]+)}i))
      "#{match[1]}/#{match[2].sub(/\.git\z/, '')}"
    elsif url.match?(%r{\A[\w.-]+/[\w.-]+\z})
      url.sub(/\.git\z/, "")
    end
  end

  def github_issues_url
    repo = github_repo
    repo ? "https://github.com/#{repo}/issues" : nil
  end

  def active_agents_count
    agents.count { |agent| agent.working_or_waiting? }
  end

  def open_tasks_count
    tasks.where.not(status: %w[approved rejected]).count
  end

  private

  def ensure_slug
    self.slug = name.to_s.parameterize.presence if slug.blank?
    self.icon = "folder" if icon.blank?
    self.color = COLORS.first if color.blank?
  end

  def workspace_path_must_be_absolute_or_blank
    return if workspace_path.blank?

    errors.add(:workspace_path, "deve ser um caminho absoluto") unless workspace_path.start_with?("/")
  end

  def repo_url_must_be_github
    return if repo_url.blank? || github_repo.present?

    errors.add(:repo_url, "deve ser uma URL do GitHub (https://github.com/dono/repo) ou dono/repo")
  end
end
