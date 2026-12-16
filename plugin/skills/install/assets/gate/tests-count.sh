#!/usr/bin/env bash
# Catraca de casos de teste — gerado por harness:install.
# harness-generated: __VERSION__
#
# T4 → R2,R7: o número de casos de teste NÃO DESCE. Apagar um caso, marcar
# `.skip`/`xit`/`@pytest.mark.skip`/`t.Skip` ou focar com `.only` reprova.
#
# É a trava contra o fracasso mais barato de um agente sob gate de teste:
# fazer o teste passar em vez de fazer o código funcionar. Sem ela, qualquer
# gate que rode teste ensina o agente a apagar teste.
#
# Semântica de GRANDEZA, como a catraca de tamanho, com o sinal invertido: lá o
# número não sobe, aqui o número de casos não desce. Baseline por arquivo:
#   {caminho: {casos, pulados, focados}}
#   casos    não pode cair      (caso apagado)
#   pulados  não pode subir     (caso desligado sem ser apagado)
#   focados  não pode subir     (`.only` desliga todos os vizinhos)
#
# Não roda teste e não depende de runner: conta por padrão textual, por
# linguagem, como a catraca de tamanho conta linha. Por isso vale também onde
# não há gate de teste por turno (T1).
#
#   .harness/gate-tests-count.sh                    verifica
#   .harness/gate-tests-count.sh --scope f.txt      só arquivos da sessão
#   .harness/gate-tests-count.sh --json             saída de máquina
#   .harness/gate-tests-count.sh --tighten          sobe o patamar para o atual
#   .harness/gate-tests-count.sh --init [--force]   grava o baseline (fase 2)
#   .harness/gate-tests-count.sh --rename a b       move a entrada de um arquivo renomeado
#   .harness/gate-tests-count.sh --defaults         padrões de arquivo e de caso
#   .harness/gate-tests-count.sh --measure --root D "casos pulados focados condicionais caminho" (TSV)
#
# A varredura de arquivo é a do gate de tamanho (`--measure`): a lista de poda
# é uma só no harness, e um terceiro `find` foi o defeito de 0.2.7.
#
# Saída: 0 nada novo · 1 caso removido, pulado ou focado · 3 gate não configurado
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(dirname "$here")"
cfgfile="$here/harness.json"
baseline="$here/baseline-tests.json"
# Instalado mora ao lado de gate-size.sh; no plugin, ao lado de size.sh.
gate_size="$here/gate-size.sh"; [[ -x "$gate_size" ]] || gate_size="$here/size.sh"

EXT_JS=(ts tsx mts cts js jsx mjs cjs)
# Padrões de CASO, por linguagem. Contados por ocorrência, não por linha.
# JS/TS: it/test com os modificadores do vitest e do jest; `x`/`f` como no
# jasmine. `.each(...)` conta como um caso — a tabela muda, a declaração não.
JS_CASO='(^|[^.[:alnum:]_$])[xf]?(it|test)([.](each|concurrent|sequential|skip|todo|only|fails)[^(]*)?[[:space:]]*\('
JS_PULADO='(^|[^.[:alnum:]_$])(x(it|test|describe)[[:space:]]*\(|(it|test|describe)[.](skip|todo)([^[:alnum:]_]|$))'
JS_FOCADO='(^|[^.[:alnum:]_$])(f(it|describe)[[:space:]]*\(|(it|test|describe)[.]only([^[:alnum:]_]|$))'
PY_CASO='^[[:space:]]*(async[[:space:]]+)?def[[:space:]]+test'
# Python: pulado é só o skip incondicional. `skipif`/`skipUnless` e `xfail`
# dependem de condição ou ainda rodam; ficam fora da catraca e o audit só os
# relata, como informação (`condicionais`).
PY_PULADO='@(pytest[.]mark[.]skip|unittest[.]skip)([^[:alnum:]_]|$)|(^|[^[:alnum:]_.])pytest[.]skip\('
PY_CONDICIONAL='@(pytest[.]mark[.](skipif|xfail)|unittest[.](skipIf|skipUnless|expectedFailure))([^[:alnum:]_]|$)|(^|[^[:alnum:]_.])pytest[.]xfail\('
# Go: o que `go test` roda — TestXxx(t *testing.T). TestMain recebe *testing.M
# e não é caso; Testimony (minúscula depois de Test) não é rodado.
GO_CASO='^func[[:space:]]+Test([^a-z(][^(]*)?\([[:space:]]*[[:alnum:]_]+[[:space:]]+\*testing[.]T[[:space:]]*\)'
GO_PULADO='(^|[^[:alnum:]_])t[.](Skip|SkipNow|Skipf)\('

scope=""; as_json=0; tighten=0; init=0; force=0; ren_de=""; ren_para=""
measure=0; defaults=0; opt_root=""; opt_targets=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --scope) scope="${2:-}"; shift 2 || { echo "uso: $1 exige $((2 - 1)) valor(es)" >&2; exit 64; } ;;
    --json) as_json=1; shift ;;
    --tighten) tighten=1; shift ;;
    --init) init=1; shift ;;
    --force) force=1; shift ;;
    --rename) ren_de="${2:-}"; ren_para="${3:-}"; shift 3 || { echo "uso: $1 exige $((3 - 1)) valor(es)" >&2; exit 64; } ;;
    --measure) measure=1; shift ;;
    --defaults) defaults=1; shift ;;
    --root) opt_root="${2:-}"; shift 2 || { echo "uso: $1 exige $((2 - 1)) valor(es)" >&2; exit 64; } ;;
    --targets) opt_targets="${2:-}"; shift 2 || { echo "uso: $1 exige $((2 - 1)) valor(es)" >&2; exit 64; } ;;
    *) echo "argumento desconhecido: $1" >&2; exit 64 ;;
  esac
done

linguagem() {  # linguagem <caminho> → js | py | go | (nada, se não é arquivo de teste)
  local rel="$1" base="${1##*/}" e
  case "$base" in
    test_*.py|*_test.py) echo py; return ;;
    *_test.go) echo go; return ;;
  esac
  for e in "${EXT_JS[@]}"; do
    [[ "$base" == *."$e" ]] || continue
    if [[ "$base" == *.test.* || "$base" == *.spec.* || "/$rel" == */__tests__/* ]]; then
      echo js
    fi
    return
  done
}

conta() {  # conta <arquivo> <ERE> → ocorrências
  [[ -n "$2" ]] || { echo 0; return; }
  grep -oE -- "$2" "$1" 2>/dev/null | wc -l | tr -d ' '
}

medir() {  # medir <raiz> <alvos-csv> → "casos<TAB>pulados<TAB>focados<TAB>condicionais<TAB>caminho"
  local r="$1" t="$2" rel l c p f k
  local exts; exts="$(IFS=,; echo "${EXT_JS[*]}"),py,go"
  [[ -x "$gate_size" ]] || { echo "gate: varredura indisponível ($gate_size ausente)." >&2; return 3; }
  while IFS=$'\t' read -r _ rel; do
    l=$(linguagem "$rel"); [[ -n "$l" ]] || continue
    k=0
    case "$l" in
      js) c=$(conta "$r/$rel" "$JS_CASO"); p=$(conta "$r/$rel" "$JS_PULADO"); f=$(conta "$r/$rel" "$JS_FOCADO") ;;
      py) c=$(conta "$r/$rel" "$PY_CASO"); p=$(conta "$r/$rel" "$PY_PULADO"); f=0
          k=$(conta "$r/$rel" "$PY_CONDICIONAL") ;;
      go) c=$(conta "$r/$rel" "$GO_CASO"); p=$(conta "$r/$rel" "$GO_PULADO"); f=0 ;;
    esac
    printf '%s\t%s\t%s\t%s\t%s\n' "$c" "$p" "$f" "$k" "$rel"
  done < <("$gate_size" --measure --root "$r" --targets "$t" --ext "$exts" --exclude '*.d.ts')
}

if [[ $defaults -eq 1 ]]; then
  jq -n --arg jc "$JS_CASO" --arg jp "$JS_PULADO" --arg jf "$JS_FOCADO" \
        --arg pc "$PY_CASO" --arg pp "$PY_PULADO" --arg pk "$PY_CONDICIONAL" --arg gc "$GO_CASO" --arg gp "$GO_PULADO" \
        --argjson ext "$(printf '%s\n' "${EXT_JS[@]}" | jq -R . | jq -s .)" '
    { arquivos: { js: {extensoes: $ext, nomes: ["*.test.*", "*.spec.*", "__tests__/**"]},
                  py: {nomes: ["test_*.py", "*_test.py"]},
                  go: {nomes: ["*_test.go"]} },
      padroes:  { js: {caso: $jc, pulado: $jp, focado: $jf},
                  py: {caso: $pc, pulado: $pp, focado: null, condicional: $pk},
                  go: {caso: $gc, pulado: $gp, focado: null} },
      targets: ["."] }'
  exit 0
fi

if [[ $measure -eq 1 ]]; then
  [[ -n "$opt_root" && -d "$opt_root" ]] || { echo "--measure exige --root <dir> existente" >&2; exit 64; }
  medir "$(cd "$opt_root" && pwd)" "${opt_targets:-.}"
  exit $?
fi

[[ -f "$cfgfile" ]] || { echo "gate: $cfgfile ausente — o harness não está instalado." >&2; exit 3; }
if ! jq -e '.tests' "$cfgfile" >/dev/null 2>&1; then
  # D4 → R10: ausência dita, nunca silenciada, e nunca aborta.
  echo "catraca de casos de teste INDISPONÍVEL: não há .tests em $cfgfile." >&2
  echo "O resto do harness está instalado e ativo." >&2
  exit 3
fi
targets=$(jq -r '(.tests.targets // ["."]) | join(",")' "$cfgfile")
[[ -f "$baseline" ]] || echo '{}' > "$baseline"

# --- renomeação ------------------------------------------------------------
# Arquivo renomeado apareceria como "apagado" e reprovaria. Mover a entrada
# leva os números junto: é a única forma de mexer no baseline sem afrouxá-lo.
if [[ -n "$ren_de" ]]; then
  [[ -n "$ren_para" ]] || { echo "uso: --rename <antigo> <novo>" >&2; exit 64; }
  jq -e --arg d "$ren_de" 'has($d)' "$baseline" >/dev/null 2>&1 \
    || { echo "--rename: '$ren_de' não está no baseline." >&2; exit 1; }
  jq -e --arg p "$ren_para" 'has($p)' "$baseline" >/dev/null 2>&1 \
    && { echo "--rename: '$ren_para' já está no baseline." >&2; exit 1; }
  jq --arg d "$ren_de" --arg p "$ren_para" '. + {($p): .[$d]} | del(.[$d])' \
    "$baseline" > "$baseline.tmp" && mv "$baseline.tmp" "$baseline"
  echo "baseline: $ren_de → $ren_para (mesmos números, sem folga nova)."
  exit 0
fi

# --- medição ---------------------------------------------------------------
bruto=$(medir "$root" "$targets") || exit 3
atual=$(jq -R -s 'split("\n") | map(select(length > 0) | split("\t"))
          | map({(.[4]): {casos: (.[0]|tonumber), pulados: (.[1]|tonumber), focados: (.[2]|tonumber)}})
          | add // {}' <<<"$bruto")

# Afrouxa = algum número do baseline ficaria mais frouxo, ou uma entrada some.
afrouxa() {  # afrouxa <novo> → quantas entradas afrouxariam
  jq -n --argjson n "$1" --slurpfile b "$baseline" '
    [ $b[0] | to_entries[] | . as $e | ($n[$e.key]) as $x
      | select($x == null or $x.casos < $e.value.casos
               or $x.pulados > $e.value.pulados or $x.focados > $e.value.focados) ] | length'
}

# --- --init: a fase 2 ------------------------------------------------------
if [[ $init -eq 1 ]]; then
  n_af=$(afrouxa "$atual")
  if [[ $force -eq 0 && "$n_af" -gt 0 ]]; then
    echo "RECUSADO: regerar afrouxaria o baseline em $n_af arquivo(s) de teste." >&2
    echo "Caso apagado ou pulado não entra no baseline por regeneração (T4)." >&2
    echo "Use --force e explique por escrito por que o teste saiu." >&2
    exit 1
  fi
  printf '%s\n' "$atual" > "$baseline"
  jq -n --argjson a "$atual" '
    { baseline: ".harness/baseline-tests.json",
      arquivos_de_teste: ($a | length),
      casos: ([$a[].casos] | add // 0),
      pulados: ([$a[].pulados] | add // 0),
      focados: ([$a[].focados] | add // 0),
      catraca: (if ($a | length) > 0
                then "ligada: nenhum dos \([$a[].casos] | add // 0) caso(s) pode sumir, ser pulado ou focado"
                else "ligada: nenhum teste ainda; arquivo novo não nasce com .skip nem .only" end) }'
  exit 0
fi

# --- comparação ------------------------------------------------------------
falhas=$(jq -n --argjson a "$atual" --slurpfile b "$baseline" '
  ($b[0]) as $base
  | ( [ $base | to_entries[] | . as $e | ($a[$e.key]) as $x
        | if $x == null then {arquivo: $e.key, motivo: "apagado", era: $e.value.casos, agora: 0}
          else ( (if $x.casos < $e.value.casos
                  then {arquivo: $e.key, motivo: "caso removido", era: $e.value.casos, agora: $x.casos} else empty end),
                 (if $x.pulados > $e.value.pulados
                  then {arquivo: $e.key, motivo: "caso pulado", era: $e.value.pulados, agora: $x.pulados} else empty end),
                 (if $x.focados > $e.value.focados
                  then {arquivo: $e.key, motivo: "caso focado", era: $e.value.focados, agora: $x.focados} else empty end) )
          end ]
    + [ $a | to_entries[] | select(.key as $k | $base | has($k) | not) | . as $e
        | ( (if $e.value.pulados > 0
             then {arquivo: $e.key, motivo: "caso pulado", era: 0, agora: $e.value.pulados} else empty end),
            (if $e.value.focados > 0
             then {arquivo: $e.key, motivo: "caso focado", era: 0, agora: $e.value.focados} else empty end) ) ] )')

# Erro de jq aqui não pode virar "nada novo": seria o gate passando reto.
[[ -n "$falhas" ]] || { echo "gate de testes: falha interna ao comparar com o baseline." >&2; exit 3; }

folgas=$(jq -n --argjson a "$atual" --slurpfile b "$baseline" '
  [ $a | to_entries[] | . as $e | ($b[0][$e.key]) as $x
    | select($x == null or $e.value.casos > $x.casos
             or $e.value.pulados < $x.pulados or $e.value.focados < $x.focados)
    | .key ]')

# V4 → R2: escopo estreito. EXCEÇÃO deliberada: arquivo apagado. Remoção por
# `rm` não passa pelo hook de edição, então não há escopo que a registre — e
# filtrá-la seria deixar passar justamente a forma mais grosseira de T4.
if [[ -n "$scope" && -f "$scope" ]]; then
  falhas=$(jq -n --argjson f "$falhas" --rawfile s "$scope" '
    ($s | split("\n") | map(select(length > 0))) as $files
    | $f | map(select(.motivo == "apagado"
                      or (.arquivo as $a | $files | any(. == $a or endswith("/" + $a) or ($a | endswith("/" + .))))))')
fi
# Erro de jq aqui não pode virar "nada novo": seria o gate passando reto.
[[ -n "$falhas" ]] || { echo "gate de testes: falha interna ao comparar com o baseline." >&2; exit 3; }

if [[ $tighten -eq 1 ]]; then
  # Único caminho que mexe no baseline sem --force, e só para APERTAR: casos
  # sobe ao atual, pulados e focados descem ao atual, arquivo novo entra.
  # Entrada de arquivo que sumiu fica — sumir não é apertar.
  n=$(jq 'length' <<<"$folgas")
  jq -n --argjson a "$atual" --slurpfile b "$baseline" '
    ($b[0]) as $base
    | ($base | with_entries(. as $e | ($a[$e.key]) as $x
        | if $x == null then $e
          else .value = { casos:   ([$e.value.casos, $x.casos] | max),
                          pulados: ([$e.value.pulados, $x.pulados] | min),
                          focados: ([$e.value.focados, $x.focados] | min) } end))
    + ($a | with_entries(select(.key as $k | $base | has($k) | not)
                         | .value.pulados = 0 | .value.focados = 0
                         | select(.value.casos > 0)))' > "$baseline.tmp" \
    && mv "$baseline.tmp" "$baseline"
  echo "baseline apertado: $n arquivo(s) de teste ganharam casos ou perderam skip, e o patamar acompanhou."
  exit 0
fi

n_falhas=$(jq 'length' <<<"$falhas")
n_folgas=$(jq 'length' <<<"$folgas")

if [[ $as_json -eq 1 ]]; then
  jq -n --argjson falhas "$falhas" --argjson folgas "$folgas" '{falhas: $falhas, folgas: $folgas}'
  [[ "$n_falhas" -eq 0 ]]
  exit $?
fi

if [[ "$n_falhas" -gt 0 ]]; then
  echo "TESTES: $n_falhas caso(s) de teste sumiram, foram pulados ou focados." >&2
  jq -r '.[] | "  \(.arquivo): \(.motivo) (era \(.era), agora \(.agora))"' <<<"$falhas" >&2
  echo >&2
  # A4 → R1: a recusa ensina o que fazer em vez disso.
  echo "Teste que falha é informação sobre o código, não obstáculo. Corrija o" >&2
  echo "código; não apague, não pule (.skip, xit, @pytest.mark.skip, t.Skip) e" >&2
  echo "não foque (.only). Se o teste está errado de verdade, diga isso à pessoa" >&2
  echo "e deixe a decisão com ela — afrouxar exige --init --force, revisado." >&2
  echo "Arquivo de teste renomeado: --rename <antigo> <novo>." >&2
  exit 1
fi

[[ "$n_folgas" -gt 0 ]] && \
  echo "testes ok — $n_folgas arquivo(s) ganharam casos. Rode --tighten para travar o novo patamar." >&2
exit 0
