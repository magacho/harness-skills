#!/usr/bin/env bash
# Remove o harness de um repositório — o inverso do harness:install, com a mesma
# regra que a instalação respeita: só sai o que é nosso e está como deixamos.
#
#   remove.sh <repo>            read-only: o manifesto do que sairia e do que fica
#   remove.sh <repo> --apply    remove, e relata o que ficou e por quê
#
# A prova de que um arquivo é nosso é a marca `harness-generated: <v> sha=<h>`
# que a instalação escreve, com o hash do corpo sem a linha da marca. São três
# casos, e só um deles apaga:
#
#   marca presente, hash bate     gerado por nós, intocado        → sai
#   marca presente, hash divergiu gerado e editado depois         → fica, relatado
#   sem marca                     não é nosso                     → nunca tocado
#
# Mesma regra D3 → R10 da instalação: o que foi editado à mão não se perde.
# E a mesma fronteira de HARNESS.md §1: a remoção só olha `CLAUDE.md`,
# `.claude/**`, `.harness/**` e a config de fronteira registrada. Código-fonte,
# baseline de ferramenta de terceiro e `docs/adr/` nunca entram na conta.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
assets="$here/../../install/assets"

repo=""; apply=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --apply) apply=1; shift ;;
    -*) echo "argumento desconhecido: $1" >&2; exit 64 ;;
    *) repo="$1"; shift ;;
  esac
done
[[ -n "$repo" ]] || { echo "uso: remove.sh <repo> [--apply]" >&2; exit 64; }
[[ -d "$repo" ]] || { echo "não é diretório: $repo" >&2; exit 1; }
root="$(cd "$repo" && pwd)"

remover=(); preservar=(); pendencias=()

# --- marca de versão: o mesmo cálculo da instalação --------------------------
# Divergir aqui faria todo arquivo intocado parecer editado — e nada sairia.
body_sha() { grep -v 'harness-generated:' "$1" | sha256sum | cut -c1-16; }
# A marca mora na linha 1, na 2 quando a 1 é shebang, ou na primeira linha
# depois do frontmatter (comandos e agentes, que podem ter frontmatter de várias
# linhas).
marca_de() {
  awk 'NR<=2 {print} NR==1 && /^---$/ {fm=1; next} fm && /^---$/ {getline; print; exit} !fm && NR>2 {exit}' "$1" 2>/dev/null \
    | grep -oE 'harness-generated: [^ ]+ sha=[0-9a-f]+' | head -1
}

classificar() {  # classificar <rel>  → remover | preservar (com motivo) | nada
  local rel="$1" f="$root/$1" m rec
  m=$(marca_de "$f")
  [[ -n "$m" ]] || return 1          # sem marca: não é nosso por este critério
  rec=${m##*sha=}
  if [[ "$rec" == "$(body_sha "$f")" ]]; then
    remover+=("$rel")
  else
    preservar+=("$(jq -cn --arg a "$rel" '{arquivo: $a, motivo: "gerado pelo harness e editado depois; customização preservada (D3)"}')")
  fi
  return 0
}

# --- candidatos: só dentro da fronteira de §1 --------------------------------
mapfile -t claude_mds < <(cd "$root" && find . \( -name .git -o -name node_modules \) -prune \
  -o -type f -name CLAUDE.md -print 2>/dev/null | sed 's|^\./||' | sort)
for rel in "${claude_mds[@]+"${claude_mds[@]}"}"; do
  [[ "$rel" == .harness/* || "$rel" == .claude/* ]] && continue   # varridos abaixo
  classificar "$rel" || true
done

# .claude/** — o que tem marca segue a regra; o que não tem é do projeto. Até
# a 0.3.0 os comandos saíam sem marca: um comando sem marca com a descrição
# exata de um dos nossos provavelmente é nosso, mas sem marca não há como saber
# se foi editado. Fica, e vai para o relatório.
if [[ -d "$root/.claude" ]]; then
  mapfile -t claude_files < <(cd "$root" && find .claude -type f 2>/dev/null | sort)
  for rel in "${claude_files[@]+"${claude_files[@]}"}"; do
    [[ "$rel" == .claude/settings.json ]] && continue               # tratado abaixo
    classificar "$rel" && continue
    case "$rel" in
      .claude/commands/plan.md|.claude/commands/review.md|.claude/commands/stats.md|.claude/commands/ship.md)
        c=$(basename "$rel" .md)
        if [[ "$c" == ship ]]; then desc="description: Prepara o PR — verifica, resume, entrega"
        else desc=$(sed -n 2p "$assets/commands/$c.md"); fi
        if [[ "$(sed -n 2p "$root/$rel")" == "$desc" ]]; then
          pendencias+=("$rel parece o /$c do harness, mas sem marca (instalado até a 0.3.0). Sem marca não há como saber se foi editado, então fica: apague à mão se não for do projeto")
        fi ;;
      .claude/agents/architect.md)
        # O subagente vem do template sem marca. No modo B ele é do projeto desde
        # o primeiro commit; igual byte a byte ao asset, vale perguntar.
        if cmp -s "$root/$rel" "$assets/agents/architect.md"; then
          pendencias+=("$rel é idêntico ao subagente do template do harness, mas sem marca: fica. Apague à mão se não quiser mais o architect (e o /review deixa de delegar a ele)")
        fi ;;
    esac
  done
fi

# .harness/** — diretório do harness por construção. Arquivo com marca segue a
# regra; os de ESTADO (sem marca, por natureza) saem pelo nome; qualquer outra
# coisa ali dentro não é nossa e fica.
cfg="$root/.harness/harness.json"
if [[ -d "$root/.harness" ]]; then
  mapfile -t harness_files < <(cd "$root" && find .harness -type f 2>/dev/null | sort)
  for rel in "${harness_files[@]+"${harness_files[@]}"}"; do
    classificar "$rel" && continue
    case "$rel" in
      .harness/harness.json|.harness/baseline.json|.harness/baseline-size.json|.harness/baseline-tests.json|\
      .harness/settings.proposto.json|.harness/settings.harness.json|\
      .harness/settings.antes.json|.harness/settings.antes.ausente|\
      .harness/CLAUDE.md.proposto|.harness/.claude-md.tmp|.harness/.ship-md.tmp|\
      .harness/log/.gitignore|.harness/log/events-*.jsonl)
        remover+=("$rel") ;;
      *)
        preservar+=("$(jq -cn --arg a "$rel" '{arquivo: $a, motivo: "dentro de .harness/ mas não é arquivo do harness; nunca tocado"}')") ;;
    esac
  done
  # A trilha é local e não versionada, mas é dado: diga quanto sai.
  n_ev=$(find "$root/.harness/log" -name 'events-*.jsonl' 2>/dev/null | wc -l | tr -d ' ')
  [[ "$n_ev" -gt 0 ]] && pendencias+=("a trilha de telemetria sai junto: $n_ev arquivo(s) em .harness/log/. Se quiser guardá-la, copie antes de confirmar")
fi

# A config de fronteira vive na raiz e o nome depende da stack: vale o que a
# instalação registrou, nunca um glob.
if [[ -f "$cfg" ]]; then
  bcfg=$(jq -r '.boundary.config // empty' "$cfg" 2>/dev/null)
  if [[ -n "$bcfg" && -f "$root/$bcfg" ]]; then
    classificar "$bcfg" || true
  fi
fi

# --- .claude/settings.json: podar, ou devolver byte a byte -------------------
set_json="$root/.claude/settings.json"
set_acao="nenhum"; set_detalhe="não existe"; set_saida=""
hooks_nossos=()
for h in "$assets"/retrofit/hooks/*.sh; do hooks_nossos+=("$(basename "$h")"); done
# Hook nosso que SAI perde o registro. Hook que fica no disco — editado à mão,
# ou do projeto com o mesmo nome — continua registrado.
saem=()
for h in "${hooks_nossos[@]}"; do
  if [[ ! -e "$root/.claude/hooks/$h" ]] || printf '%s\n' "${remover[@]+"${remover[@]}"}" | grep -qxF ".claude/hooks/$h"; then
    saem+=("$h")
  elif [[ -d "$root/.harness" ]]; then
    pendencias+=(".claude/hooks/$h fica e continua registrado no settings.json; sem .harness/ ele degrada para no-op onde depende dele. Apague os dois à mão se não quiser mais a regra")
  fi
done

if [[ -f "$set_json" ]]; then
  antes_file=/dev/null; conhecido=false
  if [[ -f "$root/.harness/settings.antes.json" ]]; then antes_file="$root/.harness/settings.antes.json"; conhecido=true
  elif [[ -f "$root/.harness/settings.antes.ausente" ]]; then conhecido=true; fi
  har_file=/dev/null
  [[ -f "$root/.harness/settings.harness.json" ]] && har_file="$root/.harness/settings.harness.json"

  if [[ "$conhecido" == true && "$antes_file" != /dev/null ]] && ! jq empty "$antes_file" >/dev/null 2>&1; then
    # O original não era JSON válido — o merge recusou e não tocou o arquivo.
    if cmp -s "$set_json" "$antes_file"; then set_acao="manter"; set_detalhe="intocado pela instalação"
    else set_acao="manter"; set_detalhe="o original não era JSON válido e o arquivo mudou depois; nada a podar com segurança"
      pendencias+=(".claude/settings.json: não foi possível podar com segurança; confira à mão")
    fi
  elif ! saida=$(jq -n -f "$here/unmerge-settings.jq" \
          --slurpfile a "$set_json" --slurpfile h "$har_file" --slurpfile o "$antes_file" \
          --argjson antes_conhecido "$conhecido" \
          --argjson saem "$(printf '%s\n' "${saem[@]+"${saem[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" 2>/dev/null); then
    set_acao="manter"; set_detalhe="não é JSON válido; não tocado"
    pendencias+=(".claude/settings.json não é JSON válido: as entradas do harness, se houver, ficam. Confira à mão")
  elif [[ "$antes_file" != /dev/null && "$(jq -r '.igual_antes' <<<"$saida")" == true ]]; then
    if cmp -s "$set_json" "$antes_file"; then set_acao="manter"; set_detalhe="já está como antes da instalação"
    else set_acao="restaurar"; set_detalhe="devolvido byte a byte ao estado anterior à instalação"; fi
  elif [[ "$(jq -r '.mudou' <<<"$saida")" != true ]]; then
    set_acao="manter"; set_detalhe="nenhuma entrada do harness"
  elif [[ "$(jq -r '.vazio' <<<"$saida")" == true ]]; then
    set_acao="apagar"; set_detalhe="só tinha entradas do harness"
  else
    set_acao="podar"; set_saida=$(jq '.resultado' <<<"$saida")
    if [[ "$conhecido" == true ]]; then
      set_detalhe="o arquivo mudou depois da instalação: saem só as entradas do harness; a formatação passa a ser a do jq"
    else
      set_detalhe="instalação anterior ao registro do estado original: saem _harness, os hooks e o allow que aponta para .harness/"
    fi
    if jq -e 'has("_harness")' "$set_json" >/dev/null 2>&1; then
      dl=$(jq -r '.deny_a_conferir | join(", ")' <<<"$saida")
      [[ -n "$dl" ]] && pendencias+=(".claude/settings.json mantém negações que podem ser do harness: $dl. Sem o estado anterior à instalação, apagá-las poderia afrouxar uma trava do projeto (A7): confira à mão")
    fi
  fi
fi

# --- C4: o que fica não pode citar o que sai ---------------------------------
# Um CLAUDE.md do projeto que manda rodar ./.harness/gate-size.sh vira
# instrução falsa no instante em que .harness/ some.
mapfile -t restantes < <(
  { printf '%s\n' "${claude_mds[@]+"${claude_mds[@]}"}"
    [[ -d "$root/.claude" ]] && (cd "$root" && find .claude -type f -name '*.md' 2>/dev/null); } \
  | sed 's|^\./||' | sort -u)
for rel in "${restantes[@]+"${restantes[@]}"}"; do
  [[ -z "$rel" || "$rel" == .harness/* ]] && continue
  printf '%s\n' "${remover[@]+"${remover[@]}"}" | grep -qxF "$rel" && continue
  if grep -q '\.harness/' "$root/$rel" 2>/dev/null; then
    pendencias+=("$rel fica e cita .harness/, que sai: instrução falsa (C4). Tire a referência à mão")
  fi
done

# --- aplicar -----------------------------------------------------------------
if [[ $apply -eq 1 ]]; then
  dirs=()
  # O settings.json vem primeiro: o original que ele restaura mora em .harness/,
  # que sai logo abaixo.
  case "$set_acao" in
    restaurar) cp -p "$root/.harness/settings.antes.json" "$set_json" ;;
    apagar)    rm -f "$set_json"; dirs+=(.claude) ;;
    podar)     printf '%s\n' "$set_saida" > "$set_json" ;;
  esac
  for rel in "${remover[@]+"${remover[@]}"}"; do
    rm -f "$root/$rel"
    dirs+=("$(dirname "$rel")")
  done
  # Diretório que ficou vazio por nossa causa sai; o resto da árvore, não.
  for d in "${dirs[@]+"${dirs[@]}"}"; do
    while [[ "$d" != "." && -n "$d" && -d "$root/$d" ]] && rmdir "$root/$d" 2>/dev/null; do
      d=$(dirname "$d")
    done
  done
fi

j() { printf '%s\n' "$@" | jq -R . | jq -s 'map(select(length>0))'; }
jq -n --arg modo "$([[ $apply -eq 1 ]] && echo aplicado || echo plano)" \
      --argjson r "$(j "${remover[@]+"${remover[@]}"}")" \
      --argjson p "$(printf '%s\n' "${preservar[@]+"${preservar[@]}"}" | jq -s 'map(select(. != null))')" \
      --argjson pe "$(j "${pendencias[@]+"${pendencias[@]}"}")" \
      --arg sa "$set_acao" --arg sd "$set_detalhe" '
  { modo: $modo,
    nada_a_remover: (($r | length) == 0 and ($sa == "nenhum" or $sa == "manter")),
    remover: $r,
    settings: {arquivo: ".claude/settings.json", acao: $sa, detalhe: $sd},
    preservar: $p,
    pendencias: $pe }'
