#!/usr/bin/env bash
# Caso: a guarda anti-loop do gate de turno (V5 → R2) e o silêncio dele no
# caminho verde (V1 → R9). As duas regras eram determinísticas no código e não
# tinham eval: um contador que parasse de zerar liberaria o gate na quarta
# tarefa da sessão, em silêncio; um `verify.sh` que passasse a falar no verde
# não reprovaria nada — e o custo apareceria como contexto consumido a cada
# turno. Era a lacuna §6.4 do CONFORMIDADE.
Y=$W/al
legado_instalado al

V="$Y/.claude/hooks/verify.sh"
C="$Y/.claude/hooks/cleanup.sh"
CFG="$Y/.harness/harness.json"
sid="al-$$-a"
pfx="al-$$"

# O que está sob teste é o CONTADOR, não os gates. Fronteira e tamanho já têm
# família própria (60, 70) e a de fronteira depende de rede; aqui eles saem do
# caminho, e o único gate é um lint de mentira que reprova quando `.falha`
# existe e cita o arquivo do escopo — para sobreviver ao filtro de saída (V4).
chmod -x "$Y/.harness/gate-boundaries.sh" "$Y/.harness/gate-size.sh" 2>/dev/null
jq '.gates = {lint: "[ ! -f .falha ] || { echo \"src/comum/moeda.js:1 erro plantado\"; false; }"}
    | del(.anti_loop_tries)' "$CFG" > "$W/al.cfg" && mv "$W/al.cfg" "$CFG"

# Uma rodada do hook Stop. Saída em arquivo, nunca em pipe: `grep -q` fecharia
# o pipe e o pipefail viraria o casamento em falha (ver 75-telemetria).
vrun() {  # vrun <sid>  → $W/al.out, $W/al.err, $W/al.rc
  echo "{\"session_id\":\"$1\"}" | CLAUDE_PROJECT_DIR="$Y" "$V" >"$W/al.out" 2>"$W/al.err"
  echo $? > "$W/al.rc"
}
rc()  { cat "$W/al.rc"; }
cnt() { cat "/tmp/cc-tries-$1" 2>/dev/null; }

echo "src/comum/moeda.js" > "/tmp/cc-touched-$sid-main.txt"

echo "→ install / anti-loop: bloqueia até o teto, libera depois (V5 → R2)"
touch "$Y/.falha"
for i in 1 2 3; do
  vrun "$sid"
  t "tentativa $i de 3 bloqueia (exit 2)"          "[ \$(rc) -eq 2 ]"
  t "e o contador marca $i"                        "[ \"\$(cnt $sid)\" = $i ]"
done
t "o motivo do bloqueio vai para stderr"           "grep -q 'erro plantado' $W/al.err"
t "e stdout fica vazio mesmo bloqueando"           "[ ! -s $W/al.out ]"
vrun "$sid"
t "tentativa 4 (teto padrão 3 + 1) libera, exit 0" "[ \$(rc) -eq 0 ]"
t "com aviso em stderr"                            "grep -q 'tentativas sem passar. Liberando' $W/al.err"
t "e nada em stdout"                               "[ ! -s $W/al.out ]"
# Achado deste eval: a liberação sai ANTES dos gates, então o caminho verde
# nunca mais era alcançado e o contador ficava acima do teto para sempre. Toda
# tarefa seguinte da sessão passava sem gate nenhum, com o mesmo aviso.
t "e a liberação zera o contador"                  "[ -f /tmp/cc-tries-$sid ] && [ ! -s /tmp/cc-tries-$sid ]"
vrun "$sid"
t "a tarefa seguinte volta a ser BLOQUEADA"        "[ \$(rc) -eq 2 ]"
t "contando de 1, não de 5"                        "[ \"\$(cnt $sid)\" = 1 ]"

echo "→ install / anti-loop: o contador ZERA quando o gate passa"
vrun "$sid"
t "segunda falha: contador em 2"                   "[ \"\$(cnt $sid)\" = 2 ]"
rm -f "$Y/.falha"
vrun "$sid"
t "gate verde sai 0"                               "[ \$(rc) -eq 0 ]"
t "e esvazia o contador"                           "[ -f /tmp/cc-tries-$sid ] && [ ! -s /tmp/cc-tries-$sid ]"
# A consequência que importa: a tarefa seguinte da mesma sessão começa do zero
# e tem de novo as N tentativas, em vez de herdar as que sobraram.
touch "$Y/.falha"
vrun "$sid"
t "a próxima falha da sessão começa de 1, não de 3" "[ \$(rc) -eq 2 ] && [ \"\$(cnt $sid)\" = 1 ]"

echo "→ install / anti-loop: o teto vem do harness.json"
jq '.anti_loop_tries = 1' "$CFG" > "$W/al.cfg" && mv "$W/al.cfg" "$CFG"
s1="$pfx-b"; cp "/tmp/cc-touched-$sid-main.txt" "/tmp/cc-touched-$s1-main.txt"
vrun "$s1"
t "com teto 1, a primeira falha bloqueia"          "[ \$(rc) -eq 2 ]"
vrun "$s1"
t "e a segunda já libera, citando o teto"          "[ \$(rc) -eq 0 ] && grep -q '^verify: 1 tentativas' $W/al.err"
jq 'del(.anti_loop_tries)' "$CFG" > "$W/al.cfg" && mv "$W/al.cfg" "$CFG"
t "sessões diferentes não dividem contador"        "[ \"\$(cnt $sid)\" = 1 ]"

echo "→ install / gate de turno: no caminho verde não fala nada (V1 → R9)"
rm -f "$Y/.falha"
vrun "$sid"
t "verde: exit 0"                                  "[ \$(rc) -eq 0 ]"
t "verde: stdout vazio"                            "[ ! -s $W/al.out ]"
t "verde: stderr vazio"                            "[ ! -s $W/al.err ]"
s2="$pfx-c"
vrun "$s2"
t "escopo vazio: exit 0, sem uma palavra"          "[ \$(rc) -eq 0 ] && [ ! -s $W/al.out ] && [ ! -s $W/al.err ]"
t "e não cria contador para quem não editou"       "[ ! -e /tmp/cc-tries-$s2 ]"

echo "→ install / cleanup.sh apaga o rastro da sessão, e só dela"
s3="$pfx-d"
: > "/tmp/cc-touched-$s3-main.txt"; echo 2 > "/tmp/cc-tries-$s3"
: > "/tmp/cc-touched-$sid-ag7.txt"   # shard de subagente (V2)
echo "{\"session_id\":\"$sid\"}" | "$C" >"$W/al.out" 2>"$W/al.err"; echo $? > "$W/al.rc"
t "sai 0, em silêncio"                             "[ \$(rc) -eq 0 ] && [ ! -s $W/al.out ] && [ ! -s $W/al.err ]"
t "contador da sessão apagado"                     "[ ! -e /tmp/cc-tries-$sid ]"
t "escopo da sessão apagado"                       "[ ! -e /tmp/cc-scope-$sid.txt ]"
t "rastro de edição apagado, inclusive o shard de subagente" \
  "! ls /tmp/cc-touched-$sid-*.txt >/dev/null 2>&1"
t "e o rastro de OUTRA sessão fica"                "[ -e /tmp/cc-tries-$s3 ] && [ -e /tmp/cc-touched-$s3-main.txt ]"

# Caso que suja /tmp reprova o caso seguinte longe da causa.
rm -f /tmp/cc-touched-"$pfx"-*.txt /tmp/cc-tries-"$pfx"-* /tmp/cc-scope-"$pfx"-*.txt
rm -f "$Y/.falha"
