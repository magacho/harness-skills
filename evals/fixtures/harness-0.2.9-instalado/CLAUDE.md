<!-- harness-generated: 0.2.9 sha=49122994171ef099 -->
# harness-0.2.9-instalado

node. Instalado por harness:install 0.2.9 — teto de autonomia:
`supervisionado`, dono: Dona Antiga <antiga@exemplo> (`.harness/harness.json`).

## Comandos
- `npm run lint`
- `./.harness/gate-boundaries.sh` — fronteiras, falha só no que é novo
- `./.harness/gate-boundaries.sh --tighten` — remove do baseline o já resolvido
- `./.harness/gate-size.sh` — tamanho: arquivo acima de 400 linhas não cresce
- `./.harness/gate-size.sh --tighten` — baixa o baseline dos que encolheram

## Módulos

- `src/cobranca`
- `src/comum`
- `src/faturamento`

Cada um tem seu `CLAUDE.md`. Leia o do módulo antes de editar dentro dele.

## Nunca
- Escrever em produção. Prod é read-only para você: investigar sim, alterar não
- Commitar `.env*` ou qualquer credencial
- Editar migration já aplicada — criar nova
- Adicionar violação ao baseline para o gate passar. O baseline só encolhe
- Import novo entre módulos sem ADR em `docs/adr/`
- Fazer crescer arquivo que já está acima do teto de tamanho. Se a
  mudança cabe lá, ela cabe num arquivo novo com responsabilidade própria
- Partir arquivo em `-parte2` para passar no gate: satisfaz o número e
  piora o código. Parta por responsabilidade ou não parta

## Antes de começar
Quando a tarefa for irreversível ou de blast radius largo — migration,
mudança de contrato, dado em produção — pergunte antes de escrever.
Perguntas em lote, com um default proposto para cada uma. Entregue as
premissas assumidas e o critério de aceitação por escrito. Tarefa
pequena e reversível não merece pergunta alguma.

## Ao terminar uma tarefa
Um hook roda os gates sobre os arquivos desta sessão. Se reportar erro,
corrija antes de dizer que terminou — não é opcional, e não é sobre
trabalho de outra pessoa.
