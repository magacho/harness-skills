#!/usr/bin/env bash
# Lista as instruções de agente de OUTRAS ferramentas no repositório e diz que
# relação cada uma tem com o CLAUDE.md. Read-only. Uma implementação só: o
# detect-stack.sh e o check-claims.sh chamam este script, não repetem a lista.
#
#   outras-ferramentas.sh <repo>  → TSV: arquivo<TAB>ferramenta<TAB>relacao
#
# relacao — o que importa é QUEM LÊ o arquivo (ADR 0003):
#   mesmo-arquivo         link simbólico para o CLAUDE.md (ou o contrário). Uma
#                         fonte só; nada a reconciliar.
#   importado             o CLAUDE.md o importa com @arquivo. O Claude lê os dois
#                         como um; contradição entre eles é contradição interna.
#   substitui-claude-md   AGENTS.md sem CLAUDE.md: o Claude Code o lê NO LUGAR do
#                         CLAUDE.md. Criar um CLAUDE.md o faz deixar de ser lido.
#   paralelo              o Claude não lê; a outra ferramenta lê. Duas fontes de
#                         instrução para o mesmo código, sem nada que as amarre.
set -uo pipefail
root="${1:-.}"; cd "$root" || exit 1

# arquivo|ferramenta. Diretório entra arquivo a arquivo (as regras do Cursor).
candidatos=(
  "AGENTS.md|agents-md"
  ".cursorrules|cursor"
  ".github/copilot-instructions.md|copilot"
  ".windsurfrules|windsurf"
  ".clinerules|cline"
  "GEMINI.md|gemini"
)
if [[ -d .cursor/rules ]]; then
  while IFS= read -r f; do candidatos+=("${f#./}|cursor"); done \
    < <(find ./.cursor/rules -type f \( -name '*.mdc' -o -name '*.md' \) 2>/dev/null | sort)
fi
# .clinerules também pode ser diretório (o [[ -f ]] abaixo pula a entrada nua).
if [[ -d .clinerules ]]; then
  while IFS= read -r f; do candidatos+=("${f#./}|cline"); done \
    < <(find ./.clinerules -type f 2>/dev/null | sort)
fi

claude_real=""
[[ -e CLAUDE.md ]] && claude_real=$(realpath CLAUDE.md 2>/dev/null || true)

for c in "${candidatos[@]}"; do
  f="${c%%|*}"; ferr="${c##*|}"
  [[ -f "$f" ]] || continue
  # A saída é TSV: nome com tab ou quebra de linha quebraria quem a lê.
  [[ "$f" == *$'\t'* || "$f" == *$'\n'* ]] && { echo "outras-ferramentas: ignorado, nome com tab ou quebra de linha: ${f//[$'\t\n']/?}" >&2; continue; }
  if [[ -n "$claude_real" && "$(realpath "$f" 2>/dev/null)" == "$claude_real" ]]; then
    rel="mesmo-arquivo"
  elif [[ -f CLAUDE.md ]] && grep -qE "(^|[[:space:]])@(\./)?$(sed 's/[.[\*^$/]/\\&/g' <<<"$f")([[:space:]]|$)" CLAUDE.md; then
    rel="importado"
  elif [[ "$f" == AGENTS.md && ! -e CLAUDE.md ]]; then
    rel="substitui-claude-md"
  else
    rel="paralelo"
  fi
  printf '%s\t%s\t%s\n' "$f" "$ferr" "$rel"
done
exit 0
