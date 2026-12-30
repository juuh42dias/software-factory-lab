class Event < ApplicationRecord
  SOURCES = %w[factory supervised opencode].freeze

  # Rótulos curtos em pt-BR para os eventos exibidos na linha do tempo.
  LABELS = {
    # ciclo de vida da fábrica
    "task_created" => "Tarefa criada",
    "task_updated" => "Tarefa atualizada",
    "run_queued" => "Execução enfileirada",
    "run_started" => "Execução iniciada",
    "run_resumed" => "Execução retomada",
    "run_interrupted" => "Execução interrompida",
    "run_halted" => "Execução pausada",
    "run_cancelled" => "Execução cancelada",
    "run_completed" => "Execução concluída",
    "run_failed" => "Execução falhou",
    "review_approved" => "Revisão: aprovada",
    "review_changes_requested" => "Revisão: mudanças solicitadas",
    "review_rejected" => "Revisão: rejeitada",
    "check_added" => "Check adicionado",
    "check_queued" => "Check enfileirado",
    "check_passed" => "Check passou",
    "check_failed" => "Check falhou",
    "check_error" => "Check com erro",
    "pr_synced" => "Pull request sincronizado",
    "github_issue_closed" => "Issue fechada no GitHub",
    "github_issue_created" => "Issue criada no GitHub",
    "workspace_cloned" => "Repositório clonado",
    "workspace_pulled" => "Workspace atualizado (git pull)",
    "task_reopened" => "Tarefa devolvida para a fila",
    # revisão automática, Q.A. e deploy
    "auto_review_queued" => "Revisão automática enfileirada",
    "auto_review_approved" => "Revisão automática aprovada",
    "auto_review_not_approved" => "Revisão automática não aprovada",
    "auto_review_inconclusive" => "Revisão automática inconclusiva",
    "auto_review_failed" => "Revisão automática falhou",
    "auto_review_skipped" => "Revisão automática não iniciada",
    "pr_merge_failed" => "Merge do PR falhou",
    "qa_queued" => "Q.A. enfileirado",
    "qa_approved" => "Q.A. aprovou",
    "qa_inconclusive" => "Q.A. sem veredito claro",
    "qa_failed" => "Q.A. falhou",
    "qa_skipped" => "Q.A. não iniciado",
    "qa_passed" => "Tarefa aprovada nos testes",
    "qa_checks_rerun" => "Checks reexecutados pelo Q.A.",
    "qa_changes_requested" => "Q.A.: mudanças solicitadas",
    "qa_rejected" => "Q.A.: rejeitada",
    "deploy_started" => "Deploy iniciado",
    "deploy_succeeded" => "Deploy concluído",
    "deploy_failed" => "Deploy falhou",
    # runtime supervisionado (supervised-agents)
    "run_created" => "Execução criada no runtime",
    "agent_created" => "Agente criado no runtime",
    "shutdown_requested" => "Desligamento solicitado",
    "supervisor_spawned" => "Líder iniciado",
    "subagent_created" => "Subagente criado",
    "subagent_spawned" => "Subagente iniciado",
    "llm_requested" => "Chamando o modelo",
    "llm_responded" => "Resposta do modelo",
    "tool_executed" => "Nota registrada",
    "capability_executed" => "Capacidade executada",
    "tool_rejected" => "Ferramenta rejeitada",
    "delegate_resolved" => "Delegação resolvida",
    "subagent_completed" => "Subagente concluiu",
    "subagent_failed" => "Subagente falhou",
    "subagent_crashed" => "Subagente caiu",
    "subagent_restart_scheduled" => "Reinício do subagente agendado",
    "signal_received" => "Sinal recebido",
    "signal_interrupt" => "Interrupção enviada",
    "supervisor_crashed" => "Líder caiu",
    "supervisor_restart_scheduled" => "Reinício do líder agendado",
    "supervisor_restart_budget_exhausted" => "Orçamento de reinícios esgotado",
    "run_supervisor_crashed" => "Supervisor de topo caiu",
    "run_supervisor_restart_scheduled" => "Supervisor de topo reagendado",
    "agent_selected" => "Agente selecionado",
    "model_selected" => "Modelo selecionado",
    # sessão OpenCode
    "session_started" => "Sessão OpenCode criada",
    "prompt_sent" => "Prompt enviado",
    "assistant_message" => "Resposta do agente",
    "tool_called" => "Ferramenta do OpenCode",
    "session_idle" => "Sessão ociosa",
    "permission_rejected" => "Permissão negada (regra da sessão)",
    "permission_auto_approved" => "Permissão aprovada automaticamente"
  }.freeze

  belongs_to :project, optional: true
  belongs_to :task, optional: true
  belongs_to :run, optional: true
  belongs_to :run_agent, optional: true

  validates :event_type, presence: true
  validates :source, inclusion: { in: SOURCES }
  validates :occurred_at, presence: true

  scope :chronological, -> { order(:occurred_at, :id) }
  scope :recent_first, -> { order(occurred_at: :desc, id: :desc) }

  def label = LABELS.fetch(event_type, event_type.humanize)

  def tone
    case event_type
    when /failed|error|crashed|rejected|exhausted|not_approved/ then "danger"
    when /restart|interrupt|shutdown|signal|halt|changes_requested|inconclusive|skipped/ then "warning"
    when /completed|passed|approved|resolved|executed|cloned|pulled|succeeded/ then "success"
    when /llm|tool|prompt|assistant|spawned|started|created|queued/ then "info"
    else "neutral"
    end
  end

  # Detalhe curto e legível para a linha do tempo.
  def detail
    parts = []
    parts << "geração #{payload['generation']}" if payload["generation"].present? && payload["generation"].to_i > 1
    parts << "passo #{payload['step']}" if payload["step"].present?
    parts << "tentativa #{payload['attempt']}/#{payload['max_restarts']}" if payload["attempt"].present?
    if payload["tool_calls"].is_a?(Array) && payload["tool_calls"].any?
      parts << "ferramentas: #{payload['tool_calls'].join(', ')}"
    end
    parts << payload["capability"] if payload["capability"].present?
    parts << "origem: #{payload['source']}" if payload["source"].present?
    parts << payload["reason"].to_s.truncate(140) if payload["reason"].present?
    parts << payload["error"].to_s.truncate(160) if payload["error"].present?
    parts.join(" · ").presence
  end

  def self.record!(attributes)
    create!({ source: "factory", occurred_at: Time.current }.merge(attributes))
  end
end
