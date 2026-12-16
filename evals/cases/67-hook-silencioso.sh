#!/usr/bin/env bash
# Caso: o hook por edição (V1 → R2,R9). Roda em TODA edição: qualquer byte que
# ele escreva vira contexto consumido muitas vezes por turno, e qualquer exit
# diferente de 0 vira ruído ou bloqueio — justamente o custo que R9 existe para
# evitar. A regra era só "por construção"; aqui ela passa a ser medida, e
# inclusive no caminho em que o formatador do projeto quebra.
Y=$W/hs
legado_instalado hs

E="$Y/.claude/hooks/on-edit.sh"
CFG="$Y/.harness/harness.json"
sid="hs-$$"

edit() {  # edit <json> → $W/hs.out, $W/hs.err, $W/hs.rc
  printf '%s' "$1" | CLAUDE_PROJECT_DIR="$Y" "$E" >"$W/hs.out" 2>"$W/hs.err"
  echo $? > "$W/hs.rc"
}
mudo() { [ "$(cat "$W/hs.rc")" -eq 0 ] && [ ! -s "$W/hs.out" ] && [ ! -s "$W/hs.err" ]; }
arq="$Y/src/comum/moeda.js"
ev() { printf '{"session_id":"%s","agent_id":"%s","tool_input":{"file_path":"%s"}}' "$sid" "$1" "$2"; }

echo "→ install / on-edit: assíncrono no settings.json (V1)"
t "PostToolUse aponta para on-edit.sh com async:true" \
  "jq -e '[.hooks.PostToolUse[].hooks[]|select(.command|test(\"on-edit.sh\"))][0].async==true' $Y/.claude/settings.json"

echo "→ install / on-edit: sai 0 e não escreve nada (V1 → R9)"
edit "$(ev main "$arq")"
t "edição comum: exit 0, stdout e stderr vazios"  "mudo"
t "e o registro, que é o produto, foi feito"      "grep -qxF '$arq' /tmp/cc-touched-$sid-main.txt"
edit "$(ev ag7 "$arq")"
t "subagente grava no próprio shard (V2)"         "mudo && [ -s /tmp/cc-touched-$sid-ag7.txt ]"

# Formatador que grita nos dois canais e sai com erro. É o caso real: binário
# ausente na máquina, config quebrada, arquivo que o formatador não entende.
printf '#!/bin/sh\necho "fmt: BARULHO no stdout"\necho "fmt: ERRO no stderr" >&2\nexit 7\n' > "$Y/fmt-ruim.sh"
chmod +x "$Y/fmt-ruim.sh"
jq '.formatter = "./fmt-ruim.sh"' "$CFG" > "$W/hs.cfg" && mv "$W/hs.cfg" "$CFG"
edit "$(ev main "$arq")"
t "formatador falhando: ainda exit 0"             "[ \$(cat $W/hs.rc) -eq 0 ]"
t "e nenhuma linha dele chega ao stdout"          "[ ! -s $W/hs.out ]"
t "nem ao stderr"                                 "[ ! -s $W/hs.err ]"
jq '.formatter = "comando-que-nao-existe-em-lugar-nenhum"' "$CFG" > "$W/hs.cfg" && mv "$W/hs.cfg" "$CFG"
edit "$(ev main "$arq")"
t "formatador que nem existe: mudo e exit 0"      "mudo"
jq 'del(.formatter)' "$CFG" > "$W/hs.cfg" && mv "$W/hs.cfg" "$CFG"
rm -f "$Y/fmt-ruim.sh"

echo "→ install / on-edit: entrada estranha também não fala"
edit '{"session_id":"x","tool_input":{}}'
t "sem file_path: mudo"                           "mudo"
edit "$(ev main "$Y/nao/existe.js")"
t "arquivo que não existe (apagado): mudo"        "mudo"
edit 'isto não é json'
t "stdin que não é JSON: exit 0, stdout vazio"    "[ \$(cat $W/hs.rc) -eq 0 ] && [ ! -s $W/hs.out ]"
mv "$CFG" "$W/hs.cfg.bak"
edit "$(ev main "$arq")"
t "sem harness.json: mudo"                        "mudo"
mv "$W/hs.cfg.bak" "$CFG"

rm -f /tmp/cc-touched-"$sid"-*.txt
