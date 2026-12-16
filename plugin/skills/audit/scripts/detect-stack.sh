#!/usr/bin/env bash
# Detecta stack, layout e ferramentas do repositório. Read-only.
# Saída: JSON em stdout.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # antes do cd: caminho relativo
root="${1:-.}"; cd "$root" || exit 1

j() { printf '%s' "$1" | sed 's/"/\\"/g'; }
has() { [[ -e "$1" ]] && echo true || echo false; }
has_any() { for f in "$@"; do [[ -e "$f" ]] && { echo true; return; }; done; echo false; }

stack="unknown"; adapter="none"
if [[ -f package.json ]]; then
  stack="node"
  grep -qE '"typescript"' package.json 2>/dev/null && stack="node-ts"
  adapter="dependency-cruiser"
elif [[ -f pyproject.toml || -f requirements.txt || -f setup.py ]]; then
  stack="python"; adapter="unsupported:import-linter"
elif [[ -f go.mod ]]; then
  stack="go"; adapter="unsupported:go-arch-lint"
elif [[ -f pom.xml || -f build.gradle || -f build.gradle.kts ]]; then
  stack="jvm"; adapter="unsupported:archunit"
fi

layout="single"
if [[ -f pnpm-workspace.yaml ]]; then layout="monorepo-pnpm"
elif [[ -f lerna.json || -f turbo.json ]]; then layout="monorepo-js"
elif [[ -f package.json ]] && grep -q '"workspaces"' package.json 2>/dev/null; then layout="monorepo-npm"
fi

pm="unknown"
[[ -f pnpm-lock.yaml ]] && pm="pnpm"
[[ -f yarn.lock ]] && pm="yarn"
[[ -f package-lock.json ]] && pm="npm"
[[ -f bun.lockb || -f bun.lock ]] && pm="bun"
[[ -f uv.lock ]] && pm="uv"
[[ -f poetry.lock ]] && pm="poetry"
[[ -f go.mod ]] && pm="go"

# A config de fronteira tem quatro extensões possíveis: o instalador escreve
# .cjs, o template traz .js. Procurar só uma deixava o audit cego para a própria
# instalação — reportava boundary_config=false em repo que tinha a config.
bcfg=$(has_any .dependency-cruiser.js .dependency-cruiser.cjs \
               .dependency-cruiser.mjs .dependency-cruiser.json)

# Quantos CLAUDE.md de módulo existem vem da mesma medição que diz o tamanho de
# cada um (C5): um find próprio aqui podava só node_modules, e o mesmo
# repositório tinha duas respostas — a de cá contava CLAUDE.md dentro de dist/.
# Exit 1 (CLAUDE.md acima do alvo) ainda traz o JSON. Exit 3 (medição não rodou)
# vira null, e o stderr do script passa: null sem motivo seria falha silenciosa.
cmods=$("$here/context-size-status.sh" . | jq '.modulos // empty' 2>/dev/null)
[[ -n "$cmods" ]] || { cmods=null; echo "detect-stack: claude_md_module_count NÃO APURADO." >&2; }

# O baseline da catraca é do harness, não da ferramenta (V8 → R7,R12).
# .dependency-cruiser-known-violations.json é o baseline NATIVO: encontrá-lo não
# é a catraca instalada, é um achado — catraca delegada ao mecanismo da
# ferramenta, que existe em duas linguagens de quatro.
hv=null; how=null; hc=null
if [[ -f .harness/harness.json ]] && command -v jq >/dev/null 2>&1; then
  hv=$(jq -c '.harness_version // null' .harness/harness.json 2>/dev/null || echo null)
  how=$(jq -c '.owner // null' .harness/harness.json 2>/dev/null || echo null)
  hc=$(jq -c '.autonomy_ceiling // null' .harness/harness.json 2>/dev/null || echo null)
fi

# .claude/ ignorado pelo git é o harness que não chega a ninguém: hooks e
# permissões ficam só na máquina de quem instalou, e a garantia passa a depender
# de configuração pessoal (D1). Repositório real tem isso (#12).
cignorado=false
if git -c safe.directory='*' rev-parse --is-inside-work-tree >/dev/null 2>&1 \
   && git -c safe.directory='*' check-ignore -q .claude/settings.json 2>/dev/null; then
  cignorado=true
fi

# Instrução de agente de outra ferramenta é achado NOMEADO, não booleano: o
# relatório precisa dizer qual arquivo, de qual ferramenta, e se o Claude o lê
# (ADR 0003). A lista e a classificação moram em outras-ferramentas.sh.
outras="[]"; tem_outras=false
if command -v jq >/dev/null 2>&1; then
  outras=$("$here/outras-ferramentas.sh" . | jq -R -s -c '
    split("\n") | map(select(length>0) | split("\t")
      | {arquivo: .[0], ferramenta: .[1], relacao: .[2]})')
  [[ "$outras" != "[]" ]] && tem_outras=true
elif [[ -n "$("$here/outras-ferramentas.sh" .)" ]]; then
  tem_outras=true
fi

cat <<JSON
{
  "stack": "$(j "$stack")",
  "layout": "$(j "$layout")",
  "package_manager": "$(j "$pm")",
  "boundary_adapter": "$(j "$adapter")",
  "harness": {
    "claude_md_root": $(has CLAUDE.md),
    "claude_dir": $(has .claude),
    "claude_dir_ignorado_pelo_git": $cignorado,
    "settings": $(has .claude/settings.json),
    "hooks": $(has .claude/hooks),
    "agents": $(has .claude/agents),
    "commands": $(has .claude/commands),
    "boundary_config": $bcfg,
    "harness_dir": $(has .harness),
    "gate": $(has .harness/gate-boundaries.sh),
    "adapters": $(has .harness/adapters),
    "baseline": $(has .harness/baseline.json),
    "baseline_nativo": $(has .dependency-cruiser-known-violations.json),
    "versao": $hv,
    "dono": $how,
    "teto_de_autonomia": $hc,
    "adr_dir": $(has docs/adr),
    "other_agent_configs": $tem_outras
  },
  "instrucoes_de_outras_ferramentas": $outras,
  "ci": $(has .github/workflows),
  "claude_md_module_count": $cmods,
  "agents_md_module_count": $(find . -mindepth 2 -name AGENTS.md -not -path '*/node_modules/*' -not -path './.git/*' 2>/dev/null | wc -l | tr -d ' ')
}
JSON
