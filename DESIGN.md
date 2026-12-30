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

- **Painel** (vista assinatura) — responde à pergunta da manhã no subtítulo ("2 entregas aguardam seu aceite · 4 na fila") e mostra o **Funil da fábrica** como quadro de trabalho: colunas Aberta → Em execução → Em revisão → Aprovada com cartões de tarefa reais (título, projeto, responsável), contagem grande em display e retrabalho (mudanças/rejeitadas) no cabeçalho. Ao lado, **Precisa de você** lista as entregas em revisão com ação "Revisar" (âncora `#revisao`) e, quando houver, as execuções ativas. Abaixo: faixa **Ritmo e verificação** com 5 métricas inline (conclusão, tempo médio, aprovação humana, checks ok, reinícios), gráfico de execuções por dia com o dia atual em destaque (dados normais apagados), uso de IA, atividade recente e retorno humano. Os 6 cartões de KPI iguais foram removidos.
- **Fábrica** — árvore de agentes (inalterada na lógica) em duas colunas: à esquerda projetos e agentes com **resumo por projeto** ("6 concluídos", "1 em atividade", "falhas"); à direita um trilho fixo com **Agora na fábrica** (execuções em andamento) e **Últimas entregas** (5 tarefas recentes com status). No mobile o trilho vai para baixo da árvore. O cabeçalho traz **Novo projeto** e **Nova tarefa** como botões rotulados (mais o ícone de busca).
- **Quadro** (kanban, rota `/quadro`) — cinco colunas com a mesma linguagem do funil: **Aberta**, **Em execução**, **Em revisão**, **Aprovada** e **Devolvidas** (agrupa mudanças solicitadas e rejeitadas, com etiqueta específica em cada cartão). Cabeçalho de coluna com ponto de status, rótulo em caixa alta e contagem em Barlow Condensed na cor do tom; cartões compactos com projeto, título (até 3 linhas), prioridade quando não é normal, checks, execuções, PR/issue, responsável, tempo e ação **Revisar** nos cartões em revisão. Só cartões em revisão são arrastáveis (indicador de alça `grip`); as colunas **Aprovada** e **Devolvidas** aceitam o drop — em Devolvidas um `<dialog>` nativo pede a decisão (Solicitar mudanças / Rejeitar) e as notas obrigatórias. Durante o arraste, a coluna-alvo ganha contorno tracejado azul e o cartão de origem fica com opacidade 45%. A coluna Aberta traz o formulário rápido **Adicionar em Aberta** (título, projeto, prioridade) dentro de um `<details>` tracejado; o cabeçalho da página tem filtro de projeto, contagem e ações **Importar issues** e **Nova tarefa**. No desktop as 5 colunas têm a mesma altura (grid stretch) e cabem em 1440px; abaixo de 1240px e no mobile o quadro rola na horizontal dentro da própria caixa, com colunas de 248px–78vw e scroll-snap.
- **Projeto e workspace local** — a página do projeto ganha o painel **Workspace local**: caminho em cápsula mono, estado ("repositório Git", "pasta local" ou "ainda não existe"), branch e último commit (com etiqueta "alterações locais" quando sujo) e ações **Clonar repositório** (quando a pasta é clonável e há repositório), **Atualizar (git pull)** (quando é Git) e **Trocar pasta**. O painel GitHub · backlog mantém **Importar issues abertas** e ganha **Exportar issues (JSON)**. A tarefa ganha o painel **Issue no GitHub** com o vínculo existente ou o botão **Publicar como issue no GitHub**.
- **Novo projeto e seletor de pastas** — formulário em `panel-form` com o campo de pasta local em linha (input mono + botão **Escolher pasta…**). O seletor é um `<dialog>` nativo com cabeçalho, breadcrumbs mono (`Raízes / projects / repo`), aviso verde quando a pasta é um repositório GitHub, lista de subpastas (ícone `folder`, nome, etiqueta `git · dono/repo` quando aplicável, chevron), estado de erro em vermelho e rodapé com o caminho atual + **Cancelar** / **Usar esta pasta**. A lista só mostra diretórios permitidos (sem arquivos nem pastas ocultas). Selecionar a pasta preenche o campo e, se o campo de repositório estiver vazio, a URL `https://github.com/dono/repo`.
- **Entregas** — lista densa em linhas (marca de status, título, projeto, responsável, checks, execuções, PR/issue; chip de status e tempo à direita); os filtros por status continuam em chips. Substitui os cartões altos.
- **Tarefa** — `Pedido` agora renderiza Markdown de verdade (negrito, código inline, listas, checklist, blocos de código, links seguros) via `MarkdownHelper`, que escapa todo o HTML antes de formatar; o resultado da execução usa o mesmo renderizador. O restante do fluxo (Executar, Aceite humano, Pull request, Detalhes) permanece.
- **Sidebar** — marca em Barlow Condensed com etiqueta "LAB" monoespaçada, ícone `factory` em placa de aço, item ativo em fundo azul suave com barra interna de 2px, cartão de status do OpenCode e nota de projeto experimental. Largura 244px; abaixo de 1024px vira topbar + barra inferior flutuante.
- **Botões e campos** — primário azul com texto quase preto (contraste alto), ghost em superfície 2, perigo-ghost com contorno vermelho; inputs em `--bg-deep` com foco em anel azul. Diálogos (`<dialog>` nativo) usam superfície, borda `--line-strong`, raio 14px, sombra de popover e backdrop `rgba(4,7,10,.72)` com blur de 3px. A navegação inferior móvel passa a ter 5 abas (Fábrica, Quadro, Entregas, Painel, Ajustes).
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
- `app/javascript/controllers/` — `poll`, `search`, `collapse`.
