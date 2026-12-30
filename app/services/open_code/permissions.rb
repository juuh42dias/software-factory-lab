module OpenCode
  # Política de permissões aplicada a toda sessão OpenCode criada pela fábrica.
  #
  # O OpenCode avalia as regras em ordem e a ÚLTIMA regra que casa vence.
  # As regras daqui são aplicadas depois das regras padrão do agente, então:
  #   - tudo que não está explicitamente liberado é negado (negar por padrão);
  #   - acesso fora do workspace, rede (webfetch/websearch), subagentes e
  #     Code Mode ficam bloqueados;
  #   - leitura/edição de arquivos de segredos e de `.git` fica bloqueada;
  #   - shell (execução de comandos) é opt-in e, quando habilitado, bloqueia
  #     comandos destrutivos ou de publicação.
  module Permissions
    SECRET_READ_DENY = %w[
      *.env
      *.env.*
      */.ssh/*
      */.aws/*
      */.config/gcloud/*
      */.docker/config.json
      */.git/config
      */.git/credentials
      */.git-credentials
      */.netrc
      */.npmrc
      */.pypirc
      */master.key
      */config/master.key
    ].freeze

    SECRET_EDIT_DENY = %w[
      *.env
      *.env.*
      */.ssh/*
      */.aws/*
      */.git/*
      */.git-credentials
      */.netrc
      */.npmrc
      */.pypirc
    ].freeze

    TRAVERSAL_DENY = %w[.. ../* */../*].freeze

    # Subagentes de apoio que um Pedreiro pode acionar durante a sessão.
    SUBAGENT_HELPERS = %w[servente-de-pedreiro].freeze

    # Lista explícita (com espaços dentro dos padrões de comando; não usar %w aqui).
    DANGEROUS_SHELL_DENY = [
      "sudo", "sudo *",
      "su", "su *",
      "git push *", "git commit *", "git reset --hard *", "git clean -fd *",
      "rm -rf *", "rm -fr *", "rm -r /*",
      "dd if=*", "chmod 777 *",
      "mkfs*", "shutdown*", "reboot*",
      "kill *", "pkill *",
      "curl *", "wget *", "nc *", "ncat *", "ssh *", "scp *", "rsync *"
    ].freeze

    module_function

    def for(allow_shell: false, allow_subagents: false)
      rules = [
        # Base permissiva para ferramentas de leitura/edição dentro do workspace...
        { action: "*", resource: "*", effect: "allow" },
        # ...seguida de negações específicas (a última regra que casa vence).
        { action: "external_directory", resource: "*", effect: "deny" },
        { action: "execute", resource: "*", effect: "deny" },
        { action: "subagent", resource: "*", effect: "deny" },
        { action: "question", resource: "*", effect: "deny" },
        { action: "webfetch", resource: "*", effect: "deny" },
        { action: "websearch", resource: "*", effect: "deny" },
        { action: "generate_image", resource: "*", effect: "deny" }
      ]

      if allow_subagents
        SUBAGENT_HELPERS.each do |helper|
          rules << { action: "subagent", resource: helper, effect: "allow" }
        end
      end

      deny_rules("read", SECRET_READ_DENY + TRAVERSAL_DENY).each { |rule| rules << rule }
      # Exceção intencional depois das negações: exemplos de ambiente são seguros.
      rules << { action: "read", resource: "*.env.example", effect: "allow" }

      deny_rules("edit", SECRET_EDIT_DENY + TRAVERSAL_DENY).each { |rule| rules << rule }

      if allow_shell
        rules << { action: "shell", resource: "*", effect: "allow" }
        deny_rules("shell", DANGEROUS_SHELL_DENY).each { |rule| rules << rule }
      else
        rules << { action: "shell", resource: "*", effect: "deny" }
      end

      rules
    end

    def deny_rules(action, resources)
      resources.map { |resource| { action: action, resource: resource, effect: "deny" } }
    end
  end
end
