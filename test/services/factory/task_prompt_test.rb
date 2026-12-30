require "test_helper"

class Factory::TaskPromptTest < ActiveSupport::TestCase
  setup do
    @project = create_project(name: "Café")
    @task = create_task(@project, title: "Ajustar botão", description: "Descrição", acceptance_criteria: "Funciona em 390px")
  end

  test "inclui os três acordos da obra padrão no prompt" do
    prompt = Factory::TaskPrompt.build(@task, engine: "opencode")

    assert_includes prompt, "Acordos da obra (siga sempre):"
    assert_includes prompt, "Princípios de design:"
    assert_includes prompt, "Menos passos vencem mais configurações."
    assert_includes prompt, "Metas do projeto:"
    assert_includes prompt, "Pesquisa empírica:"
    assert_includes prompt, "Critérios de aceite:"
  end

  test "usa os acordos customizados do projeto" do
    @project.update!(design_principles: "Regra própria de design", project_goals: "Meta própria", empirical_research: "Medir próprio")

    prompt = Factory::TaskPrompt.build(@task, engine: "opencode")
    assert_includes prompt, "Regra própria de design"
    assert_includes prompt, "Meta própria"
    assert_includes prompt, "Medir próprio"
    assert_not_includes prompt, Project::DEFAULT_DESIGN_PRINCIPLES
  end

  test "orienta o papel dos agentes OpenCode e o apoio do servente" do
    prompt = Factory::TaskPrompt.build(@task, engine: "opencode")

    assert_includes prompt, "skill impeccable"
    assert_includes prompt, "servente-de-pedreiro"
    assert_includes prompt, "Pintor"
    assert_includes prompt, "Engenheiro"
  end
end
