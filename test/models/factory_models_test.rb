require "test_helper"

class FactoryModelsTest < ActiveSupport::TestCase
  test "project gera slug, valida workspace absoluto e extrai repositório GitHub" do
    project = Project.new(name: "Loja Nova", icon: "cart", color: "#ff9f4a")
    assert project.valid?
    assert_equal "loja-nova", project.slug

    project.workspace_path = "relativo/caminho"
    assert_not project.valid?
    assert_includes project.errors[:workspace_path].join, "absoluto"

    project.workspace_path = "/tmp/loja"
    assert project.valid?

    project.repo_url = "https://github.com/juuh42dias/software-factory-lab"
    assert_equal "juuh42dias/software-factory-lab", project.github_repo
    assert_equal "https://github.com/juuh42dias/software-factory-lab/issues", project.github_issues_url

    project.repo_url = "juuh42dias/supervised-agents.git"
    assert_equal "juuh42dias/supervised-agents", project.github_repo

    project.repo_url = "https://gitlab.com/org/repo"
    assert_not project.valid?
    assert_includes project.errors[:repo_url].join, "GitHub"
  end

  test "project usa workspace derivado do slug quando não define caminho" do
    project = create_project(slug: "loja-virtual")
    assert_equal File.join(Setting.workspace_root, "loja-virtual"), project.workspace_dir
    assert_equal "/tmp/meu-repo", create_project(workspace_path: "/tmp/meu-repo").workspace_dir
  end

  test "agents são ordenados com líder primeiro e validam engine opencode" do
    project = create_project
    worker = Agent.create!(project: project, name: "Pesquisador", role: "worker", engine: "supervised")
    opencode = create_opencode_agent(project)
    leader = create_leader(project, name: "Maestro")

    assert_equal [ leader, worker, opencode ], project.agents.reload.to_a
    assert_equal "Maestro · líder", leader.display_name
    assert leader.leader?
    assert opencode.opencode?

    invalid = Agent.new(project: project, name: "Sem agente", role: "opencode", engine: "opencode")
    assert_not invalid.valid?
    assert_includes invalid.errors[:opencode_agent].join, "obrigatório"
  end

  test "find_or_create_worker mapeia subagentes para a equipe de obra e reaproveita especialistas" do
    project = create_project
    worker = Agent.find_or_create_worker!(project: project, name: "Pesquisador")

    assert_equal "Servente de Pedreiro", worker.name
    assert_equal "pesquisador", worker.slug
    assert_equal "worker", worker.role
    assert_equal worker, Agent.find_or_create_worker!(project: project, name: "pesquisador")
    assert_equal worker, Agent.find_or_create_worker!(project: project, name: "redator"), "outro nome de apoio reutiliza o mesmo servente"
    assert_equal 1, project.agents.where(role: "worker").count

    arquiteto = Agent.create!(project: project, name: "Arquiteto", slug: "arquiteto", role: "opencode", engine: "opencode", opencode_agent: "arquiteto")
    assert_equal arquiteto, Agent.find_or_create_worker!(project: project, name: "Arquiteto")
  end

  test "find_or_create_worker normaliza nome e é idempotente" do
    project = create_project
    first = Agent.find_or_create_worker!(project: project, name: "Pesquisador Sênior!")
    second = Agent.find_or_create_worker!(project: project, name: "pesquisador_senior")
    assert_equal first.id, second.id
    assert_equal "pesquisador_senior", first.slug
    assert_equal "Pesquisador Sênior", first.name
    assert_equal "worker", first.role
  end

  test "task calcula critérios, transições e vínculo com issue" do
    project = create_project
    task = create_task(project, acceptance_criteria: "- Primeiro critério\n\n* Segundo critério\n[ ] Terceiro")
    assert_equal [ "Primeiro critério", "Segundo critério", "Terceiro" ], task.criteria_list
    assert task.can_transition_to?("running")
    assert_not task.can_transition_to?("approved")
    task.update!(status: "in_review")
    assert task.can_transition_to?("approved")
    assert_not task.can_transition_to?("running")

    task.update!(github_issue_number: 7, github_issue_state: "closed")
    assert task.github?
    assert task.github_issue_closed?
    duplicate = Task.new(project: project, title: "Outra", github_issue_number: 7)
    assert_not duplicate.valid?
  end

  test "task não aceita agente de outro projeto" do
    project = create_project
    other = create_project
    foreign_leader = create_leader(other)
    task = Task.new(project: project, title: "Tarefa", agent: foreign_leader)
    assert_not task.valid?
    assert_includes task.errors[:agent].join, "mesmo projeto"
  end

  test "setting faz merge com defaults e persiste valores" do
    assert_equal 3, Setting.get("supervised_max_restarts")
    Setting.set("supervised_max_restarts", 5)
    assert_equal 5, Setting.get("supervised_max_restarts")
    Setting.reset!("supervised_max_restarts")
    assert_equal 3, Setting.get("supervised_max_restarts")
    assert_includes Setting.all_values.keys, "supervised_capabilities"
    assert_equal [], Setting.get("supervised_capabilities")
  end

  test "run expõe status, duração e resumibilidade" do
    project = create_project
    leader = create_leader(project)
    task = create_task(project)
    run = create_run(task, leader, status: "interrupted", store_path: "/tmp/inexistente.sqlite3", store_run_id: "run_x")
    assert run.terminal?
    assert_not run.resumable?

    run.store_path = __FILE__
    assert run.resumable?

    run.update!(status: "completed", started_at: 2.seconds.ago, finished_at: Time.current, duration_ms: nil)
    assert_in_delta 2000, run.duration_ms, 400
    assert_equal "Simulação (mock)", run.provider_label
  end

  test "project expõe os acordos da obra com padrões e textos próprios" do
    project = create_project
    assert_equal Project::DEFAULT_DESIGN_PRINCIPLES, project.design_principles_text
    assert_equal Project::DEFAULT_PROJECT_GOALS, project.project_goals_text
    assert_equal Project::DEFAULT_EMPIRICAL_RESEARCH, project.empirical_research_text

    project.update!(design_principles: "Regra X")
    assert_equal "Regra X", project.design_principles_text
    assert_equal [ "Princípios de design", "Metas do projeto", "Pesquisa empírica" ], project.crew_rules.map { |rule| rule[:title] }

    invalid = Project.new(name: "X", design_principles: "a" * 4001)
    assert_not invalid.valid?
  end
test "pr_url precisa pertencer ao repositório GitHub do projeto" do
    project = create_project(repo_url: "https://github.com/juuh42dias/software-factory-lab")
    task = create_task(project, title: "PR")
    task.pr_url = "https://github.com/outro/repo/pull/1"
    assert_not task.valid?
    assert_includes task.errors[:pr_url].join, "repositório do projeto"

    task.pr_url = "https://github.com/juuh42dias/software-factory-lab/pull/42"
    assert task.valid?

    sem_repo = create_project
    outra = create_task(sem_repo, title: "Sem repo")
    outra.pr_url = "https://github.com/org/repo/pull/1"
    assert_not outra.valid?
    assert_includes outra.errors[:pr_url].join, "sem um repositório GitHub"
  end
end
