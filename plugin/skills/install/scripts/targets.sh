#!/usr/bin/env bash
# Alvos e módulos de um repositório. Read-only. Saída: JSON {alvos, modulos}.
#
# Um lugar só decide o que os gates vigiam. O plano, o boundary-status e o
# size-status do audit tinham cada um a sua regra — o audit acusava 177 arquivos
# acima do teto num monorepo real e o plano, 165: o mesmo repositório com duas
# respostas, que é a família de defeito do `.next/` em 0.2.7 (#12).
#
# C6/P7 → R7: os nomes vêm do projeto. O primeiro diretório-pai conhecido que
# tem subdiretório com código vira alvo, e cada subdiretório com código vira
# módulo. Sem nenhum, `src` sozinho. Sem `src`, alvos vazios — quem chama decide
# o que isso significa (o plano usa a raiz em retrofit).
set -uo pipefail
root="${1:-.}"
root="$(cd "$root" 2>/dev/null && pwd)" || { echo "repo inexistente: ${1:-.}" >&2; exit 64; }

modulos=(); alvos=()
for parent in modules packages apps libs services src; do
  [[ -d "$root/$parent" ]] || continue
  while IFS= read -r d; do
    [[ -n "$d" ]] || continue
    find "$d" -type f \( -name '*.ts' -o -name '*.tsx' -o -name '*.js' -o -name '*.jsx' -o -name '*.py' \) \
      -print -quit 2>/dev/null | grep -q . && modulos+=("${d#"$root"/}")
  done < <(find "$root/$parent" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort)
  [[ ${#modulos[@]} -gt 0 ]] && { alvos+=("$parent"); break; }
done
if [[ ${#modulos[@]} -eq 0 && -d "$root/src" ]]; then modulos+=("src"); alvos+=("src"); fi

jq -n --argjson a "$(printf '%s\n' "${alvos[@]+"${alvos[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" \
      --argjson m "$(printf '%s\n' "${modulos[@]+"${modulos[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" \
      '{alvos: $a, modulos: $m}'
