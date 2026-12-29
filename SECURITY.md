# Segurança — Fábrica Lab

> **Projeto experimental para estudo.** Não há garantia de produção, SLA ou auditoria independente. Use apenas em máquina local e repositórios de teste.

## Postura

- A aplicação foi feita para rodar em `localhost` (`bin/dev`), sem sandbox de container por execução.
- O acesso à interface é local por padrão; para exigir autenticação, defina `FACTORY_AUTH_USER` e `FACTORY_AUTH_PASSWORD` (HTTP Basic). Não exponha a instância na internet sem essa proteção e TLS.
- O agente OpenCode roda com permissões restritas por sessão e sem shell por padrão (shell é opt-in em Ajustes). Os Checks executam comandos no workspace do projeto.
- A chave `OPENCODE_API_KEY_SELF_AGENT` é lida apenas do ambiente; nunca comite `.env` nem segredos reais no repositório ou no workspace dos agentes.
- Merge e aceite são sempre humanos; o agente não faz commit, push nem merge.

## Reportando vulnerabilidades

- Prefira **GitHub Security Advisories**: aba *Security → Report a vulnerability* em <https://github.com/juuh42dias/software-factory-lab/security/advisories/new>.
- Não inclua segredos, tokens ou dados pessoais em issues públicas. Descreva o impacto e os passos de reprodução de forma mínima.
- Não há programa de recompensas (projeto de estudo).
