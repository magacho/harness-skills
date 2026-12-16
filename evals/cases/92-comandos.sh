#!/usr/bin/env bash
# Caso: os comandos que os dois modos instalam vêm de uma fonte só, e a diferença
# entre eles é exatamente a esperada — derivada do estado, nunca deriva (#14).

legado_instalado cmdA
CA=$W/cmdA/.claude/commands
mkdir -p "$W/cmdB"
$I/scaffold.sh "$W/cmdB" --owner "Dona Eval <eval@exemplo>" > "$W/cmdB.json" 2>/dev/null
CB=$W/cmdB/.claude/commands

echo "→ comandos: o conjunto instalado difere só no que o estado explica"
# /investigate cita ./ops/investigate.sh, que só o template envia. Qualquer outra
# diferença no conjunto é deriva.
t "modo A instala plan, review, ship, stats" \
  "[ \"\$(ls $CA | sort | paste -sd' ')\" = 'plan.md review.md ship.md stats.md' ]"
t "modo B instala o mesmo conjunto, mais /investigate" \
  "[ \"\$(ls $CB | sort | paste -sd' ')\" = 'investigate.md plan.md review.md ship.md stats.md' ]"
t "/plan é idêntico nos dois modos"   "cmp -s $CA/plan.md $CB/plan.md"
t "/stats é idêntico nos dois modos"  "cmp -s $CA/stats.md $CB/stats.md"

echo "→ comandos: /plan do modo B tem a família E (HARNESS.md §5)"
t "E3: perguntas em lote, com default" "grep -q 'em lote' $CB/plan.md && grep -q 'default proposto' $CB/plan.md"
t "E5: regra de parada"                "grep -q 'deixarem de mudar a implementação' $CB/plan.md"
t "E6: premissas e critério de aceitação" \
  "grep -q 'premissas assumidas' $CB/plan.md && grep -q 'critério' $CB/plan.md"
t "E7: sai do caminho quando a demanda é clara" "grep -q 'Não re-interrogue' $CB/plan.md"

echo "→ comandos: /review delega ao architect só onde ele existe"
t "modo B delega (o agente está instalado)" \
  "[ -f $W/cmdB/.claude/agents/architect.md ] && grep -q 'subagente \`architect\`' $CB/review.md"
t "modo A também delega (o agente está instalado, #4)" \
  "[ -f $W/cmdA/.claude/agents/architect.md ] && grep -q 'subagente \`architect\`' $CA/review.md"
t "nenhum marcador condicional vaza para o repositório" \
  "! grep -q 'se-instalado' $CA/review.md $CB/review.md"
t "os dois /review são o mesmo texto" "cmp -s $CA/review.md $CB/review.md"
mkdir -p "$W/cmdD"
$I/gen-commands.sh "$W/cmdD" > /dev/null 2>&1
t "sem o agente no disco, o /review não delega (seria instrução falsa)" \
  "! grep -q 'architect' $W/cmdD/.claude/commands/review.md"
t "e não fica linha em branco dupla no lugar do bloco" \
  "! awk 'p==\"\" && \$0==\"\" && NR>1 {f=1} {p=\$0} END{exit !f}' $W/cmdD/.claude/commands/review.md"

echo "→ comandos: /ship do modo B roda os dois gates"
t "cita o gate de tamanho"     "grep -q 'gate-size.sh' $CB/ship.md"
t "cita o gate de fronteira"   "grep -q 'gate-boundaries.sh' $CB/ship.md"
t "todo pnpm citado existe no package.json (C4)" \
  "for s in \$(grep -oE 'pnpm [a-z:]+' $CB/ship.md | cut -d' ' -f2); do
     jq -e --arg s \"\$s\" '.scripts[\$s]' $W/cmdB/package.json >/dev/null || exit 1; done"
t "e todo gate citado existe no disco (C4)" \
  "for g in \$(grep -oE '\\.harness/[a-z-]+\\.sh' $CB/ship.md); do [ -x $W/cmdB/\$g ] || exit 1; done"
t "os dois /ship têm a mesma forma (gerados pelo mesmo script)" \
  "diff <(sed -n '/^2\\./,\$p' $CA/ship.md) <(sed -n '/^2\\./,\$p' $CB/ship.md)"

echo "→ comandos: comando do projeto continua mandando"
mkdir -p "$W/cmdC/.claude/commands"
echo 'meu plano' > "$W/cmdC/.claude/commands/plan.md"
$I/gen-commands.sh "$W/cmdC" > "$W/cmdC.json" 2>/dev/null
t "plan.md existente não é sobrescrito" "grep -qx 'meu plano' $W/cmdC/.claude/commands/plan.md"
t "e o pulo é relatado"                 "jq -e '.pulados | any(test(\"plan.md\"))' $W/cmdC.json"
