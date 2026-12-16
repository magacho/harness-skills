# ESTRUTURA.md — O que o harness já tem, peça por peça

Documento **descritivo**. É o mapa: que peças existem, onde moram, o que cada uma
decide e de qual regra ela vem. Não cria regra e não ensina a usar.

| se a pergunta é… | leia |
|---|---|
| por que existe | `INTENT.md` |
| qual é a regra | `HARNESS.md` |
| como foi construído e o que falta | `PLAN.md` |
| como usar, com saída real | `USAGE.md` |
| quem prova cada critério, e com que confiança | `CONFORMIDADE.md` |
| **que peças existem e como se encaixam** | este documento |
| por onde uma mudança passa, em diagramas | `SDLC.md` |

Se divergir do código, o código manda e esta página está velha. Alinhado a
`HARNESS.md` v2.3 · produto v0.4.0 · esta página v1.1

---

## 1. Visão de uma tela

O repositório tem **dois planos**, e quase toda confusão vem de misturá-los:

| plano | o que é | onde mora |
|---|---|---|
| **produto** | o plugin: três skills, dois comandos, scripts e assets | `plugin/` |
| **harness instalado** | o que as skills escrevem no repositório de quem adota | `.claude/**`, `.harness/**`, `CLAUDE.md` — no repositório alvo |
| **verificação do produto** | o que prova que o plugin faz o que diz | `scripts/validate.sh`, `evals/`, CI |
| **norma** | o porquê, as regras e o plano | `docs/` |

    plugin/
      .claude-plugin/plugin.json     nome, versão (uma das quatro cópias que o validate confere)
      commands/                      /harness:version · /harness:stats
      scripts/                       a implementação dos dois comandos
      skills/audit/                  diagnostica, read-only
        scripts/                     detect-stack · check-claims · outras-ferramentas · module-targets · boundary-status · size-status · test-status · context-size-status · telemetry-status
        reference/                   checklist de conformidade · modelo de relatório
      skills/install/                instala, dois modos
        scripts/                     plan-install · gen-config · gen-context · gen-commands · gen-agents · gen-baseline · scaffold · smoke-test · instrument-hook · merge-settings.jq
        scripts/adapters/node.sh     o único adaptador de fronteira implementado
        assets/retrofit/hooks/       os quatro hooks, uma cópia para os dois modos
        assets/commands/             /plan, /review, /stats — fonte única dos comandos
        assets/agents/               architect — fonte única dos subagentes
        assets/gate/                 os três gates com catraca (fronteira, tamanho, casos de teste)
        assets/telemetry/            emissor e leitor da trilha
        assets/template/             o scaffold do modo B, um projeto TS de quatro módulos
        reference/checkpoints.md     o que exibir e o que perguntar entre as fases
      skills/remove/                 desinstala, pela marca de versão
        scripts/                     remove.sh · unmerge-settings.jq
    docs/                            INTENT · HARNESS · PLAN · USAGE · CONFORMIDADE · adapters/ · adr/
    evals/                           run.sh · cases/ (uma família por arquivo) · fixtures/ (repositórios de teste + uma saída gravada)
    scripts/                         validate.sh · capture-usage.sh
    .github/workflows/validate.yml   CI do próprio produto

---

## 2. As skills

**A skill decide; o script executa** (`PLAN.md` §3). Todo passo determinístico —
detectar, contar, gerar config, plantar violação — é script com saída JSON e
código de saída. O modelo lê o JSON, conversa com a pessoa e escolhe; não
reimplementa a detecção.

### `harness:audit` — read-only

Porta de entrada. O relatório é a especificação do que o `install` precisa
fazer. Três listas: **remover**, **corrigir**, **adicionar**, e um sumário contra
o checklist de `HARNESS.md` §12.

| script | pergunta que responde | regra |
|---|---|---|
| `detect-stack.sh` | que stack, que layout, que harness já existe | — (contexto) |
| `check-claims.sh` | o `CLAUDE.md` — e `AGENTS.md`, `.cursorrules` e afins — afirma comando que não existe, ou diverge entre eles? | C4 → R1 |
| `outras-ferramentas.sh` | que instrução de outra ferramenta existe, e quem a lê (ADR 0003) | C4 → R1 |
| `module-targets.sh` | quais diretórios são módulos e alvos, inclusive em monorepo | C6 → R7 |
| `context-size-status.sh` | o `CLAUDE.md` passou de ~60 linhas na raiz ou ~15 no módulo? | C5 → R1, R9 |
| `boundary-status.sh` | quantas violações de fronteira uma catraca congelaria | V7 → R7 |
| `size-status.sh` | quantos god files, mediana, p95, quantos acima do teto | V10 → R4 |
| `test-status.sh` | runner, arquivos e casos de teste, skips e focos, cobertura configurada, CI roda a suíte — sem rodar teste | T4 → R2, R7 |
| `telemetry-status.sh` | a trilha existe, está ligada, o que registrou | V12, V13 → R6 |

Código de saída `3` em `boundary-status`, `size-status` e `test-status` significa **dimensão não
medida** — nunca "zero problemas" (`CONFORMIDADE.md` §5.2).

### `harness:install` — escreve, sempre com confirmação

Uma skill, dois modos. O que muda entre eles é o risco e a ordem, não o
mecanismo (`PLAN.md` §1, emenda).

| | modo A — retrofit | modo B — scaffold |
|---|---|---|
| gatilho | há código-fonte | não há |
| sequência | fase 1 → 2 → 3, checkpoint humano entre cada uma | copiar template → renomear módulos → dependências → catraca → fumaça |
| toca código-fonte | nunca | escreve o exemplo inicial |

| script | papel |
|---|---|
| `plan-install.sh` | read-only: modo, módulos, manifesto, gates que passam hoje, veredito `merece_harness` |
| `gen-config.sh` | porta de entrada das fases 1 e 3: hooks, permissões, `harness.json`. Exige `--owner` (D6) |
| `gen-context.sh` | fase 3, chamado pelo `gen-config.sh`: `CLAUDE.md` raiz enxuto e um por módulo existente |
| `gen-commands.sh` | instala `/plan`, `/review`, `/stats` e gera o `/ship`, nos dois modos; a diferença entre modos é derivada do estado do repositório, nunca de segunda cópia |
| `gen-baseline.sh` | fase 2: congela os dois baselines; recusa se regerar afrouxaria |
| `scaffold.sh` | modo B: copia o template com os nomes do domínio |
| `smoke-test.sh` | V9 e T9: planta violação nos três gates (ciclo, arquivo gordo, `.skip`), exige reprovação, remove |
| `instrument-hook.sh` | enxerta telemetria em hook editado à mão, sem mover uma linha dele (D3) |
| `gen-agents.sh` | instala o `architect` nos dois modos, com os módulos e o gate do repositório real |
| `merge-settings.jq` | une `settings.json` sem perder `deny` nem hook do projeto; recusa em vez de perder |

### `harness:remove` — desfaz, sempre com confirmação

O inverso da instalação, com a mesma regra (D3 → R10): só sai o que a marca
`harness-generated: <versão> sha=<hash>` prova que é do harness **e** está
intocado. Arquivo editado à mão fica e é relatado; arquivo sem marca nunca é
tocado. `remove.sh <repo>` mostra o manifesto sem escrever; `--apply` remove.
`unmerge-settings.jq` devolve o `settings.json` ao que era antes da instalação.

### Comandos do plugin

| comando | o que faz |
|---|---|
| `/harness:version` | versão da skill, versão que instalou o harness aqui, e se divergem |
| `/harness:stats` | exibe a trilha deste repositório, ou de todos na máquina |

---

## 3. O que fica no repositório alvo

Lista completa, com a saída real, em `USAGE.md` §7. Aqui, por função:

### Hooks — o gatilho, nunca a decisão (P8 → R12)

| hook | evento | faz | bloqueia? | regra |
|---|---|---|---|---|
| `guard-prod.sh` | `PreToolUse` (Bash) | nega escrita em produção, token a token pelo verbo; a recusa diz o que fazer | sim | A2, A4 → R5, R1 |
| `on-edit.sh` | `PostToolUse` (Edit/Write) | registra o caminho editado, formata com o formatador que o projeto já tem | nunca — assíncrono e mudo | V1, V2 → R2, R9 |
| `verify.sh` | `Stop` | roda os gates sobre os arquivos da sessão; `exit 2` devolve o erro ao agente | sim | V3, V4, V5 → R2 |
| `cleanup.sh` | `SessionEnd` | apaga o rastro de sessão em `/tmp` | não; fora da trilha de propósito | — |

### Gates — o que o `verify.sh` chama, na ordem

| # | gate | oráculo | catraca | entra no gate quando |
|---|---|---|---|---|
| 1 | fronteira — `.harness/gate-boundaries.sh` | adaptador (`dependency-cruiser` em JS/TS) | **presença**: diferença de conjunto sobre `[{origem, destino, regra}]` | há adaptador; sem ele, sai 3 e declara (D4) |
| 2 | tamanho — `.harness/gate-size.sh` | contagem de linha física | **grandeza**: `{caminho: linhas}`, o número não sobe | sempre — vale em qualquer stack |
| 2b | casos de teste — `.harness/gate-tests-count.sh` | padrão textual de caso, por linguagem; não roda teste | **grandeza invertida**: casos não caem, pulados e focados não sobem (T4) | sempre; arquivo de teste apagado reprova mesmo fora do escopo |
| 3 | lint | o comando do projeto | — | **só se estava verde no dia da instalação** |
| 4 | typecheck | o compilador | — | idem |

Fora do `verify.sh`, mas também gate: as **permissões** (`permissions.deny`,
avaliadas pela plataforma a cada tool call). São a garantia; o hook é a segunda
trava (P2 → R5).

Códigos de saída dos gates: `0` nada novo · `1` violação nova · `3` gate
indisponível, que não bloqueia e é dito em voz alta. No hook, `exit 2` é o que a
plataforma trata como bloqueio.

### Estado e configuração

| arquivo | conteúdo |
|---|---|
| `.harness/harness.json` | dono, teto de autonomia, `anti_loop_tries`, formatador, adaptador, alvos, gates ligados, telemetria |
| `.harness/baseline.json` | catraca de fronteira: as violações congeladas |
| `.harness/baseline-size.json` | catraca de tamanho: `{caminho: linhas}` |
| `.harness/baseline-tests.json` | catraca de testes: `{caminho: {casos, pulados, focados}}` |
| `.harness/adapters/node.sh` | cópia do adaptador dentro do repositório (D1 → R8) |
| `.claude/settings.json` | permissões e registro dos hooks |
| `CLAUDE.md` raiz e por módulo | instrução gerada; a linha "hoje importa" vem do grafo real (C3, C6) |

### Comandos instalados

Uma fonte só, `assets/commands/` + `gen-commands.sh`, para os dois modos.

| comando | modo | o que faz |
|---|---|---|
| `/plan` | A e B | explora e planeja sem escrever código; pergunta em lote, com default |
| `/review` | A e B | revisa o diff; declara o que não revisa por já estar no gate (G3); delega ao `architect` só se ele estiver instalado |
| `/ship` | A e B | gerado, não copiado: cita só os comandos que passaram na instalação; confere escopo do diff, escreve a descrição do PR |
| `/stats` | A e B | lê a trilha e interpreta: gate que nunca disparou, catraca parada, lacuna |
| `/investigate` | só B | diagnóstico read-only em stg/prd via `ops/investigate.sh` (A3) |

### Subagentes

| papel (`HARNESS.md` §8) | estado |
|---|---|
| arquiteto | instalado nos dois modos por `gen-agents.sh`, a partir de `assets/agents/architect.md`, com a fronteira do repositório real |
| revisor de mudança | não instalado; trabalho manual nos dois modos |
| testes, segurança | onda 2, não instalados |

---

## 4. As regras, por família

67 regras em `HARNESS.md`, cada uma com `→ R`. A tabela diz onde cada família
vira mecanismo.

| família | regras | sobre | onde vira mecanismo |
|---|---|---|---|
| **P** — princípios | 8 | o que orienta as demais | em todo lugar; P2 e P8 são os mais visíveis (permissão vs. hook; gate é script) |
| **C** — contexto | 6 | `CLAUDE.md` hierárquico e verdadeiro | `check-claims.sh`, `context-size-status.sh`; `gen-context.sh` |
| **E** — especificação | 7 | entender a demanda antes de executar | `/plan` — é etapa da thread principal, sem gate |
| **V** — verificação | 13 | hooks, gates, catracas, trilha | `on-edit.sh`, `verify.sh`, `gate-*.sh`, `log.sh`, `stats.sh` |
| **T** — teste | 9 | teste como oráculo, e a trava contra apagar teste | T4 e T9: `gate-tests-count.sh`, `smoke-test.sh`, `test-status.sh`. T1–T3 e T5–T8 ainda não |
| **A** — ambiente e autonomia | 9 | produção, segredo, teto de autonomia | `permissions.deny`, `guard-prod.sh`, `harness.json → autonomy_ceiling` |
| **G** — agentes | 6 | papéis e o que cada um não repete | `architect.md`, `/review` |
| **D** — distribuição | 6 | idempotência, dono, ausência declarada | marca `harness-generated: <versão> sha=…` (que também guia o `harness:remove`), `--owner`, exit 3 |
| **N** — concorrência | 3 | subagentes e sessões paralelas | shard por sessão e agente no `/tmp` |

O mapa critério-a-critério do checklist §12, com o tipo de validação (D, P, IA,
✗), está em `CONFORMIDADE.md` §3.

---

## 5. Telemetria

Desde a 0.3.0, todo hook que decide deixa uma linha (V12 → R6).

| peça | papel |
|---|---|
| `.harness/log.sh` | o emissor, sourceado por `guard-prod`, `verify` e `on-edit`. Nunca falha, nunca fala, nunca vaza: no veredito permissivo grava só o binário |
| `.harness/log/events-AAAA-MM.jsonl` | a trilha: append-only, mensal, não versionada |
| `.harness/stats.sh` | o leitor único. Todo consumidor lê por ele — `validate.sh` reprova quem lê a trilha por conta própria |
| `telemetry-status.sh` (audit) | estado da trilha: `sem-emissor`, `desligada`, `vazia`, `medindo` |

Eventos que entram: `guard` (`allow`/`deny`), `verify` (`pass`/`fail`/`skip`/
`released`), `edit`. O `released` é o mais importante: é o anti-loop deixando
passar o que não passou.

O leitor distingue **zero medido** de **zero desconhecido** (V13): todo número
sai com o tamanho da trilha que o produziu, e o que vem de transcript é rotulado
`RECONSTRUÍDO`. Desligável em `harness.json → telemetry.enabled`.

---

## 6. Como o próprio produto é verificado

| peça | quando roda | o que prova |
|---|---|---|
| `scripts/validate.sh` | todo push (CI) e antes de PR | invariantes do produto: frontmatter, bit de execução, ausência de segredo, versão igual nos quatro lugares, contagem de regras do README, tabela de evals completa, C4 aplicada à própria documentação |
| `evals/run.sh` | antes de PR (CONTRIBUTING) | as três skills sobre fixtures reais, sempre em cópia temporária |
| `scripts/capture-usage.sh` | ao mudar saída publicada | recaptura as saídas reais que o `USAGE.md` mostra |

### As famílias de eval

| faixa | casos |
|---|---|
| segurança | `05-guard-prod` |
| audit | `10-audit-contexto`, `15-audit-dimensao`, `87-outras-ferramentas` |
| comandos, agentes e contrato | `20-version`, `30-adapter`, `92-comandos`, `93-agentes` |
| instalação | `40-plan`, `42-monorepo`, `50-retrofit`, `55-merge-settings`, `57-migracao` |
| gate de turno | `65-anti-loop`, `67-hook-silencioso` |
| catracas | `60-catraca-fronteira`, `70-catraca-tamanho`, `72-catraca-testes` |
| trilha | `75-telemetria` |
| degradação e greenfield | `80-sem-adaptador`, `90-scaffold` |
| ponta a ponta | `95-fumaca` |
| remoção | `97-remocao` |
| repositório de terceiro | `88-terceiros` |

O que cada um prova está em `evals/README.md`. Duas notas de ambiente: os casos
de `dependency-cruiser` são **pulados com motivo** sem rede, e os de permissão
de arquivo em `75-telemetria` só fazem sentido fora de root.

---

## 7. O que não existe

Ausência declarada, mesma regra D4 que o produto cobra dos outros. Detalhe e
justificativa em `PLAN.md` §9 e `CONFORMIDADE.md` §6.

| | estado |
|---|---|
| adaptador de fronteira para Python, JVM, Go | não; o contrato de quatro verbos está escrito em `docs/adapters/` |
| **teste por turno** (T1–T3, T8) | **não.** Nenhum hook roda a suíte. A catraca de casos (T4) já impede apagar, pular e focar teste; rodar o teste relacionado é a etapa 3 da proposta |
| **cobertura** (T5–T7) | **não.** Nenhum script mede, compara ou congela cobertura; `test-status.sh` só diz se ela está configurada. Etapa 4 da proposta |
| roster completo | só o `architect`; revisor de mudança, testes e segurança não |
| varredura de segredo no repositório alvo | não; as permissões impedem ler `.env`, não detectam credencial commitada |
| piloto e repositório de terceiro | parcial: um avaliador externo, um defeito grave encontrado |

As duas linhas em negrito são as etapas 3 e 4 de
`docs/propostas/gates-de-teste.md`; as etapas 1 e 2 (`test-status.sh` e T4) já
estão no produto.
