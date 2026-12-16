# Proposta — gates de teste e cobertura

**Estado: aprovada e incorporada (2026-12-16).** A norma agora mora em
`INTENT.md` 1.2 (fracasso nº 10), `HARNESS.md` 2.3 (família T) e `PLAN.md` §9
passo 9; se divergirem desta página, eles mandam. Etapas 1 e 2 implementadas
(`test-status.sh`, `gate-tests-count.sh`); 3 e 4 por fazer. Esta página fica
como registro do raciocínio.

Ponto de partida: `ESTRUTURA.md` §7. Hoje **nenhum hook roda teste e nenhum
script mede cobertura.** O modo A não executa a suíte em momento algum; o modo B
só a cita no `/ship`.

Versão 0.3 · contra produto v0.3.0 e `HARNESS.md` v2.3

---

## 1. Por quê — o que muda no INTENT

### O problema que falta no INTENT

Os quatro gates de hoje — fronteira, tamanho, lint, tipo — respondem se o código
está **bem formado**. Nenhum responde se ele **faz o que deveria**. Para um
agente, essa é exatamente a distância entre código correto e código plausível
(`INTENT.md` §1): o typecheck passa nos dois.

E há um modo de fracasso que só aparece quando teste vira gate: **o agente faz o
teste passar em vez de fazer o código funcionar.** Apagar o caso que falha,
marcar `.skip`, afrouxar a asserção, ou escrever teste que não afirma nada. É o
fracasso nº 5 do `INTENT` (regra contornada para a tarefa passar) na sua forma
mais barata — e a mais difícil de ver no review, porque o diff do teste parece
trabalho.

### Resultados atendidos

Proposta: **nenhum R novo.** Os existentes cobrem, e isso é bom sinal — regra que
precisa de R novo merece desconfiança dobrada.

| R | como a área de testes serve |
|---|---|
| R2 — o erro é descoberto pelo agente | teste relacionado à mudança, no mesmo turno |
| R3 — fronteira é fato verificável | por extensão: comportamento também; teste é o oráculo de P3 |
| R7 — funciona em legado | suíte vermelha e cobertura baixa viram catraca, não bloqueio |
| R9 — custo proporcional | por turno só o relacionado; suíte inteira e cobertura de diff no CI |
| R12 — garantia sobrevive à ferramenta | gate é script, cobertura normalizada em formato aberto |

**Uma emenda candidata ao §11 do INTENT** (formas de fracassar), como nº 10:

> **Teste que encolhe para a tarefa passar.** Caso apagado, pulado ou
> afrouxado. O gate fica verde e a garantia some. → O número de casos é
> catraca, como o tamanho de arquivo.

### O que explicitamente não queremos

- **Percentual global de cobertura como gate.** Reprova legado inteiro no
  primeiro turno (fracasso nº 1), e em projeto novo premia teste sem asserção:
  linha executada não é linha verificada. Cobertura é **catraca por arquivo** e
  **critério sobre o diff**, nunca um número do repositório.
- **Suíte inteira por turno.** Custa minutos onde o orçamento é segundos (R9).
- **Julgar a qualidade do teste por script.** "Este teste afirma algo que
  importa?" é julgamento — é do subagente `testes` (roster, onda 2), não de gate.
- **Mutation testing como gate.** Útil e caro; cadência de julgamento, não de
  turno. Fica fora desta proposta.

---

## 2. Regras candidatas — o que entraria no HARNESS

Família nova **T** (teste), para não inchar V, que já tem 13. Cada uma com `→ R`.

**T1 — Por turno, só o teste relacionado.** `→ R2, R9`
O gate de turno roda os testes que o runner associa aos arquivos da sessão
(`vitest related`, `jest --findRelatedTests`). Suíte inteira é do CI. Se o
runner não sabe relacionar, o gate de teste por turno não existe naquela stack —
e isso é declarado (D4), não substituído por suíte inteira.

**T2 — Orçamento de tempo, com saída declarada.** `→ R9`
O teste relacionado tem teto de tempo (proposta: 60s). Estourou: o turno não
bloqueia, a trilha registra `verdict=skip reason=orcamento`, e o `/stats` mostra
a frequência. Gate que demora mais que o turno é desligado pelo time.

**T3 — Só entra no gate a suíte que já passava; o resto é catraca.** `→ R7`
Na instalação, a suíte roda uma vez. Os testes que falham hoje entram num
baseline de **presença** (`[{arquivo, caso}]`), como a fronteira. Falha nova
reprova; falha antiga, não. O baseline só encolhe.

**T4 — O número de casos não desce.** `→ R2, R7`
Catraca de **grandeza** por arquivo de teste: `{arquivo: casos}`, como o tamanho,
mas com a comparação invertida — o número não pode **cair**. `.skip`, `.only`,
`xit`, `test.todo` e equivalentes contam como caso removido. Apagar ou renomear
arquivo de teste passa pelos mesmos `--rename` e `--force` da catraca de tamanho:
afrouxar exige dizer por escrito por quê.

Não depende de runner: é contagem por padrão textual por linguagem, como a
contagem de linha. Por isso é o primeiro a entregar (§3).

*Por que:* é a regra que torna T1 seguro. Sem ela, um gate de teste ensina o
agente a apagar teste.

**T5 — Cobertura é catraca por arquivo, nunca limite global.** `→ R7, R9`
Baseline `{arquivo: linhas_cobertas / linhas_totais}`. Arquivo tocado na sessão
não pode **perder** cobertura. Arquivo novo de código precisa de cobertura acima
de um piso (proposta: 60%) — em projeto novo o baseline nasce vazio e o piso age
como limite, o mesmo "um mecanismo, dois regimes" de V10.

**T6 — Cobertura de diff é do `/ship` e do CI, não do turno.** `→ R9`
As linhas alteradas na branch precisam estar cobertas acima de um limiar
(proposta: 80%). Medir cobertura custa uma execução instrumentada; cabe em
cadência de PR. O `/ship` só cita o comando se ele existe e passou na instalação
(C4).

**T7 — Cobertura normalizada em LCOV; a comparação é do harness.** `→ R12`
Mesma lógica de V8. O adaptador produz LCOV — que `vitest`, `jest`,
`coverage.py`, `go test` (via conversor) e JaCoCo (via conversor) já emitem — e
o harness compara. Sem isso a catraca de cobertura existe em uma linguagem e é
reescrita na segunda.

**T8 — Teste instável é declarado, não absorvido.** `→ R6`
Teste relacionado que falha é rodado uma segunda vez. Falhou e passou: não
bloqueia, entra na trilha como `flaky` com o nome do caso. Absorver em silêncio
esconde o problema; bloquear faz o time desligar o gate.

**T9 — Conformidade exige teste reprovado de propósito.** `→ R3`
O `smoke-test.sh` ganha duas provas: um caso plantado que falha deve reprovar
o gate de turno, e um `.skip` plantado deve reprovar T4. Mesma regra de V9.

### Checklist §12 — itens novos

- [ ] Teste relacionado roda por turno onde o runner sabe relacionar; onde não sabe, a lacuna é dita `T1 → R2`
- [ ] Teste que falhava na instalação está no baseline, e o baseline encolhe `T3 → R7`
- [ ] Caso removido ou pulado reprova; afrouxar exige `--force` `T4 → R2`
- [ ] Arquivo tocado não perde cobertura `T5 → R7`
- [ ] **Teste plantado reprova e `.skip` plantado reprova** `T9 → R3`

### Telemetria

Sem evento novo: o `verify` já grava `gate=<nome>`. Entram `gate=tests`,
`gate=tests-count`, `gate=coverage`, e dois `reason` novos — `orcamento` (T2) e
`flaky` (T8). O `/stats` ganha os três gates na seção de cobertura, ligados ou
como lacuna.

---

## 3. Plano — como entra no produto

Mesma estratégia que funcionou para as catracas: **medir antes de instalar, e
começar pelo que não depende de ferramenta.**

| etapa | entrega | depende de runner? | versão sugerida |
|---|---|---|---|
| **1** | `audit`: novo `test-status.sh` — runner detectado, nº de arquivos e casos de teste, razão teste/código, cobertura configurada?, suíte roda no CI?, quantos `.skip` existem hoje | não para contar; sim para dizer se a suíte passa | 0.4.0 |
| **2** | T4: `gate-tests-count.sh`, catraca de casos, com `--init`, `--tighten`, `--rename`, `--force` | **não** — vale em toda stack com padrão de caso conhecido | 0.4.0 |
| **3** | T1, T2, T3, T8: teste relacionado por turno, Node (`vitest` e `jest`) | sim | 0.5.0 |
| **4** | T5, T6, T7: catraca de cobertura em LCOV e cobertura de diff no `/ship` | sim | 0.5.x |
| **5** | subagente `testes` (onda 2): escreve só em arquivo de teste, contexto fresco | — | depois |

**Por que a etapa 2 antes da 3:** T4 é a trava que impede T1 de ensinar o agente
a apagar teste. Ligar teste por turno sem ela é instalar o incentivo errado.

### Evals novos

- `legado-com-testes-vermelhos/` — suíte com 2 falhas preexistentes: baseline T3 não vazio, falha nova reprova
- `ts-com-skip/` — `.skip` novo reprova; `.skip` antigo, não
- `python-com-pytest/` — T4 conta casos (`def test_`), T1 declara lacuna (D4)
- caso negativo — teste apagado e `--force` sem motivo é recusado

### Riscos

| risco | mitigação |
|---|---|
| Suíte lenta transforma o turno em espera | T2: orçamento, `skip` registrado, e `/stats` mostra a frequência |
| Testes instáveis geram ruído e o time desliga | T8: segunda execução, `flaky` na trilha |
| Contagem textual de casos erra em DSL exótica | lista de padrões por linguagem, exposta em `--defaults` como a do tamanho; erro vira eval |
| Agente escreve teste sem asserção para subir cobertura | cobertura é catraca, não meta; qualidade é do subagente `testes` |
| `vitest related` não acha teste de integração indireto | aceito: o turno pega o próximo, o CI pega o resto (pirâmide) |

---

## 4. Decisões

Fechadas em 2026-12-16 pelo mantenedor, todas com o default proposto. Ficam na
tabela com o resultado, pela mesma razão de `PLAN.md` §10.

| decisão | resultado | por que importa |
|---|---|---|
| Família nova **T** ou extensão de **V** | **fechada:** família T | V já tem 13 regras; teste tem vocabulário próprio (caso, runner, cobertura) |
| T4 bloqueia ou só avisa | **fechada:** bloqueia | é a trava contra o fracasso nº 5; aviso é ignorado |
| Teto de tempo do teste por turno | **fechada:** 60s | acima disso o turno vira espera |
| Piso de cobertura para arquivo novo | **fechada:** 60% | baixo de propósito: catraca, não meta |
| Limiar de cobertura de diff no `/ship` | **fechada:** 80%, ajustável em `harness.json` | convenção comum |
| Ordem das etapas | **fechada:** 1 → 2 → 3 → 4 | medir, travar o incentivo, depois ligar |
| Python antes ou depois de completar Node | **fechada:** depois | uma linguagem bem feita (D4); T4 já vale em Python na etapa 2 |
| Projeto com limiar próprio mais rigoroso | **fechada:** vale o do projeto, parâmetro a parâmetro | o harness nunca afrouxa o que o projeto já cobrava (ex.: 80% geral e 90% em código novo ficam) |

## Histórico

- **0.3** — incorporada à norma; etapas 1 e 2 implementadas.
- **0.2** — decisões da §4 fechadas com os defaults propostos.
- **0.1** — primeira versão.
