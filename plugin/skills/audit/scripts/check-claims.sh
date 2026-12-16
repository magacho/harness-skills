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

# Os comandos do projeto entram só pela checagem de subagente (#4): é onde o
# /review delega ao `architect`.
shopt -s nullglob
comandos=(.claude/commands/*.md)
shopt -u nullglob

if [[ ! -f CLAUDE.md ]]; then
  [[ ${#arquivos[@]} -eq 0 && ${#comandos[@]} -eq 0 ]] && { echo "SEM_CLAUDE_MD"; exit 0; }
  if [[ ${#comandos[@]} -gt 0 ]]; then echo "SEM_CLAUDE_MD (os comandos do projeto ainda são verificados)"
  else echo "SEM_CLAUDE_MD"; fi
fi
varios=false; [[ ${#arquivos[@]} -gt 1 || ! -f CLAUDE.md ]] && varios=true

ok=0; bad=0; div=0; total_afirm=0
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
  if [[ -f ".claude/agents/$1.md" || " $EMBUTIDOS " == *" $1 "* ]]; then
    echo "OK    subagente $1"; ok=$((ok+1))
  else
    echo "FALSA subagente $1  (.claude/agents/$1.md não existe)"; bad=$((bad+1))
  fi
}

verifica() {
  local arq="$1" c p script
  # 1. Scripts de pacote citados em crase.
  mapfile -t claims < <(grep -oE '`(pnpm|npm run|yarn|bun run|npm|make) [a-zA-Z0-9:_-]+`' "$arq" \
    | tr -d '`' | sort -u)
  # 2. Caminhos executáveis citados em crase — `./ops/deploy.sh`,
  #    `./.harness/gate-boundaries.sh --tighten`. O CLAUDE.md que o próprio
  #    harness gera cita o gate; sem esta checagem, apagar o gate não aparecia
  #    como instrução falsa e o audit reportava "falsas=0".
  mapfile -t paths < <(grep -oE '`\./[^`]+`' "$arq" | tr -d '`' | awk '{print $1}' | sort -u)
  # O gerenciador entra na checagem de divergência com QUALQUER comando, inclusive
  # os nativos: `npm install` num repositório pnpm é a contradição que importa.
  pms[$arq]=$(printf '%s\n' "${claims[@]+"${claims[@]}"}" | awk '$1!="make" && NF{print $1}' | sort -u | tr '\n' ' ')
  # Mas comando nativo do gerenciador não é script do package.json: `npm install`,
  # `yarn add`, `pnpm dlx` existem sem nenhuma linha no manifesto. Sem este
  # filtro, eram acusados de FALSA. `test` e `start` NÃO entram: `npm test` roda
  # scripts.test e é falso se ele não existe.
  mapfile -t claims < <(printf '%s\n' "${claims[@]+"${claims[@]}"}" | awk 'NF && !($1!="make" && NF==2 &&
    $2 ~ /^(install|i|ci|add|remove|rm|uninstall|un|init|create|exec|dlx|x|update|up|upgrade|audit|publish|link|unlink|outdated|why|info|list|ls|config|cache|login|logout|pack|prune|dedupe|rebuild|import|fetch|store|patch|version|help)$/)')
  mapfile -t agentes < <(agentes_de "$arq")
  total_afirm=$((total_afirm + ${#claims[@]} + ${#paths[@]} + ${#agentes[@]}))

  for c in "${claims[@]+"${claims[@]}"}"; do
    script=$(awk '{print $NF}' <<<"$c")
    case "$c" in
      make\ *) if [[ -f Makefile ]] && grep -qE "^${script}:" Makefile; then
                 echo "OK    $c"; ok=$((ok+1)); else echo "FALSA $c  (alvo ausente no Makefile)"; bad=$((bad+1)); fi ;;
      *)       if [[ -f package.json ]] && grep -qE "\"${script}\"[[:space:]]*:" package.json; then
                 echo "OK    $c"; ok=$((ok+1)); else echo "FALSA $c  (script ausente no package.json)"; bad=$((bad+1)); fi ;;
    esac
  done

  for p in "${paths[@]+"${paths[@]}"}"; do
    if [[ ! -e "$p" ]]; then
      echo "FALSA $p  (caminho não existe)"; bad=$((bad+1))
    elif [[ -d "$p" ]]; then
      echo "OK    $p"; ok=$((ok+1))
    elif [[ ! -x "$p" ]]; then
      echo "FALSA $p  (existe mas não é executável)"; bad=$((bad+1))
    else
      echo "OK    $p"; ok=$((ok+1))
    fi
  done

  for a in "${agentes[@]+"${agentes[@]}"}"; do
    [[ "$arq" == CLAUDE.md ]] && agvisto[$a]=1
    verifica_agente "$a"
  done
}

for i in "${!arquivos[@]}"; do
  $varios && echo "== ${rotulos[$i]}"
  verifica "${arquivos[$i]}"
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
  for l in pnpm-lock.yaml yarn.lock package-lock.json bun.lockb; do [[ -f $l ]] && { lock=$l; break; }; done
  for arq in "${arquivos[@]}"; do
    [[ "$arq" == CLAUDE.md || -z "${pms[$arq]:-}" ]] && continue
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
  echo "verificadas=$((ok+bad)) ok=$ok falsas=$bad divergencias=$div"
else
  echo "verificadas=$((ok+bad)) ok=$ok falsas=$bad"
fi
[[ $bad -eq 0 && $div -eq 0 ]] || exit 3
