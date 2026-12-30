require "test_helper"

class Factory::QaPromptTest < ActiveSupport::TestCase
  test "monta o prompt de Q.A. com critérios, evidências, acordos e formato de veredito" do
    project = create_project(name: "Obra", design_principles: "Menos passos vencem mais configurações.")
    fiscal = create_fiscal_agent(project)
    task = create_task(project, title: "Ajustar carrinho", description: "Descrição do pedido",
                       acceptance_criteria: "Aceita cupom\nRecusa cupom expirado", status: "testing")
    work = create_run(task, create_leader(project), status: "completed", result: "Implementei o cupom e validei.")
    task.checks.create!(name: "Testes", command: "bin/rails test", status: "passed", exit_code: 0, output: "12 runs, 0 failures")
    Setting.set("qa_criteria", "- Critério cético próprio")

    prompt = Factory::QaPrompt.build(task, reviewed_run: work, agent: fiscal, diff: Workspace::Diff::Result.new(available: false, files: [], untracked: [], additions: 0, deletions: 0, truncated: false, error: nil))

    assert_includes prompt, "Fase de testes (Q.A.) — Fiscal de Obras"
    assert_includes prompt, "Q.A. cético e crítico"
    assert_includes prompt, "Tarefa: Ajustar carrinho"
    assert_includes prompt, "Aceita cupom"
    assert_includes prompt, "Implementei o cupom e validei."
    assert_includes prompt, "bin/rails test"
    assert_includes prompt, "12 runs, 0 failures"
    assert_includes prompt, "Menos passos vencem mais configurações."
    assert_includes prompt, "Critério cético próprio"
    assert_includes prompt, "AGENTS.md global (regras para todos os agentes):"
    assert_includes prompt, "AGENTS.md do agente — Fiscal de Obras (fiscal):"
    assert_includes prompt, "não altere código de produção"
    assert_includes prompt, "VEREDITO: APROVAR | SOLICITAR_MUDANCAS | REJEITAR"
    assert_includes prompt, "PARECER:"
  ensure
    Setting.reset!("qa_criteria")
  end
end
