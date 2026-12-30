# Seeds da Fábrica Lab.
#
# Sempre cria o projeto "Geral" com o líder "Mestre de Obras" e um agente OpenCode "Pedreiro".
# Com SEED_DEMO=1 (ou `bin/rails db:seed -- --demo`) também cria projetos e tarefas
# de exemplo e roda execuções de simulação (mock) para popular a interface.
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

def seed_opencode_agent!(project, name:, opencode_agent:, model:, description: nil, position: 10)
  Agent.find_or_create_by!(project: project, slug: name.parameterize(separator: "_")) do |agent|
    agent.name = name
    agent.role = "opencode"
    agent.engine = "opencode"
    agent.opencode_agent = opencode_agent
    agent.model = model
    agent.description = description
    agent.position = position
  end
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
mestre = seed_leader!(geral, name: "Mestre de Obras", description: "Mestre de obras geral: planeja, delega e consolida entregas.")
seed_opencode_agent!(
  geral, name: "Pedreiro", opencode_agent: "build",
  model: Setting.get("opencode_model"),
  description: "Pedreiro (OpenCode): executa no workspace do projeto."
)

if demo
  cafe = seed_project!(
    slug: "cafe-gelado", name: "Café Gelado", icon: "cart", color: "#ff9f4a", position: 1,
    description: "Landing page e oferta do café gelado artesanal do bairro."
  )
  encarregado = seed_leader!(cafe, name: "Encarregado", description: "Encarregado do Café Gelado.")

  portal = seed_project!(
    slug: "portal-do-cliente", name: "Portal do Cliente", icon: "layout", color: "#5fe3a1", position: 2,
    description: "Área logada de clientes: pedidos, faturas e suporte."
  )
  engenheiro = seed_leader!(portal, name: "Engenheiro Civil", description: "Engenheiro civil do Portal do Cliente.")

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
    priority: "normal", agent: engenheiro, status: "open"
  )
  if cardapio.checks.empty?
    cardapio.checks.create!(name: "Workspace acessível", command: "test -d . && echo 'workspace ok'")
  end

  puts "Demo: projetos Café Gelado e Portal do Cliente criados."
end

puts "Seeds ok: #{Project.count} projeto(s), #{Agent.count} agente(s), #{Task.count} tarefa(s)."
