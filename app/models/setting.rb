class Setting < ApplicationRecord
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
    "default_reviewer" => ""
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

  def self.reset!(key)
    where(key: key.to_s).delete_all
  end
end
