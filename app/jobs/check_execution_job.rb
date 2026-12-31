# Executa um Check (comando de verificação) e registra a evidência no check e na linha do tempo.
class CheckExecutionJob < ApplicationJob
  queue_as :default

  EVENT_TYPES = { "passed" => "check_passed", "failed" => "check_failed", "error" => "check_error" }.freeze

  def perform(check_id)
    check = Check.find_by(id: check_id)
    return unless check

    claimed = check.with_lock do
      check.reload
      next false unless check.status == "queued"

      check.update!(status: "running", ran_at: nil, exit_code: nil, output: nil, duration_ms: nil)
      true
    end
    return unless claimed

    result = Checks::Runner.call(check)
    check.update!(
      status: result.status, exit_code: result.exit_code, output: result.output,
      duration_ms: result.duration_ms, revision: result.revision, ran_at: Time.current
    )
    record_event!(check, result)
    task = check.task.reload
    moved = Runs::Qa.advance_if_ready!(task)
    Runs::AutoReview.schedule!(task) unless moved
    # Quando todos os checks terminam em Testando, o Q.A. entra em ação com
    # as evidências já coletadas (inclusive checks que falharam).
    Runs::Qa.schedule!(task) if task.testing? && !task.checks_live?
  rescue StandardError => e
    Rails.logger.error("[Check #{check_id}] #{e.class}: #{e.message}")
    if check
      check.update_columns(status: "error", output: "Erro interno ao executar o check: #{e.class}: #{e.message}", ran_at: Time.current)
      record_event!(check, Checks::Runner::Output.new(status: "error", exit_code: nil, output: e.message, duration_ms: nil, revision: nil))
      task = check.task.reload
      Runs::Qa.schedule!(task) if task.testing? && !task.checks_live?
    end
  end

  private

  def record_event!(check, result)
    event_type = EVENT_TYPES.fetch(result.status, "check_error")
    label = Check::STATUS_LABELS.fetch(result.status, result.status)
    Event.record!(
      project_id: check.task.project_id, task_id: check.task_id, source: "factory",
      event_type: event_type,
      summary: "Check “#{check.name}”: #{label}#{result.exit_code ? " (código #{result.exit_code})" : ''}",
      payload: {
        "check_id" => check.id, "status" => result.status, "exit_code" => result.exit_code,
        "duration_ms" => result.duration_ms, "revision" => result.revision
      },
      occurred_at: Time.current
    )
  end
end
