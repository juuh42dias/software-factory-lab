module Runs
  # Revisão automática pelo líder do projeto (Mestre de Obras). Quando o
  # auto-approve está ligado e a prova fica pronta, agenda uma Run de revisão
  # (kind "review"). Se o veredito for APROVAR, aplica a aprovação (e o merge do
  # PR aberto, se configurado). Qualquer outro veredito deixa a decisão com uma
  # pessoa, com o parecer registrado na linha do tempo.
  class AutoReview
    REVIEWER_SUFFIX = "revisor automático".freeze

    class << self
      def enabled? = Setting.auto_approve_enabled?

      # Agenda a revisão se fizer sentido; seguro para chamar várias vezes.
      def schedule!(task)
        return false unless enabled?
        return false unless eligible?(task)

        AutoReviewJob.perform_later(task.id)
        true
      end

      def eligible?(task)
        return false unless task
        return false unless task.status == "in_review"
        return false unless Factory::Proof.for(task).ready?

        work_run = latest_work_run(task)
        return false unless work_run
        return false unless task.project.leader

        !task.runs.review.where(reviewed_run_id: work_run.id).exists?
      end

      def latest_work_run(task)
        task.runs.work.where(status: "completed").order(:created_at, :id).last
      end

      # Interpreta a resposta do revisor: a última linha VEREDITO: ... e o bloco
      # PARECER: ... (aceita markdown ao redor).
      def parse(text)
        raw = text.to_s
        verdict_line = raw.scan(/\*{0,2}\s*VEREDITO\s*\*{0,2}\s*[:\-–]\s*([^\n]+)/i).last&.first.to_s.strip
        { decision: normalize_verdict(verdict_line), notes: extract_notes(raw), verdict_token: verdict_line.presence }
      end

      def normalize_verdict(token)
        word = I18n.transliterate(token.to_s).downcase.gsub(/[^a-z]+/, " ").strip.split.first.to_s
        case word
        when "aprovar", "aprovado", "aprovo", "approve", "approved" then "approve"
        when "solicitar", "request", "mudancas", "mudanca" then "request_changes"
        when "rejeitar", "rejeitado", "reject", "rejected" then "reject"
        end
      end

      def extract_notes(raw)
        text = raw.to_s
        match = text.match(/PARECER\s*\*{0,2}\s*[:\-–]?\s*(.+)\z/im)
        note = match ? match[1] : text.gsub(/^.*VEREDITO.*$/i, "")
        note.to_s.gsub(/\A[\s*`_]+/, "").gsub(/\*{2,}/, "").strip.truncate(1_200, omission: "…").presence
      end

      def verdict_label(decision) = verdict_labels.fetch(decision.to_s, decision.to_s)

      # Chamado pelo Finalizer quando uma Run de revisão termina com sucesso.
      def apply!(review_run)
        task = review_run.task
        return if task.nil? || task.reload.status != "in_review"

        parsed = parse(review_run.result)
        decision = parsed[:decision].presence || "inconclusive"
        notes = parsed[:notes]
        review_run.update_columns(verdict: decision, verdict_notes: notes, updated_at: Time.current)

        case decision
        when "approve"
          approve!(review_run, task, notes)
        when "request_changes", "reject"
          record_event(review_run, "auto_review_not_approved",
                       "Revisão automática de #{review_run.agent.name}: #{verdict_label(decision)} — decisão humana necessária",
                       { "verdict" => decision, "notes" => notes })
        else
          record_event(review_run, "auto_review_inconclusive",
                       "Revisão automática de #{review_run.agent.name} sem veredito claro — decisão humana necessária",
                       { "verdict" => "inconclusive", "notes" => notes })
        end
      rescue StandardError => e
        if review_run&.task
          record_event(review_run, "auto_review_failed",
                       "Revisão automática não pôde ser aplicada: #{e.message.to_s.truncate(150)}",
                       { "error" => e.message.to_s.truncate(500) })
        end
        Rails.logger.warn("[AutoReview] run ##{review_run&.id}: #{e.class}: #{e.message}")
      end

      def review_failed!(review_run, reason = nil)
        text = reason.to_s.presence || review_run.error.to_s.presence || "a execução de revisão não terminou"
        record_event(review_run, "auto_review_failed",
                     "Revisão automática não concluída: #{text.truncate(140)} — decisão humana necessária",
                     { "status" => review_run.status, "error" => text.truncate(500) })
      end

      def record_skip!(task, reason)
        return unless task

        Event.record!(
          project_id: task.project_id, task_id: task.id, source: "factory", event_type: "auto_review_skipped",
          summary: "Revisão automática não iniciada: #{reason.to_s.truncate(150)}",
          payload: { "reason" => reason.to_s.truncate(500) }, occurred_at: Time.current
        )
      end

      private

      def verdict_labels
        { "approve" => "aprovada", "request_changes" => "solicitou mudanças", "reject" => "rejeitou", "inconclusive" => "inconclusiva" }
      end

      def approve!(review_run, task, notes)
        reviewer = "#{review_run.agent.name} (#{REVIEWER_SUFFIX})"
        final_notes = notes.presence || "Aprovada na revisão automática de #{review_run.agent.name}."
        Factory::TaskReview.call(task: task, decision: "approve", reviewer: reviewer, notes: final_notes)
        Event.record!(
          project_id: task.project_id, task_id: task.id, run_id: review_run.id, source: "factory",
          event_type: "auto_review_approved",
          summary: "Revisão automática aprovada por #{review_run.agent.name} — tarefa aprovada automaticamente",
          payload: { "verdict" => "approve", "notes" => notes, "review_run_id" => review_run.id },
          occurred_at: Time.current
        )
        ok, pr_message = Github::PullRequestMerge.merge_after_approval(task.reload)
        return if ok

        Event.record!(
          project_id: task.project_id, task_id: task.id, run_id: review_run.id, source: "factory",
          event_type: "pr_merge_failed", summary: pr_message.to_s.truncate(180),
          payload: { "error" => pr_message.to_s }, occurred_at: Time.current
        )
      end

      def record_event(review_run, type, summary, payload)
        task = review_run&.task
        return unless task

        Event.record!(
          project_id: task.project_id, task_id: task.id, run_id: review_run.id, source: "factory",
          event_type: type, summary: summary.to_s.truncate(200), payload: payload, occurred_at: Time.current
        )
      end
    end
  end
end
