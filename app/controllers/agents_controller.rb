class AgentsController < ApplicationController
  before_action :set_agent, only: %i[show edit update]

  def show
    @project = @agent.project
    @runs = runs_for(@agent).recent.limit(12).to_a
    @latest_run = @runs.first
    @events = @latest_run ? @latest_run.events.includes(:run_agent).last(14) : []
    @tasks = @project.tasks.where(status: %w[open changes_requested rejected]).recent.limit(30)
    @leader = @project.leader
    @can_run = (@agent.leader? || @agent.role == "opencode") && @agent.opencode_agent.to_s != Runs::Qa::QA_AGENT_ID
  end

  def new
    @project = Project.find_by!(slug: params[:project_id]) if params[:project_id].present?
    @projects = Project.ordered
    @agent = Agent.new(
      project: @project || @projects.first, role: "opencode", engine: "opencode",
      opencode_agent: Setting.get("opencode_agent"), model: Setting.get("opencode_model")
    )
    load_opencode_options
  end

  def create
    project = Project.find(agent_params[:project_id])
    opencode_agent = agent_params[:opencode_agent].to_s.strip
    name = agent_params[:name].to_s.strip.presence || "OpenCode · #{opencode_agent}"
    @agent = Agent.new(
      project: project, name: name, role: "opencode", engine: "opencode",
      opencode_agent: opencode_agent, model: normalize_model(agent_params[:model]), description: agent_params[:description]
    )
    if @agent.save
      redirect_to agent_path(@agent), notice: "Agente OpenCode adicionado ao projeto #{project.name}."
    else
      @project = project
      @projects = Project.ordered
      load_opencode_options
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    @projects = Project.ordered
    load_opencode_options
  end

  def update
    attrs = { name: params[:agent][:name].to_s.strip.presence || @agent.name, description: params[:agent][:description] }
    if @agent.opencode?
      attrs[:opencode_agent] = params[:agent][:opencode_agent].to_s.strip if params[:agent][:opencode_agent].present?
      attrs[:model] = normalize_model(params[:agent][:model]) if params[:agent].key?(:model)
    end
    if @agent.update(attrs)
      redirect_to agent_path(@agent), notice: "Agente atualizado."
    else
      @projects = Project.ordered
      load_opencode_options
      render :edit, status: :unprocessable_entity
    end
  end

  private

  def set_agent
    @agent = Agent.includes(:project).find(params[:id])
  end

  def agent_params
    params.require(:agent).permit(:project_id, :name, :opencode_agent, :model, :description)
  end

  def runs_for(agent)
    if agent.leader? || agent.role == "opencode"
      agent.runs
    else
      Run.where(id: RunAgent.where(agent_id: agent.id).select(:run_id))
    end
  end

  def normalize_model(value)
    model = value.to_s.strip
    return nil if model.empty?
    return model if model.include?("/")

    "opencode/#{model}"
  end

  def load_opencode_options
    @opencode_agent_options = %w[pedreiro engenheiro arquiteto pintor fiscal build plan]
    @opencode_model_options = [ "opencode/deepseek-v4.1-flash-free", "opencode/big-pickle", "opencode/muse-ember-1.1-free" ]
    client = OpenCode::ServerManager.client
    agents = client.agents.select { |a| a["mode"] == "primary" && !a["hidden"] }
    @opencode_agent_options = agents.map { |a| a["id"] }.presence || @opencode_agent_options
    models = client.models.select { |m| %w[opencode opencode-go].include?(m["providerID"]) && m["type"] == "chat" && m["enabled"] != false }
    options = models.map { |m| "#{m['providerID']}/#{m['id']}" }.uniq
    @opencode_model_options = options.first(40).presence || @opencode_model_options
  rescue OpenCode::Client::Error, OpenCode::ServerManager::Error, StandardError
    # mantém as listas padrão quando o servidor OpenCode não está disponível
  end
end
