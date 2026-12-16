#!/usr/bin/env bash
# Gera a configuração do harness. Escreve — mas só nos caminhos que HARNESS.md
# §1 autoriza: CLAUDE.md · .claude/** · config de verificação · docs/adr/** ·
# ops/**  (e .harness/**, que é config de verificação). Nunca código-fonte.
#
#   gen-config.sh <repo> --plan <plan.json> --owner "<nome>" [--ceiling <modo>] --fase <1|3>
#
# D3 → R10: idempotente. Todo arquivo gerado leva marca de versão e hash do
# próprio conteúdo. Arquivo editado à mão é PULADO, nunca sobrescrito.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION="0.4.0"

repo=""; plan=""; owner=""; ceiling="supervisionado"; fase=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --plan) plan="$2"; shift 2 ;;
    --owner) owner="$2"; shift 2 ;;
    --ceiling) ceiling="$2"; shift 2 ;;
    --fase) fase="$2"; shift 2 ;;
    -*) echo "argumento desconhecido: $1" >&2; exit 64 ;;
    *) repo="$1"; shift ;;
  esac
done
[[ -n "$repo" && -n "$plan" && -n "$fase" ]] || { echo "uso: gen-config.sh <repo> --plan <json> --owner <nome> --fase <1|3>" >&2; exit 64; }
root="$(cd "$repo" && pwd)"
[[ -f "$plan" ]] || { echo "plano ausente: $plan" >&2; exit 1; }

# D6 → R6: o dono é o único parâmetro sem default. Sem ele, nenhum modo de
# fracasso tem quem reaja e o critério de três meses fica sem observador.
if [[ -z "$owner" ]]; then
  echo "FALTA O DONO. É obrigatório (D6 → R6) e não tem default." >&2
  echo "Rode de novo com --owner \"Nome <email>\"." >&2
  exit 2
fi
case "$ceiling" in assistido|supervisionado|autonomo) ;;
  *) echo "teto inválido: $ceiling (assistido|supervisionado|autonomo)" >&2; exit 64 ;; esac

escritos=(); pulados=(); telemetria=()

# --- marca de versão -------------------------------------------------------
# O hash é do corpo sem a linha de marca. Se o hash do arquivo em disco bate
# com o registrado, ninguém encostou: pode regerar. Se não bate, foi editado.
body_sha() { grep -v 'harness-generated:' "$1" | sha256sum | cut -c1-16; }

write_marked() {  # write_marked <caminho-relativo> <abre-comentario> [fecha]
  local rel="$1" ab="$2" fe="${3:-}" dest="$root/$1" body sha marca first rest
  body="$(cat)"
  if [[ -e "$dest" ]]; then
    # A marca inteira (versão + sha), não a palavra solta: arquivo do projeto que
    # só CITE "harness-generated:" não tem sha para comparar e seria reescrito.
    if ! grep -qE 'harness-generated: [^ ]+ sha=[0-9a-f]+' "$dest"; then
      pulados+=("$rel — existe e não é nosso; nunca sobrescrevemos edição manual")
      return 0
    fi
    local rec cur; rec=$(grep -o 'sha=[0-9a-f]*' "$dest" | head -1 | cut -d= -f2)
    cur=$(body_sha "$dest")
    if [[ -n "$rec" && "$rec" != "$cur" ]]; then
      pulados+=("$rel — gerado por nós e editado depois; customização preservada")
      return 0
    fi
  fi
  sha=$(printf '%s\n' "$body" | sha256sum | cut -c1-16)
  marca="$ab harness-generated: $VERSION sha=$sha${fe:+ $fe}"
  mkdir -p "$(dirname "$dest")"
  # A marca vai DEPOIS do shebang: shebang tem de ser a primeira linha do arquivo.
  first=$(head -1 <<<"$body")
  if [[ "$first" == '#!'* ]]; then
    rest=$(tail -n +2 <<<"$body")
    printf '%s\n%s\n%s\n' "$first" "$marca" "$rest" > "$dest"
  else
    printf '%s\n%s\n' "$marca" "$body" > "$dest"
  fi
  escritos+=("$rel")
}

copy_marked() {  # copy_marked <origem> <rel-destino> <abre> [fecha]
  # A marca do asset é removida aqui; write_marked põe a dele, com o hash certo.
  # Sem pipeline: pipeline roda write_marked em subshell e perde o relatório.
  local corpo; corpo=$(grep -v 'harness-generated:' "$1" | sed "s/__VERSION__/$VERSION/g")
  write_marked "$2" "$3" "${4:-}" <<<"$corpo"
  [[ -e "$root/$2" && "$2" == *.sh ]] && chmod +x "$root/$2"
  return 0
}

# --- dados do plano --------------------------------------------------------
adapter=$(jq -r '.boundary.adapter // empty' "$plan")
bcfg=$(jq -r '.boundary.config // empty' "$plan")
breason=$(jq -r '.boundary.reason // empty' "$plan")
formatter=$(jq -r '.formatter // empty' "$plan")
mapfile -t targets < <(jq -r '.boundary.targets[]?' "$plan")
mapfile -t modulos < <(jq -r '.modulos[]?' "$plan")
size_cfg=$(jq -c '.size // empty | del(.acima_do_teto, .maior)' "$plan")
# V12 → R6: default explícito e ligado. Telemetria que precisa ser escolhida
# nunca é escolhida, e o repositório fica sem trilha justamente enquanto o
# harness é novo — que é quando "isto está pegando alguma coisa?" mais importa.
telemetry='{"enabled": true, "retention_months": 6}'
# Catraca de casos de teste (T4): o repositório inteiro, com a poda canônica.
# Teste mora fora de src/ com frequência (test/, tests/, __tests__/).
tests_cfg='{"targets": ["."]}'
lint_cmd=$(jq -r 'if .gates_hoje.lint.estado=="verde" then .gates_hoje.lint.comando else empty end' "$plan")
tc_cmd=$(jq -r 'if .gates_hoje.typecheck.estado=="verde" then .gates_hoje.typecheck.comando else empty end' "$plan")

# Dono e teto já registrados MANDAM sobre o que veio na linha de comando. Duas
# razões: idempotência (D3 → R10), e o fato de que trocar o dono ou elevar o
# teto tem de ser edição revisada do arquivo versionado, nunca efeito colateral
# de rodar a instalação de novo (A7 → R5).
if [[ -f "$root/.harness/harness.json" ]]; then
  prev=$(jq -r '.owner // empty' "$root/.harness/harness.json")
  [[ -n "$prev" ]] && owner="$prev"
  prev=$(jq -r '.autonomy_ceiling // empty' "$root/.harness/harness.json")
  [[ -n "$prev" ]] && ceiling="$prev"
  # Mesma razão: quem desligou a telemetria escrevendo `enabled: false` no
  # arquivo versionado não pode tê-la religada por rodar a instalação de novo.
  prev=$(jq -c '.telemetry // empty' "$root/.harness/harness.json")
  [[ -n "$prev" ]] && telemetry="$prev"
  # Alvos da catraca de testes ajustados à mão também sobrevivem a reinstalar.
  prev=$(jq -c '.tests // empty' "$root/.harness/harness.json")
  [[ -n "$prev" ]] && tests_cfg="$prev"
fi

# ===========================================================================
# FASE 1 — hooks, permissões, comandos, dono, teto
# ===========================================================================
if [[ "$fase" == 1 ]]; then

  # A telemetria e o leitor entram ANTES dos hooks: um hook instrumentado que
  # source um `.harness/log.sh` inexistente degrada para no-op silencioso, mas
  # não há razão para deixá-lo assim por uma ordem de escrita.
  copy_marked "$here/../assets/telemetry/log.sh" ".harness/log.sh" "#"
  copy_marked "$here/../assets/telemetry/stats.sh" ".harness/stats.sh" "#"

  telemetria=()
  for h in on-edit verify guard-prod cleanup; do
    antes=${#pulados[@]}
    copy_marked "$here/../assets/retrofit/hooks/$h.sh" ".claude/hooks/$h.sh" "#"
    # `cleanup.sh` fica de fora de propósito. Ele apaga rastro de SESSÃO; a
    # trilha é persistente por definição e não pertence a esse ciclo de vida.
    [[ "$h" == cleanup ]] && continue
    # Reescrito por inteiro (o sha batia) já sai instrumentado. Só o que foi
    # PULADO — editado à mão depois de gerado — precisa do enxerto, e perder
    # uma regra `deny` local para ganhar estatística seria péssimo negócio.
    if [[ ${#pulados[@]} -gt $antes ]]; then
      # Sem `|| jq` colado no comando: essa forma é a que escondeu uma falha de
      # merge inteira na 0.2.5, e o validador reprova a família, não a instância.
      enxerto=$("$here/instrument-hook.sh" "$root" "$h" 2>/dev/null) || enxerto=""
      if [[ -z "$enxerto" ]]; then
        enxerto=$(jq -n --arg h "$h" \
          '{hook: ("\($h).sh"), acao: "nao-instrumentado", detalhe: "o enxerto falhou"}')
      fi
      telemetria+=("$enxerto")
    fi
  done
  # Subagentes ANTES dos comandos: o /review delega ao `architect` só se ele
  # estiver no disco (#4). A fronteira que o agente audita vem do plano — os
  # módulos que ESTE repositório tem —, nunca do vocabulário do template (C6 → R7).
  agentes=()
  for m in "${modulos[@]+"${modulos[@]}"}"; do agentes+=(--modulo "$m"); done
  [[ -n "$adapter" ]] && agentes+=(--gate "./.harness/gate-boundaries.sh" --config "$bcfg")
  if ags=$("$here/gen-agents.sh" "$root" "${agentes[@]+"${agentes[@]}"}"); then
    mapfile -t _e < <(jq -r '.escritos[]' <<<"$ags"); escritos+=("${_e[@]+"${_e[@]}"}")
    mapfile -t _p < <(jq -r '.pulados[]' <<<"$ags");  pulados+=("${_p[@]+"${_p[@]}"}")
  else
    pulados+=(".claude/agents/ — gen-agents.sh falhou; subagentes NÃO instalados")
  fi

  # Comandos: uma fonte só para os dois modos (gen-commands.sh). /ship só cita
  # comando que EXISTE — C4 → R1 aplicada onde a instrução falsa nasceria: um
  # comando inventado aqui é obedecido com confiança.
  verificados=()
  [[ -n "$tc_cmd" ]] && verificados+=(--verificado "$tc_cmd")
  [[ -n "$lint_cmd" ]] && verificados+=(--verificado "$lint_cmd")
  [[ -n "$adapter" ]] && verificados+=(--verificado ".harness/gate-boundaries.sh")
  [[ -n "$size_cfg" ]] && verificados+=(--verificado ".harness/gate-size.sh")
  verificados+=(--verificado ".harness/gate-tests-count.sh")
  if cmds=$("$here/gen-commands.sh" "$root" --versao "$VERSION" "${verificados[@]+"${verificados[@]}"}"); then
    mapfile -t _e < <(jq -r '.escritos[]' <<<"$cmds"); escritos+=("${_e[@]+"${_e[@]}"}")
    mapfile -t _p < <(jq -r '.pulados[]' <<<"$cmds");  pulados+=("${_p[@]+"${_p[@]}"}")
  else
    pulados+=(".claude/commands/ — gen-commands.sh falhou; comandos NÃO instalados")
  fi

  # A trilha é local: dado de máquina, não de repositório. Versioná-la geraria
  # conflito em todo merge e publicaria quais arquivos cada pessoa tocou.
  #
  # E ela se ignora DE DENTRO de `.harness/`, com um `.gitignore` próprio, em vez
  # de acrescentar uma linha ao `.gitignore` da raiz. O motivo é a fronteira de
  # HARNESS.md §1: instalar harness escreve em `CLAUDE.md`, `.claude/**`, config
  # de verificação, `docs/adr/**` e `ops/**` — e o `.gitignore` da raiz não está
  # nessa lista. Abrir exceção para uma linha de conveniência é como fronteira
  # declarada vira fronteira negociável.
  mkdir -p "$root/.harness/log"
  if [[ ! -e "$root/.harness/log/.gitignore" ]]; then
    printf '# trilha de telemetria do harness: local, nunca versionada.\n*\n!.gitignore\n' \
      > "$root/.harness/log/.gitignore"
    escritos+=(".harness/log/.gitignore")
  fi

  # gate + adaptador entram no REPOSITÓRIO, não ficam no plugin: quem clona
  # recebe o mesmo comportamento sem ter a skill instalada (D1 → R8, D5 → R12).
  copy_marked "$here/../assets/gate/boundaries.sh" ".harness/gate-boundaries.sh" "#"
  # A catraca de tamanho não tem adaptador: não depende de ferramenta e vale em
  # qualquer linguagem (V10 → R12). Vai sempre, inclusive nas stacks onde o gate
  # de fronteira não existe.
  copy_marked "$here/../assets/gate/size.sh" ".harness/gate-size.sh" "#"
  # T4 → R2,R7: catraca de casos de teste. Também sem adaptador nem runner:
  # conta por padrão textual, então vale em toda stack com padrão conhecido.
  copy_marked "$here/../assets/gate/tests-count.sh" ".harness/gate-tests-count.sh" "#"
  if [[ -n "$adapter" ]]; then
    copy_marked "$here/adapters/$adapter.sh" ".harness/adapters/$adapter.sh" "#"
    # Config com a nossa marca é nossa: passa por write_marked, que reescreve se
    # está intocada e pula (relatando) se foi editada. Sem isso, a config gerada
    # por uma versão anterior ficava congelada para sempre — o teste do "já
    # existe" não distinguia a nossa da do projeto (#10).
    # A marca inteira (versão + sha), não a palavra solta: uma config do projeto
    # que só CITE "harness-generated:" num comentário não tem sha, e write_marked
    # a reescreveria por falta de hash para comparar.
    if [[ ! -e "$root/$bcfg" ]] || grep -qE 'harness-generated: [^ ]+ sha=[0-9a-f]+' "$root/$bcfg"; then
      local_cfg=$("$here/adapters/$adapter.sh" generate-config "$root" "$(IFS=,; echo "${targets[*]}")" \
        | grep -v 'harness-generated:')
      write_marked "$bcfg" "//" <<<"$local_cfg"
    else
      pulados+=("$bcfg — já existe; a config de fronteira do projeto manda")
    fi
  fi

  # A6 → R5: teto declarado em arquivo versionado. A7: elevá-lo exige alterar
  # este arquivo com revisão, nunca uma flag de linha de comando.
  mkdir -p "$root/.harness"
  jq -n --arg v "$VERSION" --arg o "$owner" --arg c "$ceiling" \
        --arg a "$adapter" --arg bc "$bcfg" --arg br "$breason" \
        --argjson sz "${size_cfg:-null}" --argjson tel "$telemetry" --argjson tst "$tests_cfg" \
        --arg lint "$lint_cmd" --arg tc "$tc_cmd" --arg fmt "$formatter" \
        --argjson t "$(printf '%s\n' "${targets[@]+"${targets[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" '
    { harness_version: $v,
      owner: $o,
      autonomy_ceiling: $c,
      anti_loop_tries: 3,
      formatter: (if $fmt == "" then null else $fmt end),
      boundary: (if $a == "" then {adapter: null, reason: $br}
                 else {adapter: $a, config: $bc, targets: $t} end),
      size: $sz,
      tests: $tst,
      telemetry: $tel,
      gates: { boundaries: ($a != ""),
               size: ($sz != null),
               tests_count: true,
               lint: (if $lint == "" then null else $lint end),
               typecheck: (if $tc == "" then null else $tc end) } }' \
    > "$root/.harness/harness.json"
  escritos+=(".harness/harness.json")

  # A2/A5/A8 → R5. O teto é sustentado por PERMISSÃO, nunca por hook: uma flag
  # de execução desliga hook.
  #
  # `Bash(git tag:*)` é deliberadamente cego: nega o subcomando inteiro, leitura
  # incluída. Aqui é a camada de GARANTIA, e garantia precisa ser inbypassável —
  # padrão fino como `git tag -a*` é contornado só reordenando as flags. A
  # leitura de tag continua possível pelo hook (`git tag --list` passa lá) e por
  # `git describe --tags` / `git for-each-ref`. `gh release create` e
  # `git update-ref refs/tags/*` entram porque criam tag sem passar por
  # `git tag`. A9: o conjunto base é idêntico nos três modos —
  # teto mais baixo só ACRESCENTA negações, nunca remove (A7, monotonicidade).
  base_deny='["Read(./.env*)","Read(./**/.env*)","Read(./**/secrets/**)",
    "Bash(*deploy*prd*)","Bash(*deploy*prod*)","Bash(*deploy*production*)",
    "Bash(git push --force*)","Bash(git push -f*)",
    "Bash(git tag:*)","Bash(git push*--tags*)","Bash(git push*--follow-tags*)",
    "Bash(git update-ref refs/tags*)","Bash(gh release create*)",
    "Bash(aws * --profile prd*)","Bash(aws * --profile prod*)",
    "Bash(psql *prd*)","Bash(kubectl * --context *prod*)"]'
  extra_deny='[]'
  [[ "$ceiling" == assistido ]] && extra_deny='["Bash(git commit*)","Bash(git push*)"]'
  allow='["Bash(git diff:*)","Bash(git log:*)","Bash(git status:*)",
    "Bash(./.harness/gate-boundaries.sh:*)","Bash(./.harness/gate-size.sh:*)",
    "Bash(./.harness/gate-tests-count.sh:*)",
    "Bash(./.harness/stats.sh:*)"]'
  [[ -f "$root/ops/investigate.sh" ]] && allow=$(jq -c '. + ["Bash(./ops/investigate.sh:*)"]' <<<"$allow")

  hookdef() { jq -n --arg e "$1" --arg m "$2" --arg c "$3" --argjson async "$4" --argjson to "$5" '
    { ($e): [ ( {hooks:[ ({type:"command", command:("${CLAUDE_PROJECT_DIR}/.claude/hooks/" + $c), timeout:$to}
        + (if $async then {async:true} else {} end)) ]} + (if $m=="" then {} else {matcher:$m} end) ) ] }'; }
  novo_settings=$(jq -n \
    --argjson allow "$allow" --argjson deny "$base_deny" --argjson extra "$extra_deny" \
    --argjson pre "$(hookdef PreToolUse Bash guard-prod.sh false 10)" \
    --argjson post "$(hookdef PostToolUse 'Edit|Write|NotebookEdit' on-edit.sh true 15)" \
    --argjson stop "$(hookdef Stop '' verify.sh false 240)" \
    --argjson end "$(hookdef SessionEnd '' cleanup.sh false 5)" \
    --arg v "$VERSION" '
      { _harness: {generated: $v},
        permissions: { allow: $allow, deny: ($deny + $extra) },
        hooks: ($pre + $post + $stop + $end) }')
  # Merge com regra por caminho, em arquivo próprio e testado
  # (./merge-settings.jq). SEM FALLBACK: se o merge não pode ser feito com
  # segurança, o arquivo não é tocado e a lacuna é relatada como pulo (D3 → R10).
  #
  # O que havia aqui era `expr || fallback`, e o `expr` tinha erro de tipo:
  # depois de `.[0] * .[1]` o contexto já é o objeto mesclado, e `.[0]` nele não
  # existe. Toda instalação caía no fallback `.[0] * .[1]`, que em array deixa o
  # lado direito SUBSTITUIR — um reinstall apagava as negações que o projeto
  # tinha escrito à mão, e ainda contava o arquivo como escrito e saía 0.
  set_json="$root/.claude/settings.json"
  mkdir -p "$root/.claude"

  # Para o harness:remove: o settings.json de antes da PRIMEIRA instalação (o
  # merge reordena e reformata; sem o original não há volta byte a byte) e o que
  # o harness mescla (sem isso, podar uma negação arrisca a do projeto, A7).
  mkdir -p "$root/.harness"
  if [[ ! -e "$root/.harness/settings.antes.json" && ! -e "$root/.harness/settings.antes.ausente" ]]; then
    if [[ ! -e "$set_json" ]]; then
      : > "$root/.harness/settings.antes.ausente"
    elif ! jq -e 'has("_harness")' "$set_json" >/dev/null 2>&1; then
      cp -p "$set_json" "$root/.harness/settings.antes.json"
    fi
  fi
  # Acumula: o teto pode mudar entre instalações, e a negação de um teto antigo
  # continua sendo nossa.
  har="$root/.harness/settings.harness.json"; har_o=/dev/null
  [[ -f "$har" ]] && har_o="$har"
  if jq -n --slurpfile o "$har_o" --argjson n "$novo_settings" '$n
       | .permissions.allow = ((($o[0].permissions.allow // []) + .permissions.allow) | unique)
       | .permissions.deny  = ((($o[0].permissions.deny  // []) + .permissions.deny)  | unique)' \
       > "$har.tmp" 2>/dev/null; then mv "$har.tmp" "$har"
  else rm -f "$har.tmp"; printf '%s\n' "$novo_settings" > "$har"; fi
  guardar_proposta() { printf '%s\n' "$novo_settings" > "$root/.harness/settings.proposto.json"; }

  if [[ -f "$set_json" ]]; then
    if jq -n -f "$here/merge-settings.jq" \
         --slurpfile v "$set_json" \
         --slurpfile n <(printf '%s' "$novo_settings") > "$set_json.tmp" 2>/dev/null \
       && [[ -s "$set_json.tmp" ]]; then

      # Duas invariantes, verificadas contra o resultado e não contra a intenção.
      # A checagem é independente do merge de propósito: guarda que reusa a
      # lógica do que verifica esconde o próprio defeito.
      #
      # A7 → R5: nada que o projeto negou pode sair. Autonomia se restringe,
      # nunca se afrouxa.
      perdeu_deny=$(jq -n --slurpfile a "$set_json" --slurpfile b "$set_json.tmp" \
        '(($a[0].permissions.deny // []) - ($b[0].permissions.deny // [])) | length' 2>/dev/null || echo 1)
      # Hook do projeto sobrevive. O harness só escreve dentro de .claude/hooks/,
      # então todo comando FORA desse diretório é do projeto, por construção —
      # sem enumerar os nossos, que mudam de versão para versão.
      perdeu_hook=$(jq -n --slurpfile a "$set_json" --slurpfile b "$set_json.tmp" '
        def alheios: [ .. | objects | select(has("command")) | .command
                       | strings | select(test("/\\.claude/hooks/") | not) ];
        (($a[0] | alheios) - ($b[0] | alheios)) | length' 2>/dev/null || echo 1)

      if [[ "$perdeu_deny" == 0 && "$perdeu_hook" == 0 ]]; then
        mv "$set_json.tmp" "$set_json"
        escritos+=(".claude/settings.json (merge)")
      else
        rm -f "$set_json.tmp"; guardar_proposta
        pulados+=(".claude/settings.json — RECUSADO: o merge perderia $perdeu_deny negação(ões) e $perdeu_hook hook(s) do projeto. PERMISSÕES NÃO INSTALADAS (A2/A8 → R5): sem elas não há dupla trava de produção. Proposta em .harness/settings.proposto.json — compare à mão")
      fi
    else
      rm -f "$set_json.tmp"; guardar_proposta
      pulados+=(".claude/settings.json — não é JSON válido, ou o merge falhou. PERMISSÕES NÃO INSTALADAS (A2/A8 → R5). Proposta em .harness/settings.proposto.json — compare à mão")
    fi
  else
    # Passa pela MESMA função, contra `{}`. Escrever direto o $novo_settings aqui
    # produzia ordem de chave diferente da que o merge produz, e a segunda
    # instalação reescrevia o arquivo só por isso — idempotência quebrada por
    # formatação (D3 → R10).
    if jq -n -f "$here/merge-settings.jq" \
         --slurpfile v /dev/null \
         --slurpfile n <(printf '%s' "$novo_settings") > "$set_json" 2>/dev/null \
       && [[ -s "$set_json" ]]; then
      escritos+=(".claude/settings.json")
    else
      rm -f "$set_json"; guardar_proposta
      pulados+=(".claude/settings.json — o merge falhou na primeira escrita. PERMISSÕES NÃO INSTALADAS (A2/A8 → R5). Proposta em .harness/settings.proposto.json")
    fi
  fi
fi

# ===========================================================================
# FASE 3 — contexto: raiz enxuta + um CLAUDE.md por módulo EXISTENTE
# ===========================================================================
# Mora em ./gen-context.sh: descrever o contexto é outra responsabilidade que
# instalar a maquinaria. A porta continua sendo `gen-config.sh --fase 3`.
if [[ "$fase" == 3 ]]; then
  source "$here/gen-context.sh"
  gerar_contexto
fi

# --- relatório -------------------------------------------------------------
# Escrito e ignorado pelo git é escrito para ninguém: quem clona não recebe
# (D1 → R8). Dizer "escritos" sem esta lista era sucesso relatado sem ter
# acontecido para mais ninguém — achado em repositório de terceiro (#12).
ignorados=()
if git -C "$root" -c safe.directory='*' rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  for e in ${escritos[@]+"${escritos[@]}"}; do
    p="${e%% *}"   # "x (merge)", "x — motivo": o caminho é o primeiro token
    git -C "$root" -c safe.directory='*' check-ignore -q -- "$p" 2>/dev/null && ignorados+=("$p")
  done
fi
jq -n --argjson e "$(printf '%s\n' "${escritos[@]+"${escritos[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" \
      --argjson p "$(printf '%s\n' "${pulados[@]+"${pulados[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" \
      --argjson t "$(printf '%s\n' "${telemetria[@]+"${telemetria[@]}"}" | jq -s 'map(select(. != null))' 2>/dev/null || echo '[]')" \
      --argjson ig "$(printf '%s\n' "${ignorados[@]+"${ignorados[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" \
      --arg f "$fase" --arg v "$VERSION" \
  '{fase: $f, versao: $v, escritos: $e, pulados: $p, telemetria: $t}
   + (if ($ig | length) > 0 then {ignorados_pelo_git: $ig,
        aviso: "D1 → R8: estes arquivos foram escritos mas o .gitignore os ignora — não chegam a quem clona. Libere-os no .gitignore."}
      else {} end)'
