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

  # Três "skills" em texto por projeto, inspiradas em Lauren Tan
  # (/design-principles, /project-goals, /empirical-research): entram em todo
  # prompt para os agentes decidirem com o mesmo critério sem perguntar.
  DEFAULT_DESIGN_PRINCIPLES = <<~TEXT.strip.freeze
    Menos passos vencem mais configurações.
    Preserve o sistema visual existente (tokens, fontes e componentes) e verifique em 390px e 1440px.
    Acessibilidade: contraste, foco visível, teclado e estados vazios, de erro e de carregamento.
    Não invente dados, métricas ou resultados.
  TEXT

  DEFAULT_PROJECT_GOALS = <<~TEXT.strip.freeze
    Os critérios de aceite da tarefa são o contrato: nada está pronto sem evidência (checks, testes ou verificação renderizada).
    Mudanças pequenas e focadas, sem quebrar o que já funciona.
    Se algo não puder ser verificado, diga explicitamente o que ficou pendente.
  TEXT

  DEFAULT_EMPIRICAL_RESEARCH = <<~TEXT.strip.freeze
    Teste ideias contra dados reais (testes, medições, screenshots) em vez de debater.
    Quando houver duas abordagens viáveis, experimente ou meça antes de escolher e registre o porquê.
    Uma prova honesta "não verificado" vale mais que um palpite confiante.
  TEXT

  has_many :agents, -> { ordered }, dependent: :destroy, inverse_of: :project
  has_many :tasks, dependent: :destroy
  has_many :runs, dependent: :destroy
  has_many :events, dependent: :destroy
  has_many :run_batches, dependent: :destroy

  before_validation :ensure_slug

  validates :name, presence: true, length: { maximum: 60 }
  validates :slug, presence: true, uniqueness: true, format: { with: /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/ }
  validates :icon, inclusion: { in: ICONS.keys }
  validates :color, format: { with: /\A#[0-9a-fA-F]{6}\z/ }
  validates :design_principles, :project_goals, :empirical_research, length: { maximum: 4000 }, allow_blank: true
  validates :deploy_command, length: { maximum: 500 }, allow_blank: true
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

  def design_principles_text = design_principles.presence || DEFAULT_DESIGN_PRINCIPLES
  def project_goals_text = project_goals.presence || DEFAULT_PROJECT_GOALS
  def empirical_research_text = empirical_research.presence || DEFAULT_EMPIRICAL_RESEARCH

  # Acordos da obra: título, chave e texto efetivo (customizado ou padrão).
  def crew_rules
    [
      { key: "design_principles", title: "Princípios de design", text: design_principles_text },
      { key: "project_goals", title: "Metas do projeto", text: project_goals_text },
      { key: "empirical_research", title: "Pesquisa empírica", text: empirical_research_text }
    ]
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
