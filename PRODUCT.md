# PRODUCT.md — Fábrica Lab

> **Aviso:** projeto experimental para estudo. Sem garantias de produção, autenticação ou isolamento forte.

## O que é

Fábrica Lab é uma **software factory experimental** em Ruby on Rails para visualizar e gerenciar o trabalho de agentes de IA. Ela transforma um pedido (tarefa ou issue do GitHub) em um processo repetível: definição de trabalho → execução por agentes em ambiente isolado → Q.A. cético → verificação com evidências → revisão humana (ou engenheiro revisor opcional) → deploy → acompanhamento.

O desenho segue o que os artigos da Encore e da Vercel descrevem como *AI software factory*: a esteira ao redor do agente (intake, escopo, permissões, verificação, aceite, recuperação) importa tanto quanto o modelo.

## Para quem

- **Você, pesquisadora(o) ou engenheira(o) de plataforma** que quer observar, na prática, como agentes de IA se comportam dentro de um processo com guardrails.
- **Times pequenos** estudando como revisar mudanças geradas por agentes sem perder o rastro de o que foi testado, por quem e com qual evidência.

## Trabalhos a realizar (jobs)

1. Ver, em uma tela só, **quem está trabalhando agora** por projeto (líder + subagentes), com estado explícito: trabalhando, aguardando, concluído, falhou, interrompido, ocioso.
2. **Definir trabalho**: pedido original, critérios de aceite verificáveis, prioridade, responsável.
3. **Executar com supervisão**: delegar a uma equipe supervisionada (`supervised-agents`: líder + subagentes, checkpoints em SQLite, reinícios com orçamento) ou abrir uma sessão OpenCode real no workspace (agente `build`/`plan` com ferramentas).
4. **Verificar com evidências**: rodar checks (comandos) no workspace e guardar saída, código de saída, duração e revisão.
5. **Revisar com decisão humana por padrão**: aprovar, solicitar mudanças ou rejeitar com notas; o feedback volta automaticamente no próximo objetivo do agente. Opcionalmente, o Mestre de Obras pode revisar e aprovar como revisor automático (desligado por padrão); aprovar pode aprovar e mergear o PR aberto via `gh`.
6. **Recuperar e retomar**: interromper uma execução preserva o checkpoint; retomar continua sem refazer o que já foi commitado.
7. **Carregar backlog do GitHub**: issues abertas de um repositório viram tarefas, de forma idempotente.
8. **Medir a fábrica**: execuções ativas, taxa de conclusão, tempo médio, reinícios, aprovação humana, checks, uso de IA, atividade recente.
9. **Publicar com controle**: tarefas aprovadas vão para **Deploy**; o botão Fazer deploy executa o comando configurado no projeto (ou registra o deploy manual) e só o sucesso leva a **Concluído**.

## Princípios

- **Aceite humano por padrão; automação é opt-in e rastreável.** Nenhum agente aprova a própria entrega. O auto-approve pelo Mestre de Obras nasce desligado e só aprova com prova pronta + veredito `APROVAR`; o merge do PR aberto via `gh` é configurável e nunca é feito por quem construiu. O deploy só roda por clique humano em um comando configurado.
- **Estado explícito para trabalho inacabado.** "Interrompido", "falhou" e "aguardando" são cidadãos de primeira classe, não erros escondidos.
- **Evidência antes de opinião.** Checks mostram comando, saída, código e revisão; resultados de agentes ficam registrados na linha do tempo.
- **Durabilidade onde importa.** O runtime supervisionado grava cada passo em SQLite antes de seguir; a UI espelha esse estado no PostgreSQL.
- **Estudo, não produção.** O agente OpenCode roda com permissões restritas por sessão (sem shell por padrão, sem rede, sem leitura de `.env`/segredos e sem acesso fora do workspace), mas não há sandbox de container; o acesso à interface é local por padrão e pode ser protegido com HTTP Basic opcional. Não há RBAC nem isolamento multiusuário.

## Não-objetivos (por enquanto)

- Autenticação, multiusuário e autorização por papéis.
- Sandbox de containers ou isolamento forte entre projetos/máquinas.
- Auto-deploy ou pipeline de publicação com estágios/rollback. Auto-approve e merge de PR via `gh` existem como opções explícitas (auto-approve desligado por padrão), nunca como aprovação da própria entrega.
- Execução distribuída em vários nós ou fila com garantia exactly-once para efeitos externos.

## Sinais de sucesso do estudo

- Consegue-se explicar, olhando a linha do tempo de uma tarefa, por que ela avançou ou parou.
- Uma falha de subagente é recuperada do checkpoint sem repetir passos já commitados.
- Uma execução interrompida (SIGTERM) pode ser retomada e concluir.
- Um revisor humano recebe execução + checks + PR e registra uma decisão rastreável.
- Issues do GitHub alimentam o backlog sem duplicar tarefas.
