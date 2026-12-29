require "net/http"
require "json"
require "uri"

module OpenCode
  # Acesso à API de inferência do OpenCode usando OPENCODE_API_KEY_SELF_AGENT.
  # A chave é lida apenas de ENV e nunca é persistida nem exibida por inteiro.
  #
  # A URL base é validada contra uma allowlist (padrão: opencode.ai por HTTPS)
  # para impedir SSRF e exfiltração da chave via alteração de configuração.
  # Gateways locais ou outros hosts confiáveis podem ser liberados com
  # FACTORY_ALLOWED_INFERENCE_HOSTS (lista separada por vírgula).
  module Inference
    class Error < StandardError; end

    KEY_ENV = "OPENCODE_API_KEY_SELF_AGENT"
    DEFAULT_BASE_URL = "https://opencode.ai/inference/go/openai/v1"
    DEFAULT_MODELS_BASE_URL = "https://opencode.ai/inference/openai/v1"
    ALLOWED_HOSTS = %w[opencode.ai].freeze
    EXTRA_HOSTS_ENV = "FACTORY_ALLOWED_INFERENCE_HOSTS"
    LOOPBACK_HOSTS = %w[127.0.0.1 localhost ::1].freeze

    module_function

    def api_key
      ENV[KEY_ENV].to_s
    end

    def configured?
      api_key.present?
    end

    # Hosts permitidos: opencode.ai (e subdomínios) + hosts explícitos no ENV.
    def allowed_hosts
      extra = ENV.fetch(EXTRA_HOSTS_ENV, "").split(",").map { |host| host.strip.downcase }.reject(&:empty?)
      (ALLOWED_HOSTS + extra).uniq
    end

    # Aceita apenas HTTPS em hosts da allowlist; HTTP só para loopback explicitamente liberado.
    def allowed_base_url?(url)
      value = url.to_s.strip
      return false if value.empty?

      uri = URI.parse(value)
      return false unless uri.is_a?(URI::HTTP) && uri.host.present?
      return false if uri.userinfo.present? || uri.query.present? || uri.fragment.present?

      host = uri.host.downcase
      extra = ENV.fetch(EXTRA_HOSTS_ENV, "").split(",").map { |h| h.strip.downcase }.reject(&:empty?)
      return false unless (ALLOWED_HOSTS + extra).any? { |allowed| host == allowed || host.end_with?(".#{allowed}") }

      uri.scheme == "https" || (uri.scheme == "http" && LOOPBACK_HOSTS.include?(host) && extra.include?(host))
    rescue URI::InvalidURIError
      false
    end

    def chat_completions_url(base_url = DEFAULT_BASE_URL)
      base = base_url.to_s.sub(%r{/+\z}, "")
      return base if base.end_with?("/chat/completions")

      "#{base}/chat/completions"
    end

    def models_url(base_url = DEFAULT_BASE_URL)
      base = base_url.to_s.sub(%r{/+\z}, "")
      return base if base.end_with?("/models")
      return base.sub(%r{/chat/completions\z}, "/models") if base.end_with?("/chat/completions")

      "#{base}/models"
    end

    # Lista os modelos disponíveis para a chave no endpoint informado.
    def list_models(base_url: DEFAULT_MODELS_BASE_URL, key: api_key)
      raise Error, "#{KEY_ENV} não está definida no ambiente" if key.to_s.empty?
      unless allowed_base_url?(base_url)
        raise Error, "URL base não permitida pela política de segurança (#{base_url.inspect}). Use HTTPS em opencode.ai ou libere o host em #{EXTRA_HOSTS_ENV}."
      end

      uri = URI.parse(models_url(base_url))
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = 6
      http.read_timeout = 15

      request = Net::HTTP::Get.new(uri.request_uri)
      request["Authorization"] = "Bearer #{key}"
      request["Accept"] = "application/json"
      response = http.request(request)

      unless response.is_a?(Net::HTTPSuccess)
        raise Error, "HTTP #{response.code} ao listar modelos em #{uri.host}#{uri.path}: #{response.body.to_s.truncate(160)}"
      end

      payload = JSON.parse(response.body)
      Array(payload["data"]).filter_map { |model| model["id"] }.sort
    rescue Error
      raise
    rescue JSON::ParserError
      raise Error, "resposta inválida do catálogo de modelos"
    rescue StandardError => e
      raise Error, "falha de rede ao consultar o catálogo: #{e.class}: #{e.message}"
    end

    # Modelos do gateway Go (para a equipe supervisionada) e do provedor OpenCode.
    def go_models(key: api_key)
      list_models(base_url: DEFAULT_BASE_URL, key: key)
    end

    def opencode_models(key: api_key)
      list_models(base_url: DEFAULT_MODELS_BASE_URL, key: key)
    end
  end
end
