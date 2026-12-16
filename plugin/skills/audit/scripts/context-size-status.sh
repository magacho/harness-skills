#!/usr/bin/env bash
# Regra C5: mede o tamanho de cada CLAUDE.md do repositório. Read-only.
#
# Raiz até ~60 linhas, módulo até ~15. Acima disso o arquivo virou documentação,
# e documentação carregada a cada turno é custo de contexto sem retorno
# (C5 → R1,R9). Até aqui isso era leitura do modelo; o oráculo é o mesmo awk que
# a catraca de tamanho já usa, então a leitura virou número.
#
# Não confunda com V10: aquilo é tamanho de CÓDIGO (size-status.sh). Isto é
# tamanho do arquivo de CONTEXTO.
#
# A varredura é do gate de tamanho (`--measure --ext md`), não um terceiro find:
# a lista de poda reimplementada em três lugares foi o defeito corrigido em 0.2.7,
# e um CLAUDE.md esquecido em `dist/` ou `node_modules/` não é contexto do agente.
#
#   context-size-status.sh <repo> [--root-target N] [--module-target N]
#
# Saída: JSON em stdout.
#   0  todo CLAUDE.md dentro do alvo (ou nenhum CLAUDE.md — `estado` diz qual)
#   1  ao menos um passou do alvo: achado, com arquivo e número
#   3  a medição não rodou
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="${1:-.}"; shift 2>/dev/null || true
alvo_raiz=60; alvo_modulo=15
while [[ $# -gt 0 ]]; do
  case "$1" in
    --root-target)   alvo_raiz="${2:?}"; shift 2 ;;
    --module-target) alvo_modulo="${2:?}"; shift 2 ;;
    *) echo "argumento desconhecido: $1" >&2; exit 64 ;;
  esac
done
[[ -d "$root" ]] || { echo "raiz inexistente: $root" >&2; exit 64; }
root="$(cd "$root" && pwd)"

GATE_SIZE="$here/../../install/assets/gate/size.sh"
[[ -x "$GATE_SIZE" ]] || { echo "context-size-status: $GATE_SIZE ausente — a medição é dele." >&2; exit 3; }

# As exclusões padrão do gate são de código (*.min.js, *.snap…) e não casam com
# CLAUDE.md; a poda de diretório de build é a canônica, e é ela que importa aqui.
medidas=$("$GATE_SIZE" --measure --root "$root" --ext md) \
  || { echo "context-size-status: o gate não conseguiu medir $root." >&2; exit 3; }

# `.claude/CLAUDE.md` é alternativa ao da raiz: carrega no mesmo lugar, vale o
# mesmo alvo. Todo o resto é de módulo.
rel=$(jq -n --arg m "$medidas" --argjson ar "$alvo_raiz" --argjson am "$alvo_modulo" '
  ($m | split("\n") | map(select(length > 0) | split("\t"))
      | map({arquivo: .[1], linhas: (.[0] | tonumber)})
      | map(select(.arquivo | test("(^|/)CLAUDE\\.md$")))
      | map(. + (if .arquivo == "CLAUDE.md" or .arquivo == ".claude/CLAUDE.md"
                 then {escopo: "raiz", alvo: $ar} else {escopo: "modulo", alvo: $am} end))
      | sort_by(.arquivo)) as $f
  | ($f | map(select(.linhas > .alvo) | . + {excesso: (.linhas - .alvo)})
        | sort_by(-.excesso)) as $acima
  | { estado: (if ($f | length) == 0 then "sem-claude-md" else "medido" end),
      alvo_raiz: $ar,
      alvo_modulo: $am,
      raiz: ($f | map(select(.escopo == "raiz")) | map({arquivo, linhas})),
      modulos: ($f | map(select(.escopo == "modulo")) | length),
      linhas_totais: ($f | map(.linhas) | add // 0),
      acima_do_alvo: $acima,
      arquivos: ($f | map({arquivo, linhas, alvo})) }') \
  || { echo "context-size-status: jq falhou ao montar o relatório." >&2; exit 3; }

printf '%s\n' "$rel"
[[ "$(jq '.acima_do_alvo | length' <<<"$rel")" -eq 0 ]] || exit 1
exit 0
