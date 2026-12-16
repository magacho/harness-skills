#!/usr/bin/env bash
# Módulos e alvos do repositório. Read-only.
#
#   module-targets.sh <repo> → {modulos, alvos, workspaces}
#
# `modulos` são os diretórios que ganham CLAUDE.md próprio; `alvos` são os
# diretórios-pai que entram em boundary.targets e size.targets.
#
# Mora aqui, e não em cada consumidor, pelo mesmo motivo da varredura de
# arquivo-fonte morar no gate de tamanho: plan-install.sh e boundary-status.sh
# tinham cada um o seu laço, e os dois paravam no PRIMEIRO diretório-pai que
# casava. Num monorepo com `packages/` e `apps/`, `apps/` ficava fora do gate de
# fronteira, da catraca de tamanho e do contexto — e o gate reportava verde sobre
# a metade que olhou, sem dizer que havia outra metade.
#
# C6/P7 → R7: os nomes vêm do projeto. Nunca renomeamos para domain/data, nunca
# comparamos com o template.
set -uo pipefail
root="${1:-.}"
[[ -d "$root" ]] || { echo "raiz inexistente: $root" >&2; exit 64; }
root="$(cd "$root" && pwd)"

PAIS=(modules packages apps libs services src)

tem_codigo() {  # $1 = diretório; $2 = profundidade máxima (vazio = sem limite)
  local prof=()
  [[ -n "${2:-}" ]] && prof=(-maxdepth "$2")
  find "$1" "${prof[@]}" -type f \( -name '*.ts' -o -name '*.tsx' -o -name '*.js' -o -name '*.jsx' -o -name '*.py' \) \
    -not -path '*/node_modules/*' -print -quit 2>/dev/null | grep -q .
}

modulos=(); alvos=()
for parent in "${PAIS[@]}"; do
  [[ -d "$root/$parent" ]] || continue
  achou=0
  while IFS= read -r d; do
    [[ -n "$d" ]] || continue
    [[ "$(basename "$d")" == node_modules ]] && continue
    tem_codigo "$d" && { modulos+=("${d#"$root"/}"); achou=1; }
  done < <(find "$root/$parent" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort)
  # Todos os pais que casam entram — não só o primeiro.
  [[ $achou -eq 1 ]] && alvos+=("$parent")
done

# `src/` sem subdiretório de código (só arquivos soltos) não é pai de módulos,
# mas é código: fica nos alvos. Sozinho no repositório, é o próprio módulo.
if [[ -d "$root/src" ]] && ! printf '%s\n' "${alvos[@]+"${alvos[@]}"}" | grep -qx src \
   && tem_codigo "$root/src" 1; then
  alvos+=("src")
  [[ ${#modulos[@]} -eq 0 ]] && modulos+=("src")
fi

# Workspaces mudam a resolução de import: `@escopo/pacote` só vira caminho real
# quando o gerenciador de pacotes criou os links em node_modules/. Sem eles a
# ferramenta de grafo registra o import como não resolvido, a aresta some, e um
# ciclo que passa por ela fica invisível — sem erro, sem aviso.
ws_decl=false; ws_ok=false
if [[ -f "$root/package.json" ]] \
   && jq -e '(.workspaces | type) as $t | ($t == "array" and (.workspaces | length) > 0)
             or ($t == "object" and ((.workspaces.packages // []) | length) > 0)' \
        "$root/package.json" >/dev/null 2>&1; then
  ws_decl=true
fi
[[ -f "$root/pnpm-workspace.yaml" ]] && ws_decl=true
# node_modules/ existir não basta: install parcial, ou só a dependência raiz,
# deixa o diretório sem os links do workspace — e a contagem seguiria piso com
# cara de total. Resolvido é cada pacote com nome achar seu link.
if [[ $ws_decl == true && -d "$root/node_modules" ]]; then
  ws_ok=true
  for m in "${modulos[@]+"${modulos[@]}"}"; do
    [[ -f "$root/$m/package.json" ]] || continue
    nome=$(jq -r '.name // empty' "$root/$m/package.json" 2>/dev/null)
    [[ -n "$nome" ]] || continue
    [[ -e "$root/node_modules/$nome" ]] || ws_ok=false
  done
fi

jq -n \
  --argjson modulos "$(printf '%s\n' "${modulos[@]+"${modulos[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" \
  --argjson alvos "$(printf '%s\n' "${alvos[@]+"${alvos[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" \
  --argjson ws_decl "$ws_decl" --argjson ws_ok "$ws_ok" \
  '{ modulos: $modulos, alvos: $alvos,
     workspaces: { declarados: $ws_decl, resolvidos: $ws_ok } }'
