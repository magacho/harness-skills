# SDLC.md — O ciclo de desenvolvimento com o harness, em diagramas

Documento **descritivo e visual**. Mostra por onde uma mudança passa depois que
o harness está instalado, e por onde o próprio harness passa num repositório.
Não cria regra: cada passo aponta para a regra de `HARNESS.md` que o sustenta.

Se divergir do código, o código manda e esta página está velha. Alinhado a
`HARNESS.md` v2.2 · produto v0.3.0.

| diagrama | pergunta que responde |
|---|---|
| [1. O ciclo de uma mudança](#1-o-ciclo-de-uma-mudança) | quem faz o quê, do pedido ao merge |
| [2. O gate de fim de turno](#2-o-gate-de-fim-de-turno) | o que o `verify.sh` decide a cada turno |
| [3. Onde cada verificação mora](#3-onde-cada-verificação-mora) | qual camada pega o quê, e a que custo |
| [4. Da adoção à remoção](#4-da-adoção-à-remoção) | a vida do harness num repositório |

---

## 1. O ciclo de uma mudança

![Swimlane: pessoa pede e aprova o plano, agente implementa, o gate de fim de turno devolve o erro até passar, CI e merge humano](sdlc/ciclo-de-uma-mudanca.svg)

| etapa | quem | o que acontece | regra |
|---|---|---|---|
| especificar | agente, na thread principal | `/plan` lê os `CLAUDE.md`, diz onde a mudança cai e entrega **premissas** e **critério de aceitação**. Não escreve código | E1–E7 → R11 |
| aprovar o plano | pessoa | o ponto de aprovação humana mais barato que existe: antes da primeira linha | E6 → R11 |
| implementar | agente, na thread principal | o desenvolvedor não é subagente: delegar faria a thread perder o contexto do próprio trabalho | `HARNESS.md` §8 |
| registrar edição | `on-edit.sh` | anota o caminho editado e formata. Mudo, assíncrono, nunca bloqueia | V1, V2 → R2, R9 |
| gates do turno | `verify.sh` | roda os gates sobre os arquivos da sessão; reprovou, `exit 2` devolve o erro ao agente **no mesmo turno**, com o contexto ainda carregado | V3–V5 → R2 |
| revisar e entregar | agente | `/review` não repete o gate e delega ao `architect`; `/ship` cita só comando que passou na instalação | G3 → R9, C4 → R1 |
| rede final | CI | os mesmos scripts, invocados de outro lugar — não há segunda implementação | P8 → R12 |
| merge | pessoa | decisão humana. Produção nunca é do agente | A1, A2 → R5 |

Duas coisas acontecem em **toda** etapa e não cabem numa raia: as permissões
(`permissions.deny`) e o `guard-prod.sh` barram escrita em produção e leitura de
`.env` a cada tool call (P2, A2 → R5), e cada decisão de hook vira uma linha na
trilha que o `/stats` interpreta depois (V12 → R6). É por aí que o ciclo fecha:
erro recorrente vira gate ou linha de `CLAUDE.md` (P6, G5 → R6).

O que o ciclo **não** tem hoje, declarado: nenhum gate roda a suíte de testes e
nenhum mede cobertura (`ESTRUTURA.md` §7, proposta em
`propostas/gates-de-teste.md`).

---

## 2. O gate de fim de turno

![Fluxograma do verify.sh: pula sem edição, libera depois de N tentativas, senão roda os gates e devolve exit 2 quando algo novo reprova](sdlc/gate-de-turno.svg)

- **Ordem dos gates:** fronteira, tamanho, lint, typecheck. Lint e typecheck só
  entram se estavam verdes no dia da instalação — ligar gate que reprova
  trabalho legítimo é o modo de fracasso nº 1 (`INTENT.md` §11).
- **"Algo novo"** é literal: fronteira e tamanho comparam contra o baseline, e
  só o que não estava lá reprova. O baseline só encolhe (V7, V10 → R7).
- **Escopo estreito:** o projeto roda inteiro, mas só erro em arquivo da sessão
  volta ao agente (V4 → R2, R9).
- **Anti-loop:** depois de `anti_loop_tries` tentativas (padrão 3) o gate libera
  com aviso e zera a conta. É o evento `released` da trilha — o mais importante,
  porque é o harness deixando passar o que não passou (V5 → R2).
- **Códigos de saída dos gates:** `0` nada novo · `1` violação nova · `3` gate
  indisponível, dito em voz alta e sem bloquear (D4). No hook, `exit 2` é o
  bloqueio.

---

## 3. Onde cada verificação mora

![Pilha de seis camadas, da mais barata à mais cara: contexto, permissão, formatação, verificação, julgamento e CI](sdlc/camadas-de-verificacao.svg)

A regra de alocação (`HARNESS.md` §3 → R9): por edição, só o que é grátis para
o contexto; por turno, o que precisa realimentar o agente; no CI, o que só
precisa impedir o merge. A especificação não aparece na pilha porque é etapa,
não camada — ela fica no diagrama 1.

---

## 4. Da adoção à remoção

![Fluxograma: com código, audit e retrofit; sem código, scaffold; os dois passam pela fumaça, operam, e podem sair pelo harness:remove](sdlc/adocao-do-harness.svg)

| etapa | o que faz | onde |
|---|---|---|
| tem código? | `plan-install.sh` decide o modo e dá o veredito `merece_harness`; quando é `false`, a skill diz por quê e para | `USAGE.md` §4 |
| audita | `harness:audit`, read-only: três listas — remover, corrigir, adicionar | `USAGE.md` §3 |
| retrofit | modo A, fases 1 → 2 → 3 (hooks e permissões, catracas, contexto), com checkpoint humano entre cada uma. Não toca código-fonte | `USAGE.md` §5 |
| scaffold | modo B: copia o template com os nomes de módulo do domínio | `USAGE.md` §6 |
| fumaça | planta uma violação por gate e exige reprovação. Gate que nunca reprovou não é gate | V9 → R3 |
| opera | o ciclo do diagrama 1, a cada mudança | — |
| remove | `harness:remove`: só sai o que a marca `harness-generated` prova intocado; o `settings.json` volta ao que era | D3 → R10 |

---

## Como editar os diagramas

A fonte de cada diagrama é o `.html` em `docs/sdlc/`, feito com a skill
[diagram-design](https://github.com/cathrynlavery/diagram-design), com a
paleta e a tipografia da Bemobi (Google Sans Flex), e passa nos dois checks
dela, `self_check.py` e `verify_geometry.py`. O `.svg` ao lado é o `<svg>` do HTML copiado como está, para o GitHub
renderizar nesta página. Depois de editar um HTML, regere o SVG:

    cd docs/sdlc && for f in *.html; do sed -n '/<svg /,/<\/svg>/p' "$f" | sed 's/^      //' > "${f%.html}.svg"; done
