module Deploys
  class Error < StandardError; end

  module_function

  # Inicia o deploy de uma tarefa aprovada (coluna Deploy): com comando
  # configurado no projeto roda em background (DeployJob) e move para Concluído
  # quando o comando termina com sucesso; sem comando, registra deploy manual.
  def start!(task)
    task.reload
    raise Error, "Só é possível fazer deploy de uma tarefa aprovada (status atual: #{task.status_label})." unless task.status == "approved"
    raise Error, "Já existe um deploy em andamento para esta tarefa." if task.deploy_status == "deploying"

    command = task.project.deploy_command.to_s.strip
    if command.empty?
      mark_deployed!(task, output: nil)
      Event.record!(
        project_id: task.project_id, task_id: task.id, source: "factory", event_type: "deploy_succeeded",
        summary: "Tarefa implantada (deploy manual registrado — projeto sem comando de deploy)",
        payload: { "manual" => true }, occurred_at: Time.current
      )
      return :deployed
    end

    task.update_columns(deploy_status: "deploying", deploy_output: nil, updated_at: Time.current)
    Event.record!(
      project_id: task.project_id, task_id: task.id, source: "factory", event_type: "deploy_started",
      summary: "Deploy iniciado: #{command.truncate(90)}", payload: { "command" => command }, occurred_at: Time.current
    )
    DeployJob.perform_later(task.id)
    :started
  end

  def perform!(task)
    return unless task
    task.reload
    return unless task.status == "approved" && task.deploy_status == "deploying"

    result = Runner.call(task)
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

  def mark_deployed!(task, output:)
    task.update_columns(status: "deployed", deploy_status: "deployed", deployed_at: Time.current,
                        deploy_output: output.to_s.presence, updated_at: Time.current)
  end
end
