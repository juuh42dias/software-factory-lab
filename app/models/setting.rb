class Setting < ApplicationRecord
  DEFAULT_REVIEW_CRITERIA = <<~TEXT.strip.freeze
    - A entrega atende a todos os critérios de aceite da tarefa, sem escopo extra desnecessário.
    - Há evidência real: resultado coerente com o diff e checks verdes (testes, lint ou verificação equivalente).
    - O código é claro, pequeno e consistente com o padrão existente do projeto.
    - Erros, estados vazios e casos de borda estão tratados; sem segredos, dados sensíveis ou dependências desnecessárias.
    - Riscos de segurança, permissões, dados/schema ou incompatibilidade foram avaliados e documentados.
    - O que não pôde ser verificado está dito com honestidade (nunca inventar resultados).
  TEXT

  DEFAULT_QA_CRITERIA = <<~TEXT.strip.freeze
    - Ceticismo: tente quebrar a entrega; procure bugs, casos de borda, entradas inválidas, corridas e falhas silenciosas.
    - Testes: verifique se os testes cobrem os critérios de aceite e cenários de erro; crie/ajuste testes quando houver lacunas (apenas em arquivos de teste).
    - Código: leia o diff com olhar crítico — lógica, validação de entrada, estados vazios/erro, acessibilidade e segurança.
    - Evidência: os checks precisam passar depois dos testes; se um critério não tem evidência, não aprove.
    - Escopo: não reescreva código de produção; seu papel é testar, revisar e reportar com clareza.
  TEXT

  PR_MERGE_METHODS = %w[merge squash rebase].freeze

  DEFAULTS = {
    "supervised_provider" => "openai", # "openai" (OpenCode Go) ou "mock" (simulação)
    "supervised_base_url" => "https://opencode.ai/inference/go/openai/v1",
    "supervised_model" => "deepseek-v4.1-flash",
    "supervised_max_restarts" => 3,
    "supervised_max_steps" => 10,
    "supervised_timeout" => 600,
    "supervised_capabilities" => [],
    "opencode_agent" => "build",
    "opencode_model" => "opencode/deepseek-v4.1-flash-free",
    "opencode_timeout" => 900,
    "opencode_allow_shell" => false, # shell é opt-in: aumenta muito o poder do agente
    "max_active_runs" => 3, # teto de execuções simultâneas (contenção de consumo)
    "workspace_root" => "", # vazio => ~/fabrica-lab-workspaces (fora do repositório da fábrica)
    "check_timeout" => 120,
    "default_reviewer" => "",
    # Revisão automática pelo líder do projeto (Mestre de Obras) e merge de PR
    "auto_approve_enabled" => false, # quando ligado, o Mestre de Obras revisa a prova pronta e pode aprovar sozinho
    "review_criteria" => DEFAULT_REVIEW_CRITERIA, # critérios de avaliação do revisor (editáveis em Ajustes)
    "pr_merge_on_approve" => true, # ao aprovar uma tarefa com PR aberto, aprova a revisão e faz merge pelo gh
    "pr_merge_method" => "merge", # merge | squash | rebase
    # Fase de testes (Testing): Fiscal de Obras (Q.A.) e deploy
    "qa_enabled" => true, # o Fiscal de Obras testa/revisa com ceticismo antes da Revisão
    "qa_criteria" => DEFAULT_QA_CRITERIA, # critérios de Q.A. (editáveis em Ajustes)
    "deploy_timeout" => 600 # timeout do comando de deploy por projeto (s)
  }.freeze

  validates :key, presence: true, uniqueness: true

  def self.get(key)
    key = key.to_s
    record = find_by(key: key)
    return record.value unless record.nil? || record.value.nil?

    DEFAULTS[key]
  end

  def self.set(key, value)
    key = key.to_s
    record = find_or_initialize_by(key: key)
    record.value = value
    record.save!
    value
  end

  def self.all_values
    stored = where(key: DEFAULTS.keys).pluck(:key, :value).to_h
    DEFAULTS.keys.index_with { |key| stored.key?(key) && !stored[key].nil? ? stored[key] : DEFAULTS[key] }
  end

  # Diretório raiz dos workspaces dos projetos (usado pelo agente OpenCode e pelos checks).
  # Fica fora do repositório da Fábrica Lab para que agentes não alcancem o código,
  # configurações e artefatos da própria fábrica via worktree do Git.
  def self.workspace_root
    configured = get("workspace_root").to_s.strip
    return File.expand_path(configured) if configured.present?

    ENV["FACTORY_WORKSPACES_ROOT"].presence || File.expand_path("~/fabrica-lab-workspaces")
  end

  def self.boolean(key)
    ActiveModel::Type::Boolean.new.cast(get(key))
  end

  def self.auto_approve_enabled? = boolean("auto_approve_enabled")
  def self.pr_merge_on_approve? = boolean("pr_merge_on_approve")

  def self.pr_merge_method
    value = get("pr_merge_method").to_s
    PR_MERGE_METHODS.include?(value) ? value : "merge"
  end

  def self.review_criteria
    get("review_criteria").to_s.strip.presence || DEFAULT_REVIEW_CRITERIA
  end

  def self.qa_enabled? = boolean("qa_enabled")

  def self.qa_criteria
    get("qa_criteria").to_s.strip.presence || DEFAULT_QA_CRITERIA
  end

  def self.reset!(key)
    where(key: key.to_s).delete_all
  end
end
