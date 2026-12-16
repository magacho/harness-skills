#!/usr/bin/env bash
# Caso: a catraca de CASOS DE TESTE (T4 → R2,R7). Grandeza com o sinal
# invertido: o número de casos não desce, o de pulados e focados não sobe. É a
# trava contra o agente que faz o teste passar apagando o teste.
Z=$W/tc
legado_instalado tc
mkdir -p "$Z/test" "$Z/py"
cat > "$Z/test/cobrar.test.js" <<'EOF'
describe("cobrar", () => {
  it("cobra o valor", () => {});
  test("recusa valor negativo", () => {});
  it.each([1, 2])("arredonda %s", () => {});
  const ok = /x/.test("x");
});
EOF
printf 'it("velho", () => {});\nit.skip("pulado desde sempre", () => {});\n' > "$Z/test/legado.spec.js"
printf 'import pytest\ndef test_a(): pass\n@pytest.mark.skip\ndef test_b(): pass\n' > "$Z/py/test_conta.py"
$I/gen-baseline.sh "$Z" --from-raw "$F/depcruise-bruto.json" > "$W/tc.f2.json" 2>/dev/null
G="$Z/.harness/gate-tests-count.sh"
B="$Z/.harness/baseline-tests.json"

echo "→ install / catraca de casos de teste (T4 → R2,R7)"
t "gate é comando invocável à mão (D5)"   "[ -x $G ]"
t "config de testes no harness.json"      "jq -e '.tests.targets==[\".\"] and .gates.tests_count==true' $Z/.harness/harness.json"
# 4 arquivos: os 3 acima e o test/moeda.test.js do fixture, que não declara caso.
t "fase 2 congela os casos de hoje"       "jq -e '.testes.arquivos_de_teste==4 and .testes.casos==7' $W/tc.f2.json"
t "conta caso, não chamada de .test()" \
  "jq -e '.[\"test/cobrar.test.js\"]=={casos:3,pulados:0,focados:0}' $B"
t "o skip antigo entra no baseline, não reprova" \
  "jq -e '.[\"test/legado.spec.js\"].pulados==1' $B && $G"
t "pytest também é contado" \
  "jq -e '.[\"py/test_conta.py\"]=={casos:2,pulados:1,focados:0}' $B"
t "Go: conta TestXxx(t *testing.T), não TestMain nem Testimony" \
  "mkdir -p $W/tc-go && printf 'func TestA(t *testing.T) {}\\nfunc TestMain(m *testing.M) {}\\nfunc Testimony(t *testing.T) {}\\nfunc TestB(t *testing.T) { t.Skip() }\\n' > $W/tc-go/x_test.go \
   && $G --measure --root $W/tc-go | grep -qP '^2\\t1\\t0\\t0\\tx_test.go$'"
t "Python: só o skip incondicional é pulado; skipif/xfail são condicionais" \
  "mkdir -p $W/tc-py && printf 'import pytest, unittest\\n@pytest.mark.skip(reason=\"x\")\\ndef test_a(): pass\\n@pytest.mark.skipif(True, reason=\"y\")\\ndef test_b(): pass\\n@pytest.mark.xfail\\ndef test_c(): pass\\n@unittest.skipIf(True, \"z\")\\ndef test_d(): pass\\ndef test_e(): pytest.skip(\"w\")\\n' > $W/tc-py/test_cond.py \
   && $G --measure --root $W/tc-py | grep -qP '^5\\t2\\t0\\t3\\ttest_cond.py$'"
t "skipif novo não reprova a catraca"    "printf '@pytest.mark.skipif(True, reason=\"so local\")\\ndef test_c(): pass\\n' >> $Z/py/test_conta.py && $G && jq -e '.[\"py/test_conta.py\"].pulados==1' $B"
t "skip incondicional novo reprova"      "( cp $Z/py/test_conta.py $W/tc-py.bak && printf '@pytest.mark.skip\\ndef test_d(): pass\\n' >> $Z/py/test_conta.py; ! $G; r=\$?; cp $W/tc-py.bak $Z/py/test_conta.py; exit \$r )"
t "arquivo que não é de teste fica fora"  "jq -e 'has(\"src/comum/moeda.js\")|not' $B"

sed -i 's/test("recusa/test.skip("recusa/' "$Z/test/cobrar.test.js"
t "pular um caso reprova"                 "! $G"
t "a recusa diz o que mudou"              "{ $G 2>&1 || true; } | grep -q 'caso pulado (era 0, agora 1)'"
t "e ensina a saída certa, não só nega (A4)" \
  "{ $G 2>&1 || true; } | grep -q 'Corrija o'"
sed -i 's/test.skip("recusa/test("recusa/' "$Z/test/cobrar.test.js"
t "voltar o caso volta a passar"          "$G"
sed -i '/cobra o valor/d' "$Z/test/cobrar.test.js"
t "apagar um caso reprova"                "! $G"
t "e o motivo é caso removido"            "{ $G 2>&1 || true; } | grep -q 'caso removido (era 3, agora 2)'"
t "mas não fora do raio da sessão (V4)" \
  "echo src/comum/data.js > $W/tc.scope.txt; $G --scope $W/tc.scope.txt"
sed -i '1a\  it("cobra o valor", () => {});' "$Z/test/cobrar.test.js"
t "--init recusa afrouxar" \
  "sed -i '/arredonda/d' $Z/test/cobrar.test.js; ! $G --init"
t "e diz por quê"                         "{ $G --init 2>&1 || true; } | grep -q 'afrouxaria'"
sed -i '3a\  it.each([1, 2])("arredonda %s", () => {});' "$Z/test/cobrar.test.js"
t "restaurado, o gate passa"              "$G"

printf 'it.only("foco", () => {});\n' > "$Z/test/novo.test.js"
t "arquivo novo com .only reprova"        "! $G"
printf 'it("novo", () => {});\nxit("desligado", () => {});\n' > "$Z/test/novo.test.js"
t "arquivo novo com xit reprova"          "! $G"
printf 'it("novo", () => {});\nit("outro", () => {});\n' > "$Z/test/novo.test.js"
t "arquivo novo limpo passa"              "$G"
t "e o gate avisa do patamar a travar"    "{ $G 2>&1 || true; } | grep -q 'tighten'"
t "--tighten trava o patamar novo" \
  "$G --tighten && jq -e '.[\"test/novo.test.js\"].casos==2' $B"
t "e depois apagar o arquivo reprova" \
  "mv $Z/test/novo.test.js $W/tc.novo.js; ! $G"
t "remoção reprova mesmo fora do escopo: rm não deixa rastro de sessão" \
  "! $G --scope $W/tc.scope.txt"
mv "$W/tc.novo.js" "$Z/test/novo.test.js"
t "renomear não reprova nem afrouxa" \
  "mv $Z/test/novo.test.js $Z/test/novo2.test.js; ! $G \
   && $G --rename test/novo.test.js test/novo2.test.js && $G"
t "--tighten não afrouxa: skip a mais não entra" \
  "sed -i 's/it(\"outro\"/it.skip(\"outro\"/' $Z/test/novo2.test.js; $G --tighten; ! $G"
sed -i 's/it.skip("outro"/it("outro"/' "$Z/test/novo2.test.js"

echo "→ gates / argumento faltando é erro de uso, não laço infinito"
# Sem `set -e`, `shift 3` com dois argumentos falha sem consumir nada e o
# `while [[ $# -gt 0 ]]` girava para sempre: hang em vez de exit 64.
for g in gate-tests-count gate-size gate-boundaries; do
  t "$g --scope sem valor sai 64" \
    "timeout 5 $Z/.harness/$g.sh --scope; [ \$? -eq 64 ]"
done
t "--rename com um nome só sai 64"        "timeout 5 $G --rename a; [ \$? -eq 64 ]"

echo "→ install / sessão que só apaga teste não passa batido pelo turno"
# `rm` não passa pelo hook de edição: o escopo fica vazio, e o verify.sh saía
# com skip antes de qualquer gate. A catraca de testes roda mesmo assim.
tsid="tc-$$-rm"; rm -f /tmp/cc-touched-"$tsid"-*.txt /tmp/cc-tries-"$tsid"
vrun_tc() { echo "{\"session_id\":\"$tsid\"}" | CLAUDE_PROJECT_DIR="$Z" "$Z/.claude/hooks/verify.sh" >/dev/null 2>"$W/tc.verr"; echo $?; }
t "escopo vazio e nada apagado: turno passa"   "[ \$(vrun_tc) -eq 0 ]"
mv "$Z/test/legado.spec.js" "$W/tc.legado.js"
t "escopo vazio e teste apagado: turno bloqueia (exit 2)" "[ \$(vrun_tc) -eq 2 ]"
t "e diz qual arquivo sumiu"                   "grep -q 'test/legado.spec.js: apagado' $W/tc.verr"
mv "$W/tc.legado.js" "$Z/test/legado.spec.js"; rm -f /tmp/cc-tries-"$tsid"

echo "→ install / a catraca de testes entra no gate de turno e na fumaça"
t "verify.sh chama a catraca"             "grep -q 'gate-tests-count.sh' $Z/.claude/hooks/verify.sh"
t "a permissão do gate está no settings.json" \
  "jq -e '.permissions.allow|index(\"Bash(./.harness/gate-tests-count.sh:*)\")' $Z/.claude/settings.json"
t "T9: fumaça prova a catraca de testes" \
  "o=\$($I/smoke-test.sh $Z 2>&1 || true); grep -q 'T9 OK (testes)' <<<\"\$o\""
t "e não deixa o .skip plantado para trás" \
  "[ -z \"\$(find $Z -name '__harness_smoke_tests__')\" ]"
t "sem .tests no harness.json, a ausência é dita (D4)" \
  "jq 'del(.tests)' $Z/.harness/harness.json > $W/tc.h && cp $Z/.harness/harness.json $W/tc.h0 \
   && cp $W/tc.h $Z/.harness/harness.json; $G; rc=\$?; cp $W/tc.h0 $Z/.harness/harness.json; [ \$rc -eq 3 ]"
