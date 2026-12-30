module ApplicationHelper
  NAV_ITEMS = [
    { key: :board, label: "Trabalho", path: :root_path, icon: "board", desc: "O fluxo: de A fazer a Concluído" },
    { key: :tasks, label: "Entregas", path: :tasks_path, icon: "branch", desc: "Lista de tarefas, checks e revisões" },
    { key: :factory, label: "Equipe", path: :factory_path, icon: "factory", desc: "Agentes da obra por projeto" },
    { key: :dashboard, label: "Painel", path: :dashboard_path, icon: "chart", desc: "Métricas e sinais da fábrica" },
    { key: :settings, label: "Ajustes", path: :settings_path, icon: "gear", desc: "Conexões, políticas e sobre" }
  ].freeze

  AGENT_TONES = {
    "working" => "working", "waiting" => "working", "done" => "done",
    "failed" => "failed", "interrupted" => "interrupted", "idle" => "idle"
  }.freeze

  RUN_TONES = {
    "queued" => "waiting", "running" => "working", "completed" => "done",
    "failed" => "failed", "interrupted" => "interrupted", "cancelled" => "idle"
  }.freeze

  TASK_TONES = {
    "open" => "idle", "running" => "working", "testing" => "info", "in_review" => "review",
    "changes_requested" => "warning", "approved" => "done", "deployed" => "done", "rejected" => "failed"
  }.freeze

  CHECK_TONES = {
    "pending" => "idle", "queued" => "waiting", "running" => "working",
    "passed" => "done", "failed" => "failed", "error" => "failed"
  }.freeze

  RUN_AGENT_TONES = {
    "pending" => "waiting", "waiting" => "waiting", "running" => "working",
    "completed" => "done", "failed" => "failed", "interrupted" => "interrupted"
  }.freeze

  TONE_ICONS = {
    "working" => "asterisk", "waiting" => "clock", "done" => "check-circle", "failed" => "x-circle",
    "interrupted" => "clock", "review" => "eye", "warning" => "alert-triangle", "idle" => "dot",
    "info" => "flask"
  }.freeze

  def nav_items = NAV_ITEMS
  def nav_path(item) = public_send(item[:path])

  def page_title(title = nil)
    if title.present?
      content_for(:title, "#{title} · Fábrica Lab")
      title
    else
      content_for?(:title) ? content_for(:title) : "Fábrica Lab — software factory experimental"
    end
  end

  def tone_for_agent_status(status) = AGENT_TONES.fetch(status.to_s, "idle")
  def tone_for_run_status(status) = RUN_TONES.fetch(status.to_s, "idle")
  def tone_for_task_status(status) = TASK_TONES.fetch(status.to_s, "idle")
  def tone_for_check_status(status) = CHECK_TONES.fetch(status.to_s, "idle")
  def tone_for_run_agent_status(status) = RUN_AGENT_TONES.fetch(status.to_s, "waiting")
  def tone_icon(tone) = TONE_ICONS.fetch(tone.to_s, "dot")

  def time_ago_pt(time)
    return "—" if time.blank?

    seconds = (Time.current - time).round
    return "agora" if seconds < 45
    return "há #{(seconds / 60.0).round.clamp(1, 59)} min" if seconds < 3600
    return "há #{(seconds / 3600.0).round} h" if seconds < 86_400
    if seconds < 7.days.to_i
      days = (seconds / 86_400.0).round
      return "há #{days} #{days == 1 ? 'dia' : 'dias'}"
    end

    time.in_time_zone.strftime("%d/%m/%Y")
  end

  def full_time_pt(time)
    time&.in_time_zone&.strftime("%d/%m/%Y %H:%M:%S")
  end

  def format_duration(ms)
    return "—" if ms.nil?

    ms = ms.to_i
    return "#{ms} ms" if ms < 1000

    seconds = ms / 1000.0
    return "#{format('%.1f', seconds).tr('.', ',')} s" if seconds < 60

    minutes = (seconds / 60).floor
    rest = (seconds % 60).round
    "#{minutes} min #{rest.to_s.rjust(2, '0')} s"
  end

  def format_number(number)
    number.to_i.to_s.reverse.scan(/\d{1,3}/).join(".").reverse
  end

  def format_percent(value)
    value.nil? ? "—" : "#{value.to_s.tr('.', ',')}%"
  end

  def format_cost(value)
    amount = value.to_f
    return "US$ 0" if amount.zero?

    digits = amount >= 0.01 ? 2 : 4
    "US$ #{format("%.#{digits}f", amount).tr('.', ',')}"
  end

  def github_href(url)
    value = url.to_s.strip
    value if value.match?(%r{\Ahttps://github\.com/[\w.-]+/[\w.-]+(?:/[^\s]*)?\z})
  end

  def event_icon_for(event)
    case event.tone
    when "success" then "check-circle"
    when "danger" then "x-circle"
    when "warning" then "alert-triangle"
    when "info" then "zap"
    else "dot"
    end
  end

  def agent_status_sentence(agent)
    case agent.status
    when "working" then "Trabalhando agora"
    when "waiting" then "Aguardando subagentes"
    when "done" then "Concluído"
    when "failed" then "Falhou"
    when "interrupted" then "Interrompido"
    else "Ocioso"
    end
  end

  def project_style(project)
    "color: #{project.color}"
  end

  # Papel curto do agente na obra, usado no formulário de despacho e nas fichas.
  def agent_crew_hint(agent)
    return "plano e análise (não edita o workspace)" if agent.leader?

    case agent.opencode_agent.to_s
    when "arquiteto" then "front + back"
    when "engenheiro" then "backend"
    when "pintor" then "frontend/design + impeccable"
    when "pedreiro" then "full-stack sênior"
    when "servente-de-pedreiro" then "apoio dos Pedreiros"
    when "fiscal" then "Q.A. cético · testes e revisão de código"
    else agent.description.presence || agent.engine_label
    end
  end

  # Frase-resumo da esteira (mesma lógica no Trabalho e no Painel).
  def station_answer(counts)
    review = counts["review"].to_i
    testing = counts["testing"].to_i
    building = counts["building"].to_i
    planned = counts["planned"].to_i
    deploy = counts["deploy"].to_i
    done = counts["done"].to_i

    main = if review.positive?
      "#{review} #{review == 1 ? 'entrega em revisão' : 'entregas em revisão'}"
    elsif deploy.positive?
      "#{deploy} #{deploy == 1 ? 'entrega pronta' : 'entregas prontas'} para deploy"
    elsif testing.positive?
      "#{testing} #{testing == 1 ? 'tarefa em testes' : 'tarefas em testes'} (Q.A.)"
    elsif building.positive?
      "#{building} #{building == 1 ? 'tarefa em construção' : 'tarefas em construção'} agora"
    elsif planned.positive?
      "#{planned} #{planned == 1 ? 'tarefa planejada' : 'tarefas planejadas'} para despachar"
    elsif done.positive?
      "#{done} #{done == 1 ? 'entrega implantada' : 'entregas implantadas'}"
    else
      "Nada na esteira agora"
    end

    rest = []
    rest << "#{deploy} para deploy" if deploy.positive? && review.positive?
    rest << "#{testing} em testes" if testing.positive? && (review.positive? || deploy.positive?)
    rest << "#{building} em construção" if building.positive? && (review.positive? || deploy.positive? || testing.positive?)
    rest << "#{planned} #{planned == 1 ? 'planejada' : 'planejadas'}" if planned.positive? && (review.positive? || deploy.positive? || testing.positive? || building.positive?)
    rest << "#{done} #{done == 1 ? 'implantada' : 'implantadas'}" if done.positive? && review.zero? && deploy.zero? && testing.zero? && building.zero? && planned.zero?
    { main: main, rest: rest }
  end

  # Confirmação antes de um deploy de produção (comando configurado no projeto
  # ou registro manual quando não há comando).
  def deploy_confirm_for(project)
    command = project.deploy_command.to_s.strip
    if command.present?
      "Executar o deploy de produção agora? Comando: #{command}. Isso roda no workspace do projeto e pode publicar em produção."
    else
      "Marcar esta entrega como implantada em produção? O projeto não tem comando de deploy configurado."
    end
  end

  def proof_icon_for(status)
    case status.to_sym
    when :ok then "check-circle"
    when :failed then "x-circle"
    when :pending then "clock"
    when :info then "git-pr"
    else "alert-triangle"
    end
  end

  def selected_agent_option(agent)
    if agent.leader?
      "#{agent.name} · líder (Equipe supervisionada)"
    elsif agent.role == "opencode"
      "#{agent.name} (agente OpenCode)"
    else
      "#{agent.name} · subagente (Equipe supervisionada)"
    end
  end
end
