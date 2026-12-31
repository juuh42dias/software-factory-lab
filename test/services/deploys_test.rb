require "test_helper"

class DeploysTest < ActiveSupport::TestCase
  setup do
    @task = nil
  end

  def with_workspace(command:)
    with_temp_dir do |dir|
      project = create_project(name: "App", workspace_path: dir, deploy_command: command)
      @task = create_task(project, title: "Entregar recurso", status: "approved", reviewer: "Ana", reviewed_at: Time.current)
      yield dir, project
    end
  end

  test "executa o comando de deploy no workspace e move a tarefa para Concluído" do
    with_workspace(command: "printf 'deploy feito\\n' && printf ok > publicado.txt") do |dir|
      assert_enqueued_with(job: DeployJob, args: [ @task.id ]) do
        assert_equal :started, Deploys.start!(@task)
      end

      @task.reload
      assert_equal "approved", @task.status, "só vai para Concluído quando o comando termina"
      assert_equal "deploying", @task.deploy_status
      assert_includes @task.events.pluck(:event_type), "deploy_started"

      Deploys.perform!(@task)

      @task.reload
      assert_equal "deployed", @task.status
      assert_equal "deployed", @task.deploy_status
      assert_not_nil @task.deployed_at
      assert_includes @task.deploy_output, "deploy feito"
      assert_equal "ok", File.read(File.join(dir, "publicado.txt"))
      last = @task.events.order(:id).last
      assert_equal "deploy_succeeded", last.event_type
      assert_equal 0, last.payload["exit_code"]
    end
  end

  test "sem comando configurado registra o deploy manual" do
    with_workspace(command: nil) do
      assert_no_enqueued_jobs only: DeployJob do
        assert_equal :deployed, Deploys.start!(@task)
      end

      @task.reload
      assert_equal "deployed", @task.status
      assert_equal "deployed", @task.deploy_status
      assert_not_nil @task.deployed_at
      assert_nil @task.deploy_output
      last = @task.events.order(:id).last
      assert_equal "deploy_succeeded", last.event_type
      assert_equal true, last.payload["manual"]
    end
  end

  test "falha no comando mantém a tarefa em Deploy com a saída e permite tentar de novo" do
    with_workspace(command: "echo 'quebrou o build' >&2; exit 3") do |_dir, project|
      Deploys.start!(@task)
      Deploys.perform!(@task)

      @task.reload
      assert_equal "approved", @task.status
      assert_equal "failed", @task.deploy_status
      assert_includes @task.deploy_output, "quebrou o build"
      last = @task.events.order(:id).last
      assert_equal "deploy_failed", last.event_type
      assert_equal 3, last.payload["exit_code"]

      project.update!(deploy_command: "echo agora foi")
      assert_equal :started, Deploys.start!(@task.reload)
      Deploys.perform!(@task)
      assert_equal "deployed", @task.reload.status
    end
  end

  test "recusa tarefa não aprovada e deploy já em andamento" do
    project = create_project
    reviewing = create_task(project, status: "in_review")
    error = assert_raises(Deploys::Error) { Deploys.start!(reviewing) }
    assert_includes error.message, "aprovada"

    approved = create_task(project, status: "approved", reviewer: "Ana", reviewed_at: Time.current, deploy_status: "deploying")
    error = assert_raises(Deploys::Error) { Deploys.start!(approved) }
    assert_includes error.message, "andamento"
  end

  test "respeita o timeout do deploy e mata o processo" do
    Setting.set("deploy_timeout", 1)
    with_workspace(command: "sleep 5") do
      Deploys.start!(@task)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      Deploys.perform!(@task)
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

      @task.reload
      assert_equal "approved", @task.status
      assert_equal "failed", @task.deploy_status
      assert_includes @task.deploy_output, "Tempo limite de 1s excedido"
      assert_operator elapsed, :<, 4.5
    end
  ensure
    Setting.reset!("deploy_timeout")
  end
test "job duplicado não executa o comando duas vezes" do
    with_workspace(command: "echo deploy >> execucoes.txt") do |dir|
      Deploys.start!(@task)
      Deploys.perform!(@task)
      Deploys.perform!(@task)

      assert_equal 1, File.readlines(File.join(dir, "execucoes.txt")).size
      assert_equal "deployed", @task.reload.status
    end
  end

  test "recupera deploy preso em deploying/running após o timeout e permite tentar de novo" do
    with_workspace(command: "echo ok") do |_dir, project|
      Deploys.start!(@task)
      @task.update_columns(deploy_status: "running", updated_at: 2.hours.ago)

      assert_equal 1, Deploys.recover_stale!
      @task.reload
      assert_equal "approved", @task.status
      assert_equal "failed", @task.deploy_status
      assert_includes @task.deploy_output, "não terminou dentro do tempo esperado"
      assert_equal "deploy_failed", @task.events.order(:id).last.event_type

      project.update!(deploy_command: "echo recuperado")
      assert_equal :started, Deploys.start!(@task.reload)
      Deploys.perform!(@task)
      assert_equal "deployed", @task.reload.status
    end
  end

  test "estado running também bloqueia novo start e conta como deploy ativo" do
    with_workspace(command: "echo ok") do
      Deploys.start!(@task)
      @task.update_columns(deploy_status: "running")
      assert Deploys.active?(@task)
      error = assert_raises(Deploys::Error) { Deploys.start!(@task.reload) }
      assert_includes error.message, "andamento"
    end
  end
end
