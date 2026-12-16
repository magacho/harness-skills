# CONFORMIDADE.md — Como cada critério é validado

Documento **derivado e descritivo**. O checklist de `HARNESS.md` §12 diz *o que
precisa ser verdade*; esta página diz *quem verifica, com que mecanismo, e com
que grau de confiança*.

Não cria regra. Se divergir de `HARNESS.md`, o `HARNESS.md` manda. Se divergir do
código, o código manda e esta página está velha — reverifique com
`./scripts/validate.sh` e `./evals/run.sh` (§7).

Alinhado a `HARNESS.md` v2.3 · scripts do produto v0.4.0 · esta página v1.6

---

## 1. Por que este documento existe

O checklist §12 é uma lista de afirmações. Sozinho, ele não responde às duas
perguntas que decidem se a conformidade vale algo:

1. **É medido por script ou por leitura?** Critério que depende de alguém ler um
   arquivo só é verificado quando alguém pede a auditoria.
2. **Existe prova de que reprova?** Gate que nunca falhou de propósito não é
   gate (V9 → R3) — e o mesmo raciocínio vale para os critérios que não são gate.

Este documento responde as duas, item por item.

## 2. Taxonomia e os dois planos

**Cinco métodos de validação:**

| tipo | significado | sobrevive a um agente distraído? |
|---|---|---|
| **D** | determinístico puro — script, código de saída, sem modelo no caminho | sim |
| **P** | garantia da plataforma — `permissions.deny`, avaliada por tool call | sim |
| **D→IA** | script mede, o modelo interpreta o número no relatório | parcialmente |
| **IA** | julgamento por leitura, sem oráculo executável | não |
| **✗** | afirmado no checklist, sem verificação automatizada | não |

**Dois planos, e a distinção importa.** Um critério pode ser determinístico no
produto e não no repositório alvo:

| plano | quem valida | quando |
|---|---|---|
| **no produto** | `scripts/validate.sh` + `evals/cases/*.sh` | por push (CI: `.github/workflows/validate.yml`) |
| **no repositório alvo** | scripts de `harness:audit`, geradores de `harness:install`, e os gates instalados em `.harness/` | na auditoria, na instalação, e a cada turno |

Exemplo de por que separar: V11 (limite de função no linter, de arquivo na
catraca) é **D no produto** — `validate.sh` reprova se o `eslint.config.js`
enviado ganhar um `max-lines` — e **IA no repositório alvo**, porque o `audit`
não lê a config de lint do projeto. O critério é o mesmo; a confiança, não.

## 3. Os 24 critérios de `HARNESS.md` §12

| # | critério (regra) | validação no repositório alvo | tipo | prova no produto |
|---|---|---|---|---|
| 1 | `CLAUDE.md` raiz, e todo comando citado executa `C4 → R1` | `audit/scripts/check-claims.sh` extrai `` `pnpm x` ``, `` `npm run x` ``, `` `make x` ``, `` `./caminho` `` e `` `dir/caminho` `` em crase e comando em bloco cercado; confere script em `package.json`, alvo em `Makefile`, e existência + bit de execução do caminho; o que não sabe conferir sai como `NAO_VERIFICADA`, contado à parte. Também lê "subagente `x`" no `CLAUDE.md` e em `.claude/commands/*.md` e exige `.claude/agents/x.md` (embutidos do Claude Code à parte). Verifica também o `CLAUDE.md`/`AGENTS.md` de cada módulo, a partir do diretório dele. Exit 3 se houver afirmação falsa. Na instalação, `plan-install.sh` **executa de verdade** `lint` e `typecheck`, depois do ok da pessoa (`--executar-gates`) | **D** | `10-audit-contexto`, `93-agentes`, `88-terceiros`; `validate.sh` aplica C4 ao próprio produto |
| 2 | `CLAUDE.md` por módulo, com o que importa e o que não importa `C3 → R1,R4` | contagem: `detect-stack.sh → claude_md_module_count`, pela mesma medição de `context-size-status.sh` (C5). Conteúdo: `gen-config.sh --fase 3` deriva a linha "hoje importa" do **grafo real** (adaptador → `jq`), e escreve `NÃO APURADO` quando não conseguiu ler o grafo, em vez de afirmar "não importa nada". A linha "o que este módulo faz" fica em branco de propósito | **D** (grafo) + **IA** (semântica) | `50-retrofit`, `90-scaffold` |
| 3 | Nenhuma garantia depende de configuração pessoal `D1 → R8` | por construção: gate, adaptador e baselines são escritos em `.harness/**` versionado, e as permissões em `.claude/settings.json` do projeto — nada mora em config de usuário. Em repositório alheio, é leitura (audit §3.1) | **D** (construção) + **IA** (auditoria) | `50-retrofit` (gate e adaptador dentro do repo) |
| 4 | Hook por edição assíncrono, silencioso, não escreve no contexto `V1 → R9` | por construção: `async: true` no `settings.json`, `on-edit.sh` sempre sai 0, formatador com saída para `/dev/null`; o hook só registra caminho em `/tmp/cc-touched-$sid-$aid.txt` (shard por agente, V2) | **D** (construção); auditoria **IA** | `67-hook-silencioso`: exit 0 e stdout/stderr vazios com formatador que grita e sai 7, formatador ausente, entrada sem `file_path` e sem `harness.json`; `async:true` no `settings.json` instalado. `55-merge-settings` (a entrada `PostToolUse` sobrevive ao merge) |
| 5 | Gate de turno filtra por arquivos da sessão e bloqueia de verdade `V3,V4 → R2` | `verify.sh` monta `/tmp/cc-scope-$sid.txt` a partir do rastro dos hooks e passa `--scope` aos dois gates, que filtram por `jq` — fronteira por origem **ou** destino, porque um ciclo novo pode ser relatado pela ponta que a sessão não editou. Lint e typecheck rodam no projeto inteiro e têm a **saída** filtrada (`grep -F -f`). Bloqueio é `exit 2` | **D** | `60-catraca-fronteira`, `70-catraca-tamanho` (ambos exercitam `--scope`) |
| 6 | Guarda anti-loop; contador zera ao passar `V5 → R2` | contador em `/tmp/cc-tries-$sid`, teto lido de `.anti_loop_tries` no `harness.json` (padrão 3); acima disso libera com aviso em `stderr`; `: > "$tries"` no caminho verde **e na liberação** (até 0.3.0 só no verde, e a liberação sai antes dos gates: depois da primeira, toda tarefa seguinte da sessão passava sem gate); `cleanup.sh` apaga no fim da sessão | **D** | `65-anti-loop`: N falhas bloqueiam, a N+1 libera com aviso em `stderr`, o contador zera no verde e na liberação, teto lido do `harness.json`, e o gate é mudo no verde |
| 7 | **Violação plantada de propósito reprova** `V9 → R3` | `smoke-test.sh` planta um ciclo de import e um arquivo de `teto + 1` linhas, exige `rc = 1` **com** a violação e `rc = 0` **sem**, e remove os arquivos na mesma execução. Exit 3 só quando nenhum dos dois gates pôde ser provado | **D** | `95-fumaca` (com a ferramenta de verdade); `validate.sh` exige que a fumaça cubra os dois gates |
| 8 | Baseline existe se havia violações, e só encolhe `V7 → R7` | `gen-baseline.sh` recusa (exit 1) se regerar acrescentaria violação; `gate-size.sh --init` recusa se afrouxaria; há exatamente dois caminhos que mexem no baseline sem afrouxá-lo — `--tighten` (o arquivo encolheu, o teto individual acompanha) e `--rename <a> <b>` (move a entrada, mesmo número). `--force` é a escapatória explícita, e existe para que afrouxar exija dizer por escrito por que | **D** | `60-catraca-fronteira`, `70-catraca-tamanho` |
| 9 | Catraca de tamanho ativa: arquivo acima do teto não cresce `V10 → R4,R7` | `gate-size.sh` conta linha física com `awk 'END{print NR+0}'` (não `wc -l`: arquivo sem newline final ficaria devendo uma linha), baseline `{caminho: linhas}`, comparação `>` por arquivo. Teto 400. Sem ferramenta externa — vale em qualquer stack, inclusive nas que não têm adaptador de fronteira. Arquivo com marca de gerado fica fora, exceto se já está no baseline | **D** | `15-audit-dimensao`, `70-catraca-tamanho`; `validate.sh` exige baseline próprio, `--tighten` e recusa que ensina |
| 10 | Limite de função no linter, de arquivo na catraca — nunca os dois no mesmo lugar `V11 → R4` | `eslint.config.js` traz `max-lines-per-function: 60`, `complexity: 10`, `max-depth: 4`, e **ausência deliberada** de `max-lines`; testes têm as duas primeiras desligadas. No repositório alvo, nada lê a config de lint do projeto | **IA** no alvo, **D** no produto | `validate.sh`: reprova `max-lines` no template e exige `max-lines-per-function` |
| 11 | Todo gate roda como comando à mão `D5 → R12` | por construção: `gate-boundaries.sh` e `gate-size.sh` têm CLI própria (`--scope`, `--json`, `--tighten`, `--init`, `--rename`) e o hook apenas os invoca (P8). Indiretamente coberto pelo item 1: o `CLAUDE.md` gerado cita `./.harness/gate-*.sh`, e `check-claims.sh` exige que o caminho exista e seja executável | **D** (indireto) | `60`, `70`, `95` invocam os gates fora de qualquer hook |
| 12 | Escrita em produção negada em permissão **e** em hook `A2 → R5` | `permissions.deny` com 17 padrões (`*deploy*prd*`, `aws * --profile prd*`, `psql *prd*`, `kubectl * --context *prod*`, `git push --force*`, `git tag:*`, `gh release create*`, `Read(./**/.env*)`…) **e** `guard-prod.sh`: deploy por segmento sem exigir ordem, verbo de leitura como válvula (`LEITURA`, num lugar só), `drop`/`truncate` com cliente SQL, e tag decidida **token a token** pelo verbo de escrita — nunca pelo formato do nome, que era o furo até 0.2.7 e foi fechado em 0.2.8. A recusa devolve o que fazer em vez disso (A4) | **P** + **D** | `05-guard-prod` (49 testes, nos dois sentidos) prova o bloqueio e prova que a leitura passa; `55-merge-settings` prova que as negações do projeto sobrevivem ao reinstall |
| 13 | Script de investigação existe e é read-only `A3 → R5` | `plan-install.sh` checa `ops/investigate.sh` e emite **pendência declarada** se faltar; a instalação segue sem ele. "Usar só verbos de leitura" é por construção e revisão | **D** (presença) + **IA** (conteúdo) | `40-plan` (pendências) |
| 14 | Teto de autonomia declarado; elevá-lo exige revisão `A6,A7 → R5` | `gen-config.sh` valida o enum (`assistido\|supervisionado\|autonomo`) e, na reinstalação, o valor gravado em `.harness/harness.json` **vence a flag de linha de comando**. O teto é sustentado por permissão, nunca por hook (A8): `assistido` **acrescenta** negações (`git commit`, `git push`) e nunca remove. Depois do merge, `perdeu_deny` verifica que nenhuma negação do projeto saiu | **D** | `50-retrofit`, `55-merge-settings` |
| 15 | Dono registrado `D6 → R6` | `gen-config.sh` e `scaffold.sh` saem com **exit 2** sem `--owner`. Único parâmetro sem default | **D** bloqueante | `validate.sh` exige a checagem nos dois geradores |
| 16 | Nenhum arquivo do harness contém segredo `A5 → R5` | `deny` de `Read(./.env*)`, `Read(./**/.env*)` e `Read(./**/secrets/**)` — isso impede **ler**, não detecta segredo já escrito. Nenhum script do `audit` varre o repositório alvo | **P** + **✗** | `validate.sh` varre o próprio produto (`AKIA…`, `BEGIN … PRIVATE KEY`) |
| 17 | Hook que decide deixa trilha, sem falhar, bloquear ou vazar argumento `V12 → R6` | `.harness/log.sh` é sourceado pelos três hooks que decidem — `guard-prod`, `verify`, `on-edit` — e `cleanup.sh` fica **deliberadamente** fora, porque apaga rastro de sessão. A casca `harness_log() { { … } >/dev/null 2>&1 \|\| true; }` é o que torna "não derruba o hook" estrutural em vez de disciplina; `harness_bin` é o que torna "não vaza" estrutural, gravando só o primeiro token no veredito permissivo, e o truncamento de `subject` mora no emissor, não no chamador — regra de vazamento que depende de cada call site lembrar já vazou | **D** | `75-telemetria`: trilha sem permissão de escrita com o guard ainda negando; `API_KEY=` e senha de URL ausentes do arquivo; stdout vazio no caminho permissivo. `validate.sh` reprova hook que monta JSON por fora do emissor, `cleanup.sh` instrumentado, e a perda da casca |
| 18 | A estatística distingue zero medido de zero desconhecido `V13 → R6` | `stats.sh` calcula `cobre_a_janela` a partir do primeiro evento da trilha e da janela pedida, e o texto humano tem três saídas diferentes para "0 bloqueios": trilha vazia (*sem dado*), trilha que cobre (*é um fato sobre o repositório*) e trilha curta (*não há dado sobre o resto*). O que vem dos transcripts é rotulado `RECONSTRUÍDO`, e `permissao.allow_efetivo` é `null` — não `true` — quando não há transcript | **D** | `75-telemetria`: os três ramos, e o `null` do modo de permissão desconhecido. `validate.sh` exige `cobre_a_janela` e o rótulo de reconstrução |
| 19 | Cada subagente declara o que não repete `G3 → R9` | `.claude/agents/architect.md`, instalado nos dois modos por `gen-agents.sh`, tem a seção "O que você NÃO repete" gerada do estado (gate de fronteira se existe, gate de tamanho, a parte do `/review`). Read-only por permissão — `tools: Read, Grep, Glob` (`G2`). Se o que ele diz é suficiente continua sendo leitura. O revisor de mudança não é instalado — metade da onda, declarada como metade | **D** (presença) + **IA** (conteúdo) | `93-agentes`; `validate.sh` reprova agente sem a seção ou com ferramenta de escrita |
| 20 | Caso de teste removido, pulado ou focado reprova; afrouxar exige `--force` `T4 → R2,R7` | `.harness/gate-tests-count.sh` conta por padrão textual (JS/TS `it`/`test` e modificadores, `x`/`f`; Python `def test`, `@pytest.mark.skip` incondicional — `skipif`/`xfail` só no audit, como `condicionais`; Go `func Test`, `t.Skip`), baseline `{caminho: {casos, pulados, focados}}`, chamado pelo `verify.sh` com `--scope`. Arquivo de teste apagado reprova mesmo fora do escopo, porque `rm` não deixa rastro de sessão. `--init` recusa afrouxar; `--tighten` só aperta; `--rename` move sem folga | **D** | `72-catraca-testes` |
| 21 | **`.skip` plantado reprova** `T9 → R3` | `smoke-test.sh` planta `__harness_smoke_tests__/plantado.test.js` com `it.skip`, exige `rc = 1` com ele e `rc = 0` sem, e remove | **D** | `72-catraca-testes` |
| 22 | Teste relacionado por turno, ou lacuna dita `T1 → R2` | não implementado (etapa 3 da proposta) | **✗** | — |
| 23 | Teste que falhava na instalação no baseline, que encolhe `T3 → R7` | não implementado (etapa 3) | **✗** | — |
| 24 | Arquivo tocado não perde cobertura `T5 → R7` | não implementado (etapa 4). `test-status.sh` só diz se há config de cobertura | **✗** | — |

## 4. Os gates no repositório instalado

O que efetivamente roda depois da instalação, e sob qual regime:

| gate | cadência | oráculo | catraca | bloqueia? |
|---|---|---|---|---|
| formatação | por edição | formatador do projeto (só o que ele já escolheu) | — | não — silencioso por desenho (V1) |
| lint | fim de turno | `eslint --max-warnings=0` | — | sim; **só entra no gate se estava verde no dia da instalação** |
| typecheck | fim de turno | compilador | — | idem, com saída filtrada pelo escopo da sessão |
| fronteira | fim de turno | `dependency-cruiser`: `sem-ciclos` (error) e `sem-orfaos` (warn) | **presença** — diferença de conjunto sobre `[{origem,destino,regra}]` | sim |
| tamanho | fim de turno | contagem de linha | **grandeza** — `{caminho: linhas}`, o número não sobe | sim |
| casos de teste | fim de turno | padrão textual de caso, sem runner | **grandeza invertida** — casos não caem, pulados e focados não sobem | sim |
| produção | por tool call | `permissions.deny` + regex do `guard-prod.sh` | — | sim (`permissionDecision: deny`) |
| trilha | por decisão de hook | nenhum — registra, não julga | — | **nunca**, por desenho (V12) |

**As duas semânticas de catraca são diferentes de propósito.** Fronteira pergunta
se a violação existe; tamanho pergunta se o número subiu. Um baseline de lista e
um de dicionário, e é por isso que são dois arquivos: `.harness/baseline.json` e
`.harness/baseline-size.json`.

**Códigos de saída, e por que não são convenção Unix.** Nos gates: `0` nada novo,
`1` violação nova, `3` gate indisponível — que **não bloqueia** e é dito em voz
alta (D4 → R10). No hook de turno: `exit 2` é o que a plataforma trata como
bloqueio com devolução da saída ao agente; `exit 1` seria erro não-bloqueante e a
ação prosseguiria.

## 5. Garantias determinísticas que o checklist não lista

Nenhuma delas está em §12, e todas reprovam sozinhas:

1. **Adaptador que cruzou zero módulo não é verde.** `adapters/node.sh run` sai 3
   quando o `dependency-cruiser` analisou zero módulos — TypeScript sem
   `typescript` instalado, alvo errado, ou diretório nu entregue à ferramenta 18,
   que não expande sem glob. Antes disso, todo projeto TS recebia um gate que
   nunca verificava nada e reportava sucesso.
2. **Dimensão desconhecida não é ausência de problema.** `size-status.sh` e
   `boundary-status.sh` saem 3 quando não acharam código ou não cruzaram o grafo,
   com a frase explícita de que a dimensão não foi medida.
3. **Nem todo repositório merece harness.** `plan-install.sh → merece_harness`
   reprova: ≤3 arquivos de código sem teste e sem CI, nome do repositório
   anunciando descarte (`spike`, `poc`, `proto`, `scratch`, `tmp`…), ou um único
   arquivo de código.
4. **Só entra no gate o que já passava.** `lint`/`typecheck` são executados no
   plano; vermelho vira pendência declarada em vez de gate. Script que corrige em
   disco (`--fix`, `--write`) nem é executado (V6).
5. **Idempotência por hash.** Cada arquivo gerado leva
   `harness-generated: <versão> sha=<hash do corpo sem a linha de marca>`. Hash
   divergente significa edição humana: o arquivo entra em `pulados` e nunca é
   sobrescrito (D3 → R10).
6. **O merge de `settings.json` recusa em vez de perder.** `merge-settings.jq`
   faz união de conjunto em `permissions`, substitui só as entradas de hook do
   próprio harness e preserva as do projeto. Depois do merge, duas invariantes são
   verificadas **contra o resultado**: `perdeu_deny` e `perdeu_hook`. Qualquer uma
   diferente de zero, ou JSON inválido, e o arquivo não é tocado — a proposta fica
   em `.harness/settings.proposto.json` e o relatório diz `PERMISSÕES NÃO
   INSTALADAS`. Não há fallback: um `.[0] * .[1]` do `jq` já apagou 11 negações de
   produção escritas à mão, reportando sucesso.
7. **Regra de bloqueio enumera verbo, não formato de argumento.** A trava de tag
   casava `tag` seguido de `v<dígito>`; `git tag -a v1.2.3` passava, e era a forma
   usual de release. Regex de formato erra na próxima flag, na próxima ordem e no
   próximo nome — o conjunto de verbos de escrita é finito e a decisão virou token
   a token. `validate.sh` reprova o retorno do padrão por formato.
8. **Hook mora em um lugar só.** Havia duas cópias divergentes de cada um dos
   quatro hooks, e o `scaffold.sh` trocava apenas o `verify.sh`: projeto novo saía
   com trava de produção mais fraca que projeto legado. `validate.sh` reprova a
   segunda cópia.
9. **Lacuna é declarada, nunca silenciada.** Stack sem adaptador instala todo o
   resto — inclusive a catraca de tamanho — e diz que o gate de fronteira não
   existe ali (D4 → R10).

## 6. Lacunas conhecidas

O que o checklist afirma e a implementação ainda não mede:

1. **Segredo no repositório alvo (A5, item 16).** `validate.sh` varre o produto;
   nada varre o repositório instalado. As permissões impedem leitura de `.env`,
   não detectam credencial já commitada. É o único item de §12 cuja conformidade
   hoje é declarada, não verificada.
2. ~~**Dupla trava de produção sem teste de fumaça (A2, item 12).**~~ **Fechada em
   0.2.8**, e a lacuna cobrou o preço antes: um avaliador externo achou num
   repositório real que `git tag -a v1.2.3 -m rel` — a forma usual de release —
   contornava a trava, porque a regra casava o formato do nome da tag em vez do
   verbo. `05-guard-prod` cobre os dois sentidos e reprova 20 vezes contra o hook
   anterior.

   **O que permanece é alcance, não ausência de prova.** O hook não é à prova de
   adversário: a válvula de leitura é por palavra, então `./ops/deploy.sh prd
   --status` passa. Quem garante é `permissions.deny`, avaliado pela plataforma
   antes do hook (P2/A8 → R5) — e o comportamento do casamento de permissão é da
   plataforma, fora do alcance dos evals daqui. O hook cobre a variação
   distraída, que é o caso real.
3. ~~**C5 (tamanho do `CLAUDE.md`: ~60 linhas na raiz, ~15 no módulo).**~~
   **Fechada.** `audit/scripts/context-size-status.sh` mede cada `CLAUDE.md` pelo
   gate de tamanho (`gate-size.sh --measure --ext md`), com a mesma poda e o mesmo
   `awk`, e sai 1 com arquivo, linhas, alvo e excesso de cada um que passou.
   `detect-stack.sh → claude_md_module_count` passou a vir da mesma medição, em vez
   de um `find` que só podava `node_modules`; se a medição não roda, o campo é
   `null` com `NÃO APURADO` no stderr, nunca um número. Eval: `10-audit-contexto`, sobre o
   fixture `claude-md-inchado`. O que segue sendo leitura é **qual seção sai** —
   o número diz que sobra, não o quê.
4. ~~**V5 (anti-loop) e V1 (hook silencioso)** sem eval próprio.~~ **Fechada** por
   `65-anti-loop` e `67-hook-silencioso` — e a lacuna cobrou o preço antes: o
   primeiro eval achou que a liberação do anti-loop não zerava o contador. Como
   ela sai antes dos gates, o zeramento do caminho verde nunca mais era
   alcançado, e depois da primeira liberação **todo** turno seguinte da sessão
   passava sem gate, com o mesmo aviso de sempre.
5. **G3 (item 19)** depende de leitura, e o roster que ele governa só é instalado
   pela metade (o `architect`, nos dois modos) — a conformidade do item fica com
   quem instalar o revisor de mudança à mão.
6. **A granularidade do hook enxertado (V12, item 17).** Em `guard-prod.sh`
   editado à mão, o bloqueio entra na trilha sem rótulo de motivo, e em
   `verify.sh` editado à mão os vereditos `skip` e `released` não são
   distinguidos de `pass`. Isso é **declarado no relatório de instalação e na
   própria linha da trilha** (`reason: nao-rotulado`, `reason: sem-granularidade`)
   em vez de chutado — mas quem for somar `pass` num repositório assim está
   somando também os turnos que saíram cedo. Fechar depende de o projeto adotar a
   assinatura nova de `deny()`/`fail()`, que é edição revisada e não coisa que a
   instalação possa fazer sozinha.
7. **O patamar da catraca de testes sobe à mão (T4, item 20).** Caso novo só
   entra no baseline com `--tighten`. Até lá, apagar o caso que acabou de ser
   escrito não reprova — o gate avisa que há patamar a travar, mas não trava
   sozinho, porque o gate de turno não escreve em disco (V6). A garantia cobre
   todo caso que existia na instalação ou no último `--tighten`.
8. **Contagem textual não é parser (T4).** Uma DSL de teste fora dos padrões
   conhecidos não é contada, e `test(` fora de teste, num arquivo de teste,
   conta como caso. Os padrões estão expostos em `--defaults`; erro de contagem
   vira eval.
9. **T1–T3 e T5–T8 não têm mecanismo** (itens 22–24). A família inteira é norma;
   só T4 e T9 estão no produto.

## 7. Como reverificar

    ./scripts/validate.sh              # invariantes do produto — o que o CI roda
    ./evals/run.sh                     # a suíte inteira, sobre fixtures reais
    ./evals/run.sh 70-catraca-tamanho  # um caso (prefixo basta)

No repositório alvo:

    <plugin>/skills/audit/scripts/check-claims.sh   .   # C4
    <plugin>/skills/audit/scripts/context-size-status.sh . # C5
    <plugin>/skills/audit/scripts/size-status.sh    .   # dimensão de V10
    <plugin>/skills/audit/scripts/boundary-status.sh .  # dimensão de V7
    ./.harness/gate-boundaries.sh --json
    ./.harness/gate-size.sh --json
    <plugin>/skills/install/scripts/smoke-test.sh   .   # V9, nos dois gates

Sem rede, os casos que dependem do `dependency-cruiser` são **pulados com
motivo** — a mesma regra D4 que a skill cobra dos outros.

## Histórico

- **1.6** — itens 20–24, família T (`HARNESS.md` 2.3). T4 e T9 entram como **D**
  com `72-catraca-testes`; T1, T3 e T5 entram como **✗**, declarados. Lacunas
  §6.7–9: patamar subido à mão, contagem textual, e o resto da família.
- **1.5** — item 19: o `architect` passa a ser instalado nos dois modos, e a
  presença da seção "não repete" e o read-only por permissão ganham eval
  (`93-agentes`). Item 1: `check-claims.sh` também verifica subagente citado.
- **1.4** — itens 4 e 6 ganham eval (`67-hook-silencioso`, `65-anti-loop`) e a
  lacuna §6.4 fecha. O item 6 registra o defeito que o eval achou: a liberação
  do anti-loop não zerava o contador.
- **1.3** — itens 17 e 18 (V12 e V13, telemetria) entram na tabela e o roster vira
  item 19. A §4 ganha a trilha: a única linha da tabela de gates que **nunca**
  bloqueia, o que é o desenho e não uma limitação. Lacuna §6.6 registra a
  granularidade menor do hook enxertado.
- **1.2** — item 17 e a lacuna §6.5 param de dizer que o roster não é instalado:
  o `architect` vem no template do modo B, e "não instalado" era verdade só no
  modo A. Item 12 datava o furo de tag como sendo de 0.2.8, que é a versão que o
  fechou.
- **1.1** — item 12 deixa de ser "nada prova o bloqueio": `05-guard-prod` cobre a
  trava de produção nos dois sentidos. A lacuna §6.2 fecha, e o que resta dela
  passa a ser declarado como limite de alcance do hook, não como ausência de
  prova. Duas garantias novas em §5 (verbo em vez de formato; hook em um lugar
  só), ambas aprendidas de defeito real encontrado por avaliador externo.
- **1.0** — primeira versão. Mapeia os 17 critérios de `HARNESS.md` §12 (v2.1) à
  implementação v0.2.5, separa os dois planos de validação (produto e repositório
  alvo) e registra cinco lacunas.
