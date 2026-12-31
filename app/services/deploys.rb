module Deploys
  class Error < StandardError; end

  ACTIVE_STATUSES = %w[deploying running].freeze

  module_function

  # Inicia o deploy de uma tarefa aprovada (coluna Deploy): com comando
  # configurado roda em background (DeployJob) e move para Concluído quando o
  # comando termina com sucesso; sem comando, registra deploy manual.
  def start!(task)
    task_id = task.id
    outcome = nil

    task.with_lock do
      task.reload
      raise Error, "Só é possível fazer deploy de uma tarefa aprovada (status atual: #{task.status_label})." unless task.status == "approved"
      raise Error, "Já existe um deploy em andamento para esta tarefa." if ACTIVE_STATUSES.include?(task.deploy_status)

      command = task.project.deploy_command.to_s.strip
      if command.empty?
        mark_deployed!(task, output: nil)
        Event.record!(
          project_id: task.project_id, task_id: task.id, source: "factory", event_type: "deploy_succeeded",
          summary: "Tarefa implantada (deploy manual registrado — projeto sem comando de deploy)",
          payload: { "manual" => true }, occurred_at: Time.current
        )
        outcome = :deployed
      else
        task.update_columns(deploy_status: "deploying", deploy_output: nil, updated_at: Time.current)
        Event.record!(
          project_id: task.project_id, task_id: task.id, source: "factory", event_type: "deploy_started",
          summary: "Deploy iniciado: #{command.truncate(90)}", payload: { "command" => command }, occurred_at: Time.current
        )
        outcome = :started
      end
    end

    DeployJob.perform_later(task_id) if outcome == :started
    outcome
  end

  def perform!(task)
    return unless task

    # Reivindica o deploy de forma atômica: só um job passa de "deploying" para
    # "running"; jobs duplicados/retardatários não executam o comando de novo.
    claimed = Task.where(id: task.id, status: "approved", deploy_status: "deploying")
                  .update_all(deploy_status: "running", updated_at: Time.current)
    return unless claimed == 1

    task.reload
    result = Runner.call(task)
    record_result!(task, result)
  end

  def record_result!(task, result)
    task.with_lock do
      task.reload
      return unless task.status == "approved" && task.deploy_status == "running"

      if result.success?
        mark_deployed!(task, output: result.output)
        Event.record!(
          project_id: task.project_id, task_id: task.id, source: "factory", event_type: "deploy_succeeded",
          summary: "Deploy concluído — tarefa implantada em produção",
          payload: { "exit_code" => result.exit_code, "duration_ms" => result.duration_ms }, occurred_at: Time.current
        )
      else
        task.update_columns(deploy_status: "failed", deploy_output: result.output, updated_at: Time.current)
        Event.record!(
          project_id: task.project_id, task_id: task.id, source: "factory", event_type: "deploy_failed",
          summary: "Deploy falhou#{result.exit_code ? " (código #{result.exit_code})" : ''}: #{task.project.deploy_command.to_s.truncate(70)}",
          payload: { "exit_code" => result.exit_code, "output" => result.output.to_s.truncate(500) }, occurred_at: Time.current
        )
      end
    end
  end

  # Deploy marcado como em andamento há mais que o timeout + folga (job perdido
  # em restart, por exemplo): falha a tarefa para permitir tentar de novo.
  def recover_stale!(now: Time.current)
    timeout = Setting.get("deploy_timeout").to_i.clamp(1, 7200)
    cutoff = now - (timeout + 60).seconds
    recovered = 0

    Task.where(status: "approved", deploy_status: ACTIVE_STATUSES).where("updated_at < ?", cutoff).find_each do |task|
      task.with_lock do
        task.reload
        next unless task.status == "approved" && ACTIVE_STATUSES.include?(task.deploy_status)

        output = "O deploy não terminou dentro do tempo esperado (#{timeout + 60}s). " \
                 "Nenhum processo de deploy foi encontrado; tente novamente."
        task.update_columns(deploy_status: "failed", deploy_output: output, updated_at: Time.current)
        Event.record!(
          project_id: task.project_id, task_id: task.id, source: "factory", event_type: "deploy_failed",
          summary: "Deploy marcado como falho por inatividade (job não concluiu a tempo)",
          payload: { "stale" => true, "output" => output.truncate(500) }, occurred_at: Time.current
        )
        recovered += 1
      end
    end
    recovered
  end

  def active?(task) = ACTIVE_STATUSES.include?(task.deploy_status)

  def mark_deployed!(task, output:)
    task.update_columns(status: "deployed", deploy_status: "deployed", deployed_at: Time.current,
                        deploy_output: output.to_s.presence, updated_at: Time.current)
  end
end
