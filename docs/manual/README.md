# Manual do projeto — fonte

O **Manual do projeto** publicado em [`public/docs/arquitetura.html`](../../public/docs/arquitetura.html)
(servido em `/docs/arquitetura.html`) é gerado a partir desta pasta.

## Como editar

| Arquivo | Conteúdo |
| --- | --- |
| `00-head.html` | `<head>`, CSS completo (tokens, layout, componentes, responsivo, impressão), sprite de ícones SVG, trilho lateral e abertura do `<main>` |
| `01-capa.html` | Capa, capítulo 01 (tese) e capítulo 02 (esteira, prova, laboratório interativo, capturas) |
| `02-arquitetura.html` | Capítulo 03 (diagrama de containers), 04 (motores, equipe, prompt) e 05 (ER e espelho) |
| `03-decisoes.html` | Capítulo 06 (20 ADRs) e 07 (segurança, permissões, não-objetivos) |
| `04-prova.html` | Capítulos 08–11 (prova real, qualidade, operação, referências), rodapé, `<dialog>` de zoom e JavaScript |
| `img/*.webp` | Capturas otimizadas (1440×900 e 390×844) usadas nas figuras |
| `build.rb` | Monta as partes em ordem e embute fontes e imagens |

## Como gerar

```bash
ruby docs/manual/build.rb
```

O script:

1. concatena `00-head.html` … `04-prova.html`;
2. troca `{{FONT:nome}}` por `data:font/woff2;base64,…` lendo `app/assets/fonts/<nome>.woff2`
   (hoje: `geist-latin`, `geist-mono-latin`, `barlow-condensed-600`, `barlow-condensed-700`);
3. troca `{{IMG:nome}}` por `data:image/webp;base64,…` lendo `img/<nome>.webp`;
4. grava o arquivo único em `public/docs/arquitetura.html` (≈ 900 KB, sem CDN nem requisição externa).

Qualquer token sem arquivo correspondente interrompe o build.

## Capturas

As figuras usam capturas reais da aplicação em desenvolvimento (`http://127.0.0.1:3210`):

- `trabalho.webp` — tela Trabalho em 1440×900 (seis estações; hoje capturada com dados de vitrine em banco temporário)
- `tarefa.webp` — tarefa em Revisão com prova pronta e PR vinculado (1440×900)
- `painel.webp`, `equipe.webp` — telas Painel e Equipe (1440×900)
- `acordos.webp` — painel “Acordos da obra” na página do projeto
- `trabalho-mobile.webp` — tela Trabalho em 390×844

Convenção: PNG em 1440×900 → `cwebp -q 82 -m 6 -metadata none entrada.png -o img/nome.webp`.

## O que o documento carrega de intencional

- **Mundo visual do produto**: aço grafite, malha de blueprint, Barlow Condensed na display, Geist na leitura, Geist Mono em rótulos e dados; azul = acontecendo agora, âmbar = esperando uma pessoa, verde = verificado, vermelho = falhou.
- **Sem CDN**: diagramas são SVG inline (não Mermaid); fontes e imagens são data URIs; o JavaScript é vanilla e progressivo (o documento funciona sem ele).
- **Laboratório da prova**: reproduz em JS as mesmas decisões de `Factory::Proof` (execução + checks obrigatórios; PR opcional; resumo pelo primeiro bloqueio; Testando × Revisão; Q.A. como segunda porteira na explicação).
- **Impressão**: `@media print` esconde a navegação e força cor exata para preservar o mundo escuro no PDF.

## Aviso do detector (impeccable)

O detector ainda aponta dois itens intencionais: `overused-font` (Geist é a fonte de leitura definida no `DESIGN.md` do produto) e `codex-grid-background` (a malha de blueprint é a assinatura visual da Fábrica Lab). Os demais avisos são `tiny-text` em rótulos de 12–12,5 px dentro dos diagramas SVG.
