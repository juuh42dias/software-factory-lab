require "test_helper"

class Factory::TaskReviewTest < ActiveSupport::TestCase
  setup do
    @project = create_project
    @task = create_task(@project, status: "in_review")
  end

  test "aprovação registra revisor, notas e evento" do
    Factory::TaskReview.call(task: @task, decision: "approve", reviewer: "Ana", notes: "Tudo certo")
    @task.reload
    assert_equal "approved", @task.status
    assert_equal "Ana", @task.reviewer
    assert_equal "Tudo certo", @task.review_notes
    assert_not_nil @task.reviewed_at
    event = @task.events.last
    assert_equal "review_approved", event.event_type
    assert_equal "Ana", event.payload["reviewer"]
  end

  test "devolver para mudanças exige notas" do
    error = assert_raises(Factory::TaskReview::Error) do
      Factory::TaskReview.call(task: @task, decision: "request_changes", reviewer: "Ana", notes: "  ")
    end
    assert_includes error.message, "Descreva o motivo"
    assert_equal "in_review", @task.reload.status
  end

  test "rejeição e decisão inválida" do
    error = assert_raises(Factory::TaskReview::Error) do
      Factory::TaskReview.call(task: @task, decision: "merge", reviewer: "Ana", notes: "x")
    end
    assert_includes error.message, "inválida"

    Factory::TaskReview.call(task: @task, decision: "reject", reviewer: "Ana", notes: "Abordagem errada")
    assert_equal "rejected", @task.reload.status
    assert_equal "review_rejected", @task.events.last.event_type
  end

  test "só aceita revisão de tarefa em revisão e com revisor" do
    open_task = create_task(@project, status: "open")
    error = assert_raises(Factory::TaskReview::Error) do
      Factory::TaskReview.call(task: open_task, decision: "approve", reviewer: "Ana")
    end
    assert_includes error.message, "em revisão"

    error = assert_raises(Factory::TaskReview::Error) do
      Factory::TaskReview.call(task: @task, decision: "approve", reviewer: "  ")
    end
    assert_includes error.message, "nome de quem revisou"
  end
end
