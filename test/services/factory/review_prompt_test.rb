require "test_helper"

class Factory::ReviewPromptTest < ActiveSupport::TestCase
  test "monta o prompt de revisão com critérios configuráveis, evidências e formato de veredito" do
    project = create_project(name: "Obra")
    leader = create_leader(project, name: "Mestre de Obras")
    autor = create_opencode_agent(project, name: "Pintor", opencode_agent: "pintor", slug: "pintor")
    task = create_task(project, title: "Ajustar botão", description: "Descrição do pedido", acceptance_criteria: "Funciona em 390px")
    work = create_run(task, autor, status: "completed", result: "Implementei o botão e validei.")
    task.checks.create!(name: "Testes", command: "bin/rails test", status: "passed", exit_code: 0, output: "10 runs, 0 failures")
    Setting.set("review_criteria", "- Critério próprio de revisão")
    diff = Workspace::Diff::Result.new(
      available: true,
      files: [ Workspace::Diff::FileChange.new(path: "app.js", additions: 2, deletions: 1, binary: false,
                                                lines: [ [ :hunk, "@@ -1 +1 @@" ], [ :del, "-antigo" ], [ :add, "+novo" ] ], truncated: false) ],
      untracked: [ "novo.js" ], additions: 2, deletions: 1, truncated: false, error: nil
    )

    prompt = Factory::ReviewPrompt.build(task, reviewed_run: work, reviewer: leader, diff: diff)

    assert_includes prompt, "Revisão automática — Mestre de Obras (revisor)"
    assert_includes prompt, "Tarefa: Ajustar botão"
    assert_includes prompt, "Funciona em 390px"
    assert_includes prompt, "Implementei o botão e validei."
    assert_includes prompt, "bin/rails test"
    assert_includes prompt, "10 runs, 0 failures"
    assert_includes prompt, "app.js (+2 −1)"
    assert_includes prompt, "-antigo"
    assert_includes prompt, "novo.js"
    assert_includes prompt, "Critério próprio de revisão"
    assert_includes prompt, "AGENTS.md do agente — Mestre de Obras (mestre-de-obras):"
    assert_includes prompt, "VEREDITO: APROVAR | SOLICITAR_MUDANCAS | REJEITAR"
    assert_includes prompt, "PARECER:"
  ensure
    Setting.reset!("review_criteria")
  end
end
