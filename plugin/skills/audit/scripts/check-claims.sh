#!/usr/bin/env bash
# Regra C4: executa as afirmações do CLAUDE.md. Instrução falsa é o achado mais
# comum e o mais barato de corrigir. Read-only: consulta manifesto e disco.
set -uo pipefail
root="${1:-.}"; cd "$root" || exit 1
shopt -s nullglob
comandos=(.claude/commands/*.md)
shopt -u nullglob
[[ -f CLAUDE.md || ${#comandos[@]} -gt 0 ]] || { echo "SEM_CLAUDE_MD"; exit 0; }
[[ -f CLAUDE.md ]] || echo "SEM_CLAUDE_MD (os comandos do projeto ainda são verificados)"
fontes=(); [[ -f CLAUDE.md ]] && fontes+=(CLAUDE.md); fontes+=("${comandos[@]+"${comandos[@]}"}")

# 1. Scripts de pacote citados em crase.
mapfile -t claims < <([[ -f CLAUDE.md ]] && grep -oE '`(pnpm|npm run|yarn|bun run|npm|make) [a-zA-Z0-9:_-]+`' CLAUDE.md \
  | tr -d '`' | sort -u)

# 2. Caminhos executáveis citados em crase — `./ops/deploy.sh`,
#    `./.harness/gate-boundaries.sh --tighten`. O CLAUDE.md que o próprio
#    harness gera cita o gate; sem esta checagem, apagar o gate não aparecia
#    como instrução falsa e o audit reportava "falsas=0".
mapfile -t paths < <([[ -f CLAUDE.md ]] && grep -oE '`\./[^`]+`' CLAUDE.md | tr -d '`' | awk '{print $1}' | sort -u)

# 3. Subagente citado — "subagente `architect`", no CLAUDE.md ou num comando do
#    projeto. Delegar a agente que não existe é instrução falsa como qualquer
#    outra (C4 → R1): o /review mandava chamar o `architect` e o modo A não o
#    instalava (#4). Vale o agente do PROJETO, em `.claude/agents/`: um agente
#    só do usuário não existe para quem clona. Os embutidos do Claude Code
#    existem em toda instalação.
EMBUTIDOS="general-purpose Explore Plan statusline-setup claude-code-guide"
mapfile -t agentes < <(grep -ohiE 'sub-?agen(te|t)s? `[A-Za-z0-9_-]+`' "${fontes[@]}" 2>/dev/null \
  | grep -oE '`[^`]+`' | tr -d '`' | sort -u)

if [[ ${#claims[@]} -eq 0 && ${#paths[@]} -eq 0 && ${#agentes[@]} -eq 0 ]]; then
  echo "SEM_AFIRMACOES"; exit 0
fi

ok=0; bad=0
for c in "${claims[@]}"; do
  script=$(awk '{print $NF}' <<<"$c")
  case "$c" in
    make\ *) if [[ -f Makefile ]] && grep -qE "^${script}:" Makefile; then
               echo "OK    $c"; ok=$((ok+1)); else echo "FALSA $c  (alvo ausente no Makefile)"; bad=$((bad+1)); fi ;;
    *)       if [[ -f package.json ]] && grep -qE "\"${script}\"[[:space:]]*:" package.json; then
               echo "OK    $c"; ok=$((ok+1)); else echo "FALSA $c  (script ausente no package.json)"; bad=$((bad+1)); fi ;;
  esac
done

for p in "${paths[@]}"; do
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

for a in "${agentes[@]}"; do
  if [[ -f ".claude/agents/$a.md" || " $EMBUTIDOS " == *" $a "* ]]; then
    echo "OK    subagente $a"; ok=$((ok+1))
  else
    echo "FALSA subagente $a  (.claude/agents/$a.md não existe)"; bad=$((bad+1))
  fi
done

echo "---"
echo "verificadas=$((ok+bad)) ok=$ok falsas=$bad"
[[ $bad -eq 0 ]] || exit 3
