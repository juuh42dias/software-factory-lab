require "test_helper"

class Factory::AgentRulesTest < ActiveSupport::TestCase
  test "lê o AGENTS.md global e o específico por agente, sem frontmatter" do
    project = create_project
    leader = create_leader(project, name: "Mestre de Obras")
    pintor = create_opencode_agent(project, name: "Pintor", opencode_agent: "pintor", slug: "pintor")

    assert_includes Factory::AgentRules.global_text, "AGENTS.md global"
    assert_equal "mestre-de-obras", Factory::AgentRules.agent_key(leader)
    assert_equal "pintor", Factory::AgentRules.agent_key(pintor)

    leader_rules = Factory::AgentRules.agent_text(leader)
    assert_includes leader_rules, "Revisão de entregas"
    assert_includes leader_rules, "VEREDITO"
    assert_not_includes leader_rules, "mode: primary", "frontmatter não deve entrar no prompt"

    pintor_rules = Factory::AgentRules.agent_text(pintor)
    assert_includes pintor_rules, "Pintor"
    assert_includes pintor_rules, "impeccable"
    assert_not_includes pintor_rules, "---"

    block = Factory::AgentRules.prompt_block(agent: pintor)
    assert_includes block, "AGENTS.md global (regras para todos os agentes):"
    assert_includes block, "AGENTS.md do agente — Pintor (pintor):"
    assert_includes block, "Pintor"

    fiscal = create_fiscal_agent(project)
    fiscal_rules = Factory::AgentRules.agent_text(fiscal)
    assert_includes fiscal_rules, "Fiscal de Obras (Q.A.)"
    assert_includes fiscal_rules, "não altere código de produção"
    assert_includes Factory::AgentRules.prompt_block(agent: fiscal), "AGENTS.md do agente — Fiscal de Obras (fiscal):"

    desconhecido = create_opencode_agent(project, name: "Build", opencode_agent: "build", slug: "build")
    assert_nil Factory::AgentRules.agent_text(desconhecido)
    assert_includes Factory::AgentRules.prompt_block(agent: desconhecido), "AGENTS.md global"
    assert_nil Factory::AgentRules.agent_key(nil)
  end
end
