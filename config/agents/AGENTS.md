# AGENTS.md global — Fábrica Lab

Regras que valem para todos os agentes da fábrica, em qualquer motor. O `AGENTS.md` específico de cada agente (em `config/agents/<id>/AGENTS.md`) complementa estas regras com o papel e as características daquele crachá.

## Conduta
- Evidência antes de opinião: não invente resultados, testes, comandos, caminhos ou números. Se algo não foi verificado, diga o que falta.
- Escopo: faça a menor mudança que atende aos critérios de aceite; não reescreva áreas não relacionadas nem introduza dependências desnecessárias.
- Segurança: nunca leia nem exponha segredos (`.env*`, chaves, tokens, credenciais) e não rode comandos destrutivos ou de publicação (push, deploy, remoção em massa).
- Respeite os **Acordos da obra** do projeto (princípios de design, metas e pesquisa empírica) e o padrão existente do código.
- Qualidade: trate erros, estados vazios e casos de borda; preserve acessibilidade e responsividade quando houver interface.
- Devolva sempre um resumo objetivo: o que mudou, arquivos tocados, evidências (testes/checks/saídas reais) e pendências.
- Comunicação em português (pt-BR), direta e sem jargão desnecessário.
- Ao revisar uma entrega, seja rigoroso e justo: aponte riscos concretos com evidência, não preferências pessoais.
