class ChecksController < ApplicationController
  before_action :set_check, only: %i[run destroy]

  def create
    @task = Task.find(params[:task_id])
    check = @task.checks.new(check_params)
    if check.save
      @task.events.create!(
        source: "factory", event_type: "check_added",
        summary: "Check adicionado: #{check.name}", payload: { "check_id" => check.id, "command" => check.command },
        occurred_at: Time.current
      )
      redirect_to task_path(@task, anchor: "checks"), notice: "Check adicionado. Rode os checks para gerar evidências."
    else
      redirect_to task_path(@task, anchor: "checks"), alert: check.errors.full_messages.to_sentence
    end
  end

  def run
    if @check.enqueue!
      CheckExecutionJob.perform_later(@check.id)
      redirect_to task_path(@check.task_id, anchor: "checks"), notice: "Check “#{@check.name}” enfileirado."
    else
      redirect_to task_path(@check.task_id, anchor: "checks"), alert: "Check “#{@check.name}” já está em execução."
    end
  end

  def destroy
    task = @check.task
    @check.destroy!
    redirect_to task_path(task, anchor: "checks"), notice: "Check removido."
  end

  private

  def set_check
    @check = Check.find(params[:id])
  end

  def check_params
    params.require(:check).permit(:name, :command)
  end
end
