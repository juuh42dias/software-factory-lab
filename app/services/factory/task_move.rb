module Factory
  # Movimentações manuais permitidas no Quadro (kanban): decisões humanas de
  # revisão (aprovar, solicitar mudanças, rejeitar) e devolução para a fila quando
  # não há execução ativa. Iniciar execução continua sendo papel do despachante
  # (Runs::Dispatcher) — o quadro não finge uma execução que não existe.
  class TaskMove
    class Error < StandardError; end

    REVIEW_DECISIONS = {
      "approved" => "approve",
      "changes_requested" => "request_changes",
      "rejected" => "reject"
    }.freeze

    def self.call(task:, to:, reviewer: nil, notes: nil)
      new(task: task, to: to, reviewer: reviewer, notes: notes).call
    end

    def initialize(task:, to:, reviewer: nil, notes: nil)
      @task = task
      @to = to.to_s
      @reviewer = reviewer.to_s.strip.presence || Setting.get("default_reviewer").presence || ENV["USER"].presence || "Revisor"
      @notes = notes.to_s
    end

    def call
      raise Error, "Mover para o mesmo estágio não muda nada." if @to == @task.status

      case @task.status
      when "in_review"
        decision = REVIEW_DECISIONS[@to]
        raise Error, "Não é possível mover de #{@task.status_label} para #{label_for(@to)}." unless decision

        Factory::TaskReview.call(task: @task, decision: decision, reviewer: @reviewer, notes: @notes)
      when "running"
        raise Error, "Só é possível devolver para a fila uma tarefa sem execução ativa." unless @to == "open"
        raise Error, "Há uma execução ativa; interrompa-a antes de devolver a tarefa para a fila." if @task.active_runs.exists?

        @task.update!(status: "open")
        Event.record!(
          project_id: @task.project_id, task_id: @task.id, source: "factory", event_type: "task_reopened",
          summary: "Tarefa devolvida para a fila por #{@reviewer}", occurred_at: Time.current
        )
      else
        raise Error, move_error
      end
      @task
    end

    private

    def move_error
      if @to == "running"
        "Dispare uma execução pela tarefa para colocá-la em execução."
      else
        "Não é possível mover de #{@task.status_label} para #{label_for(@to)}."
      end
    end

    def label_for(status) = Task::STATUS_LABELS[status] || status
  end
end
