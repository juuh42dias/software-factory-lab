module Runs
  # Fase de testes (Testing): o Fiscal de Obras (Q.A.) revisa a entrega com
  # ceticismo, pode criar/ajustar testes e dá o veredito. APROVAR + prova
  # pronta (execução + checks) → Revisão; pedir mudanças/rejeitar → A fazer com
  # o parecer; sem Q.A. configurado, a prova sozinha libera para Revisão.
  class Qa
    QA_AGENT_ID = "fiscal".freeze

    class Error < StandardError; end

    class << self
      def enabled? = Setting.qa_enabled?

      def qa_agent(task)
        task.project.agents.ordered.find { |agent| agent.role == "opencode" && agent.opencode_agent.to_s == QA_AGENT_ID }
      end

      def latest_work_run(task)
        task.runs.work.where(status: "completed").order(:created_at, :id).last
      end

      def eligible_for_qa?(task)
        return false unless enabled? && qa_agent(task)
        return false unless task.status == "testing"
        return false if task.active_runs.exists?
        return false if task.checks_live?

        work_run = latest_work_run(task)
        return false unless work_run

        !task.runs.qa.where(reviewed_run_id: work_run.id).exists?
      end

      # Chamado quando uma execução de trabalho conclui (tarefa em testing).
      def schedule!(task)
        return false unless task&.testing?
        return advance_if_ready!(task) unless enabled? && qa_agent(task)

        if eligible_for_qa?(task)
          QaJob.perform_later(task.id)
          true
        else
          advance_if_ready!(task)
          false
        end
      end

      def apply!(qa_run)
        task = qa_run.task
        return if task.nil? || task.reload.status != "testing"

        parsed = Runs::AutoReview.parse(qa_run.result)
        decision = parsed[:decision].presence || "inconclusive"
        notes = parsed[:notes]
        qa_run.update_columns(verdict: decision, verdict_notes: notes, updated_at: Time.current)

        case decision
        when "approve"
          record_event(qa_run, "qa_approved", "Q.A. (#{qa_run.agent.name}) aprovou a entrega — indo para revisão", { "verdict" => "approve", "notes" => notes })
          rerun_checks_after_qa!(task, qa_run)
          advance_if_ready!(task)
        when "request_changes", "reject"
          apply_verdict_to_task!(task, qa_run, decision, notes)
        else
          record_event(qa_run, "qa_inconclusive", "Q.A. (#{qa_run.agent.name}) não deu veredito claro — decisão humana necessária", { "verdict" => "inconclusive", "notes" => notes })
        end
      rescue StandardError => e
        if qa_run&.task
          record_event(qa_run, "qa_failed", "Q.A. não pôde ser aplicado: #{e.message.to_s.truncate(140)}",
                       { "error" => e.message.to_s.truncate(500) })
        end
        Rails.logger.warn("[Qa] run ##{qa_run&.id}: #{e.class}: #{e.message}")
      end

      def failed!(qa_run)
        detail = qa_run.error.to_s.presence&.truncate(120) || "sem detalhes"
        record_event(qa_run, "qa_failed", "Q.A. não concluído (#{qa_run.status_label.downcase}): #{detail} — decisão humana necessária",
                     { "status" => qa_run.status })
      end

      def record_skip!(task, reason)
        return unless task

        Event.record!(
          project_id: task.project_id, task_id: task.id, source: "factory", event_type: "qa_skipped",
          summary: "Q.A. não iniciado: #{reason.to_s.truncate(140)}",
          payload: { "reason" => reason.to_s.truncate(500) }, occurred_at: Time.current
        )
      end

      # Move Testing → Revisão quando a prova está pronta e (se houver Q.A.) o
      # último Q.A. desta execução aprovou. Idempotente.
      def advance_if_ready!(task)
        task.reload
        return false unless task.status == "testing"
        return false if task.active_runs.exists?
        return false unless Factory::Proof.for(task).ready?

        needs_qa = enabled? && qa_agent(task).present?
        return false if needs_qa && !qa_approved_for_latest_work?(task)

        moved = task.with_lock do
          task.reload
          if task.status == "testing" && Factory::Proof.for(task).ready? && (!needs_qa || qa_approved_for_latest_work?(task))
            task.update!(status: "in_review")
            Event.record!(
              project_id: task.project_id, task_id: task.id, source: "factory", event_type: "qa_passed",
              summary: needs_qa ? "Prova pronta e Q.A. aprovou — tarefa em revisão" : "Prova pronta — tarefa em revisão",
              payload: { "qa" => needs_qa }, occurred_at: Time.current
            )
            true
          end
        end
        Runs::AutoReview.schedule!(task.reload) if moved
        moved
      end

      # O veredito de aprovação precisa ser de um Q.A. que revisou a execução
      # de trabalho mais recente — um Q.A. antigo não libera uma entrega nova.
      def qa_approved_for_latest_work?(task)
        work = latest_work_run(task)
        return false unless work

        task.runs.qa.where(reviewed_run_id: work.id, status: "completed", verdict: "approve").exists?
      end

      # Ação humana "Enviar para revisão" na tarefa (pula Q.A. pendente).
      def force_review!(task, reviewer: "humano")
        task.reload
        raise Error, "A tarefa precisa estar em testes (status atual: #{task.status_label})." unless task.status == "testing"
        raise Error, "Há uma execução ativa; aguarde ou interrompa antes de enviar para revisão." if task.active_runs.exists?
        raise Error, "Sem prova pronta: rode os checks antes de enviar para revisão." unless Factory::Proof.for(task).ready?

        task.with_lock do
          task.reload
          raise Error, "A tarefa saiu de testes (status atual: #{task.status_label})." unless task.status == "testing"

          task.update!(status: "in_review")
          Event.record!(
            project_id: task.project_id, task_id: task.id, source: "factory", event_type: "qa_passed",
            summary: "Enviada para revisão manualmente (#{reviewer})", payload: { "manual" => true }, occurred_at: Time.current
          )
        end
        Runs::AutoReview.schedule!(task.reload)
        true
      end

      private

      # Depois que o Q.A. aprova, os checks rodam de novo para executar também
      # os testes que o Fiscal porventura tenha adicionado/ajustado.
      def rerun_checks_after_qa!(task, qa_run)
        checks = task.checks.to_a
        return if checks.empty?

        queued = 0
        checks.each do |check|
          next unless check.enqueue!

          CheckExecutionJob.perform_later(check.id)
          queued += 1
        end
        return if queued.zero?

        record_event(qa_run, "qa_checks_rerun", "Checks reexecutados depois dos testes do Q.A. (#{queued})", { "checks" => queued })
      end

      def apply_verdict_to_task!(task, qa_run, decision, notes)
        new_status = decision == "reject" ? "rejected" : "changes_requested"
        task.with_lock do
          task.reload
          return unless task.status == "testing"

          task.update!(status: new_status, reviewer: "#{qa_run.agent.name} (Q.A.)",
                       review_notes: notes.presence || "Q.A. pediu ajustes.", reviewed_at: Time.current)
          Event.record!(
            project_id: task.project_id, task_id: task.id, run_id: qa_run.id, source: "factory",
            event_type: decision == "reject" ? "qa_rejected" : "qa_changes_requested",
            summary: "Q.A. (#{qa_run.agent.name}): #{Runs::AutoReview.verdict_label(decision)} — tarefa devolvida para ajustes",
            payload: { "verdict" => decision, "notes" => notes }, occurred_at: Time.current
          )
        end
      end

      def record_event(qa_run, type, summary, payload)
        task = qa_run&.task
        return unless task

        Event.record!(
          project_id: task.project_id, task_id: task.id, run_id: qa_run.id, source: "factory",
          event_type: type, summary: summary.to_s.truncate(200), payload: payload, occurred_at: Time.current
        )
      end
    end
  end
end
