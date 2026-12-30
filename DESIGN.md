# DESIGN.md — Fábrica Lab

Sistema visual do console de operações da Fábrica Lab. A direção é uma **sala de controle de chão de fábrica**: aço grafite, malha fina de blueprint no fundo, títulos condensados (Barlow Condensed), corpo em Geist e dados em Geist Mono. O azul de blueprint é a única cor de ação/seleção; âmbar, verde e vermelho ficam reservados para estado.

## Referência

Método do Refcat MCP (`get_design_skill`, 30/12/2026): produto interno é compacto e previsível, mas a identidade vive na fonte de display, na cor de marca e em uma **vista assinatura** — aqui, o funil "trabalho de verdade" do Painel (cartões de tarefa por estágio, não cartões de KPI). A estrutura de pipeline/traços foi inspirada nas telas de relatórios por estágio (Workable) e de traces de agentes (LangChain) vistas no catálogo Refcat; tokens, componentes e textos são próprios da Fábrica Lab.

## Tokens

### Cor (aço grafite, foco em operação diária)

| Papel | Valor | Uso |
| --- | --- | --- |
| `--bg` | `#0d1217` | fundo em aço + malha de blueprint de 40px a 2,6% de opacidade |
| `--bg-deep` | `#080c10` | blocos de código/saída |
| `--surface` / `--surface-2` / `--surface-3` | `#131a21` / `#19222b` / `#202b36` | painéis, linhas, hover |
| `--line` / `--line-strong` | `rgba(198,216,232,.08)` / `.16` | bordas de 1px |
| `--text` / `--text-2` / `--text-3` / `--text-4` | `#eef3f7` / `#b5c3cf` / `#7f8fa0` / `#5d6d7d` | hierarquia de texto |
| `--accent` / `--accent-strong` | `#3f8cff` / `#7fb2ff` | ação primária, links, navegação ativa, foco |
| `--accent-soft` / `--accent-line` | `rgba(63,140,255,.15)` / `.44` | fundo e borda de estados ativos |
| `--amber` | `#ffb14a` | espera por uma pessoa: em revisão, na fila, aguardando, mudanças solicitadas |
| `--green` | `#46d99a` | concluído, aprovado, checks ok |
| `--red` | `#ff6470` | falha, rejeitado, perigo |

Semântica de tom: **azul = acontecendo agora** (trabalhando/em execução); **âmbar = esperando alguém** (revisão, fila, mudanças solicitadas, interrompido); **verde = pronto**; **vermelho = falhou**. Cada tom é exposto por `.tone-<papel>` (`working/info`, `waiting/warning/review/interrupted`, `done`, `failed`, `idle`), que define `--tone` e `--tone-soft`; chips, ícones, timeline e o spinner (`.spin-mark`) consomem essas variáveis. Nunca há cor sem papel semântico.

### Tipografia

- **Barlow Condensed** (500/600/700, self-hosted em `app/assets/fonts`) para display: título de página (42px; 31px em tarefa), marca, contadores do funil e números das métricas. Dá o caráter industrial sem competir com a leitura.
- **Geist** (400–700) para toda a interface; **Geist Mono** para código, comandos, identificadores e modelos.
- Títulos de painel: 15–16px Geist 630. Corpo 14–15px. Labels 11–12px; micro-rótulos em caixa alta só onde já existia hierarquia (`.section-label`, `.nav-section`). Números tabulares em métricas e colunas.

### Espaço, raio e profundidade

- Raio: 7px (botões pequenos), 8px (botões, inputs, pills, chips), 10px (cartões internos), 12–14px (painéis). O antigo efeito "tudo muito arredondado" saiu junto com os halos radiais.
- Ritmo: painéis com 18–20px de padding (15px no mobile); `stack`/`grid` de 14–16px; grupos separados por 14–22px.
- Profundidade: bordas de 1px e sombras só em popovers e na barra inferior flutuante. Sem halos decorativos; o fundo é a própria malha de blueprint.

## Telas e componentes

- **Painel** — mesma frase-resumo da esteira ("1 entrega pronta para o seu aceite · 2 em prova · N planejadas") e o **Funil da fábrica** nas mesmas cinco estações (Planejado → Construindo → Provando → Precisa de você → Entregue), com no máximo 3 cartões por estação. Ao lado, **Precisa de você** lista só entregas com prova pronta (execução com resultado + checks ok), com ação "Revisar"; se não houver, explica quantas estão em prova. Abaixo: **Ritmo e verificação** (5 métricas inline), execuções por dia com o dia atual em destaque, uso de IA, atividade recente e retorno humano.
- **Equipe** (rota `/equipe`, antiga `/fabrica`) — árvore de agentes em duas colunas: à esquerda projetos e agentes com **resumo por projeto** ("6 concluídos", "1 em atividade", "falhas"); à direita um trilho fixo com **Agora na fábrica** (execuções em andamento) e **Últimas entregas** (5 tarefas recentes com status). No mobile o trilho vai para baixo da árvore. O cabeçalho traz **Novo projeto** e **Nova tarefa** como botões rotulados (mais o ícone de busca).
- **Trabalho** (rota `/` e `/trabalho`; `/quadro` redireciona) — vista assinatura e porta de entrada, inspirada no board de Lauren Tan: cinco estações **Planejado** (abertas + devolvidas com etiqueta e motivo), **Construindo** (execução rodando), **Provando** (em revisão sem prova), **Precisa de você** (em revisão com prova pronta) e **Entregue** (aprovadas). A frase-resumo no topo responde o que precisa de você; a coluna **Precisa de você** é a única destacada em âmbar (borda + gradiente suave, sem faixa lateral), com legenda "só o que precisa de decisão". Cada estação tem legenda própria ("para despachar", "agentes no workspace", "falta prova", "só o que precisa de decisão", "nada sem prova") e limite de 6 cartões + link "+N nesta estação · ver na lista". Cartões: projeto, título (até 3 linhas), linha de status contextual (ex.: "EM PROVA · 1 de 2 check(s) não rodados", "PROVA PRONTA · 1/1 checks ok · execução ok", "aprovada por fulana · há 1 dia"), rodapé com responsável, tempo e ação (Revisar em âmbar, Ver prova, Acompanhar ou Despachar). Só cartões de **Precisa de você** são arrastáveis (alça `grip`); soltar em **Entregue** aprova e soltar em **Planejado** abre o `<dialog>` nativo de devolução (Solicitar mudanças / Rejeitar + notas obrigatórias). Durante o arraste, as colunas-alvo ganham contorno tracejado azul e a legenda "Solte para aprovar/devolver". No desktop as 5 colunas cabem em 1440px; abaixo de 1240px e no mobile a esteira rola na horizontal dentro da própria caixa, e no mobile a ordem visual é **Precisa de você → Construindo → Provando → Planejado → Entregue**, com colunas de 272px–82vw e scroll-snap. A coluna Planejado traz o `<details>` tracejado **Adicionar em Planejado**.
- **Projeto e workspace local** — a página do projeto tem o painel **Workspace local** (caminho, estado, branch/commit/alterações locais, **Clonar repositório**, **Atualizar (git pull)**, **Trocar pasta**), o painel **GitHub · backlog** (**Importar issues abertas**, **Exportar issues (JSON)**, issues no GitHub) e, abaixo da grade, **Acordos da obra**: três cartões (Princípios de design, Metas do projeto, Pesquisa empírica) com o texto efetivo e link **Editar acordos** (âncora `#acordos` em Editar projeto, onde três textareas aceitam texto próprio ou deixam o padrão). A tarefa em revisão tem o painel **Issue no GitHub** com o vínculo ou **Publicar como issue no GitHub**.
- **Novo projeto e seletor de pastas** — formulário em `panel-form` com o campo de pasta local em linha (input mono + botão **Escolher pasta…**). O seletor é um `<dialog>` nativo com cabeçalho, breadcrumbs mono (`Raízes / projects / repo`), aviso verde quando a pasta é um repositório GitHub, lista de subpastas (ícone `folder`, nome, etiqueta `git · dono/repo` quando aplicável, chevron), estado de erro em vermelho e rodapé com o caminho atual + **Cancelar** / **Usar esta pasta**. A lista só mostra diretórios permitidos (sem arquivos nem pastas ocultas). Selecionar a pasta preenche o campo e, se o campo de repositório estiver vazio, a URL `https://github.com/dono/repo`.
- **Entregas** — lista densa em linhas (marca de status, título, projeto, responsável, checks, execuções, PR/issue; chip de status e tempo à direita); os filtros por status continuam em chips. Substitui os cartões altos.
- **Tarefa** — quando o status é *Em revisão*, o topo da página mostra chips de status e de prova ("Prova pronta · 1/1 checks ok · execução ok" ou "Falta prova · …") e a coluna principal é renderizada na ordem **Decisão humana → Pedido** (no mobile também: decisão primeiro, depois pedido, depois laterais). O painel **Decisão humana** (`#revisao`) começa com o bloco **Prova antes da decisão**: lista `Execução`, `Checks` e, se houver, `Pull request`, com ícones por estado (ok, pendente, falhou, faltando, info); se a prova estiver incompleta, um callout âmbar avisa e aponta para `#checks`, mas a decisão humana continua possível. Em seguida vêm o formulário (Aprovar / Solicitar mudanças / Rejeitar, revisor, notas) e, abaixo, a **Execução** com resultado, checks e histórico (ordem visual via `order` no stack de execução). Fora de revisão, a ordem é Pedido → Execução. O `Pedido` renderiza Markdown com `MarkdownHelper` e só repete a lista de critérios quando eles não estão no texto. A tarefa também ganha o painel **Issue no GitHub** (vínculo ou **Publicar como issue no GitHub**).
- **Sidebar** — marca em Barlow Condensed com etiqueta "LAB" monoespaçada, ícone `factory` em placa de aço, item ativo em fundo azul suave + borda azul (sem faixa lateral), cartão de status do OpenCode e nota de projeto experimental. Largura 244px; abaixo de 1024px vira topbar + barra inferior flutuante. A navegação tem cinco abas: **Trabalho, Entregas, Equipe, Painel, Ajustes**.
- **Botões e campos** — primário azul com texto quase preto (contraste alto), ghost em superfície 2, perigo-ghost com contorno vermelho; inputs em `--bg-deep` com foco em anel azul. O formulário **Executar** agrupa os agentes em `<optgroup>` ("Coordenação — planeja e delega" e "Equipe de obra — trabalha no workspace") com o papel de cada um ao lado do nome, e o campo **Modo** (IA real / Simulação) só aparece quando a coordenação supervisionada está selecionada (Stimulus `dispatch-form`). Diálogos (`<dialog>` nativo) usam superfície, borda `--line-strong`, raio 14px, sombra de popover e backdrop `rgba(4,7,10,.72)` com blur de 3px. A navegação inferior móvel tem 5 abas (Trabalho, Entregas, Equipe, Painel, Ajustes).
- **Timeline, run panel, checks, formulários, agentes e ajustes** — mantidos, agora com os novos tokens, raios e tipografia.

## Movimento

- Transições de 150–250ms com `cubic-bezier(0.22, 1, 0.36, 1)` em hover, foco, popovers e setas de recolher; `translateY(1px)` no pressionar de botões.
- O único movimento contínuo é o **asterisco girando** (`.spin-mark`), que comunica "trabalhando" — nunca é decorativo. Em âmbar quando o estado é espera; em azul quando a tarefa está em execução.
- Polling discreto (1,8–3s) atualiza apenas as regiões `[data-live="true"]`, preservando formulários.
- `prefers-reduced-motion` desliga rotações e transições.

## Acessibilidade e craft

- Texto principal/secundário com contraste ≥4.5:1 sobre as superfícies; tons de estado aparecem em texto/ícone sobre fundo tingido de baixa opacidade.
- Foco visível (`:focus-visible`) em todos os controles; `<summary>` nativos; botões-rádio reais (visualmente ocultos, foco preservado); `aria-label`/`aria-current`; alvos de toque ≥40px.
- Abaixo de 1024px: navegação inferior flutuante; o quadro do funil rola dentro da própria caixa (4 colunas de no mínimo 176–190px) sem rolagem lateral da página; `page-head` empilha título e ações no mobile.
- Layout verificado em 390×844, 1440×900 e larguras intermediárias (breakpoints em 1240px, 1023px e 720px).
- Gráfico de barras com rótulo direto do dia atual e `role="img"` com descrição; números com unidade/período no rótulo.

## Arquivos

- `app/assets/stylesheets/application.css` — tokens, componentes, telas e responsividade (fonte única de verdade).
- `app/assets/fonts/` — Geist, Geist Mono e Barlow Condensed (self-hosted).
- `app/helpers/icon_helper.rb` — biblioteca de ícones SVG (um conjunto, traço 1,75).
- `app/helpers/markdown_helper.rb` — Markdown mínimo e seguro para descrições/resultados.
- `app/views/` — ERB + Hotwire (Turbo/Stimulus), sem build step.
- `app/javascript/controllers/` — `poll`, `search`, `collapse`, `board`, `dispatch-form`, `directory-picker`.
- `docs/manual/` + `public/docs/arquitetura.html` — fonte e saída do **Manual do projeto** (HTML único, offline): herda os tokens, fontes e a semântica de cor do produto, com diagramas SVG autorais e capturas reais; gerado por `ruby docs/manual/build.rb`.
