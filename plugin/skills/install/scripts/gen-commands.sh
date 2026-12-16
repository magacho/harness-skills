#!/usr/bin/env bash
# Instala os comandos do projeto (/plan, /review, /stats, /ship). Um script só
# para os dois modos: gen-config.sh (A) e scaffold.sh (B) chamam este, e nenhum
# dos dois tem cópia própria de comando.
#
#   gen-commands.sh <repo> [--verificado "<comando>"]...
#
# Saída: {"escritos": [...], "pulados": [...]} em stdout.
#
# Por que existe: os comandos moravam em duas cópias — `assets/retrofit/commands`
# para o modo A e `assets/template/.claude/commands` para o B — e divergiram. O
# /plan do modo B ficou sem a família E do HARNESS.md §5, e o /ship do modo B
# nunca ganhou o gate de tamanho. Terceira vez da mesma classe de defeito
# (varredura em 0.2.7, hooks em 0.2.8). Política duplicada diverge, sempre.
#
# Onde o comportamento PRECISA diferir entre os modos, a diferença é derivada do
# estado real do repositório, nunca mantida como segunda cópia:
#   - /review delega ao subagente `architect` só se ele estiver instalado. Os
#     dois modos o instalam (gen-agents.sh, antes deste), mas o projeto pode
#     não tê-lo — e aí delegar seria instrução falsa. O asset marca o trecho
#     com `<!-- se-instalado: <caminho> -->` … `<!-- fim-se-instalado -->`.
#   - /ship cita só comando que o chamador verificou (C4 → R1): no modo A, o que
#     passou na hora da instalação; no modo B, o que o template declara.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
src="$here/../assets/commands"

repo=""; verificados=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --verificado) verificados+=("$2"); shift 2 ;;
    -*) echo "argumento desconhecido: $1" >&2; exit 64 ;;
    *) repo="$1"; shift ;;
  esac
done
root="$(cd "${repo:?uso: gen-commands.sh <repo> [--verificado <cmd>]...}" && pwd)"

escritos=(); pulados=()
mkdir -p "$root/.claude/commands"

# Resolve os blocos condicionais contra o estado do repositório: mantém o miolo
# quando o caminho existe, some com o bloco inteiro (e a linha em branco que o
# separava) quando não existe. Os marcadores nunca chegam ao repositório.
renderiza() {  # renderiza <asset>
  local linha alvo="" dentro=0 manter=0 pula_branco=0
  while IFS= read -r linha || [[ -n "$linha" ]]; do
    if [[ "$linha" =~ ^\<!--\ se-instalado:\ (.+)\ --\>$ ]]; then
      alvo="${BASH_REMATCH[1]}"; dentro=1
      [[ -e "$root/$alvo" ]] && manter=1 || manter=0
      continue
    fi
    if [[ "$linha" == '<!-- fim-se-instalado -->' ]]; then
      dentro=0; [[ $manter -eq 0 ]] && pula_branco=1
      continue
    fi
    if [[ $pula_branco -eq 1 ]]; then
      pula_branco=0; [[ -z "$linha" ]] && continue
    fi
    [[ $dentro -eq 1 && $manter -eq 0 ]] && continue
    printf '%s\n' "$linha"
  done < "$1"
}

for c in plan review stats; do
  if [[ -e "$root/.claude/commands/$c.md" ]]; then
    pulados+=(".claude/commands/$c.md — já existe; comando do projeto manda")
  else
    renderiza "$src/$c.md" > "$root/.claude/commands/$c.md"
    escritos+=(".claude/commands/$c.md")
  fi
done

# /ship é gerado, não copiado: a lista de verificação é o estado do repositório.
{
  echo "---"
  echo "description: Prepara o PR — verifica, resume, entrega"
  echo "---"
  if [[ ${#verificados[@]} -gt 0 ]]; then
    echo "1. Rode e exija verde:"
    for v in "${verificados[@]}"; do echo "   - \`$v\`"; done
  else
    echo "1. Este projeto ainda não tem comando de verificação verificado pelo"
    echo "   harness. Rode a suíte que o time usa e diga qual foi."
  fi
  cat <<'SHIP'
2. `git diff --stat` contra a branch base e confirme que só há arquivos da
   tarefa. Se tem arquivo fora do escopo, pare e me mostre.
3. Escreva a descrição do PR: o que muda, por quê, como testar, o que NÃO muda.
4. Se algum ADR foi necessário, confirme que está em `docs/adr/` e referenciado.

Não faça push nem abra o PR sem eu pedir.
SHIP
} > "$root/.claude/commands/ship.md"
escritos+=(".claude/commands/ship.md")

jq -n --argjson e "$(printf '%s\n' "${escritos[@]+"${escritos[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" \
      --argjson p "$(printf '%s\n' "${pulados[@]+"${pulados[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" \
      '{escritos: $e, pulados: $p}'
