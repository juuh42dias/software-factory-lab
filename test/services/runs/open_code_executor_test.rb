require "test_helper"

class Runs::OpenCodeExecutorTest < ActiveSupport::TestCase
  class FakeClient
    attr_reader :prompts, :replies, :interrupted, :created_sessions, :permission_replies

    def initialize(script, outcome: "succeeded", error: nil, pending_permissions: [])
      @script = script
      @outcome = outcome
      @error = error
      @index = 0
      @prompts = []
      @replies = []
      @interrupted = []
      @created_sessions = []
      @session_reads = 0
      @pending_permissions = pending_permissions
      @permission_replies = []
    end

    def create_session(**kwargs)
      @created_sessions << kwargs
      { "id" => "ses_test_1", "agent" => kwargs[:agent], "title" => kwargs[:title] }
    end

    def prompt(session_id, text:, resume: true)
      @prompts << { session_id: session_id, text: text, resume: resume }
      { "id" => "msg_user" }
    end

    def messages(_session_id)
      list = @script[[ @index, @script.size - 1 ].min]
      @index += 1
      list
    end

    def session(_session_id)
      @session_reads += 1
      { "id" => "ses_test_1", "outcome" => @outcome, "tokens" => { "input" => 120, "output" => 30, "reasoning" => 5 }, "cost" => 0.002 }
    end

    def permissions(_session_id)
      pending = @pending_permissions
      @pending_permissions = []
      pending
    end

    def reply_permission(session_id, request_id, decision:, message: nil)
      @permission_replies << { session_id: session_id, request_id: request_id, decision: decision, message: message }
    end

    def interrupt(session_id)
      @interrupted << session_id
      true
    end
  end

  setup do
    @project = create_project
    @agent = create_opencode_agent(@project)
    @task = create_task(@project)
  end

  def build_run(overrides = {})
    create_run(@task, @agent, {
      engine: "opencode", provider: "opencode", model: "opencode/deepseek-v4.1-flash-free",
      config: { "opencode_agent" => "build", "timeout" => 60 }
    }.merge(overrides))
  end

  def success_messages
    base = (Time.current.to_f * 1000).to_i
    [
      { "type" => "idle", "id" => "msg_idle", "time" => { "created" => base + 7_000 }, "outcome" => "succeeded" },
      { "type" => "assistant", "id" => "msg_a1", "time" => { "created" => base + 6_000 },
        "model" => { "id" => "deepseek-v4.1-flash-free", "providerID" => "opencode" }, "finish" => "stop",
        "content" => [
          { "type" => "tool", "id" => "part_1", "name" => "read", "state" => { "status" => "completed", "input" => { "filePath" => "README.md" }, "content" => [ { "type" => "text", "text" => "conteúdo do readme" } ] } },
          { "type" => "text", "text" => "Li o README e resumi o projeto." }
        ] },
      { "type" => "user", "id" => "msg_u1", "time" => { "created" => base + 5_000 }, "text" => "Resuma o projeto" }
    ]
  end

  test "cria sessão, envia prompt, espelha mensagens/ferramentas e conclui a tarefa" do
    client = FakeClient.new([ success_messages ])
    run = build_run

    finished = Runs::OpenCodeExecutor.new(run, client: client, sleeper: ->(_) { }).start!.reload

    assert_equal "completed", finished.status
    assert_equal "Li o README e resumi o projeto.", finished.result
    assert_equal "ses_test_1", finished.opencode_session_id
    assert_equal "testing", @task.reload.status, "execução de trabalho conclui em Testando (Q.A.)"
    assert_equal "done", @agent.reload.status

    session_args = client.created_sessions.first
    assert_equal "build", session_args[:agent]
    assert_equal({ providerID: "opencode", id: "deepseek-v4.1-flash-free" }, session_args[:model])
    permissions = session_args[:permissions]
    assert_equal({ action: "*", resource: "*", effect: "allow" }, permissions.first)
    assert_includes permissions, { action: "external_directory", resource: "*", effect: "deny" }
    assert_includes permissions, { action: "shell", resource: "*", effect: "deny" }, "shell deve ser negado por padrão"
    assert_includes permissions, { action: "read", resource: "*.env", effect: "deny" }
    assert_includes permissions, { action: "webfetch", resource: "*", effect: "deny" }
    assert_equal 1, client.prompts.size
    assert_equal "Objetivo de teste", client.prompts.first[:text]
    assert_equal "ses_test_1", client.prompts.first[:session_id]

    run_agent = finished.run_agents.sole
    assert_equal "opencode", run_agent.role
    assert_equal "completed", run_agent.status
    assert_equal 1, run_agent.step
    assert_equal "Li o README e resumi o projeto.", run_agent.result

    events = finished.events.chronological.to_a
    assert_equal %w[session_started prompt_sent tool_called assistant_message session_idle],
                 events.select { |event| event.source == "opencode" }.map(&:event_type)
    assert_equal %w[run_started run_completed], events.select { |event| event.source == "factory" }.map(&:event_type)
    tool_event = events.find { |event| event.event_type == "tool_called" }
    assert_equal "read", tool_event.payload["name"]
    assert_equal "README.md", tool_event.payload["input"]
    assert_includes tool_event.payload["output"], "conteúdo do readme"
    assert_equal "Li o README e resumi o projeto.", events.find { |event| event.event_type == "assistant_message" }.text
    assert_equal 120 + 30 + 5, finished.usage.dig("tokens", "input").to_i + finished.usage.dig("tokens", "output").to_i + finished.usage.dig("tokens", "reasoning").to_i
    assert_in_delta 0.002, finished.usage["cost"]
  end

  test "sessão com falha marca run e agente como falhos e devolve a tarefa para a fila" do
    client = FakeClient.new(
      [ [ { "type" => "idle", "id" => "msg_idle", "time" => { "created" => 5_000 }, "outcome" => "failed", "error" => { "message" => "modelo indisponível" } } ] ],
      outcome: "failed"
    )
    run = build_run

    finished = Runs::OpenCodeExecutor.new(run, client: client, sleeper: ->(_) { }).start!.reload

    assert_equal "failed", finished.status
    assert_includes finished.error, "modelo indisponível"
    assert_equal "open", @task.reload.status
    assert_equal "failed", @agent.reload.status
    assert_equal "failed", finished.run_agents.sole.status
    assert_includes finished.events.pluck(:event_type), "run_failed"
  end

  test "respeita o timeout, interrompe a sessão e deixa a execução interrompida" do
    client = FakeClient.new([ [ { "type" => "user", "id" => "msg_u1", "time" => { "created" => 1_000 }, "text" => "oi" } ] ])
    run = build_run(config: { "opencode_agent" => "build", "timeout" => 30 })
    base = Time.current
    ticks = 0
    clock = -> { ticks += 1; base + (ticks * 20) }

    finished = Runs::OpenCodeExecutor.new(run, client: client, sleeper: ->(_) { }, clock: clock).start!.reload

    assert_equal "interrupted", finished.status
    assert_includes finished.error, "Tempo limite"
    assert_equal [ "ses_test_1" ], client.interrupted
    assert_equal "open", @task.reload.status
    assert_equal "interrupted", @agent.reload.status
    assert_equal 1, finished.events.where(event_type: "run_interrupted").count
  end

  test "watch retoma o acompanhamento de uma sessão existente e finaliza" do
    client = FakeClient.new([ success_messages ])
    run = build_run(status: "running", opencode_session_id: "ses_test_1", started_at: 5.seconds.ago)

    finished = Runs::OpenCodeExecutor.new(run, client: client, sleeper: ->(_) { }).watch!.reload

    assert_equal "completed", finished.status
    assert_equal 0, client.created_sessions.size
    assert_equal 0, client.prompts.size
    assert_equal "Li o README e resumi o projeto.", finished.result
  end
  test "nega pedidos de permissão pendentes (ask) em vez de aprovar automaticamente" do
    busy = [ { "type" => "user", "id" => "msg_u1", "time" => { "created" => 1_000 }, "text" => "oi" } ]
    client = FakeClient.new([ busy, busy, success_messages ],
                            pending_permissions: [ { "id" => "per_1", "action" => "read", "resources" => [ "segredo.txt" ] } ])
    run = build_run

    finished = Runs::OpenCodeExecutor.new(run, client: client, sleeper: ->(_) { }).start!.reload

    assert_equal "completed", finished.status
    reply = client.permission_replies.sole
    assert_equal "per_1", reply[:request_id]
    assert_equal "reject", reply[:decision]
    assert_includes reply[:message], "Aprovação automática desabilitada"
    event = finished.events.where(event_type: "permission_rejected").sole
    assert_includes event.summary, "read"
    assert_includes event.summary, "segredo.txt"
  end

  test "Pedreiro recebe permissão para acionar o subagente servente-de-pedreiro" do
    pedreiro = create_opencode_agent(@project, name: "Pedreiro", opencode_agent: "pedreiro")
    client = FakeClient.new([ success_messages ])
    run = build_run(agent: pedreiro, config: { "opencode_agent" => "pedreiro", "timeout" => 60 })

    Runs::OpenCodeExecutor.new(run, client: client, sleeper: ->(_) { }).start!

    permissions = client.created_sessions.first[:permissions]
    assert_includes permissions, { action: "subagent", resource: "servente-de-pedreiro", effect: "allow" }
    assert_includes permissions, { action: "subagent", resource: "*", effect: "deny" }
    assert_equal "pedreiro", client.created_sessions.first[:agent]
  end

  test "Engenheiro não recebe permissão de subagente" do
    engenheiro = create_opencode_agent(@project, name: "Engenheiro", opencode_agent: "engenheiro")
    client = FakeClient.new([ success_messages ])
    run = build_run(agent: engenheiro, config: { "opencode_agent" => "engenheiro", "timeout" => 60 })

    Runs::OpenCodeExecutor.new(run, client: client, sleeper: ->(_) { }).start!

    permissions = client.created_sessions.first[:permissions]
    assert_not_includes permissions, { action: "subagent", resource: "servente-de-pedreiro", effect: "allow" }
  end

  test "respeita o ajuste que libera shell nas sessões OpenCode" do
    Setting.set("opencode_allow_shell", true)
    client = FakeClient.new([ success_messages ])
    run = build_run

    Runs::OpenCodeExecutor.new(run, client: client, sleeper: ->(_) { }).start!

    permissions = client.created_sessions.first[:permissions]
    allow_shell = permissions.index { |rule| rule[:action] == "shell" && rule[:resource] == "*" && rule[:effect] == "allow" }
    deny_sudo = permissions.index { |rule| rule[:action] == "shell" && rule[:resource] == "sudo *" && rule[:effect] == "deny" }
    assert allow_shell.present?, "shell deve ser liberado quando o ajuste está ativo"
    assert_operator deny_sudo, :>, allow_shell, "comandos perigosos continuam negados depois do allow"
  ensure
    Setting.reset!("opencode_allow_shell")
  end
end
