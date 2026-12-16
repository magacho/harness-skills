#!/usr/bin/env bash
# Instala os subagentes do projeto (hoje: `architect`). Um script só para os dois
# modos: gen-config.sh (A) e scaffold.sh (B) chamam este, e nenhum dos dois tem
# cópia própria de agente — mesma regra do gen-commands.sh (#14).
#
#   gen-agents.sh <repo> [--modulo <dir>]... [--gate <cmd>] [--config <caminho>]
#
#   --modulo  diretório de módulo como o repositório o tem HOJE (o plano do modo
#             A, ou `modules/*` do modo B depois da renomeação). Repetível.
#   --gate    comando do gate de fronteira que roda a cada turno, se houver.
#   --config  config de fronteira onde uma REGRA nova entraria, se houver.
#
# Saída: {"escritos": [...], "pulados": [...]} em stdout.
#
# Por que existe (#4): até a 0.3.0 só o modo B recebia o `architect`, copiado do
# template com o vocabulário do template (`modules/data`, `api/contracts`,
# `.dependency-cruiser.js`). O modo A — legado, a maioria dos casos (R7) — não
# recebia agente nenhum. A fronteira que o agente audita agora é descrita a
# partir do repositório real (C6, P7 → R7), nunca do template.
#
# Roda ANTES do gen-commands.sh: o /review delega ao `architect` só se o arquivo
# estiver no disco. Instalar o agente depois deixaria o /review sem delegar.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
src="$here/../assets/agents"

repo=""; modulos=(); gate=""; cfg=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --modulo) modulos+=("$2"); shift 2 ;;
    --gate) gate="$2"; shift 2 ;;
    --config) cfg="$2"; shift 2 ;;
    -*) echo "argumento desconhecido: $1" >&2; exit 64 ;;
    *) repo="$1"; shift ;;
  esac
done
root="$(cd "${repo:?uso: gen-agents.sh <repo> [--modulo <dir>]... [--gate <cmd>] [--config <caminho>]}" && pwd)"

escritos=(); pulados=()

# --- trechos derivados do estado -------------------------------------------
fronteira() {
  if [[ ${#modulos[@]} -gt 0 ]]; then
    echo "Módulos, com os nomes que este repositório tem hoje:"
    echo
    local m
    for m in "${modulos[@]}"; do echo "- \`$m\`"; done
    echo
    echo "A fronteira declarada de cada um está no \`CLAUDE.md\` do módulo. Onde o"
    echo "harness gerou esse arquivo, a linha \"Hoje importa\" foi descrita do grafo"
    echo "real de import, não de template."
    echo "Módulo sem \`CLAUDE.md\` não tem fronteira declarada: relate isso como"
    echo "achado, não a invente."
  else
    echo "O harness não identificou módulos neste repositório. Não traga"
    echo "vocabulário de template (\`domain\`, \`data\`, \`api\`): descreva as"
    echo "fronteiras que o código mostra e proponha a declaração como ADR."
  fi
}

nao_repita() {
  if [[ -n "$gate" ]]; then
    echo "- Ciclo e direção de import: \`$gate\` cobre, e roda a cada"
    echo "  turno pelo hook de fim de turno. Não reporte o que ele já reprova."
  else
    echo "- Este repositório não tem gate de fronteira (a stack não tem adaptador)."
    echo "  Ciclo de import é achado seu aqui — e o destino dele é \`REGRA\`, quando"
    echo "  houver ferramenta que o verifique."
  fi
  echo "- Tamanho de arquivo: \`./.harness/gate-size.sh\` cobre."
}

destino_regra() {
  if [[ -n "$cfg" ]]; then echo "vira regra em \`$cfg\`"
  else echo "vira regra verificável — este repositório ainda não tem config de fronteira"
  fi
}

# Substitui cada linha `{{CHAVE}}` pelo trecho inteiro. Placeholder que sobrar é
# erro do asset: falha em vez de instalar texto com `{{` no meio.
renderiza() {  # renderiza <asset>
  local linha
  while IFS= read -r linha || [[ -n "$linha" ]]; do
    case "$linha" in
      '{{FRONTEIRA}}')  fronteira ;;
      '{{NAO_REPITA}}') nao_repita ;;
      *'{{DESTINO_REGRA}}'*) printf '%s\n' "${linha//\{\{DESTINO_REGRA\}\}/$(destino_regra)}" ;;
      *'{{'*) echo "placeholder desconhecido no asset: $linha" >&2; return 1 ;;
      *) printf '%s\n' "$linha" ;;
    esac
  done < "$1"
}

mkdir -p "$root/.claude/agents"
for a in architect; do
  dest="$root/.claude/agents/$a.md"
  if [[ -e "$dest" ]]; then
    pulados+=(".claude/agents/$a.md — já existe; agente do projeto manda")
  elif renderiza "$src/$a.md" > "$dest.tmp"; then
    mv "$dest.tmp" "$dest"
    escritos+=(".claude/agents/$a.md")
  else
    rm -f "$dest.tmp"
    pulados+=(".claude/agents/$a.md — o asset não renderizou; agente NÃO instalado")
  fi
done

jq -n --argjson e "$(printf '%s\n' "${escritos[@]+"${escritos[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" \
      --argjson p "$(printf '%s\n' "${pulados[@]+"${pulados[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" \
      '{escritos: $e, pulados: $p}'
