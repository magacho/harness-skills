#!/usr/bin/env bash
# Regra C4: executa as afirmações do CLAUDE.md. Instrução falsa é o achado mais
# comum e o mais barato de corrigir. Read-only: consulta manifesto e disco.
#
# Lê o CLAUDE.md e o AGENTS.md da raiz — o mesmo arquivo uma vez só, quando um
# é link para o outro. Em repositório de terceiro o AGENTS.md é onde as
# instruções moram com frequência (#12): ler só o CLAUDE.md devolvia
# SEM_CLAUDE_MD, ou SEM_AFIRMACOES quando o CLAUDE.md era um link de uma linha,
# e o relatório dizia "nada falso" sobre um arquivo que nem foi lido.
#
# Três desfechos por afirmação:
#   OK               verificada e verdadeira
#   FALSA            verificada e falsa — exit 3
#   NAO_VERIFICADA   tem cara de comando, mas este script não sabe conferir.
#                    É lacuna DECLARADA (D4), nunca "ok": contada à parte.
set -uo pipefail
root="${1:-.}"; cd "$root" || exit 1

fontes=(); vistos=()
for f in CLAUDE.md AGENTS.md; do
  [[ -f "$f" ]] || continue
  real=$(readlink -f "$f")
  dup=0; for v in ${vistos[@]+"${vistos[@]}"}; do [[ "$v" == "$real" ]] && dup=1; done
  [[ $dup -eq 1 ]] && continue
  vistos+=("$real"); fontes+=("$f")
done
[[ ${#fontes[@]} -gt 0 ]] || { echo "SEM_CLAUDE_MD"; exit 0; }
[[ ${#fontes[@]} -gt 1 || "${fontes[0]}" != CLAUDE.md ]] && echo "LIDOS: ${fontes[*]}"

texto=$(cat "${fontes[@]}")

# Trechos que podem conter comando:
#  1. código em crase na mesma linha: `pnpm test`
#  2. cada linha de bloco cercado (```bash ... ```). É onde CLAUDE.md de
#     terceiro costuma pôr os comandos; só a crase deixava `pnpm fix` dentro de
#     um bloco fora da verificação.
trechos=$( {
  grep -oE '`[^`]+`' <<<"$texto" | tr -d '`'
  awk '/^[[:space:]]*```/{dentro=!dentro; next} dentro' <<<"$texto"
} | sed -E 's/^[[:space:]]*\$?[[:space:]]*//; s/[[:space:]]+#.*$//' | sed -E 's/[[:space:]]+$//' )

# Subcomando embutido do gerenciador: `pnpm install` não é script de pacote.
EMBUTIDOS=" install i add remove rm uninstall update up upgrade exec dlx x create init
  publish pack link unlink outdated audit why list ls store prune rebuild ci
  config help version run test start restart stop env patch dedupe import "
# Comandos que têm cara de afirmação mas este script não verifica.
OUTROS='^(npx|bunx|uv|uvx|poetry|pip|python3?|pytest|tox|nox|go|cargo|rustc|mvn|gradle|\./gradlew|dotnet|bundle|rake|just|task|docker|docker-compose|deno|turbo|nx)( |$)'

pkg_tem_script() { [[ -f package.json ]] && jq -e --arg s "$1" '.scripts[$s] // empty' package.json >/dev/null 2>&1; }
pkg_tem_dep() {
  [[ -f package.json ]] && jq -e --arg s "$1" \
    '[.dependencies, .devDependencies, .optionalDependencies] | map(select(. != null) | has($s)) | any' \
    package.json >/dev/null 2>&1
}

ok=0; bad=0; nv=0
declare -A visto=()
while IFS= read -r t; do
  [[ -n "$t" ]] || continue
  read -r -a w <<<"$t"
  cmd="${w[0]}"; a1="${w[1]:-}"; a2="${w[2]:-}"
  chave=""; veredito=""; motivo=""
  case "$cmd" in
    make)
      [[ -n "$a1" && "$a1" != -* ]] || continue
      chave="make $a1"
      if [[ -f Makefile ]] && grep -qE "^${a1}:" Makefile; then veredito=OK
      else veredito=FALSA; motivo="alvo ausente no Makefile"; fi ;;
    npm|pnpm|yarn|bun|nub)
      [[ -n "$a1" ]] || continue
      script=""
      if [[ "$a1" == run || "$a1" == run-script ]]; then
        script="$a2"; chave="$cmd run $a2"
      elif [[ "$a1" == -* ]]; then
        # --filter, -r, -C: o script mora em outro package.json.
        chave="$cmd $a1 ${a2}"; veredito=NAO_VERIFICADA; motivo="opção de workspace: script de outro pacote"
      elif [[ "$EMBUTIDOS" == *" $a1 "* && "$a1" != test && "$a1" != start ]]; then
        continue   # subcomando do próprio gerenciador
      else
        chave="$cmd $a1"
        if [[ "$cmd" == npm && "$a1" != test && "$a1" != start ]]; then
          veredito=FALSA; motivo="npm só roda script com 'npm run'"
        else script="$a1"; fi
      fi
      if [[ -z "$veredito" ]]; then
        [[ -n "$script" && "$script" != -* && "$script" != \<* ]] || continue
        if pkg_tem_script "$script"; then veredito=OK
        elif [[ "$cmd" != npm && "$a1" != run ]] && pkg_tem_dep "$script"; then
          veredito=NAO_VERIFICADA; motivo="binário de dependência, não script"
        else veredito=FALSA; motivo="script ausente no package.json"; fi
      fi ;;
    ./*)
      chave="$cmd"
      if [[ ! -e "$cmd" ]]; then veredito=FALSA; motivo="caminho não existe"
      elif [[ -d "$cmd" ]]; then veredito=OK
      elif [[ ! -x "$cmd" ]]; then veredito=FALSA; motivo="existe mas não é executável"
      else veredito=OK; fi ;;
    *)
      if [[ ${#w[@]} -eq 1 && "$cmd" == */* && "$cmd" != *[\<\>\*\{\}\$:@\(\)]* && "$cmd" != .* ]]; then
        # Caminho do repositório citado em crase: `packages/core/`. Só conta
        # quando o primeiro segmento existe na raiz — `zod/mini` é especificador
        # de import, não caminho, e acusá-lo seria afirmação falsa nossa.
        topo="${cmd%%/*}"
        [[ -e "$topo" ]] || continue
        chave="$cmd"
        if [[ -e "${cmd%/}" ]]; then veredito=OK; else veredito=FALSA; motivo="caminho não existe"; fi
      elif [[ "$t" =~ $OUTROS ]]; then
        chave="$cmd ${a1}"; [[ "$a1" == run || "$a1" == exec ]] && chave+=" $a2"; chave="${chave% }"
        veredito=NAO_VERIFICADA; motivo="'$cmd' não é verificado por este script"
      else
        continue
      fi ;;
  esac
  [[ -n "${visto[$chave]:-}" ]] && continue
  visto[$chave]=1
  case "$veredito" in
    OK)             echo "OK    $chave"; ok=$((ok+1)) ;;
    FALSA)          echo "FALSA $chave  ($motivo)"; bad=$((bad+1)) ;;
    NAO_VERIFICADA) echo "NAO_VERIFICADA $chave  ($motivo)"; nv=$((nv+1)) ;;
  esac
done <<<"$trechos"

if [[ $((ok+bad+nv)) -eq 0 ]]; then
  echo "SEM_AFIRMACOES"; exit 0
fi

echo "---"
echo "verificadas=$((ok+bad)) ok=$ok falsas=$bad nao_verificadas=$nv"
[[ $bad -eq 0 ]] || exit 3
