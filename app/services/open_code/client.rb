require "net/http"
require "json"
require "uri"
require "base64"

module OpenCode
  # Cliente HTTP para a API v2 do servidor OpenCode (`opencode serve`).
  # Autenticação: Basic Auth com usuário "opencode" e a senha do servidor.
  class Client
    class Error < StandardError
      attr_reader :status, :body

      def initialize(message, status: nil, body: nil)
        @status = status
        @body = body
        super(message)
      end
    end

    DEFAULT_OPEN_TIMEOUT = 5
    DEFAULT_READ_TIMEOUT = 30

    attr_reader :base_url

    def initialize(base_url:, password:, open_timeout: DEFAULT_OPEN_TIMEOUT, read_timeout: DEFAULT_READ_TIMEOUT)
      @base_url = base_url.to_s.sub(%r{/+\z}, "")
      @password = password.to_s
      @open_timeout = open_timeout
      @read_timeout = read_timeout
    end

    def info
      request(:get, "/api/info")
    end

    def agents
      request(:get, "/api/agent").fetch("data", [])
    end

    def models
      request(:get, "/api/model").fetch("data", [])
    end

    # permissions é obrigatório: toda sessão nasce com uma política explícita
    # (ver OpenCode::Permissions). Nunca use "allow *" sem regras restritivas.
    def create_session(title:, agent:, model:, directory:, permissions:, metadata: nil)
      body = {
        title: title,
        agent: agent,
        model: model,
        location: { directory: directory },
        permissions: permissions
      }
      body[:metadata] = metadata if metadata
      request(:post, "/api/session", body: body).fetch("data")
    end

    def session(session_id)
      request(:get, "/api/session/#{escape(session_id)}").fetch("data")
    end

    def sessions(limit: 20)
      request(:get, "/api/session", query: { limit: limit }).fetch("data", [])
    end

    def prompt(session_id, text:, resume: true)
      request(:post, "/api/session/#{escape(session_id)}/prompt", body: { text: text, resume: resume }).fetch("data")
    end

    # Mensagens chegam da mais recente para a mais antiga.
    def messages(session_id)
      request(:get, "/api/session/#{escape(session_id)}/message").fetch("data", [])
    end

    def wait(session_id, timeout: 25)
      request(:post, "/api/experimental/session/#{escape(session_id)}/wait", read_timeout: timeout + 5)
      true
    end

    def interrupt(session_id)
      request(:post, "/api/session/#{escape(session_id)}/interrupt")
      true
    end

    def permissions(session_id)
      response = request(:get, "/api/session/#{escape(session_id)}/permission")
      response.is_a?(Hash) ? Array(response["data"]) : []
    end

    def reply_permission(session_id, request_id, decision:, message: nil)
      body = { decision: decision }
      body[:message] = message if message
      request(:post, "/api/session/#{escape(session_id)}/permission/#{escape(request_id)}/reply", body: body)
    end

    private

    def escape(value)
      URI.encode_uri_component(value.to_s)
    end

    def request(method, path, body: nil, query: nil, read_timeout: @read_timeout)
      uri = URI.parse("#{@base_url}#{path}")
      uri.query = URI.encode_www_form(query) if query.present?

      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = @open_timeout
      http.read_timeout = read_timeout
      http.write_timeout = @open_timeout if http.respond_to?(:write_timeout=)

      klass = method == :get ? Net::HTTP::Get : Net::HTTP::Post
      req = klass.new(uri.request_uri)
      req["Authorization"] = "Basic #{Base64.strict_encode64("opencode:#{@password}")}"
      req["Accept"] = "application/json"
      if body
        req["Content-Type"] = "application/json"
        req.body = JSON.generate(body)
      end

      response = http.request(req)
      parse_response(response)
    rescue Error
      raise
    rescue Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNREFUSED, Errno::ECONNRESET, Errno::EHOSTUNREACH,
           SocketError, EOFError, IOError, OpenSSL::SSL::SSLError => e
      raise Error, "Falha ao falar com o servidor OpenCode (#{@base_url}): #{e.class}: #{e.message}"
    end

    def parse_response(response)
      code = response.code.to_i
      body = response.body.to_s
      return nil if code == 204 || body.strip.empty?

      parsed = JSON.parse(body)
      return parsed if code.between?(200, 299)

      message = extract_error(parsed) || "HTTP #{code}"
      raise Error.new(message, status: code, body: body)
    rescue JSON::ParserError
      return nil if code.between?(200, 299)

      raise Error.new("HTTP #{code}: #{body.truncate(200)}", status: code, body: body)
    end

    def extract_error(parsed)
      return nil unless parsed.is_a?(Hash)

      error = parsed["error"]
      if error.is_a?(Hash)
        error["message"] || error["name"] || error.to_json
      elsif error.is_a?(String)
        error
      else
        parsed["message"]
      end
    end
  end
end
