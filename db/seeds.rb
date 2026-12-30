# Seeds da Fábrica Lab.
#
# Sempre cria o projeto "Geral" com a equipe de obra: líder "Mestre de Obras",
# os agentes OpenCode Arquiteto, Engenheiro, Pintor, Pedreiro e Fiscal de Obras
# (Q.A.), e o subagente Servente de Pedreiro. Com SEED_DEMO=1 (ou `bin/rails db:seed -- --demo`)
# também cria projetos e tarefas de exemplo e roda execuções de simulação
# (mock) para popular a interface.
#
# É idempotente: pode rodar várias vezes sem duplicar registros.

demo = ENV["SEED_DEMO"] == "1" || ARGV.include?("--demo")

def seed_project!(attributes)
  Project.find_or_create_by!(slug: attributes[:slug]) do |project|
    project.assign_attributes(attributes)
  end
end

def seed_leader!(project, name:, description: nil)
  Agent.find_or_create_by!(project: project, slug: name.parameterize(separator: "_")) do |agent|
    agent.name = name
    agent.role = "leader"
    agent.engine = "supervised"
    agent.model = Setting.get("supervised_model")
    agent.description = description
    agent.position = 0
  end
end

CREW_MEMBERS = [
  {
    name: "Servente de Pedreiro", role: "worker", opencode_agent: "servente-de-pedreiro", position: 5,
    description: "Servente de Pedreiro: subagente de apoio dos Pedreiros (pesquisa, testes e tarefas repetitivas)."
  },
  {
    name: "Arquiteto", role: "opencode", opencode_agent: "arquiteto", position: 10,
    description: "Arquiteto: olha a engenharia de ponta a ponta (front e back), contratos, dados e trade-offs."
  },
  {
    name: "Engenheiro", role: "opencode", opencode_agent: "engenheiro", position: 11,
    description: "Engenheiro: cuida da engenharia backend — APIs, banco, jobs, integrações e testes."
  },
  {
    name: "Pintor", role: "opencode", opencode_agent: "pintor", position: 12,
    description: "Pintor: frontend e design; usa sempre a skill impeccable."
  },
  {
    name: "Pedreiro", role: "opencode", opencode_agent: "pedreiro", position: 13,
    description: "Pedreiro: dev full-stack sênior; implementa de ponta a ponta e pode apoiar-se no Servente de Pedreiro."
  },
  {
    name: "Fiscal de Obras", role: "opencode", opencode_agent: "fiscal", position: 14,
    description: "Fiscal de Obras (Q.A.): testa e revisa o código com ceticismo na estação Testando; pode criar/ajustar testes, não altera código de produção."
  }
].freeze

def seed_crew!(project, leader_name:, leader_description:)
  leader = seed_leader!(project, name: leader_name, description: leader_description)
  CREW_MEMBERS.each do |member|
    Agent.find_or_create_by!(project: project, slug: member[:name].parameterize(separator: "_")) do |agent|
      agent.name = member[:name]
      agent.role = member[:role]
      agent.engine = "opencode"
      agent.opencode_agent = member[:opencode_agent]
      agent.model = Setting.get("opencode_model")
      agent.description = member[:description]
      agent.position = member[:position]
    end
  end
  leader
end

def seed_task!(project, attributes)
  Task.find_or_create_by!(project: project, title: attributes[:title]) do |task|
    task.assign_attributes(attributes)
  end
end

geral = seed_project!(
  slug: "geral", name: "Geral", icon: "sparkles", color: "#6f8cff", position: 0,
  description: "Coordenação geral, pesquisas e experimentos da fábrica.",
  repo_url: "https://github.com/juuh42dias/software-factory-lab"
)
geral.update!(repo_url: "https://github.com/juuh42dias/software-factory-lab") if geral.repo_url.blank?
mestre = seed_crew!(
  geral,
  leader_name: "Mestre de Obras",
  leader_description: "Mestre de obras geral: coordena o plano, delega análises e consolida entregas."
)

if demo
  cafe = seed_project!(
    slug: "cafe-gelado", name: "Café Gelado", icon: "cart", color: "#ff9f4a", position: 1,
    description: "Landing page e oferta do café gelado artesanal do bairro."
  )
  encarregado = seed_crew!(
    cafe,
    leader_name: "Encarregado",
    leader_description: "Encarregado do Café Gelado: coordena o plano e delega análises."
  )

  portal = seed_project!(
    slug: "portal-do-cliente", name: "Portal do Cliente", icon: "layout", color: "#5fe3a1", position: 2,
    description: "Área logada de clientes: pedidos, faturas e suporte."
  )
  mestre_portal = seed_crew!(
    portal,
    leader_name: "Mestre de Obras",
    leader_description: "Mestre de obras do Portal do Cliente: coordena o plano e delega análises."
  )

  landing = seed_task!(
    cafe,
    title: "Landing page do café gelado",
    description: "Criar a página de vendas do café gelado artesanal: promessa, público, oferta e chamada para pedido no WhatsApp.",
    acceptance_criteria: "Promessa clara em uma frase\nPúblico-alvo e dores descritos\nOferta com combo café + pão de queijo\nChamada para ação no fim da página",
    priority: "high", agent: encarregado, branch: "feat/landing-cafe-gelado",
    status: "open"
  )
  if landing.checks.empty?
    landing.checks.create!(name: "Workspace acessível", command: "test -d . && echo 'workspace ok'")
    landing.checks.create!(name: "Estrutura de arquivos", command: "ls -la | head -20")
  end

  if landing.runs.empty? && Rails.env.development?
    result = Runs::Dispatcher.dispatch!(agent: encarregado, task: landing, mode: "mock", enqueue: false)
    RunJob.perform_now(result.run.id, "start")
  end

  cardapio = seed_task!(
    portal,
    title: "Cardápio digital no portal",
    description: "Exibir o cardápio atualizado do café com preços e disponibilidade, respeitando o design system do portal.",
    acceptance_criteria: "Lista carrega do arquivo JSON do workspace\nPreços formatados em reais\nEstado vazio quando não há itens",
    priority: "normal", agent: mestre_portal, status: "open"
  )
  if cardapio.checks.empty?
    cardapio.checks.create!(name: "Workspace acessível", command: "test -d . && echo 'workspace ok'")
  end

  puts "Demo: projetos Café Gelado e Portal do Cliente criados."
end

puts "Seeds ok: #{Project.count} projeto(s), #{Agent.count} agente(s), #{Task.count} tarefa(s)."
