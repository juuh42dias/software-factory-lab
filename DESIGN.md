# DESIGN.md — Fábrica Lab

Sistema visual do console de operações da Fábrica Lab. A direção é uma **sala de controle de chão de fábrica**: aço grafite, malha fina de blueprint no fundo, títulos condensados (Barlow Condensed), corpo em Geist e dados em Geist Mono. O azul de blueprint é a única cor de ação/seleção; ciano, âmbar, verde e vermelho ficam reservados para estado.

## Referência

Método do Refcat MCP (`get_design_skill`, 30/12/2026): produto interno é compacto e previsível, mas a identidade vive na fonte de display, na cor de marca e em uma **vista assinatura** — aqui, o fluxo de trabalho em seis estações (cartões de tarefa por estágio, não cartões de KPI). A estrutura de pipeline/traços foi inspirada nas telas de relatórios por estágio (Workable) e de traces de agentes (LangChain) vistas no catálogo Refcat; tokens, componentes e textos são próprios da Fábrica Lab.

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
| `--amber` | `#ffb14a` | espera por uma pessoa: Revisão, fila, mudanças solicitadas |
| `--cyan` (tom `info`) | `#6fd6e8` | fase de testes/Q.A. em andamento |
| `--green` | `#46d99a` | aprovado, Deploy, checks ok, concluído |
| `--red` | `#ff6470` | falha, rejeitado, deploy falhou, perigo |

Semântica de tom: **azul = acontecendo agora** (Fazendo); **ciano = Q.A./testes** (Testando); **âmbar = esperando uma pessoa** (Revisão, fila, mudanças solicitadas, interrompido); **verde = pronto** (Deploy/Concluído/checks ok); **vermelho = falhou**. Cada tom é exposto por `.tone-<papel>` (`working`, `info`, `waiting/warning/review/interrupted`, `done`, `failed`, `idle`), que define `--tone` e `--tone-soft`; chips, ícones, colunas, cartões e o spinner (`.spin-mark`) consomem essas variáveis. Nunca há cor sem papel semântico.

### Tipografia

- **Barlow Condensed** (500/600/700, self-hosted em `app/assets/fonts`) para display: título de página (42px; 31px em tarefa), marca, contadores das colunas e números das métricas. Dá o caráter industrial sem competir com a leitura.
- **Geist** (400–700) para toda a interface; **Geist Mono** para código, comandos, identificadores e modelos.
- Títulos de painel: 15–16px Geist 630. Corpo 14–15px. Labels 11–12px; micro-rótulos em caixa alta só onde já existia hierarquia (`.section-label`, `.nav-section`). Números tabulares em métricas e colunas.

### Espaço, raio e profundidade

- Raio: 7px (botões pequenos), 8px (botões, inputs, pills, chips), 10px (cartões internos), 12–14px (painéis).
- Ritmo: painéis com 18–20px de padding (15px no mobile); `stack`/`grid` de 14–16px; grupos separados por 14–22px.
- Profundidade: bordas de 1px e sombras só em popovers e na barra inferior flutuante. Sem halos decorativos; o fundo é a própria malha de blueprint.

## Telas e componentes

- **Painel** (`/painel`) — mesma frase-resumo do fluxo ("1 entrega em revisão · 3 para deploy · 7 planejadas") e o **Funil da fábrica** nas seis estações (A fazer → Fazendo → Testando → Revisão → Deploy → Concluído), com no máximo 3 cartões por estação. Ao lado, **Revisão** lista só entregas **com prova pronta** (execução com resultado + checks ok) e com ação "Revisar"; se não houver, explica quantas estão em testes ou em Revisão sem prova completa. Abaixo: **Ritmo e verificação** (5 métricas inline), execuções por dia com o dia atual em destaque, uso de IA, atividade recente e retorno humano.
- **Equipe** (`/equipe`, antiga `/fabrica`) — árvore de agentes em duas colunas: à esquerda projetos e agentes (incluindo o **Fiscal de Obras**) com resumo por projeto; à direita um trilho fixo com **Agora na fábrica** e **Últimas entregas**. No mobile o trilho vai para baixo da árvore. O cabeçalho traz **Novo projeto** e **Nova tarefa**.
- **Trabalho** (`/` e `/trabalho`; `/quadro` redireciona) — vista assinatura e porta de entrada: **seis estações**. **A fazer** (abertas, mudanças solicitadas e rejeitadas, com etiqueta e motivo; inclui o `<details>` tracejado **Adicionar tarefa**), **Fazendo** (execução rodando), **Testando** (Fiscal de Obras/Q.A. em ação, veredito ou falta de prova), **Revisão** (em âmbar, decisão humana ou do engenheiro revisor), **Deploy** (aprovadas, com botão verde **Fazer deploy**) e **Concluído** (implantadas em produção). A frase-resumo no topo responde o que precisa de atenção; cada estação tem legenda própria ("backlog e issues", "agentes trabalhando", "Q.A. cético: testes e revisão de código", "pessoa ou engenheiro revisor", "prontas para produção", "implantadas em produção") e limite de 6 cartões + link "+N nesta estação · ver na lista". Cartões: projeto, título (até 3 linhas), linha de status contextual (ex.: `FALTA PROVA`, `PRONTA PARA REVISAR`, `Q.A. TESTANDO`, `APROVADA · pronta para produção`, `EM DEPLOY`, `IMPLANTADA`), rodapé com responsável e ação (Revisar em âmbar, Ver Q.A., Ver prova, Acompanhar, Despachar, Fazer deploy ou Ver entrega). Só cartões de **Revisão** com prova pronta são arrastáveis (alça `grip`); soltar em **Deploy** aprova e soltar em **A fazer** abre o `<dialog>` nativo de devolução (Solicitar mudanças / Rejeitar + notas obrigatórias). Durante o arraste, as colunas-alvo ganham contorno tracejado e a legenda "Solte para aprovar/devolver". No desktop as 6 colunas cabem em 1440px (~178px cada); abaixo de 1240px a esteira rola na horizontal com scroll-snap e a ordem visual passa a ser **Revisão → Deploy → Testando → Fazendo → A fazer → Concluído** (o que pede decisão primeiro), com colunas de 272px–82vw no mobile.
- **Projeto e workspace local** — a página do projeto tem o painel **Workspace local** (caminho, estado, branch/commit/alterações locais, **Clonar repositório**, **Atualizar (git pull)**, **Trocar pasta**), o painel **GitHub · backlog** (**Importar issues abertas**, **Exportar issues (JSON)**) e, abaixo da grade, **Acordos da obra**: três cartões (Princípios de design, Metas do projeto, Pesquisa empírica) editáveis em *Editar projeto*. O formulário de projeto ganhou o campo **Comando de deploy (opcional)**. A tarefa tem o painel **Issue no GitHub** com o vínculo ou **Publicar como issue no GitHub**.
- **Novo projeto e seletor de pastas** — formulário em `panel-form` com o campo de pasta local em linha (input mono + botão **Escolher pasta…**). O seletor é um `<dialog>` nativo com cabeçalho, breadcrumbs mono, aviso verde quando a pasta é um repositório GitHub, lista de subpastas (ícone `folder`, etiqueta `git · dono/repo`, chevron), estado de erro em vermelho e rodapé com o caminho atual + **Cancelar** / **Usar esta pasta**. A lista só mostra diretórios permitidos.
- **Entregas** — lista densa em linhas (marca de status, título, projeto, responsável, checks, execuções, PR/issue; chip de status e tempo à direita); filtros por status em chips, agora com os oito status do fluxo.
- **Tarefa** — o topo se adapta à estação:
  - **Testando**: chips de status e prova no cabeçalho, e a coluna principal abre com **Fase de testes (Q.A.)** (`#revisao`): checklist **Prova antes da revisão**, bloco do Fiscal de Obras (em andamento com spinner, veredito com parecer, não concluído ou aviso "sem Fiscal ativo"), botão **Enviar para revisão** (habilitado só com prova pronta e sem execução/checks rodando) e `<details>` **Devolver para ajustes sem esperar**.
  - **Revisão**: chips de status e prova no topo; a coluna principal abre com **Decisão humana** (`#revisao`): **Prova antes da decisão**, aviso âmbar se faltar prova, bloco **Revisão automática** (quando ligada ou quando já houve run de revisão: em andamento, veredito/parecer ou falha), lembrete de merge de PR, formulário Aprovar / Solicitar mudanças / Rejeitar (revisor + notas). Ordem visual via CSS `order`: decisão → execução → checks → histórico.
  - **Deploy**: painel **Deploy** (`#revisao`) com o aceite registrado, comando configurado (ou explicação do deploy manual), botão **Fazer deploy** (com confirmação), callout de **Deploy em andamento** (com polling) ou de falha com a saída e botão **Tentar deploy de novo**. Em **Concluído**, o mesmo painel vira **Entrega implantada** com data e saída do deploy.
  - Nos demais status, a ordem é Pedido → Execução, com o painel de próxima etapa explicando o que falta (ex.: "Ao concluir, a tarefa entra em Testando").
  - O `Pedido` renderiza Markdown com `MarkdownHelper`; **Mudanças no workspace** (`git diff` somente leitura) aparece em Testando, Revisão ou sempre que houver alterações não commitadas.
- **Ajustes** (`/ajustes`) — painéis: **Revisão automática e merge de PR** (auto-approve desligado por padrão, critérios de revisão em textarea mono, merge do PR ao aprovar, método merge/squash/rebase) e **Testes (Q.A.) e deploy** (ligar/desligar Fiscal de Obras, critérios de Q.A. em textarea mono, timeout de deploy em segundos), além de workspace, revisor padrão, checks e limites.
- **Sidebar** — marca em Barlow Condensed com etiqueta "LAB", ícone `factory` em placa de aço, item ativo em fundo azul suave + borda azul, cartão de status do OpenCode e nota de projeto experimental. Largura 244px; abaixo de 1024px vira topbar + barra inferior flutuante. A navegação tem cinco abas: **Trabalho, Entregas, Equipe, Painel, Ajustes**.
- **Botões e campos** — primário azul com texto quase preto, ghost em superfície 2, perigo-ghost com contorno vermelho; inputs em `--bg-deep` com foco em anel azul. O formulário **Executar** agrupa os agentes em `<optgroup>` ("Coordenação" e "Equipe de obra") com o papel de cada um ao lado do nome e não oferece o **Fiscal de Obras** como construtor; o campo **Modo** só aparece para a coordenação supervisionada. Diálogos (`<dialog>` nativo) usam superfície, borda `--line-strong`, raio 14px, sombra de popover e backdrop com blur.

## Movimento

- Transições de 150–250ms com `cubic-bezier(0.22, 1, 0.36, 1)` em hover, foco, popovers e setas de recolher; `translateY(1px)` no pressionar de botões.
- O único movimento contínuo é o **asterisco girando** (`.spin-mark`), que comunica "trabalhando" — no Q.A., no deploy em andamento, na revisão automática e nas execuções. Nunca é decorativo.
- Polling discreto (1,8–3s) atualiza apenas as regiões `[data-live="true"]` (inclui deploy em andamento), preservando formulários.
- `prefers-reduced-motion` desliga rotações e transições.

## Acessibilidade e craft

- Texto principal/secundário com contraste ≥4.5:1 sobre as superfícies; tons de estado aparecem em texto/ícone sobre fundo tingido de baixa opacidade.
- Foco visível (`:focus-visible`) em todos os controles; `<summary>` nativos; botões-rádio reais (visualmente ocultos, foco preservado); `aria-label`/`aria-current`; alvos de toque ≥40px.
- Abaixo de 1024px: navegação inferior flutuante; a esteira rola dentro da própria caixa sem rolagem lateral da página; `page-head` empilha título e ações no mobile; a explicação do arraste some no mobile (`.board-help-drag`).
- Layout verificado em 390×844, 1000×700, 1440×900 e larguras intermediárias (breakpoints em 1240px, 1023px e 720px).
- Gráfico de barras com rótulo direto do dia atual e `role="img"` com descrição; números com unidade/período no rótulo.

## Arquivos

- `app/assets/stylesheets/application.css` — tokens, componentes, telas e responsividade (fonte única de verdade).
- `app/assets/fonts/` — Geist, Geist Mono e Barlow Condensed (self-hosted).
- `app/helpers/icon_helper.rb` — biblioteca de ícones SVG (um conjunto, traço 1,75; inclui `flask`, `rocket`, `upload`, `send`).
- `app/helpers/markdown_helper.rb` — Markdown mínimo e seguro para descrições/resultados.
- `app/views/` — ERB + Hotwire (Turbo/Stimulus), sem build step.
- `app/javascript/controllers/` — `poll`, `search`, `collapse`, `board`, `dispatch-form`, `directory-picker`.
- `config/agents/` — `AGENTS.md` global + `<id>/AGENTS.md` por agente; `docs/manual/` + `public/docs/arquitetura.html` — fonte e saída do **Manual do projeto** (HTML único, offline), gerado por `ruby docs/manual/build.rb`.
