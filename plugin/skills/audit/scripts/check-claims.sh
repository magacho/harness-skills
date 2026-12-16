#!/usr/bin/env bash
# Regra C4: executa as afirmações do CLAUDE.md — e das instruções de agente de
# outras ferramentas (AGENTS.md, .cursorrules, ...). Afirmação falsa em AGENTS.md
# é lida com a mesma confiança; pelo Claude Code, inclusive, quando não há
# CLAUDE.md (ADR 0003). Instrução falsa é o achado mais comum e o mais barato
# de corrigir. Read-only: consulta manifesto e disco.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # antes do cd: caminho relativo
root="${1:-.}"; cd "$root" || exit 1

# Arquivos a verificar: o CLAUDE.md e cada instrução de outra ferramenta que não
# seja o próprio CLAUDE.md por link simbólico (seria verificar duas vezes).
arquivos=(); rotulos=()
[[ -f CLAUDE.md ]] && { arquivos+=(CLAUDE.md); rotulos+=(CLAUDE.md); }
while IFS=$'\t' read -r f _ferr rel; do
  [[ -n "$f" && "$rel" != mesmo-arquivo ]] || continue
  arquivos+=("$f"); rotulos+=("$f ($rel)")
done < <("$here/outras-ferramentas.sh" .)

# Instruções de MÓDULO (#12): `packages/a/CLAUDE.md`, `apps/web/AGENTS.md`. O
# Claude Code lê o CLAUDE.md do diretório em que trabalha, então afirmação falsa
# ali engana igual. Cada uma é verificada a partir do diretório dela: o
# package.json e o Makefile do módulo (o da raiz quando ele não tem), caminho
# relativo ao módulo ou à raiz. CLAUDE.md que é link para o AGENTS.md ao lado
# conta uma vez só.
modulos=(); declare -A emodulo=() real=()
# Os da raiz entram primeiro: módulo que é link para o AGENTS.md da raiz não
# é verificado de novo.
for f in "${arquivos[@]+"${arquivos[@]}"}"; do r=$(realpath "$f" 2>/dev/null) && real[$r]=1; done
while IFS= read -r f; do
  f="${f#./}"
  r=$(realpath "$f" 2>/dev/null) || continue
  [[ -f "$r" && -z "${real[$r]:-}" ]] || continue
  real[$r]=1; modulos+=("$f"); emodulo[$f]=1
# Sem -mindepth: com ele o find não poda node_modules/ e dist/ da raiz (nível 1).
# O -path './*/*' é que tira os da raiz, já verificados acima.
done < <(find . \( -name node_modules -o -name .git -o -name .harness -o -name .claude \
           -o -name dist -o -name build -o -name vendor -o -name .venv \) -prune \
           -o \( -name CLAUDE.md -o -name AGENTS.md \) -path './*/*' -print 2>/dev/null | sort)
for f in "${modulos[@]+"${modulos[@]}"}"; do arquivos+=("$f"); rotulos+=("$f (módulo)"); done

# Os comandos do projeto entram só pela checagem de subagente (#4): é onde o
# /review delega ao `architect`.
shopt -s nullglob
comandos=(.claude/commands/*.md)
shopt -u nullglob

if [[ ! -f CLAUDE.md ]]; then
  [[ ${#arquivos[@]} -eq 0 && ${#comandos[@]} -eq 0 ]] && { echo "SEM_CLAUDE_MD"; exit 0; }
  # Só módulo: o "SEM_CLAUDE_MD" é sobre a raiz; os dos módulos seguem abaixo.
  if [[ ${#comandos[@]} -gt 0 ]]; then echo "SEM_CLAUDE_MD (os comandos do projeto ainda são verificados)"
  else echo "SEM_CLAUDE_MD"; fi
fi
varios=false; [[ ${#arquivos[@]} -gt 1 || ! -f CLAUDE.md ]] && varios=true

ok=0; bad=0; div=0; nv=0; total_afirm=0
declare -A pms   # arquivo → gerenciadores citados, para a checagem de divergência
declare -A agvisto  # subagente já verificado no CLAUDE.md (não repetir nos comandos)

# Subagente citado — "subagente `architect`". Delegar a agente que não existe é
# instrução falsa como qualquer outra (C4 → R1): o /review mandava chamar o
# `architect` e o modo A não o instalava (#4). Vale o agente do PROJETO, em
# `.claude/agents/`: um agente só do usuário não existe para quem clona. Os
# embutidos do Claude Code existem em toda instalação.
EMBUTIDOS="general-purpose Explore Plan statusline-setup claude-code-guide"
agentes_de() { grep -ohiE 'sub-?agen(te|t)s? `[A-Za-z0-9_-]+`' "$@" 2>/dev/null \
  | grep -oE '`[^`]+`' | tr -d '`' | sort -u; }
verifica_agente() {
  if [[ -f "${RAIZ:-.}/.claude/agents/$1.md" || " $EMBUTIDOS " == *" $1 "* ]]; then
    echo "OK    subagente $1"; ok=$((ok+1))
  else
    echo "FALSA subagente $1  (.claude/agents/$1.md não existe)"; bad=$((bad+1))
  fi
}

# Trechos que podem conter comando (#12): código em crase na mesma linha, e cada
# linha de bloco cercado (```bash ... ```). É no bloco que CLAUDE.md de terceiro
# costuma pôr os comandos; só a crase deixava `pnpm fix` de fora.
trechos_de() {
  { grep -oE '`[^`]+`' "$1" | tr -d '`'
    awk '/^[[:space:]]*```/{dentro=!dentro; next} dentro' "$1"
  } | sed -E 's/^[[:space:]]*\$?[[:space:]]*//; s/[[:space:]]+#.*$//; s/[[:space:]]+$//'
}
# Subcomando do próprio gerenciador: existe sem linha no manifesto. `test` e
# `start` NÃO entram: `npm test` roda scripts.test e é falso se ele não existe.
NATIVOS=" install i ci add remove rm uninstall un init create exec dlx x update up upgrade audit publish link unlink outdated why info list ls config cache login logout pack prune dedupe rebuild import fetch store patch version help env "
# Cara de afirmação, mas este script não sabe conferir: declarado, nunca "ok" (D4).
OUTROS='^(npx|bunx|uv|uvx|poetry|pip|python3?|pytest|tox|nox|go|cargo|rustc|mvn|gradle|\./gradlew|dotnet|bundle|rake|just|task|docker|docker-compose|deno|turbo|nx)( |$)'
# PKG/MAKE/BASE mudam por arquivo: no módulo, o manifesto dele (o da raiz se
# ele não tem) e caminho relativo a ele ou à raiz.
RAIZ="$PWD"; PKG=package.json; MAKE=Makefile; BASE=""
pkg_tem_script() { [[ -f "$PKG" ]] && jq -e --arg s "$1" '.scripts[$s] // empty' "$PKG" >/dev/null 2>&1; }
pkg_tem_dep() { [[ -f "$PKG" ]] && jq -e --arg s "$1" \
  '[.dependencies, .devDependencies, .optionalDependencies] | map(select(. != null) | has($s)) | any' "$PKG" >/dev/null 2>&1; }
# Caminho que o arquivo cita: vale relativo ao diretório dele ou à raiz.
onde() { if [[ -e "$1" ]]; then echo "$1"; elif [[ -n "$BASE" && -e "$RAIZ/$1" ]]; then echo "$RAIZ/$1"; fi; }

verifica() {
  local arq="$1" t cmd a1 a2 chave veredito motivo script topo gs=""
  local -a w
  local -A visto=()
  mapfile -t agentes < <(agentes_de "${arq##*/}")
  while IFS= read -r t; do
    [[ -n "$t" ]] || continue
    read -r -a w <<<"$t"
    cmd="${w[0]}"; a1="${w[1]:-}"; a2="${w[2]:-}"
    chave=""; veredito=""; motivo=""
    case "$cmd" in
      make)
        [[ -n "$a1" && "$a1" != -* ]] || continue
        chave="make $a1"
        if [[ -f "$MAKE" ]] && grep -qE "^${a1}:" "$MAKE"; then veredito=OK
        else veredito=FALSA; motivo="alvo ausente no Makefile"; fi ;;
      npm|pnpm|yarn|bun|nub)
        [[ -n "$a1" ]] || continue
        # O gerenciador conta para DIVERGE com qualquer comando, inclusive nativo:
        # `npm install` num repositório pnpm é a contradição que importa.
        [[ "$cmd" != nub && " $gs " != *" $cmd "* ]] && gs+="$cmd "
        script=""
        if [[ "$a1" == run || "$a1" == run-script ]]; then
          script="$a2"; chave="$cmd run $a2"
        elif [[ "$a1" == -* ]]; then
          chave="$cmd $a1 $a2"; veredito=NAO_VERIFICADA; motivo="opção de workspace: script de outro pacote"
        elif [[ "$NATIVOS" == *" $a1 "* ]]; then
          continue
        else
          chave="$cmd $a1"
          if [[ "$cmd" == npm && "$a1" != test && "$a1" != start ]]; then
            # Fora de test/start, `npm x` é subcomando do npm (view, pkg,
            # whoami, ...) — a lista é longa e muda. Não sabemos conferir;
            # acusar seria o falso positivo que o `pnpm install` já foi.
            veredito=NAO_VERIFICADA; motivo="subcomando do npm, não script"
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
        # Caminho executável — `./.harness/gate-boundaries.sh --tighten`. O
        # CLAUDE.md que o próprio harness gera cita o gate.
        chave="$cmd"; local alvo; alvo=$(onde "$cmd")
        if [[ -z "$alvo" ]]; then veredito=FALSA; motivo="caminho não existe"
        elif [[ -d "$alvo" ]]; then veredito=OK
        elif [[ ! -x "$alvo" ]]; then veredito=FALSA; motivo="existe mas não é executável"
        else veredito=OK; fi ;;
      *)
        if [[ ${#w[@]} -eq 1 && "$cmd" == */* && "$cmd" != *[\<\>\*\{\}\$:@\(\)]* && "$cmd" != .* ]]; then
          # Caminho do repositório em crase: `packages/core/`. Só conta quando o
          # primeiro segmento existe na raiz — `zod/mini` é especificador de
          # import, e acusá-lo seria afirmação falsa nossa.
          topo="${cmd%%/*}"
          [[ -n "$(onde "$topo")" ]] || continue
          chave="$cmd"
          if [[ -n "$(onde "${cmd%/}")" ]]; then veredito=OK; else veredito=FALSA; motivo="caminho não existe"; fi
        elif [[ "$t" =~ $OUTROS ]]; then
          chave="$cmd $a1"; [[ "$a1" == run || "$a1" == exec ]] && chave+=" $a2"; chave="${chave% }"
          veredito=NAO_VERIFICADA; motivo="'$cmd' não é verificado por este script"
        else
          continue
        fi ;;
    esac
    [[ -n "${visto[$chave]:-}" ]] && continue
    visto[$chave]=1
    total_afirm=$((total_afirm+1))
    case "$veredito" in
      OK)             echo "OK    $chave"; ok=$((ok+1)) ;;
      FALSA)          echo "FALSA $chave  ($motivo)"; bad=$((bad+1)) ;;
      NAO_VERIFICADA) echo "NAO_VERIFICADA $chave  ($motivo)"; nv=$((nv+1)) ;;
    esac
  done < <(trechos_de "${arq##*/}")
  pms[$arq]="$gs"
  total_afirm=$((total_afirm + ${#agentes[@]}))

  for a in "${agentes[@]+"${agentes[@]}"}"; do
    [[ "$arq" == CLAUDE.md ]] && agvisto[$a]=1
    verifica_agente "$a"
  done
}

for i in "${!arquivos[@]}"; do
  $varios && echo "== ${rotulos[$i]}"
  arq="${arquivos[$i]}"
  if [[ -n "${emodulo[$arq]:-}" ]]; then
    # Módulo: roda de dentro do diretório dele, no mesmo shell (os contadores
    # são globais). Subagente continua relativo à raiz: .claude/agents/ é um só.
    d="${arq%/*}"
    PKG=package.json; [[ -f "$d/package.json" ]] || PKG="$RAIZ/package.json"
    MAKE=Makefile;    [[ -f "$d/Makefile" ]]     || MAKE="$RAIZ/Makefile"
    BASE="$RAIZ"
    cd "$d" && verifica "$arq"; cd "$RAIZ"
    PKG=package.json; MAKE=Makefile; BASE=""
  else
    verifica "$arq"
  fi
done

if [[ ${#comandos[@]} -gt 0 ]]; then
  mapfile -t agcmd < <(agentes_de "${comandos[@]}")
  novos=()
  for a in "${agcmd[@]+"${agcmd[@]}"}"; do [[ -n "${agvisto[$a]:-}" ]] || novos+=("$a"); done
  if [[ ${#novos[@]} -gt 0 ]]; then
    $varios && echo "== .claude/commands"
    total_afirm=$((total_afirm + ${#novos[@]}))
    for a in "${novos[@]}"; do verifica_agente "$a"; done
  fi
fi

# 3. Divergência entre fontes. Duas instruções que mandam usar gerenciadores
#    diferentes não podem estar as duas certas — e o agente obedece à que leu.
#    É a contradição que se mede sem ler prosa; as outras ficam para a leitura
#    (audit, passo 2.1). O lockfile, quando há, diz qual das duas é a verdade.
if [[ -f CLAUDE.md && -n "${pms[CLAUDE.md]:-}" ]]; then
  lock=""
  for l in pnpm-lock.yaml yarn.lock package-lock.json bun.lockb bun.lock; do [[ -f $l ]] && { lock=$l; break; }; done
  for arq in "${arquivos[@]}"; do
    # Módulo fica fora: a verificação dele é afirmação por afirmação.
    [[ "$arq" == CLAUDE.md || -n "${emodulo[$arq]:-}" || -z "${pms[$arq]:-}" ]] && continue
    comum=false
    for g in ${pms[$arq]}; do [[ " ${pms[CLAUDE.md]} " == *" $g "* ]] && comum=true; done
    $comum && continue
    echo "DIVERGE $arq usa ${pms[$arq]% }; CLAUDE.md usa ${pms[CLAUDE.md]% }${lock:+  (lockfile: $lock)}"
    div=$((div+1))
  done
fi

# Só depois da divergência: comando nativo (`npm install`) não é afirmação
# verificável contra o manifesto, mas conta para DIVERGE. Sair antes engolia
# a contradição de quem só cita comando nativo.
if [[ $total_afirm -eq 0 && $div -eq 0 ]]; then
  echo "SEM_AFIRMACOES"; exit 0
fi

echo "---"
if $varios; then
  echo "verificadas=$((ok+bad)) ok=$ok falsas=$bad divergencias=$div nao_verificadas=$nv"
else
  echo "verificadas=$((ok+bad)) ok=$ok falsas=$bad nao_verificadas=$nv"
fi
[[ $bad -eq 0 && $div -eq 0 ]] || exit 3
