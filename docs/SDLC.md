# SDLC.md — O ciclo de desenvolvimento com o harness, em diagramas

Documento **descritivo e visual**, com os diagramas em Mermaid. Mostra por onde
uma mudança passa depois que o harness está instalado, e por onde o próprio harness passa num repositório.
Não cria regra: cada passo aponta para a regra de `HARNESS.md` que o sustenta.

Se divergir do código, o código manda e esta página está velha. Alinhado a
`HARNESS.md` v2.2 · produto v0.4.0.

| diagrama | pergunta que responde |
|---|---|
| [1. O ciclo de uma mudança](#1-o-ciclo-de-uma-mudança) | quem faz o quê, do pedido ao merge |
| [2. O gate de fim de turno](#2-o-gate-de-fim-de-turno) | o que o `verify.sh` decide a cada turno |
| [3. Onde cada verificação mora](#3-onde-cada-verificação-mora) | qual camada pega o quê, e a que custo |
| [4. Da adoção à remoção](#4-da-adoção-à-remoção) | a vida do harness num repositório |

---

## 1. O ciclo de uma mudança

```mermaid
sequenceDiagram
    actor P as Pessoa
    participant A as Agente
    participant H as Harness
    participant CI
    P->>A: pede a mudança
    A->>A: /plan: premissas e critério de aceitação
    A->>P: plano
    P->>A: aprovado
    loop até o gate passar, ou o anti-loop liberar
        A->>H: Edit / Write
        H-->>H: on-edit.sh registra e formata, mudo
        A->>H: fim do turno (hook Stop)
        H->>H: verify.sh roda os gates nos arquivos da sessão
        H-->>A: exit 2 com o erro, se algo novo reprova
    end
    A->>A: /review e /ship
    A->>CI: abre o PR
    CI->>CI: os mesmos gates
    CI->>P: verde
    P->>P: merge, decisão humana
    Note over A,H: em toda tool call: permissions.deny + guard-prod.sh
```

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

Duas coisas acontecem em **toda** etapa, e por isso o diagrama as deixa numa nota: as permissões
(`permissions.deny`) e o `guard-prod.sh` barram escrita em produção e leitura de
`.env` a cada tool call (P2, A2 → R5), e cada decisão de hook vira uma linha na
trilha que o `/stats` interpreta depois (V12 → R6). É por aí que o ciclo fecha:
erro recorrente vira gate ou linha de `CLAUDE.md` (P6, G5 → R6).

O que o ciclo **não** tem hoje, declarado: nenhum gate roda a suíte de testes e
nenhum mede cobertura (`ESTRUTURA.md` §7, proposta em
`propostas/gates-de-teste.md`).

---

## 2. O gate de fim de turno

```mermaid
flowchart TD
    S(["Agente conclui o turno<br/>hook Stop"]) --> E{"Editou algo<br/>nesta sessão?"}
    E -- não --> F(["Turno encerra<br/>exit 0 · trilha"])
    E -- sim --> L{"Anti-loop<br/>tentativa > N?"}
    L -- sim --> R["Libera com aviso<br/>released · revise à mão"]
    R -.-> F
    L -- não --> G["Roda os gates<br/>fronteira → tamanho → testes → lint → tipo"]
    G --> N{"Algo novo?<br/>fora do baseline"}
    N -- "não · zera a conta" --> F
    N -- sim --> X["Devolve o erro<br/>exit 2"]
    X -- agente corrige --> S
    classDef focal fill:#ECE7FE,stroke:#400FF2,color:#18233C
    class X focal
```

- **Ordem dos gates:** fronteira, tamanho, casos de teste (T4), lint, typecheck.
  Lint e typecheck só
  entram se estavam verdes no dia da instalação — ligar gate que reprova
  trabalho legítimo é o modo de fracasso nº 1 (`INTENT.md` §11).
- **"Algo novo"** é literal: fronteira, tamanho e casos de teste comparam contra o baseline, e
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

```mermaid
flowchart TB
    L1["<b>L1 · Contexto</b><br/>CLAUDE.md raiz e por módulo<br/>sempre carregado · custo zero"]
    L2["<b>L2 · Permissão</b><br/>permissions.deny · guard-prod.sh<br/>a cada tool call · custo zero"]
    L3["<b>L3 · Formatação</b><br/>on-edit.sh<br/>por edição · ~200 ms"]
    L4["<b>L4 · Verificação</b><br/>verify.sh → gates com catraca<br/>por turno · segundos"]
    L5["<b>L5 · Julgamento</b><br/>/review · subagente architect<br/>pré-PR · caro"]
    L6["<b>L6 · Rede final</b><br/>CI com os mesmos scripts<br/>por push · minutos"]
    L1 --- L2 --- L3 --- L4 --- L5 --- L6
    classDef focal fill:#ECE7FE,stroke:#400FF2,color:#18233C
    class L4 focal
```

A regra de alocação (`HARNESS.md` §3 → R9): por edição, só o que é grátis para
o contexto; por turno, o que precisa realimentar o agente; no CI, o que só
precisa impedir o merge. A especificação não aparece na pilha porque é etapa,
não camada — ela fica no diagrama 1.

---

## 4. Da adoção à remoção

```mermaid
flowchart LR
    R(["Repositório alvo"]) --> C{"Tem código?<br/>plan-install"}
    C -- sim --> A["Audita<br/>harness:audit"]
    A --> T["Retrofit<br/>fases 1 → 2 → 3"]
    C -- não --> B["Scaffold<br/>template + nomes"]
    T --> F["Fumaça<br/>viola de propósito"]
    B --> F
    F --> O["Opera<br/>gates + /stats"]
    O -. se sair .-> X["Remove<br/>harness:remove"]
    classDef focal fill:#ECE7FE,stroke:#400FF2,color:#18233C
    class O focal
```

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

Os quatro diagramas são blocos `mermaid` dentro desta página: texto puro, que o
GitHub desenha sozinho. Para mudar um passo, edite a linha dele no bloco; a
sintaxe está em [mermaid.js.org](https://mermaid.js.org/intro/syntax-reference.html).
O nó em destaque usa a classe `focal`, a mesma em todos os diagramas.
