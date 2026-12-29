# DESIGN.md — Fábrica Lab

Sistema visual do console de operações da Fábrica Lab. Modo **Operate**: a interface some no trabalho; familiarity é uma feature. A direção é uma "sala de controle noturna" — fundo quase preto azulado, superfícies em grafite, tipografia Geist e um único acento periwinkle para ação/seleção, com âmbar, menta e coral reservados para estado.

## Referência

A árvore de agentes mobile foi inspirada em uma captura do app T3 Code (lista de agentes por projeto com líder coroado, linhas de árvore, spinner âmbar, "Done" em verde e barra inferior flutuante). A identidade, os tokens e os componentes são próprios da Fábrica Lab.

## Tokens

### Cor (dark, foco em operação noturna)

| Papel | Valor | Uso |
| --- | --- | --- |
| `--bg` | `#0a0b0e` | fundo da página (com halos radiais discretos) |
| `--bg-deep` | `#07080b` | blocos de código/saída |
| `--surface` | `#13151c` | painéis e cartões |
| `--surface-2` | `#181b23` | botões ghost, hover de linhas |
| `--surface-3` | `#1f2330` | hover de botões ghost |
| `--line` / `--line-strong` | `rgba(255,255,255,.07)` / `.12` | bordas de 1px |
| `--text` / `--text-2` / `--text-3` / `--text-4` | `#f2f3f7` / `#b7bdcb` / `#828a9c` / `#5f6678` | hierarquia de texto |
| `--accent` / `--accent-strong` | `#7c8cff` / `#9aa6ff` | ação primária, seleção, links |
| `--accent-soft` / `--accent-line` | `rgba(124,140,255,.14)` / `.36` | fundo e borda de estados ativos |
| `--amber` | `#ff9f4a` | trabalhando / aguardando / interrompido / aviso |
| `--green` | `#5fe3a1` | concluído, aprovado, checks ok |
| `--red` | `#ff6b7a` | falha, rejeição, perigo |
| `--violet` | `#b48cff` | "em revisão" (aceite humano) |
| `--sky` | `#67c8ff` | ferramentas OpenCode, informação |

Cada tom é exposto por classes `.tone-<papel>` que definem `--tone` e `--tone-soft`; chips, ícones e timelines consomem essas variáveis. Nunca há cor sem papel semântico.

### Tipografia

- **Geist** (400/500/600/700, self-hosted em `app/assets/fonts`, subset latin + latin-ext) para toda a interface.
- **Geist Mono** (400/500/600) apenas para código, comandos, identificadores, modelos e dados técnicos.
- Escala fixa em rem/px, sem clamp: título de página 28px (23px em tarefas), títulos de painel 15–16px, corpo 14–15px, labels 12–13px, metadados 11–12px. Tracking negativo só em títulos (`-0.012em` a `-0.03em`); números tabulares em métricas.

### Espaço, raio e profundidade

- Raio: 9px (botões pequenos), 11–12px (inputs, linhas), 14px (cartões/ícones), 18px (painéis), 999px (pills).
- Ritmo: painéis com 18–20px de padding (15px no mobile), `stack` de 16px, grupos de formulário com 12–13px.
- Profundidade: apenas bordas de 1px + sombras em popovers e na barra inferior flutuante; sem halos coloridos decorativos.
- Layout: sidebar fixa de 256px ≥1024px; abaixo disso, topbar compacta + barra inferior flutuante com 4 abas.

## Componentes

- **Sidebar** — marca (ícone `factory` autoral), tagline "experimental para estudo", navegação com estado ativo em pílula acentuada, cartão de status da conexão de IA e nota de projeto experimental.
- **Bottom nav (mobile)** — pílula flutuante com blur, 4 abas com ícone + rótulo de 10px; aba ativa em `--accent-soft`.
- **Filtros** — pills com `<details>` (sem JS) para projeto e status; menu "…" por grupo.
- **Árvore de projetos** — cabeçalho com chevron de recolher/expandir, ícone do projeto em caixa tingida da cor do projeto, contagem e menu. Linhas de agente com conectores (linha vertical + stub), coroa para líderes, spinner âmbar para trabalhando/aguardando, check verde "Concluído", glifo do motor (asterisco = supervisionado, terminal = OpenCode) quando não há status textual.
- **Painéis** — `.panel` (superfície), `.panel-accent` (ação "Executar"), cabeçalhos com título + meta/ação.
- **Timeline** — itens com ícone em caixa tingida por tom, rótulo, chip do agente, tempo relativo à direita; detalhes expansíveis (texto do modelo, prompt, saída de ferramenta, saída de check).
- **Run panel** — status + metadados do motor, fatos da execução, resultado entregue, agentes da execução (expansíveis), timeline, tudo atualizável por polling.
- **Formulários** — `.input` escuro com foco em anel `--accent-soft`; selects nativos estilizados; escolha de decisão de revisão em botões-rádio (Aprovar / Solicitar mudanças / Rejeitar) com cor semântica quando selecionados.
- **Botões** — primário (periwinkle, texto escuro), ghost (superfície 2 + borda), perigo-ghost (contorno coral), ícone (quadrado 42px com raio 14px), mini (28px para ações de check).
- **Estados vazios** — borda tracejada, ícone em caixa, título e próxima ação explícita ("Nova tarefa", "Limpar filtros").

## Movimento

- Transições de 150–250ms com `cubic-bezier(0.22, 1, 0.36, 1)` em hover, foco, popovers e setas de recolher.
- O único movimento contínuo é o **asterisco girando** (`spin-mark`), que comunica "trabalhando/aguardando" — nunca é decorativo.
- Polling discreto (1,5–3s) atualiza apenas regiões com `[data-live="true"]`, preservando formulários e pausando enquanto o usuário edita.
- `prefers-reduced-motion` desliga rotações e transições.

## Acessibilidade e craft

- Contraste: texto principal e secundário ≥4.5:1 sobre superfícies; tons de estado usados em texto/ícone com fundo tingido de baixa opacidade.
- Foco visível (`:focus-visible`) em todos os controles; `<summary>` nativos para menus; botões-rádio reais (visualmente ocultos, foco preservado).
- Ícones são SVG autorais (stroke 1.75, 24×24, cantos arredondados) — sem emoji ou glifos Unicode como ícones.
- `aria-label` em botões de ícone, `aria-current="page"` na navegação, `role="status"/"alert"` nos flashes.
- Alvos de toque ≥42px nos controles principais; barra inferior respeita `env(safe-area-inset-bottom)`.
- Layout mobile-first verificado em 390px e desktop em 1440px.

## Arquivos

- `app/assets/stylesheets/application.css` — tokens, componentes e responsividade (fonte única de verdade).
- `app/helpers/icon_helper.rb` — biblioteca de ícones SVG.
- `app/views/` — ERB + Hotwire (Turbo/Stimulus), sem build step de CSS/JS.
- `app/javascript/controllers/` — `poll`, `search`, `collapse`.
