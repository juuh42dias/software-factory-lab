require "test_helper"

class Factory::TaskMoveTest < ActiveSupport::TestCase
  setup do
    @project = create_project
  end

  test "aprova, devolve para mudanças e rejeita tarefas em revisão com decisão humana" do
    task = create_task(@project, status: "in_review")
    Factory::TaskMove.call(task: task, to: "approved", reviewer: "Ana")
    assert_equal "approved", task.reload.status
    assert_equal "Ana", task.reviewer

    changes = create_task(@project, status: "in_review")
    error = assert_raises(Factory::TaskReview::Error) { Factory::TaskMove.call(task: changes, to: "changes_requested", reviewer: "Ana") }
    assert_includes error.message, "Descreva o motivo"
    assert_equal "in_review", changes.reload.status

    Factory::TaskMove.call(task: changes, to: "changes_requested", reviewer: "Ana", notes: "Faltou teste")
    assert_equal "changes_requested", changes.reload.status
    assert_equal "Faltou teste", changes.review_notes

    rejected = create_task(@project, status: "in_review")
    Factory::TaskMove.call(task: rejected, to: "rejected", reviewer: "Ana", notes: "Fora do escopo")
    assert_equal "rejected", rejected.reload.status
  end

  test "devolve para a fila uma tarefa em execução sem run ativa" do
    task = create_task(@project, status: "running")
    Factory::TaskMove.call(task: task, to: "open", reviewer: "Ana")

    assert_equal "open", task.reload.status
    assert_equal "task_reopened", task.events.last.event_type
    assert_includes task.events.last.summary, "Ana"
  end

  test "recusa execução ativa e transições que pertencem ao despachante" do
    running = create_task(@project, status: "running")
    create_run(running, create_leader(@project), status: "running")
    error = assert_raises(Factory::TaskMove::Error) { Factory::TaskMove.call(task: running, to: "open") }
    assert_includes error.message, "execução ativa"
    assert_equal "running", running.reload.status

    open = create_task(@project, status: "open")
    error = assert_raises(Factory::TaskMove::Error) { Factory::TaskMove.call(task: open, to: "running") }
    assert_includes error.message, "Dispare uma execução"

    error = assert_raises(Factory::TaskMove::Error) { Factory::TaskMove.call(task: open, to: "approved") }
    assert_includes error.message, "Não é possível mover"

    error = assert_raises(Factory::TaskMove::Error) { Factory::TaskMove.call(task: open, to: "open") }
    assert_includes error.message, "mesmo estágio"
  end
end
