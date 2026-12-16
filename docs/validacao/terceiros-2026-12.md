# Harness em repositório de terceiro — dezembro de 2026

Issue #12. Todo fixture da suíte foi escrito por quem escreveu o produto; os três
defeitos mais caros até a 0.3.0 nasceram de contato com repositório de verdade.
Esta rodada repete o contato de propósito, em repositórios que ninguém do
harness escreveu, e transforma cada achado em eval (`evals/cases/88-terceiros.sh`).

## O que rodou, e onde

Clone raso, código aberto, sem nenhuma alteração nos repositórios.

| repositório | commit | stack | layout | instruções de agente |
|---|---|---|---|---|
| excalidraw/excalidraw | `0d01218` (2026-12-15) | TypeScript | monorepo pnpm | `CLAUDE.md` + `AGENTS.md` |
| honojs/hono | `aa9467b` (2026-12-14) | TypeScript | pacote único (+ workspace de benchmarks) | nenhuma |
| trpc/trpc | `5f78df5` (2026-12-13) | TypeScript | monorepo pnpm | só `AGENTS.md` (e um por pacote) |
| colinhacks/zod | `e330964` (2026-12-14) | TypeScript | monorepo (workspaces) | `CLAUDE.md` → link para `AGENTS.md` |
| pallets/flask | `49943b5` (2026-10-30) | Python | pacote único, `uv` | nenhuma |
| spf13/cobra | `27be414` (2026-12-12) | Go | pacote único | nenhuma |

- **`harness:audit`** (os cinco scripts) nos seis.
- **`harness:install`** modo A completo — plano, fases 1, 2 e 3 e fumaça — em
  hono, flask e excalidraw, numa branch descartável, como usuário sem root.
  **Nenhum arquivo rastreado foi alterado nos três** (`git status` só mostrou
  arquivos novos). A fumaça provou os dois gates em hono e excalidraw, e o de
  tamanho em flask (sem adaptador, lacuna declarada).

## O que o audit disse de errado ou de vazio

Cada linha tem eval em `88-terceiros`; 25 dos 28 reprovam no código anterior a
esta correção (os outros 3 são guardas contra o exagero da correção).

| # | achado | onde | o que acontecia | agora |
|---|---|---|---|---|
| 1 | instruções em `AGENTS.md` não eram lidas | trpc, zod | trpc: `SEM_CLAUDE_MD`. zod: `CLAUDE.md` é link de uma linha para `AGENTS.md` com ~20 comandos, e o resultado era `SEM_AFIRMACOES` — "nada falso" sobre um arquivo não lido | lê `CLAUDE.md` e `AGENTS.md`, um só quando um aponta para o outro. zod: 20 verificadas |
| 2 | comando em bloco cercado não era verificado | excalidraw | `pnpm fix` só aparecia no bloco ```` ```bash ````; renomear o script não seria acusado | linhas de bloco cercado entram na verificação |
| 3 | falso positivo em comando legítimo | trpc | `pnpm install`, `pnpm vitest run` (binário de dependência) e `pnpm --filter www x` seriam FALSA | embutido do gerenciador é ignorado; binário de dependência e `--filter` saem como `NAO_VERIFICADA` |
| 4 | comando de outro executor contado como "nenhuma afirmação" | zod (`nub run`), trpc (`npx`) | silêncio | `nub run x` é verificado contra `package.json`; `npx`, `go`, `uv`, `cargo`… saem como `NAO_VERIFICADA`, contados em `nao_verificadas` |
| 5 | caminho citado sem `./` não era verificado | excalidraw, trpc, zod | `packages/excalidraw/` renomeado não seria acusado | caminho em crase cujo primeiro segmento existe na raiz é verificado; especificador de import (`zod/mini`) não é confundido com caminho |
| 6 | **instalador escreve afirmação falsa** no `CLAUDE.md` de módulo | excalidraw | `packages/element` importa `@excalidraw/common` 81 vezes, e o arquivo gerado dizia "Hoje importa: nenhum outro módulo deste repositório". O pacote do workspace importado pelo nome não resolve sem `node_modules` | o nome de cada módulo vem do `package.json` dele e casa o import cru. `boundary-status` passa a dizer `GRAFO_PARCIAL` e `imports_internos_nao_resolvidos` (1020 no excalidraw): o número de violações é piso |
| 7 | código fora dos alvos sem gate e sem aviso | excalidraw (`excalidraw-app/`, 59 arquivos), hono (`adapters/`, 82), trpc (`www/`, `examples/`) | os gates vigiavam só o primeiro diretório-pai, e nada dizia isso | pendência D4 no plano listando o que fica de fora; `fora_do_grafo` no `boundary-status` |
| 8 | audit e plano davam dois números para o mesmo repositório | excalidraw 177 × 165, hono 63 × 58, flask 11 × 7 | `size-status` media a raiz, o plano media os alvos — a família do defeito de `.next/` (0.2.7) | regra única em `audit/scripts/module-targets.sh` (#29), usada por plano, `boundary-status` e `size-status`. `acima_do_teto_nos_alvos` bate com o plano; o da raiz fica ao lado |
| 9 | `.claude/` no `.gitignore` | excalidraw (`.claude`), trpc (`.claude/*`) | a instalação escrevia hooks e `settings.json` e relatava "escritos"; nada disso seria versionado — a dupla trava de produção existiria só na máquina de quem instalou (D1) | `detect-stack` tem `claude_dir_ignorado_pelo_git`; o plano avisa antes de escrever; a fase 1 lista `ignorados_pelo_git` |
| 10 | arquivo de teste domina o "pior" | os seis (hono: 8 dos 10 piores) | o número não distinguia teste de produto | `acima_do_teto_em_teste` separado |
| 11 | `package_manager: unknown` | flask (`uv.lock`), cobra (`go.mod`) | dimensão não medida | detecta `uv`, `poetry`, `go` e `bun.lock` |

## O que fica para depois — decidido com o dono em 2026-12-16

Não corrigido no PR da validação; cada ponto teve a decisão registrada e as
cinco foram implementadas no PR seguinte (evals em `88-terceiros`, seção
"decisões"). No excalidraw, o mapeamento pelo nome levou
`imports_internos_nao_resolvidos` de 1020 a 0, e as violações de fronteira
passaram a contar os ciclos entre pacotes.

| # | ponto | decisão |
|---|---|---|
| 1 | o plano "read-only" executa `lint` e `typecheck` do repositório — código alheio, e `tsc` incremental pode escrever `.tsbuildinfo` | **perguntar antes de rodar**: o plano lista os comandos e só executa com o ok; sem ok, os gates entram como não verificados e a pendência é declarada |
| 2 | o gate de fronteira não vê ciclo entre pacotes quando o import é pelo nome e não resolve (excalidraw: condição de export `excalidraw-source`) | **mapear pelo nome do pacote** no adaptador: `@escopo/pacote` vira o diretório do pacote, sem depender de `node_modules` |
| 3 | script de typecheck com outro nome (`test:typecheck`, `typecheck-packages`) não é encontrado, e a ausência não vira pendência | **procurar as variações comuns** (`typecheck`, `type-check`, `check-types`, `*:typecheck`, `typecheck-*`) e **declarar a ausência** quando nenhuma existir |
| 4 | arquivo gerado ou vendorizado entra no baseline de tamanho (`woff2-bindings.ts`, 4051 linhas) | **excluir por marca de gerado** (`@generated`, `DO NOT EDIT`, `auto-generated`), e o audit lista o que excluiu |
| 5 | `CLAUDE.md`/`AGENTS.md` de módulo não passam pelo `check-claims` | **verificar relativo ao módulo**: `package.json` e caminhos daquele diretório, falsas por arquivo |

## Como repetir

```bash
git clone --depth 1 https://github.com/<org>/<repo>.git /tmp/t/<repo>
for s in detect-stack check-claims boundary-status size-status telemetry-status; do
  plugin/skills/audit/scripts/$s.sh /tmp/t/<repo>
done
```

Instalação: numa cópia, como usuário sem root e com `HOME` gravável, `plan-install`,
`gen-config --fase 1`, `gen-baseline`, `gen-config --fase 3`, `smoke-test`, e
`git status --porcelain | grep -v '^??'` precisa sair vazio.
