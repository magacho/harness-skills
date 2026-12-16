# harness

Plugin do Claude Code com **três skills** que auditam, instalam e removem um harness de
desenvolvimento agêntico: contexto, verificação e fronteiras de módulo
**verificáveis por máquina**, em projeto novo ou legado — sem tocar em
código-fonte.

| skill | o que faz | escreve? |
|---|---|---|
| `harness:audit` | diagnostica o repositório e produz três listas: remover, corrigir, adicionar | **não** — read-only |
| `harness:install` | instala hooks, permissões, catraca de violações, telemetria e `CLAUDE.md` por módulo | sim, sempre com confirmação |
| `harness:remove` | desfaz a instalação: só sai o que a marca de versão prova intocado, e o `settings.json` volta byte a byte | sim, sempre com confirmação |

E um comando: **`/harness:version`** — que versão da skill está rodando, que
versão instalou o harness deste repositório, e se as duas divergiram.

E **`/harness:stats`** — o que os hooks gravaram nesta máquina: deste
repositório, ou de todos os que têm trilha, com o estado de cada uma.

O harness instalado ganha o seu: **`/stats`** lê a trilha deste repositório e
**interpreta** — aponta o gate que nunca disparou, a catraca parada e a lacuna
de cobertura. Os dois se complementam: um mostra, o outro julga.

O guia de uso, com a saída real de cada passo, está em
[`docs/USAGE.md`](docs/USAGE.md).

## Instalação

São dois "instalar" diferentes, e vale separá-los.

**1 — o plugin, no seu Claude Code.**

    /plugin marketplace add magacho/harness-skills
    /plugin install harness@harness-mp

Do diretório local também funciona, para desenvolver a própria skill:
`/plugin marketplace add ~/Workspace/harness-skills`.

**2 — o harness, no seu repositório.** É o que as skills fazem depois de
instaladas.

*Projeto existente* — rode `harness:audit` primeiro. É read-only e o relatório
dele é a especificação do que corrigir; a lista de *remover* costuma ser a mais
valiosa. Depois `harness:install`, que executa as fases 1 a 3 com um checkpoint
humano entre cada uma. Nenhuma delas toca código-fonte.

*Projeto novo* — `harness:install` detecta que não há código e cai no modo
scaffold: copia o template, pergunta os nomes dos módulos do seu domínio, ajusta
os paths da config de fronteira junto, e planta uma violação para confirmar que o
gate reprova.

Nos dois modos a instalação mostra o que vai escrever e espera confirmação, é
idempotente, e nunca sobrescreve o que você editou à mão.

*Para sair* — `harness:remove` mostra o que vai apagar e espera confirmação. Sai
só o que foi gerado pelo harness e continua intocado; o que você editou fica e
é relatado, e o `.claude/settings.json` volta ao que era antes da instalação.

## O problema

Um agente escreve código correto e código plausível com a mesma fluência e na
mesma velocidade. Sem um mecanismo que os distinga, a conta de revisão migra para
o humano e cresce, a arquitetura decai silenciosamente, e cada mudança precisa do
sistema inteiro carregado em contexto.

A aposta: **a restrição que importa não é a capacidade do modelo — é a ausência de
oráculo e o tamanho da janela.**

## A pirâmide de verificação

Por edição só o que é grátis para o contexto; por turno o que precisa realimentar
o agente; no CI o que só precisa impedir o merge. As regras completas estão em
[`docs/HARNESS.md`](docs/HARNESS.md).

| camada | quando | custo | pega |
|---|---|---|---|
| `CLAUDE.md` por módulo | sempre em contexto | zero | intenção |
| formatador | por edição | ~200ms | formatação |
| lint + fronteira + tipos | por turno | segundos | o que realimenta o agente |
| subagentes de auditoria | pré-PR / semanal | caro | acoplamento invisível ao grafo |
| suíte completa | CI | minutos | impedir o merge |

## Catraca

Em repositório legado você não fica verde. O gate opera sobre um baseline do que
já existe e falha **só no que é novo** — e o baseline só encolhe. Isso converte
"40 erros, gate inútil" em "40 erros parados": a decadência para antes de
qualquer refactor.

É a regra que torna o harness aplicável a código que já existe. São três
catracas, com semânticas diferentes de propósito:

| | fronteira | tamanho | casos de teste |
|---|---|---|---|
| pergunta | esta dependência existe? | este arquivo passou do teto? | algum caso sumiu, foi pulado ou focado? |
| baseline | conjunto de violações | `{caminho: linhas}` | `{caminho: {casos, pulados, focados}}` |
| falha quando | aparece violação nova | arquivo novo passa do teto, ou um antigo cresce | casos caem, ou pulados/focados sobem |
| depende de ferramenta | sim, por adaptador | não — contagem de linha vale em toda linguagem | não — padrão textual por linguagem (JS/TS, Python, Go) |

A de testes existe para que um gate de teste não ensine o agente a apagar teste
(T4): fazer o teste passar removendo o caso é o contorno mais barato que há.

Em projeto novo os baselines nascem vazios, e aí o teto age como limite
absoluto. Um mecanismo, dois regimes.

## God file e god function

O que a catraca de tamanho protege não é estética: é R4 — *uma mudança típica
cabe num módulo, e portanto num contexto pequeno*. Arquivo de 2.000 linhas obriga
a carregar tudo para mudar uma coisa.

A divisão de trabalho é deliberada. **Arquivo** é da catraca do harness, porque
precisa valer em legado e em qualquer linguagem. **Função e ramificação** são do
linter, porque quem sabe onde uma função começa é o parser — no template,
`max-lines-per-function` em 60 e `complexity` em 10. Nunca as duas no mesmo
lugar: duas respostas para a mesma pergunta divergem na primeira correção.

Contagem de arquivos por módulo **não** é gate. Mede ao contrário do que se
quer: um módulo de dados com 40 repositórios pequenos é saudável, um domínio com
6 arquivos de 900 linhas é doente, e a contagem premia o segundo.
Responsabilidade dupla continua sendo julgamento, e o lugar dela é o subagente
`architect`.

## Telemetria

Quatro hooks e dois gates decidem coisas o tempo todo, e até a `0.2.9` nenhum
deixava rastro: o rastreamento de sessão era apagado no `SessionEnd`, de
propósito. Quem quisesse saber se o harness estava pegando alguma coisa tinha de
ler os transcripts da ferramenta — onde só o gate de turno aparece.

A partir da `0.3.0` cada decisão vira uma linha em `.harness/log/events-AAAA-MM.jsonl`
(append-only, mensal, não versionada), e `./.harness/stats.sh` lê a trilha. O
emissor tem três regras que valem mais que qualquer evento: **nunca falha**
— erro dele é engolido, porque derrubar o hook que decide permissão custa mais
que perder uma linha de log —, **nunca vaza** — no veredito permissivo grava só
o binário, nunca os argumentos, que carregam `API_KEY=...` — e **nunca fala**,
porque o `PreToolUse` usa stdout como protocolo de decisão.

O `harness:audit` passa a medir isso também: o relatório tem seção de trilha, e
o estado `sem-emissor` — harness anterior à `0.3.0`, gates funcionando e nenhum
registro deles — vira item da lista de *adicionar*, não um `0 bloqueios` que
soaria como boa notícia.

E a estatística distingue **zero medido** de **zero desconhecido**: `0 bloqueios`
com trilha de 30 dias é um fato; com trilha de ontem é ausência de dado, e o
relatório diz qual dos dois é. Desligável em `.harness/harness.json`
(`telemetry.enabled: false`), caso em que o leitor diz isso em vez de imprimir
relatório vazio.

## Status

`0.4.0` — diagnostica, instala, registra e desinstala.

| | disponível |
|---|---|
| `harness:audit` | sim, read-only |
| `harness:install` — modo A, projeto existente | sim: fases 1 a 3 do `PLAN.md` §4 |
| `harness:install` — modo B, projeto novo | sim: scaffold com módulos renomeados |
| `harness:remove` | sim: sai o que tem a nossa marca e está intocado; o editado fica, e é relatado |
| Catraca de violações | sim, genérica: a comparação é do harness, não da ferramenta |
| Fronteiras em JS/TS | sim, via dependency-cruiser |
| Catraca de casos de teste (T4) | sim, sem runner: JS/TS, Python e Go |
| Teste relacionado por turno, cobertura (T1–T3, T5–T8) | não ainda — etapas 3 e 4 de `docs/propostas/gates-de-teste.md` |
| Fronteiras em Python, JVM, Go | não — contrato de adaptador escrito, ausência declarada em voz alta |
| Telemetria e `/stats` | sim, nos dois modos; retrofit enxerta em hook editado à mão sem sobrescrevê-lo |
| Roster de subagentes (fase 4) | parcial: o `architect` é instalado nos dois modos, com a fronteira do repositório real; o revisor de mudança é manual |
| Piloto de modularização (fases 5–6) | não, e não é escopo do harness |

`harness:install` para na fase 3. Do roster da onda 1, o arquiteto é instalado
nos dois modos — no legado, com os módulos que o repositório tem, não com os do
template — e o revisor de mudança é trabalho manual. A skill diz qual metade falta ao terminar, em vez de
deixar como omissão.

O contrato de adaptador só foi exercitado por uma implementação. Provavelmente
está errado em algum detalhe, e a segunda é que vai revelar onde.

## Escopo

O harness **verifica** fronteiras; não as **desenha**. Reorganizar módulos, mover
código e redesenhar limites é modularização — outra disciplina, outro risco. As
fases que instalam harness não tocam código-fonte, e isso é o que torna a adoção
possível.

## O que tem aqui

    plugin/commands/        /harness:version · /harness:stats
    plugin/skills/audit/    diagnostica: read-only, produz o relatório
    plugin/skills/install/  instala: dois modos, um mecanismo
    plugin/skills/remove/   remove: o inverso da instalação, pela marca de versão
      assets/template/      scaffold de projeto novo
      scripts/adapters/     o contrato de adaptador, implementado
    docs/USAGE.md       guia de uso — avaliação, instalação, saídas reais
    docs/INTENT.md      por quê — problema, resultados (R1–R12), o que não queremos
    docs/HARNESS.md     regras — 67 regras, cada uma rastreando a um resultado
    docs/PLAN.md        como — construção da skill, implantação, deploy
    docs/CONFORMIDADE.md  mapa de validação — cada critério de §12, o mecanismo e o tipo
    docs/ESTRUTURA.md   mapa das peças — skills, hooks, gates, regras, trilha, evals
    docs/SDLC.md        o ciclo de desenvolvimento em diagramas Mermaid
    docs/propostas/     propostas em discussão, ainda não normativas
    docs/adapters/      contrato de adaptador por linguagem
    docs/adr/           decisões deste repositório
    evals/              fixtures e testes dos scripts
    scripts/validate.sh    validação do próprio produto antes do release
    scripts/capture-usage.sh  recaptura as saídas reais que o USAGE publica

## Licença

MIT.
