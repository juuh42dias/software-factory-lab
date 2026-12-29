module Factory
  # Registra a decisão humana de revisão de uma tarefa (aceite, mudanças ou rejeição).
  # O aceite é sempre humano: nenhuma execução aprova a si mesma.
  class TaskReview
    class Error < StandardError; end

    DECISIONS = {
      "approve" => { status: "approved", event: "review_approved", label: "aprovada" },
      "request_changes" => { status: "changes_requested", event: "review_changes_requested", label: "devolvida para mudanças" },
      "reject" => { status: "rejected", event: "review_rejected", label: "rejeitada" }
    }.freeze

    def self.call(task:, decision:, reviewer:, notes: nil)
      new(task: task, decision: decision, reviewer: reviewer, notes: notes).call
    end

    def initialize(task:, decision:, reviewer:, notes: nil)
      @task = task
      @decision = decision.to_s
      @reviewer = reviewer.to_s.strip
      @notes = notes.to_s.strip
    end

    def call
      choice = DECISIONS[@decision] or raise Error, "Decisão de revisão inválida."
      raise Error, "Informe o nome de quem revisou." if @reviewer.empty?
      raise Error, "A tarefa precisa estar em revisão para receber uma decisão (status atual: #{@task.status_label})." unless @task.status == "in_review"
      if choice[:status] != "approved" && @notes.empty?
        raise Error, "Descreva o motivo ou o que precisa mudar antes de devolver a tarefa."
      end

      ActiveRecord::Base.transaction do
        @task.with_lock do
          @task.reload
          raise Error, "A tarefa não está mais em revisão." unless @task.status == "in_review"

          @task.update!(status: choice[:status], reviewer: @reviewer, review_notes: @notes.presence, reviewed_at: Time.current)
          Event.record!(
            project_id: @task.project_id, task_id: @task.id, source: "factory",
            event_type: choice[:event],
            summary: "Revisão: #{choice[:label]} por #{@reviewer}",
            payload: { "decision" => choice[:status], "reviewer" => @reviewer, "notes" => @notes },
            text: @notes.presence, occurred_at: Time.current
          )
        end
      end
      @task
    end
  end
end
