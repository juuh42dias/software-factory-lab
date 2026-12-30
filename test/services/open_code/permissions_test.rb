require "test_helper"

class OpenCode::PermissionsTest < ActiveSupport::TestCase
  test "padrão nega shell, acesso externo, rede, subagentes e segredos" do
    rules = OpenCode::Permissions.for

    assert_equal({ action: "*", resource: "*", effect: "allow" }, rules.first)
    assert_includes rules, { action: "external_directory", resource: "*", effect: "deny" }
    assert_includes rules, { action: "shell", resource: "*", effect: "deny" }
    assert_not_includes rules, { action: "shell", resource: "*", effect: "allow" }
    assert_includes rules, { action: "webfetch", resource: "*", effect: "deny" }
    assert_includes rules, { action: "websearch", resource: "*", effect: "deny" }
    assert_includes rules, { action: "subagent", resource: "*", effect: "deny" }
    assert_includes rules, { action: "execute", resource: "*", effect: "deny" }
    assert_includes rules, { action: "question", resource: "*", effect: "deny" }
    assert_includes rules, { action: "read", resource: "*.env", effect: "deny" }
    assert_includes rules, { action: "read", resource: "*/.ssh/*", effect: "deny" }
    assert_includes rules, { action: "read", resource: "*/.git/config", effect: "deny" }
    assert_includes rules, { action: "read", resource: "../*", effect: "deny" }
    assert_includes rules, { action: "edit", resource: "*.env", effect: "deny" }
    assert_includes rules, { action: "edit", resource: "*/.git/*", effect: "deny" }
    assert_includes rules, { action: "edit", resource: "*/../*", effect: "deny" }
  end

  test "exceção para .env.example vem depois da negação de .env.* (última regra vence)" do
    rules = OpenCode::Permissions.for

    deny_index = rules.index { |rule| rule[:action] == "read" && rule[:resource] == "*.env.*" && rule[:effect] == "deny" }
    allow_index = rules.index { |rule| rule[:action] == "read" && rule[:resource] == "*.env.example" && rule[:effect] == "allow" }
    assert deny_index.present? && allow_index.present?
    assert_operator allow_index, :>, deny_index
  end

  test "permite ao Pedreiro acionar apenas o subagente Servente de Pedreiro" do
    default_rules = OpenCode::Permissions.for
    assert_not_includes default_rules, { action: "subagent", resource: "servente-de-pedreiro", effect: "allow" }

    rules = OpenCode::Permissions.for(allow_subagents: true)
    deny_all = rules.index { |rule| rule[:action] == "subagent" && rule[:resource] == "*" && rule[:effect] == "deny" }
    allow_helper = rules.index { |rule| rule[:action] == "subagent" && rule[:resource] == "servente-de-pedreiro" && rule[:effect] == "allow" }
    assert deny_all.present? && allow_helper.present?
    assert_operator allow_helper, :>, deny_all, "allow do servente precisa vir depois da negação geral de subagentes"
    assert_includes rules, { action: "subagent", resource: "*", effect: "deny" }
  end

  test "com shell habilitado, libera shell mas mantém bloqueios de comandos perigosos depois" do
    rules = OpenCode::Permissions.for(allow_shell: true)

    allow_index = rules.index { |rule| rule[:action] == "shell" && rule[:resource] == "*" && rule[:effect] == "allow" }
    assert allow_index.present?

    %w[sudo\ * git\ push\ * git\ commit\ * rm\ -rf\ * curl\ * wget\ * ssh\ *].each do |pattern|
      deny_index = rules.index { |rule| rule[:action] == "shell" && rule[:resource] == pattern && rule[:effect] == "deny" }
      assert deny_index.present?, "faltou negar shell #{pattern.inspect}"
      assert_operator deny_index, :>, allow_index, "negação de #{pattern.inspect} deve vir depois do allow"
    end
  end
end
