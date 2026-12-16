#!/usr/bin/env bash
# Dimensão dos testes. Read-only. Etapa 1 de docs/propostas/gates-de-teste.md.
#
# Mede o que existe ANTES de qualquer gate de teste: runner, quantos arquivos e
# casos, quantos já estão pulados ou focados, se a cobertura está configurada e
# se o CI roda a suíte. Não executa teste nenhum — rodar a suíte de um
# repositório alheio no audit seria efeito colateral, e o audit não tem nenhum.
#
# A contagem de casos é a da catraca de testes (`--measure`), e a varredura de
# arquivo é a do gate de tamanho: o número que o audit relata é o que a fase 2
# vai congelar, por construção.
#
#   test-status.sh <repo>   → JSON
#
# Saída: 0 mediu · 3 não achou código-fonte (dimensão desconhecida, não "zero teste")
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="${1:-.}"
[[ -d "$root" ]] || { echo "raiz inexistente: $root" >&2; exit 64; }
root="$(cd "$root" && pwd)"

GATE_SIZE="$here/../../install/assets/gate/size.sh"
GATE_TC="$here/../../install/assets/gate/tests-count.sh"
for g in "$GATE_SIZE" "$GATE_TC"; do
  [[ -x "$g" ]] || { echo "test-status: $g ausente — a medição é dele." >&2; exit 3; }
done

fontes=$("$GATE_SIZE" --measure --root "$root" | cut -f2)
if [[ -z "$fontes" ]]; then
  echo "SEM_FONTE: nenhum arquivo de código reconhecido em $root." >&2
  echo "Isto NÃO é 'nenhum teste': a dimensão não foi medida." >&2
  exit 3
fi
casos=$("$GATE_TC" --measure --root "$root")

# --- runner: o que o projeto declara, nunca o que achamos que deveria usar ---
runners=(); script_test=""
pkg="$root/package.json"
if [[ -f "$pkg" ]]; then
  for r in vitest jest mocha ava; do
    jq -e --arg r "$r" '((.devDependencies // {}) + (.dependencies // {})) | has($r)' "$pkg" >/dev/null 2>&1 \
      && runners+=("$r")
  done
  script_test=$(jq -r '.scripts.test // empty' "$pkg")
  [[ "$script_test" == *"node --test"* ]] && runners+=("node:test")
fi
if [[ -f "$root/pytest.ini" || -f "$root/conftest.py" ]] \
   || grep -qs '\[tool.pytest' "$root/pyproject.toml" || grep -qs 'pytest' "$root/pyproject.toml" "$root/requirements"*.txt; then
  runners+=("pytest")
fi
[[ -f "$root/go.mod" ]] && runners+=("go test")

# --- cobertura configurada? Presença de config, não valor medido. ------------
cob=()
for f in .nycrc .nycrc.json .coveragerc codecov.yml .codecov.yml; do
  [[ -e "$root/$f" ]] && cob+=("$f")
done
grep -qs '\[tool.coverage' "$root/pyproject.toml" && cob+=("pyproject.toml [tool.coverage]")
for f in "$root"/vitest.config.* "$root"/vite.config.* "$root"/jest.config.*; do
  [[ -f "$f" ]] && grep -qs 'coverage' "$f" && cob+=("${f#"$root"/}")
done
[[ -f "$pkg" ]] && jq -e '[.scripts // {} | .[] | test("coverage")] | any' "$pkg" >/dev/null 2>&1 \
  && cob+=("package.json scripts")

# --- o CI roda a suíte? ------------------------------------------------------
ci=(); ci_teste=false
for f in "$root"/.github/workflows/*.y*ml "$root"/.gitlab-ci.yml "$root"/bitbucket-pipelines.yml \
         "$root"/Jenkinsfile "$root"/.circleci/config.yml; do
  [[ -f "$f" ]] || continue
  ci+=("${f#"$root"/}")
  grep -qiE '(npm|pnpm|yarn|bun)( run)? test|vitest|jest|pytest|go test|mvn .*test|gradle.* test' "$f" && ci_teste=true
done

arr() { if [[ $# -eq 0 ]]; then echo '[]'; else printf '%s\n' "$@" | jq -R . | jq -s .; fi; }

jq -n --arg f "$fontes" --arg c "$casos" --arg st "$script_test" \
      --argjson run "$(arr ${runners[@]+"${runners[@]}"})" \
      --argjson cob "$(arr ${cob[@]+"${cob[@]}"})" \
      --argjson ci "$(arr ${ci[@]+"${ci[@]}"})" --argjson cit "$ci_teste" '
  ($c | split("\n") | map(select(length > 0) | split("\t"))
      | map({arquivo: .[4], casos: (.[0]|tonumber), pulados: (.[1]|tonumber), focados: (.[2]|tonumber),
                condicionais: (.[3]|tonumber)})) as $t
  | ($f | split("\n") | map(select(length > 0))) as $src
  | ($t | map(.arquivo)) as $tf
  | ($src | map(select(. as $s | $tf | index($s) | not)) | length) as $codigo
  | { runners: $run,
      script_test: (if $st == "" then null else $st end),
      arquivos_de_codigo: $codigo,
      arquivos_de_teste: ($t | length),
      casos: ([$t[].casos] | add // 0),
      pulados: ([$t[].pulados] | add // 0),
      focados: ([$t[].focados] | add // 0),
      condicionais: ([$t[].condicionais] | add // 0),
      razao_teste_codigo: (if $codigo == 0 then null
                           else (($t | length) / $codigo * 100 | round / 100) end),
      cobertura_configurada: $cob,
      ci: $ci,
      ci_roda_teste: (if ($ci | length) == 0 then null else $cit end),
      com_pulado_ou_focado: ($t | map(select(.pulados > 0 or .focados > 0))
                               | sort_by(-(.pulados + .focados)) | .[0:10]),
      catraca_de_testes: (if ($t | length) == 0
                          then "nasce vazia: arquivo de teste novo não pode nascer com .skip nem .only"
                          else "congelaria \([$t[].casos] | add // 0) caso(s) em \($t | length) arquivo(s)" end) }'
