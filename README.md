# Fábrica Lab

[![CI](https://github.com/juuh42dias/software-factory-lab/actions/workflows/ci.yml/badge.svg)](https://github.com/juuh42dias/software-factory-lab/actions/workflows/ci.yml)
![Rails](https://img.shields.io/badge/Rails-8.1-CC0000?logo=rubyonrails&logoColor=white)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-17-4169E1?logo=postgresql&logoColor=white)
![Ruby](https://img.shields.io/badge/Ruby-4.0-CC342D?logo=ruby&logoColor=white)
![Status](https://img.shields.io/badge/status-experimental-FF9F4A)
![License](https://img.shields.io/badge/license-MIT-5FE3A1)

> **Projeto experimental para estudo.** Sem garantias de produção nem isolamento por container. O acesso pode ser protegido por HTTP Basic opcional (`FACTORY_AUTH_USER` / `FACTORY_AUTH_PASSWORD`); o agente OpenCode roda com permissões restritas por sessão (sem shell por padrão). Use apenas em máquina e repositórios de teste. Veja [`SECURITY.md`](SECURITY.md).

Uma **software factory experimental** em Ruby on Rails para **visualizar e gerenciar o trabalho de agentes de IA**: intake de tarefas (manual ou issues do GitHub) → definição de trabalho → execução supervisionada com checkpoints → verificação com evidências → **aceite humano** → acompanhamento.

O desenho parte de duas leituras: [What Is an AI Software Factory?](https://encore.dev/articles/what-is-an-ai-software-factory) (Encore) e [What is an AI software factory?](https://vercel.com/i/what-is-an-ai-software-factory) (Vercel). A esteira ao redor do agente — escopo, permissões, verificação, aceite e recuperação — é tratada como parte do produto, não como detalhe.

A usabilidade segue os conceitos públicos de **Lauren Tan** sobre software factories ([Superbash](https://www.superbash.ai/articles/lauren-tan-software-factory-3-skills/), [All Code Is Slop (Except Mine)](https://ai.engineer/talks/O_zcc6Xl12g-all-code-is-slop-except-mine)): **uma esteira de cinco estações** (Planejado → Construindo → Provando → Precisa de você → Entregue) em que o humano só olha **Precisa de você**, a regra **"sem prova, sem entrega"** (execução com resultado + checks passando) e **três acordos em texto por projeto** (princípios de design, metas e pesquisa empírica) injetados em todo prompt.

<p align="center">
  <img src="docs/screenshots/trabalho-mobile.png" width="300" alt="Tela Trabalho no mobile: Precisa de você em primeiro, seguido das outras estações" />
  &nbsp;&nbsp;
  <img src="docs/screenshots/trabalho.png" width="760" alt="Tela Trabalho no desktop: as cinco estações da esteira com Precisa de você em destaque" />
</p>

## Sumário

- [O que dá para fazer](#o-que-dá-para-fazer)
- [Dois motores de execução](#dois-motores-de-execução)
- [Teste real com o mini projeto](#teste-real-com-o-mini-projeto)
- [Arquitetura](#arquitetura)
- [Começando](#começando)
- [Como usar](#como-usar)
- [Testes e qualidade](#testes-e-qualidade)
- [Segurança, limites e não-objetivos](#segurança-limites-e-não-objetivos)
- [Documentos e referências](#documentos-e-referências)

## O que dá para fazer

- **Trabalho** (`/`, antigo `/quadro`): a esteira em **cinco estações** — **Planejado** (abertas + devolvidas), **Construindo** (execução rodando), **Provando** (em revisão sem prova completa), **Precisa de você** (em revisão com prova pronta: execução com resultado + checks ok) e **Entregue** (aprovadas). O cabeçalho responde o que precisa de você; a coluna **Precisa de você** é a única destacada em âmbar e os cartões dela podem ser arrastados para **Entregue** (aprovar) ou de volta para **Planejado** (solicitar mudanças/rejeitar com notas). Tem criação rápida em Planejado, filtro por projeto, importação de issues e, no mobile, **Precisa de você aparece primeiro**. No topo, o botão **Executar todos (N)** distribui em rodízio as tarefas em Planejado do escopo atual (projeto filtrado ou todos os projetos) entre os agentes da equipe — líder e agentes OpenCode, sem subagentes —, cria um **lote** e inicia até o teto de execuções ativas; a faixa **Lote #N** no quadro mostra o progresso e cada execução concluída libera a próxima vaga automaticamente.
- **Equipe** (`/equipe`, antigo `/fabrica`): árvore de agentes por projeto — líder coroado, subagentes criados em execução e agentes OpenCode — com estado explícito (trabalhando, aguardando, concluído, falhou, interrompido, ocioso), resumo por projeto, filtros por projeto/status, busca, atualização ao vivo e um trilho com o que está rodando agora e as últimas entregas.
- **Projetos e workspace local** (`/projects/new`, `/projects/:slug`): crie um projeto apontando para uma **pasta que já existe na máquina** (seletor de diretórios com raízes permitidas), **clone** um repositório GitHub (`gh repo clone`, com fallback `git clone`), **atualize** com `git pull --ff-only` e veja branch, último commit e alterações locais. O seletor detecta repositórios Git e preenche a URL do GitHub sozinho. A página do projeto mostra os **Acordos da obra** (editáveis em *Editar projeto*).
- **Entregas** (`/tasks`): backlog em lista densa, carregado de tarefas manuais e de issues abertas do GitHub, com status, responsável, checks, execuções e vínculo com PR/issue. No projeto, **Exportar issues (JSON)** baixa todas as issues do repositório (abertas e fechadas) via `gh issue list`.
- **Tarefa** (`/tasks/:id`): quando está em revisão, abre com a **Decisão humana no topo** — checklist de prova (resultado da execução + checks; PR é evidência opcional), aviso quando falta prova e o formulário aprovar / solicitar mudanças / rejeitar com notas. O pedido (Markdown renderizado com segurança) e a execução com linha do tempo, checks, formulário de despacho, pull request e **Publicar como issue no GitHub** (`gh issue create`) vêm em seguida. O feedback da revisão entra automaticamente no próximo prompt do agente. Em revisão (ou sempre que houver alterações não commitadas), o painel **Mudanças no workspace** mostra o `git diff` do projeto — arquivos alterados com contagem +/−, diff colorido por arquivo e arquivos novos não rastreados — para conferir o que mudou antes de decidir.
- **Execução** (`/runs/:id`): status, duração, tokens/custo, resultado, agentes que participaram (geração, reinícios, passo), linha do tempo completa, **Interromper**, **Retomar** do checkpoint e **Executar novamente**.
- **Agentes e projetos**: ficha do agente com histórico, formulário para executar direto pelo agente, edição de projeto (ícone, cor, workspace, repositório GitHub) e adição de agentes OpenCode ao roster.
- **Painel** (`/painel`): o que espera por você agora (só entregas com prova pronta), **funil da fábrica** nas mesmas cinco estações da esteira, ritmo e verificação (conclusão, tempo médio, reinícios, aprovação humana, checks), execuções por dia, uso de IA e atividade recente.
- **Ajustes** (`/ajustes`): status da chave de IA, teste de conexão com o gateway, políticas da equipe supervisionada, ciclo de vida do servidor OpenCode da fábrica, workspace e revisor padrão.

<p align="center">
  <img src="docs/screenshots/tarefa-revisao.png" width="860" alt="Tarefa em revisão: decisão humana e checklist de prova no topo, execução e evidências em seguida" />
</p>

## Esteira, prova e acordos (inspirado em Lauren Tan)

- **Uma esteira, um olhar.** As cinco estações espelham o trabalho real: *Planejado* (backlog e devolvidas), *Construindo* (agente rodando), *Provando* (execução terminou, prova incompleta), *Precisa de você* (prova pronta, decisão humana) e *Entregue* (aprovada). O dono do produto só precisa vigiar **Precisa de você**.
- **Sem prova, sem entrega.** `Factory::Proof` define prova como execução concluída com resultado **e** pelo menos um check, todos passando. Sem isso a tarefa fica em **Provando** (com CTA *Ver prova* para adicionar/rodar checks) e não entra em **Precisa de você**; o arrasto para **Entregue** só existe a partir de **Precisa de você**. Na tarefa, a prova aparece antes do formulário de decisão; se estiver incompleta, há um aviso — a decisão humana continua possível, mas explícita.
- **Três acordos da obra (as 3 skills).** Cada projeto guarda `design_principles`, `project_goals` e `empirical_research` (com padrões sensatos) editáveis em *Editar projeto*. Eles entram em **todo prompt** enviado aos agentes, para que decidam com o mesmo critério sem perguntar: ex. *"Menos passos vencem mais configurações"*, metas verificáveis e *"teste contra dados reais; registre o porquê"*.
- **Equipe de obra com papéis explícitos.** *Mestre de Obras/Encarregado* coordena o plano; *Arquiteto* (front+back), *Engenheiro* (backend), *Pintor* (frontend/design + skill `impeccable`), *Pedreiro* (dev full-stack sênior) e o subagente *Servente de Pedreiro* executam no workspace. O formulário de despacho agrupa a coordenação e a equipe de obra com o papel de cada um e só mostra o campo *Modo* quando a coordenação supervisionada está selecionada.
- **O que fica deliberadamente de fora:** auto-merge, auto-deploy e qualquer decisão irreversível automática. O aceite e o merge continuam humanos, como manda a constituição da fábrica.

<p align="center">
  <img src="docs/screenshots/equipe.png" width="860" alt="Tela Equipe: árvore de agentes da obra por projeto, com trilho de execuções e últimas entregas" />
</p>

## Dois motores de execução

O mesmo roster de agentes pode executar trabalho de duas formas complementares:

| Motor | Para que serve | Como funciona |
| --- | --- | --- |
| **Equipe supervisionada** (`leader`) | Planejar, analisar, especificar, pesquisar | Usa a gem [supervised-agents](https://github.com/juuh42dias/supervised-agents) como processo filho: um líder delega a subagentes, cada passo vira checkpoint em SQLite, falhas e sinais disparam reinícios com orçamento e gerações. A Fábrica Lab espelha o SQLite no PostgreSQL e mostra a árvore e a linha do tempo ao vivo. |
| **Sessão OpenCode** (`opencode`) | Editar arquivos no workspace (e, opcionalmente, rodar comandos) | Usa um servidor `opencode serve` dedicado e isolado da fábrica (autenticado com a chave do ambiente). Cada execução é uma sessão com um agente da equipe de obra (`pedreiro`, `engenheiro`, `arquiteto`, `pintor`) ou `build`/`plan`, modelo e a política `OpenCode::Permissions` (sem shell por padrão, sem rede, sem acesso externo ao workspace, sem leitura de `.env`/segredos). Mensagens, ferramentas, tokens e custo são espelhados como eventos. |

Os subagentes do runtime supervisionado **não têm shell nem sistema de arquivos** (apenas `note`, `finish` e capacidades registradas, como `web_search`). Por isso o prompt do líder é explícito sobre esse limite, e a execução no workspace fica com o agente OpenCode. O aceite e o merge são sempre humanos.

**Permissões do agente OpenCode:** a sessão nasce sem shell, sem `webfetch`/`websearch`, sem subagentes/Code Mode, sem acesso a diretórios fora do workspace e sem leitura/edição de arquivos de segredos (`.env*`, chaves, credenciais). Exceção única: o **Pedreiro** pode acionar o subagente `servente-de-pedreiro` (permissão `subagent` liberada só para esse helper). Pedidos pendentes de permissão são negados e registrados. O shell é **opt-in** em Ajustes (`opencode_allow_shell`). Os checks da fábrica rodam os comandos de verificação (com ambiente mínimo, sem segredos do processo Rails) — o fluxo recomendado é: agente edita → Checks rodam testes → humano revisa.

## Equipe de obra (agentes)

Cada projeto recebe uma equipe de construção civil. Os títulos são os cargos e cada um tem um papel explícito no prompt e no fluxo:

| Agente | Motor | Papel |
| --- | --- | --- |
| **Mestre de Obras** (ou **Encarregado**) | Equipe supervisionada (`leader`) | Coordena o plano, delega análises a subagentes (Arquiteto/Engenheiro/Pintor) e consolida a entrega. |
| **Arquiteto** | OpenCode (`arquiteto`) | Olha a engenharia de ponta a ponta: **front e back**, fronteiras, contratos, dados e trade-offs. |
| **Engenheiro** | OpenCode (`engenheiro`) | Cuida da engenharia do **lado backend**: APIs, banco e migrações, jobs, integrações, regras e testes. |
| **Pintor** | OpenCode (`pintor`) | Cuida do **frontend e design**; usa **sempre** a skill `impeccable` (carregada no XDG isolado do servidor OpenCode) e verifica a interface. |
| **Pedreiro** | OpenCode (`pedreiro`) | Dev **full-stack sênior**: implementa de ponta a ponta (front + back), escreve/roda testes e pode acionar o subagente `servente-de-pedreiro`. |
| **Servente de Pedreiro** | Subagente OpenCode (`servente-de-pedreiro`) | Apoio dos Pedreiros: localizar arquivos/símbolos, resumir código, rodar testes pontuais e tarefas repetitivas, sem decidir arquitetura. |

Os prompts dos agentes OpenCode ficam versionados em `config/opencode/agents/*.md`; ao subir o servidor dedicado, `OpenCode::AgentCatalog` copia esses agentes e cria um symlink somente leitura para as skills locais do usuário (`~/.config/opencode/skills`, ex.: `impeccable`; configurável por `FACTORY_OPENCODE_SKILLS_DIR`). Assim o Pintor tem a skill disponível sem que a fábrica herde o restante da configuração pessoal do OpenCode.

No modo **Equipe supervisionada**, os subagentes do runtime não têm shell/arquivos: o prompt orienta o líder a usar os nomes estáveis `arquiteto`, `engenheiro`, `pintor` e `servente` para análises; quando o trabalho exige edição no workspace, a execução fica com um agente OpenCode (normalmente o Pedreiro). Subagentes do runtime que não sejam especialistas são exibidos como **Servente de Pedreiro** no roster.

### `OPENCODE_API_KEY_SELF_AGENT`

A chave é lida **somente de variável de ambiente** (`ENV["OPENCODE_API_KEY_SELF_AGENT"]`) e nunca vai para banco, log ou repositório:

- na **equipe supervisionada**, é passada como `OPENAI_API_KEY` ao CLI do `supervised-agents`, que chama o gateway OpenAI-compatible `https://opencode.ai/inference/go/openai/v1` com `Authorization: Bearer …`;
- no **servidor OpenCode da fábrica**, é injetada como `OPENCODE_API_KEY`, habilitando o provedor `opencode` (incluindo modelos `opencode/*-free`);
- em **Ajustes**, nunca é exibida (nem parcialmente) e é usada apenas pelo botão “Testar conexão” (consulta `/models`).

Sem a chave, a equipe supervisionada funciona no modo **Simulação (mock)** (cenário com falha e retomada de subagente) e as sessões OpenCode podem usar modelos gratuitos `opencode/*-free`.

## Teste real com o mini projeto

Para exercitar a fábrica de ponta a ponta, foi criado o mini projeto de estudo **[mini-cafe-gelado](https://github.com/juuh42dias/mini-cafe-gelado)** (site estático + testes com `node --test`), com 4 issues abertas como backlog:

| Issue | Motor usado | O que aconteceu |
| --- | --- | --- |
| [#1 Busca por nome no cardápio](https://github.com/juuh42dias/mini-cafe-gelado/issues/1) | OpenCode (`Pedreiro`) | Importada do GitHub → checks configurados (`node --test`, sintaxe JS) → agente editou `menu.js`, `app.js`, `index.html`, `styles.css` e testes em 15 chamadas de ferramenta → 7 testes passando → checks passaram → **aprovada** por revisão humana → commit/merge manual fechou a issue. |
| [#2 Selo “mais pedido”](https://github.com/juuh42dias/mini-cafe-gelado/issues/2) | OpenCode (`Pedreiro`) | Executada em uma branch → checks + revisão humana → PR [#5](https://github.com/juuh42dias/mini-cafe-gelado/pull/5) aberto e sincronizado na tarefa (`pr_state: open → merged`) → merge manual → importação seguinte marcou a issue como fechada sem alterar o aceite. |
| [#3 Seção de depoimentos](https://github.com/juuh42dias/mini-cafe-gelado/issues/3) | Equipe supervisionada (`Encarregado`) | O mestre de obras delegou a `Arquiteto`, `Engenheiro` e `Pintor`; entregou a especificação e os textos finais da seção; **aprovada** como especificação para implementação posterior. |
| [#4 Botão de pedido no WhatsApp](https://github.com/juuh42dias/mini-cafe-gelado/issues/4) | OpenCode (`Pintor`) | Executada com os **Acordos da obra** no prompt e a esteira de prova: `opencode-go/deepseek-v4.1-flash`, Run #8 concluída em 44,4 s (30.743 tokens de entrada + saída), 6 arquivos (+118/−4), check `node --test` com 11/11 → prova pronta → **Precisa de você**, aguardando aceite humano. |

Os registros dessa execução (issues, PR, commits e o diff gerado pelos agentes) estão no repositório do mini projeto; o banco local da fábrica é descartável (`bin/rails db:seed` recria o demo). *Nota:* no teste acima o shell estava liberado na sessão (o agente rodou `node --test` por conta própria). Hoje o padrão é **sem shell** — os testes continuam sendo executados pelos Checks da fábrica, e o shell pode ser reativado conscientemente em Ajustes. Na execução mais recente (Pintor, Run #8), o diff segue no workspace do mini-café e a tarefa aguarda o aceite humano: o estado é `in_review` com prova pronta, então o cartão aparece em **Precisa de você** — não em Entregue. O passo a passo e os números estão no [Manual do projeto](public/docs/arquitetura.html).

## Arquitetura

📐 **Manual do projeto (HTML único, offline): [`public/docs/arquitetura.html`](public/docs/arquitetura.html)** — 11 capítulos com o problema e a tese, a esteira estação por estação, arquitetura em uma página, os dois motores e a equipe de obra, modelo de dados, 16 decisões de arquitetura (com o porquê e o custo), segurança, a prova real no mini-café, qualidade, operação e referências. Diagramas em SVG, capturas reais e um laboratório interativo da prova; fontes, imagens e estilos embutidos (sem CDN, sem Mermaid, nenhuma requisição externa). Com o servidor no ar, abra [`/docs/arquitetura.html`](http://localhost:3000/docs/arquitetura.html). A fonte editável vive em [`docs/manual/`](docs/manual/) e é montada com `ruby docs/manual/build.rb`.

```text
Navegador
   │
   ▼
Rails 8 (Hotwire + CSS autoral + Geist) ──── PostgreSQL (fonte de verdade da UI)
   │
   ├─ Runs::Dispatcher ─► RunJob ─┬─► Runs::SupervisedExecutor ─► supervised-agents CLI ─► SQLite WAL por Run
   │                              │                                        │
   │                              └─► Runs::OpenCodeExecutor ─► OpenCode::Client ─► opencode serve (XDG isolado)
   │                                                                                     │
   ├─ Checks::Runner ─► CheckExecutionJob (bash no workspace, saída + código + revisão git)
   ├─ Github::IssueImport / PullRequestSync (gh CLI: issues → backlog, PR ← estado/checks)
   └─ Factory::TaskPrompt / TaskReview / Metrics
```

Decisões principais (detalhadas no documento HTML):

1. **PostgreSQL para a UI, SQLite do runtime para a execução** — espelhamento idempotente (`store_agent_id`, `store_event_id`).
2. **Runtime supervisionado como processo filho** — o job Rails é um watchdog que lê snapshots em WAL, aplica timeout e finaliza.
3. **Dois motores com papéis explícitos** — planejar/analisar vs. editar/executar no workspace.
4. **Aceite e merge humanos** — nenhuma execução aprova a si mesma; PR é leitura via `gh`.
5. **Chave só no ambiente** — nunca persistida.
6. **Servidor OpenCode dedicado** — XDG próprio em `storage/opencode/`, Basic Auth e porta livre.
7. **Polling dirigido a regiões** (`[data-live="true"]`) — sem WebSocket, pausa enquanto o usuário edita.
8. **Recuperação** — varredura leve marca runs órfãs como interrompidas ou reenvia jobs de acompanhamento (`watch`).
9. **GitHub como intake e saída** — issues idempotentes por `(projeto, número)`; checklist `- [ ]` vira critérios de aceite; fechamento não muda o aceite. Exportação em JSON, publicação de tarefas como issues e sincronização de PR usam o `gh` CLI autenticado.
10. **Front-end sem build step** — importmap + Stimulus + CSS com tokens; navegação inferior flutuante no mobile.
11. **Workspace local com git/gh CLI** — o seletor de pastas lista apenas raízes permitidas (`FACTORY_BROWSE_ROOTS`), sem arquivos nem pastas ocultas e bloqueando symlinks para fora; clone/pull rodam por argv (sem shell), com ambiente mínimo sem segredos do Rails e timeout.

Mais detalhes de produto e design: [`PRODUCT.md`](PRODUCT.md) e [`DESIGN.md`](DESIGN.md).

## Começando

### Pré-requisitos

- **Ruby 4.0** (ou ≥ 3.2 compatível com Rails 8.1) e **Bundler**
- **PostgreSQL** rodando localmente
- Opcional: **[OpenCode](https://opencode.ai)** (`opencode` no `PATH` ou `OPENCODE_BIN`) para sessões OpenCode reais
- **git** CLI (clone, pull e status do workspace)
- Opcional: **`gh` CLI autenticado** (`gh auth login`) para clonar repositórios privados, importar/exportar/publicar issues e sincronizar PRs

### Instalação

```bash
git clone https://github.com/juuh42dias/software-factory-lab.git
cd software-factory-lab

bin/setup --skip-server        # bundle install + db:prepare

export OPENCODE_API_KEY_SELF_AGENT="..."   # opcional para IA real; sem ela use o modo Simulação / modelos free
bin/rails db:seed                          # projeto "Geral" + equipe de obra (Mestre de Obras, Arquiteto, Engenheiro, Pintor, Pedreiro, Servente)
# ou, para dados de exemplo (projetos Café Gelado e Portal do Cliente + execução mock):
SEED_DEMO=1 bin/rails db:seed

bin/dev                                    # http://localhost:3000
```

Você também pode copiar [`.env.example`](.env.example) para `.env` (ignorado pelo Git) com a chave.

### Variáveis de ambiente

| Variável | Obrigatória | Descrição |
| --- | --- | --- |
| `OPENCODE_API_KEY_SELF_AGENT` | não | Chave do OpenCode usada pela equipe supervisionada (gateway Go) e injetada no servidor OpenCode da fábrica. |
| `OPENCODE_BIN` | não | Caminho do binário `opencode` (padrão: `opencode` no `PATH` ou `~/.opencode/bin/opencode`). |
| `OPENCODE_FACTORY_HOME` | não | Diretório isolado do servidor OpenCode da fábrica (padrão: `storage/opencode`). |
| `FACTORY_AUTH_USER` / `FACTORY_AUTH_PASSWORD` | não | Quando **ambas** estão definidas, exige HTTP Basic em toda a interface (recomendado fora de `localhost`). |
| `FACTORY_ALLOWED_INFERENCE_HOSTS` | não | Hosts extras (separados por vírgula) permitidos como URL base do gateway de inferência, além de `https://opencode.ai`. Ex.: `127.0.0.1,meu-gateway.interno`. |
| `FACTORY_WORKSPACES_ROOT` | não | Diretório raiz dos workspaces padrão (padrão: `~/fabrica-lab-workspaces`, fora do repositório da fábrica). |
| `FACTORY_BROWSE_ROOTS` | não | Raízes navegáveis pelo seletor de pastas dos projetos, separadas por `:` (padrão: `~/projects`, `~/code`, `~/src`, `~/Developer`, `~/workspace` ou `~`). |
| `FACTORY_ALLOWED_HOSTS` | não | Em produção, lista de hosts permitidos no Host Authorization do Rails (separados por vírgula). |

### Diretórios locais (ignorados pelo Git)

- `storage/supervised/runs/run-<id>.sqlite3` + `.log` — banco e log do runtime supervisionado por execução (diretório `0700`, arquivos `0600`).
- `storage/opencode/` — XDG isolado, `server.json` (senha/porta), log e sessões do servidor OpenCode da fábrica (`0700`/`0600`).
- `~/fabrica-lab-workspaces/<slug>/` — workspace padrão dos projetos sem `workspace_path`, fora do repositório da fábrica (configurável por `FACTORY_WORKSPACES_ROOT` ou `workspace_path` no projeto).

## Como usar

1. **Abra um projeto.** Em **Equipe → Novo projeto**, escolha uma pasta local existente com **Escolher pasta…** (o seletor navega as raízes permitidas e preenche o repositório GitHub se a pasta for um clone) ou informe a URL de um repositório GitHub. Na página do projeto, use **Clonar repositório** (quando a pasta ainda não existe) e **Atualizar (git pull)** para manter o workspace em dia. Sem pasta escolhida, o projeto usa `~/fabrica-lab-workspaces/<slug>`.
2. **Crie ou importe uma tarefa.** Em *Entregas → Nova tarefa*, no **Trabalho** (coluna Planejado → *Adicionar em Planejado* ou botão *+ Nova tarefa*), ou configure o repositório GitHub de um projeto e use **Importar issues abertas** (na página do projeto, no Trabalho ou em *Importar do GitHub* em Entregas). Em *Exportar issues (JSON)* o projeto baixa todas as issues do repositório; na tarefa, **Publicar como issue no GitHub** cria uma issue a partir do pedido local.
3. **Despache um agente.** Na tarefa (painel **Executar**) ou pelo cartão **Despachar** na esteira, escolha o agente:
   - **Coordenação** (`Mestre de Obras`/`Encarregado`, equipe supervisionada): escolha **IA real (OpenCode Go)** ou **Simulação (mock)** — o campo *Modo* só aparece aqui;
   - **Equipe de obra** (`Arquiteto`, `Engenheiro`, `Pintor` ou `Pedreiro`, agentes OpenCode): edita o workspace (shell desligado por padrão; ative em Ajustes se quiser que o agente execute comandos).
   - Para despachar várias de uma vez, use **Executar todos (N)** no topo do **Trabalho**: as tarefas em Planejado do filtro atual são distribuídas em rodízio entre os agentes da equipe e o lote respeita o teto de execuções simultâneas.
4. **Acompanhe ao vivo.** A página da execução atualiza status, agentes, resultado e linha do tempo sozinha. Você pode sair — o estado fica salvo.
5. **Verifique.** Adicione checks (ex.: `node --test`, `bin/rails test`, `bin/rubocop`) e rode. Cada check guarda saída, código de saída, duração e revisão git.
6. **Revise quando a prova estiver pronta.** Em revisão, a tarefa aparece em **Provando** enquanto faltar execução com resultado ou checks verdes, e em **Precisa de você** quando a prova fecha. Na página da tarefa, o painel **Decisão humana** abre com o checklist de prova e o formulário **Aprovar / Solicitar mudanças / Rejeitar** (notas obrigatórias ao devolver ou rejeitar). No **Trabalho**, só cartões de *Precisa de você* arrastam: solte em **Entregue** para aprovar ou em **Planejado** para devolver com notas. Antes de decidir, confira **Mudanças no workspace** (`git diff` das alterações não commitadas, com +/− por arquivo e novos arquivos não rastreados). O aceite é humano; o merge é feito por você no GitHub (a fábrica pode sincronizar o estado do PR via `gh`).
7. **Recupere quando precisar.** **Interromper** (SIGTERM ou `/interrupt`) preserva o checkpoint; **Retomar** continua do último passo commitado no SQLite. **Executar novamente** cria uma nova tentativa.

### Rotas principais

| Rota | Tela |
| --- | --- |
| `/` e `/trabalho` | **Trabalho**: a esteira de cinco estações (Planejado → Construindo → Provando → Precisa de você → Entregue) |
| `/equipe` | **Equipe**: árvore de agentes por projeto (filtros e busca) |
| `/quadro`, `/fabrica` | Redirecionam para `/trabalho` e `/equipe` |
| `POST /trabalho/executar-todos` | Cria um lote **Executar todos**: distribui as tarefas em Planejado entre os agentes da equipe e libera as próximas conforme o teto |
| `/tasks` | Entregas (backlog, importação do GitHub) |
| `/tasks/:id` | Tarefa: decisão humana + prova no topo (em revisão), pedido, execução, checks, PR, issue e histórico |
| `/runs/:id` | Execução: resultado, agentes, timeline, interromper/retomar |
| `/agents/:id`, `/projects/:slug` | Agente e projeto (workspace local, clone/pull, issues, Acordos da obra) |
| `/projects/new`, `/projects/:slug/edit` | Criar/editar projeto com seletor de pastas local |
| `/diretorios` | JSON somente leitura das pastas permitidas (usado pelo seletor) |
| `/painel` | Métricas e atividade recente |
| `/ajustes` | Chave, políticas, servidor OpenCode, workspace |
| `/docs/arquitetura.html` | Manual do projeto (HTML único, offline): arquitetura, esteira, ADRs, dados e prova real |

## Testes e qualidade

```bash
bin/rails test          # 133 testes (Minitest)
bin/rubocop             # estilo (rubocop-rails-omakase)
bin/brakeman            # análise estática de segurança
bin/bundler-audit       # vulnerabilidades em gems
bin/importmap audit     # vulnerabilidades em pacotes JS
```

A suíte cobre modelos e configurações (incluindo os Acordos da obra), os dois executores (incluindo o CLI real do `supervised-agents` em modo mock e o ciclo **interromper → retomar → concluir** com SIGTERM), dispatcher (teto de concorrência e allowlist de gateway), prova e estações da esteira (separação Provando × Precisa de você), revisão humana e movimentação pelo Trabalho, catálogo de agentes OpenCode e skill `impeccable`, importação/exportação/publicação de issues, seletor de pastas (raízes permitidas, symlinks, bloqueio fora das raízes), comandos externos sem shell e sem herdar segredos, clone/pull com fallback `gh`/`git` e status do workspace, checks (sucesso, falha, timeout, revisão git), recuperação de execuções órfãs, política de permissões do OpenCode, allowlist de inferência, cabeçalhos de segurança, gate HTTP Basic e fluxos completos de integração — sem exigir rede, `gh` autenticado, chave de IA ou servidor OpenCode.

## Segurança, limites e não-objetivos

Projeto experimental para estudo — veja [`SECURITY.md`](SECURITY.md). Resumo:

- **Uso local por padrão:** a interface roda em `127.0.0.1` e pode ser protegida com HTTP Basic opcional (`FACTORY_AUTH_USER` / `FACTORY_AUTH_PASSWORD`). Não há RBAC/multiusuário. Em produção, use TLS (`force_ssl` já ativo) e `FACTORY_ALLOWED_HOSTS`.
- **Acesso ao sistema de arquivos:** o seletor de pastas só lista diretórios dentro de `FACTORY_BROWSE_ROOTS` (padrão: pastas de código da home), sem arquivos nem pastas ocultas, e bloqueia caminhos e symlinks que escapem das raízes. `git`/`gh` rodam por argv (sem shell), com ambiente mínimo (`Factory::ChildEnv`), `GIT_TERMINAL_PROMPT=0`/`GH_PROMPT_DISABLED=1` e timeout; o que o agente pode ler/escrever continua limitado ao workspace do projeto e às permissões do OpenCode.
- **Agentes e checks:** o agente OpenCode trabalha com permissões restritas por sessão (sem shell por padrão; shell opt-in em Ajustes). Checks executam comandos (`bash -lc`) no workspace do projeto com timeout. Não há sandbox de container — use apenas workspaces sem segredos reais.
- **Chave de IA:** `OPENCODE_API_KEY_SELF_AGENT` vive só no ambiente, nunca é persistida nem logada, e o gateway de inferência é validado por allowlist (`https` em `opencode.ai` ou `FACTORY_ALLOWED_INFERENCE_HOSTS`).
- **Aceite e merge humanos:** o agente não faz commit, push nem merge; issues fechadas no GitHub não alteram o aceite.
- **Uso de IA:** tokens/custo são medidos nas sessões OpenCode; há teto global de execuções ativas (padrão 3), timeouts e orçamento de passos/reinícios.
- **Dependências locais:** `gh` e `opencode` precisam estar disponíveis para os recursos correspondentes.

Próximos passos possíveis: isolamento por container/worktree por execução, autenticação/RBAC, webhooks do GitHub, orçamento de tokens/custo por sessão e comparação entre modelos.

## Documentos e referências

- [`public/docs/arquitetura.html`](public/docs/arquitetura.html) — **Manual do projeto** visual (HTML único, offline): visão geral, esteira e prova, arquitetura, motores, dados, 16 ADRs, segurança, prova real, qualidade e operação.
- [`docs/manual/`](docs/manual/) — fonte do manual (`fonte` em partes HTML, capturas WebP e `build.rb`, que embute fontes e imagens e gera `public/docs/arquitetura.html`).
- [`SECURITY.md`](SECURITY.md) — postura de segurança e canal para reportar vulnerabilidades.
- [`PRODUCT.md`](PRODUCT.md) — problema, jobs, princípios e não-objetivos.
- [`DESIGN.md`](DESIGN.md) — sistema visual, tokens e componentes.
- [What Is an AI Software Factory? — Encore](https://encore.dev/articles/what-is-an-ai-software-factory)
- [What is an AI software factory? — Vercel](https://vercel.com/i/what-is-an-ai-software-factory)
- [supervised-agents](https://github.com/juuh42dias/supervised-agents) — runtime de supervisão usado como base.
- [mini-cafe-gelado](https://github.com/juuh42dias/mini-cafe-gelado) — mini projeto usado no teste de ponta a ponta.

## Licença

MIT — veja [`LICENSE`](LICENSE). Projeto experimental para estudo.
