class SettingsController < ApplicationController
  INTEGER_KEYS = %w[supervised_max_restarts supervised_max_steps supervised_timeout opencode_timeout check_timeout max_active_runs deploy_timeout].freeze
  STRING_KEYS = %w[supervised_provider supervised_base_url supervised_model opencode_agent opencode_model workspace_root default_reviewer review_criteria qa_criteria].freeze
  BOOLEAN_KEYS = %w[opencode_allow_shell auto_approve_enabled pr_merge_on_approve qa_enabled].freeze

  def show
    @settings = Setting.all_values
    @key_configured = OpenCode::Inference.configured?
    @server_status = OpenCode::ServerManager.status
    @documented_models = %w[deepseek-v4.1-flash glm-5.3-flash gpt-5.6-luna claude-haiku-5-5 qwen3.8-flash]
    @gatekeeper_enabled = gatekeeper_enabled?
  end

  def update
    attrs = params[:settings] || {}
    errors = []
    pending = {}

    STRING_KEYS.each do |key|
      next unless attrs.key?(key)

      value = attrs[key].to_s.strip
      if key == "supervised_provider" && !%w[openai mock].include?(value)
        errors << "Provedor inválido."
        next
      end
      if key == "supervised_base_url" && value.present?
        unless value.match?(%r{\Ahttps?://})
          errors << "A URL base precisa começar com http:// ou https://."
          next
        end
        unless OpenCode::Inference.allowed_base_url?(value)
          errors << "URL base não permitida pela política de segurança: use HTTPS em opencode.ai ou libere o host em #{OpenCode::Inference::EXTRA_HOSTS_ENV}."
          next
        end
      end
      if key == "workspace_root" && value.present?
        unless value.start_with?("/")
          errors << "O workspace root precisa ser um caminho absoluto."
          next
        end
        if File.expand_path(value) == "/"
          errors << "O workspace root não pode ser a raiz do sistema de arquivos."
          next
        end
      end
      pending[key] = value
    end

    INTEGER_KEYS.each do |key|
      next unless attrs.key?(key)

      value = attrs[key].to_s.strip
      unless value.match?(/\A\d+\z/)
        errors << "O campo #{key.humanize} precisa ser um número inteiro."
        next
      end
      if key == "max_active_runs" && value.to_i < 1
        errors << "O máximo de execuções ativas precisa ser pelo menos 1."
        next
      end
      if key == "deploy_timeout" && !(1..7200).cover?(value.to_i)
        errors << "O timeout do deploy precisa estar entre 1 e 7200 segundos."
        next
      end
      pending[key] = value.to_i
    end

    BOOLEAN_KEYS.each do |key|
      pending[key] = ActiveModel::Type::Boolean.new.cast(attrs[key]) if attrs.key?(key)
    end

    if attrs.key?("pr_merge_method")
      value = attrs["pr_merge_method"].to_s.strip
      if Setting::PR_MERGE_METHODS.include?(value)
        pending["pr_merge_method"] = value
      else
        errors << "Método de merge inválido (use merge, squash ou rebase)."
      end
    end

    %w[review_criteria qa_criteria].each do |key|
      next unless pending.key?(key)

      errors << "Os critérios aceitam até 8.000 caracteres." if pending[key].to_s.length > 8000
    end

    if attrs.key?("capabilities") || attrs.key?(:capabilities)
      pending["supervised_capabilities"] = Array(attrs[:capabilities]).map(&:to_s).select { |cap| cap == "web_search" }
    end

    # Validação tudo-ou-nada: nada é gravado se qualquer campo estiver inválido.
    if errors.any?
      redirect_to settings_path, alert: errors.uniq.to_sentence
    else
      pending.each { |key, value| Setting.set(key, value) }
      redirect_to settings_path, notice: "Ajustes salvos."
    end
  end

  def test_connection
    base_url = params[:base_url].presence || Setting.get("supervised_base_url")
    unless OpenCode::Inference.allowed_base_url?(base_url)
      redirect_to settings_path, alert: "URL base não permitida pela política de segurança: use HTTPS em opencode.ai ou libere o host em #{OpenCode::Inference::EXTRA_HOSTS_ENV}."
      return
    end

    models = OpenCode::Inference.list_models(base_url: base_url)
    sample = models.first(4).join(", ")
    redirect_to settings_path, notice: "Conexão com o OpenCode OK — #{models.size} modelos disponíveis (#{sample}#{models.size > 4 ? '…' : ''})."
  rescue OpenCode::Inference::Error => e
    redirect_to settings_path, alert: "Falha na conexão: #{e.message}"
  end

  def opencode_server
    case params[:operation].to_s
    when "stop"
      OpenCode::ServerManager.stop!
      redirect_to settings_path, notice: "Servidor OpenCode da fábrica encerrado."
    when "restart"
      client = OpenCode::ServerManager.restart!
      redirect_to settings_path, notice: "Servidor OpenCode reiniciado em #{client.base_url}."
    else
      client = OpenCode::ServerManager.ensure_running!
      info = client.info
      redirect_to settings_path, notice: "Servidor OpenCode ativo em #{client.base_url} (versão #{info['version']})."
    end
  rescue OpenCode::ServerManager::Error, OpenCode::Client::Error => e
    redirect_to settings_path, alert: "Servidor OpenCode: #{e.message}"
  end
end
