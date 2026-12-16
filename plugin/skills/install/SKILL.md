---
name: install
description: Instala o harness em um repositório — hooks, permissões, comandos, catraca de violações e CLAUDE.md hierárquico. Use quando o usuário pedir para instalar, aplicar, montar ou configurar o harness num projeto, quiser preparar um repositório novo com scaffold pronto, pedir para ligar os gates de verificação e fronteira de módulo, quiser fazer o retrofit de um projeto legado, ou depois de rodar harness:audit e quiser executar o que o relatório recomendou. Uma skill, dois modos: projeto novo e projeto existente. Nunca escreve sem confirmação.
---

# harness:install

Aplica o harness a um repositório. **Dois modos, um mecanismo:** o que muda entre
eles é o risco e a ordem das fases, não a maquinaria.

| | modo A — projeto existente | modo B — projeto novo |
|---|---|---|
| gatilho | há código-fonte | não há código-fonte |
| ordem | fases 1 → 2 → 3, com checkpoint humano entre elas | scaffold → dependências → catraca → fumaça |
| risco | alto: repositório com trabalho de outras pessoas | baixo: não há o que estragar |
| toca código-fonte | **nunca** | escreve o exemplo inicial |

Base normativa: `docs/HARNESS.md` (regras) e `docs/INTENT.md` (resultados).
A ordem das fases é `docs/PLAN.md` §4.

## Princípio

**A skill decide; o script executa.** Detecção, geração de config, baseline e
teste de fumaça são determinísticos e vivem em `scripts/`. Não escreva config à
mão: mais caro, mais lento, menos confiável, e não reproduzível entre execuções.

## 0. Antes de qualquer coisa

```bash
./scripts/plan-install.sh <repo>        # read-only: modo, stack, módulos, manifesto
```

O plano **não executa** o `lint` nem o `typecheck` do repositório: é código
alheio, e `tsc` incremental pode escrever `.tsbuildinfo`. Ele lista os comandos
em `gates_hoje` com estado `nao-executado` e declara a pendência. Mostre os
comandos, peça o ok, e só com o ok rode de novo com `--executar-gates` para
saber se estão verdes hoje. Sem o ok, os dois ficam fora do gate de turno — gate
nunca medido não entra.

Rode também `harness:audit` se o repositório já tem harness — o relatório dele é
a especificação do que corrigir. Não reimplemente a detecção.

Leia `merece_harness` na saída. **Se o veredito for `false`, diga isso e pare.**
Script de uso único e protótipo descartável pagam a cerimônia e não recebem nada;
instalar mesmo assim é como o harness ganha má fama. Ofereça o audit, que é
read-only, e deixe a decisão com a pessoa.

**Mostre o manifesto e espere o ok.** Nenhum script que escreve roda antes disso.
Vale para as duas coisas que o manifesto revela: o que será criado, e o que já
existe e por isso não será tocado.

Pergunte o **dono** — é obrigatório e não tem default (D6 → R6). Sem alguém
nomeado, nenhum modo de fracasso tem quem reaja e o critério de sucesso de três
meses fica sem observador. Pergunte junto o **teto de autonomia**; o default é
`supervisionado` e ratificar basta.

---

## Modo A — projeto existente

Fases 1 a 3 do `PLAN.md` §4, **nesta ordem, com checkpoint humano entre cada
uma**. Ver `./reference/checkpoints.md` para o que exibir em cada parada.

### Fase 1 — hooks, permissões, comandos, dono, teto

```bash
./scripts/gen-config.sh <repo> --plan <plan.json> --owner "<nome>" \
    [--ceiling supervisionado] --fase 1
```

Instala os quatro hooks, as permissões, os comandos, os **dois gates** — fronteira
e tamanho — e o adaptador **dentro do repositório** (`.harness/`), não no plugin:
quem clona recebe o mesmo comportamento sem ter a skill instalada (D1 → R8).

O gate de tamanho não tem adaptador e não depende de ferramenta: vale em qualquer
stack, inclusive nas que não têm gate de fronteira (V10 → R12). Relate quantos
arquivos já passam do teto — está em `size.acima_do_teto` no plano. Esse número
não muda a instalação; muda a conversa depois dela.

Instala junto a **telemetria** (V12 → R6): `.harness/log.sh`, o emissor
sourceado pelos hooks; `.harness/stats.sh`, o leitor; o comando `/stats`; e
`.harness/log/` no `.gitignore`. O default é ligado, e `telemetry.enabled: false`
já registrado no `harness.json` sobrevive à reinstalação — desligar é decisão do
projeto, nunca efeito colateral de rodar a instalação de novo.

Quatro coisas para conferir na saída e relatar:

- **`pulados`** — arquivo editado à mão nunca é sobrescrito (D3 → R10). Diga
  quais foram e por quê; não insista.
- **`.claude/settings.json` em `pulados` é caso especial e grave.** O merge só
  recusa quando não pode ser feito sem perder o que o projeto escreveu — e a
  consequência é que **as permissões não foram instaladas**, ou seja, não há
  dupla trava de produção (A2/A8 → R5). Não trate como rodapé: leia o motivo,
  abra `.harness/settings.proposto.json` ao lado do arquivo atual e faça o merge
  com a pessoa, entrada por entrada, antes de seguir.
- **Gates ligados** — só entra o que já passava hoje. Lint ou typecheck vermelho
  fica **fora** do gate e vira pendência declarada. Ligar gate que reprova
  trabalho legítimo é o modo de fracasso nº 1: o time desliga em duas semanas, e
  um gate desligado é pior que nenhum.
- **`telemetria`** — o que foi feito nos hooks que a regra D3 mandou não
  sobrescrever. Hook cujo sha batia foi reescrito inteiro e já sai instrumentado;
  hook editado à mão recebe **enxerto cirúrgico**, que envolve a função existente
  (`deny`, `fail`) sem mover uma linha das regras locais. Leia o `detalhe` de
  cada um: alguns enxertos vêm com granularidade menor — `guard-prod` editado à
  mão registra o bloqueio sem rótulo de motivo, porque a assinatura antiga não o
  carrega. Perder uma regra `deny` escrita à mão para ganhar estatística seria um
  péssimo negócio, e a ação `nao-instrumentado` é a regra funcionando.
- **`ignorados_pelo_git`** — arquivo escrito que o `.gitignore` do projeto
  ignora. Escrito para ninguém: quem clona não recebe hook nem permissão (D1 →
  R8). O plano já avisou; aqui é a confirmação. Não dê a instalação por entregue
  enquanto `.claude/settings.json` e os hooks estiverem nessa lista.
- **`pendencias`** — leia em voz alta, uma por uma. Ausência declarada é
  requisito (D4 → R10), não rodapé.

A fase 1 guarda também o que o `harness:remove` precisa para desfazê-la:
`.harness/settings.antes.json` (o `settings.json` de antes da **primeira**
instalação, nunca reescrito) e `.harness/settings.harness.json` (o que foi
mesclado). Não apague nenhum dos dois: sem eles a remoção só consegue podar, e
deixa para trás as negações que não sabe de quem são.

Aceite da fase: o gate roda, passa hoje, e reprova violação plantada.

### Fase 2 — a catraca

```bash
./scripts/gen-baseline.sh <repo>
```

Congela o que já existe e liga os gates em "falha só no que é novo" (V7 → R7).
São **duas catracas**, com semânticas diferentes de propósito: fronteira é
presença (a violação existe ou não), tamanho é grandeza (o número não pode
subir). A de tamanho roda primeiro, porque não depende de adaptador.

**É onde o valor chega.** Transforma "40 erros, gate inútil" em "40 erros
parados": a decadência para antes de qualquer refactor. Não pule, não inverta a
ordem, e se a instalação for interrompida, que seja depois desta fase.

O baseline **só encolhe**. O script recusa regerar se o total cresceria — e essa
recusa é a regra funcionando, não um obstáculo a contornar com `--force`.

Se a stack não tem adaptador, o script sai com código 3 e diz o que falta.
**Não aborte a instalação:** o resto está instalado e ativo — inclusive a catraca
de tamanho — e a lacuna é dita em voz alta (D4 → R10). Nesse caso, exit 3
significa "faltou a catraca de fronteira", nunca "não há catraca".

### Fase 3 — contexto

```bash
./scripts/gen-config.sh <repo> --plan <plan.json> --owner "<nome>" --fase 3
```

`CLAUDE.md` raiz enxuto e um por módulo **existente**, com os nomes inferidos do
grafo real (C6, P7 → R7).

- **Nunca renomeie módulo** para `domain`/`data`/`api`. Eles se chamam como já se
  chamam.
- **Nunca compare com o template.** O template é ponto de partida de projeto
  novo, não gabarito de projeto existente.
- O `CLAUDE.md` de módulo descreve **o que hoje importa**, lido do grafo. É
  descrição, não prescrição.
- Se o `CLAUDE.md` raiz já existe e não é nosso, o script não o sobrescreve e
  deixa a proposta em `.harness/CLAUDE.md.proposto`. **Faça o merge com a pessoa,
  item a item** — e comece pelas afirmações falsas que o audit encontrou, que são
  o achado mais barato de corrigir e o mais caro de deixar (C4 → R1).
- **Instrução de outra ferramenta** (`AGENTS.md`, `.cursorrules`, ...) não é
  tocada pelos scripts — nem convertida, nem importada, nem apagada (ADR 0003).
  O plano traz uma pendência por arquivo; leia-a com a pessoa **antes** do ok.
  Quando o `AGENTS.md` é hoje o que o Claude lê (não havia `CLAUDE.md`), criar o
  `CLAUDE.md` o tira de cena: ofereça acrescentar `@AGENTS.md` ao `CLAUDE.md`
  gerado, e só faça com o sim dela.
- Complete a linha "o que este módulo faz" de cada módulo. O gerador não sabe;
  você, depois de ler o código, sabe.

### Fim — obrigatório nos dois modos

```bash
./scripts/smoke-test.sh <repo>
```

V9 → R3: planta uma violação por gate, confirma que cada um reprova, remove.
**Gate que nunca reprovou não é gate.** Prova um ciclo de import contra o gate de
fronteira e um arquivo de `teto + 1` linhas contra o de tamanho; reporta por gate,
e só sai 3 quando nenhum dos dois pôde ser provado. Se o teste falhar, não
reporte a instalação como concluída — investigue primeiro.

Diga ao entregar o que **não** foi instalado, em vez de deixar como omissão. A
conta é a mesma nos dois modos: `gen-agents.sh` instala `.claude/agents/architect.md`
(no modo A pelo `gen-config.sh`, no B pelo `scaffold.sh`), com os módulos que o
repositório tem de fato, e o `/review` delega a ele. Da onda 1 da fase 4 falta o
**revisor de mudança**, que é trabalho manual.

Não diga "o roster não é instalado": é falso nos dois modos, e o usuário deixa de
revisar um subagente que está no repositório dele. Se o `.claude/agents/architect.md`
já existia, ele foi **pulado** (o agente do projeto manda) — diga isso também.

---

## Modo B — projeto novo

```bash
./scripts/scaffold.sh <repo> --owner "<nome>" \
    --modules "shared=<nome>,domain=<nome>,data=<nome>,api=<nome>,web=<nome>"
```

**Pergunte os nomes dos módulos antes de copiar.** Em lote, com um default
proposto para cada um, e com o bloco inteiro pulável — "mantém os nomes do
template" é resposta válida. O script renomeia diretórios, imports e os paths da
config de fronteira na mesma passada, e reporta o que sobrou como
`residuo_de_prosa`; varra o que sobrou.

O script recusa rodar se houver código-fonte. Havendo, é modo A.

Depois, nesta ordem:

1. **Instale as dependências do projeto.** Sem elas o gate de fronteira cruza
   zero módulo e reporta verde sem ter verificado nada — o adaptador detecta e
   recusa, mas o certo é instalar antes. O `eslint.config.js` do template precisa
   de `typescript-eslint`: sem ele o lint do gate de turno falha por config
   ausente, não por código ruim.
2. `./scripts/gen-baseline.sh <repo>` — baseline vazio, catraca ligada. Em
   projeto novo qualquer violação é nova, e é assim que deve ser.
3. `./scripts/smoke-test.sh <repo>` — obrigatório.
4. Em projeto novo o baseline de tamanho nasce vazio, e aí o teto age como
   **limite absoluto** — que é o que se pode exigir de greenfield sem custo. Diga
   os três números ao entregar: arquivo 400 linhas, função 60, complexidade 10.
5. **Substitua o exemplo de `invoice` pelo primeiro caso de uso real.** O exemplo
   do scaffold é o que o agente vai imitar; trocá-lo cedo importa mais do que
   parece.

---

## Limites

- **Não toque em código-fonte no modo A.** Só `CLAUDE.md`, `.claude/**`,
  `.harness/**`, config de verificação, `docs/adr/**`, `ops/**`. Se a instalação
  parecer exigir mover código, **pare**: isso é modularização, outra disciplina e
  outro risco (`HARNESS.md` §10). Diga isso em vez de fazer.
- **Nunca instale sem confirmação.** Mostre o manifesto, espere o ok.
- **Idempotente.** Rodar duas vezes não estraga customização. Se algo foi pulado,
  isso é a regra funcionando — relate, não contorne.
- **O dono é obrigatório.** Os scripts se recusam a rodar sem ele. Não invente um.
- **Ausência é declarada em voz alta.** Stack sem adaptador instala todo o resto
  e diz que o gate de fronteira não está disponível. Não abortar, não silenciar.
  Vale igual para o hook que não pôde ser instrumentado.
- **A trilha nunca custa uma decisão.** Se o emissor de telemetria falhar, o hook
  segue: perder uma linha de log é barato, derrubar o `PreToolUse` que decide
  permissão não é. Não "conserte" isso trocando por um caminho que possa abortar.
- **Não escreva config à mão.** Se um gerador está errado, conserte o gerador.
- **Nem todo repositório merece harness.** Diga isso quando for o caso.
