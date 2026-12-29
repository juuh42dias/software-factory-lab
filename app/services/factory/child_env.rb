module Factory
  # Ambiente mínimo para processos filhos (OpenCode, runtime supervisionado e checks).
  # Evita herdar segredos do processo Rails — como OPENCODE_API_KEY_SELF_AGENT,
  # tokens do gh ou credenciais de banco — que não são necessários aos filhos.
  module ChildEnv
    PASSTHROUGH = %w[PATH HOME LANG LC_ALL LC_CTYPE LC_MESSAGES TMPDIR USER SHELL SSL_CERT_FILE SSL_CERT_DIR].freeze
    DEFAULT_PATH = "/usr/local/bin:/usr/bin:/bin".freeze

    module_function

    def base(overrides = {})
      env = PASSTHROUGH.each_with_object({}) do |key, hash|
        value = ENV[key]
        hash[key] = value if value.present?
      end
      env["PATH"] ||= DEFAULT_PATH
      env.merge(overrides.transform_keys(&:to_s))
    end
  end
end
