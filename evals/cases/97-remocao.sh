#!/usr/bin/env bash
# Caso: harness:remove. Instala, remove, e a árvore volta ao original byte a
# byte — menos o arquivo editado à mão, que sobrevive (D3 → R10).
RM=plugin/skills/remove/scripts/remove.sh
arvore() { (cd "$1" && find . -type f -exec sha256sum {} \; | sort -k2); }

echo "→ remove / ida e volta em legado sem settings.json"
X=$W/rm-ida; cp -a "$F/legado-com-ciclos" "$X"
arvore "$X" > "$W/rm-ida.orig"
"$I/plan-install.sh" "$X" > "$W/rm-ida.plan.json" 2>/dev/null
"$I/gen-config.sh" "$X" --plan "$W/rm-ida.plan.json" --owner "Dona Eval" --fase 1 >/dev/null 2>&1
"$I/gen-baseline.sh" "$X" --from-raw "$F/depcruise-bruto.json" >/dev/null 2>&1
"$I/gen-config.sh" "$X" --plan "$W/rm-ida.plan.json" --owner "Dona Eval" --fase 3 >/dev/null 2>&1
echo "# o que este módulo faz, escrito pelo time" >> "$X/src/comum/CLAUDE.md"
cp "$X/src/comum/CLAUDE.md" "$W/rm-ida.custom"
# Uma marca fora da fronteira de §1: código-fonte nunca entra na conta, nem
# quando carrega a nossa marca.
printf '// harness-generated: 0.3.0 sha=0000000000000000\nmodule.exports = 1;\n' > "$X/src/comum/marcado.js"
cp "$X/src/comum/marcado.js" "$W/rm-ida.marcado"

h_antes=$(arvore "$X" | sha256sum)
"$RM" "$X" > "$W/rm-ida.plano.json" 2>/dev/null
t "sem --apply é read-only"               "[ \"\$(arvore $X | sha256sum)\" = '$h_antes' ]"
t "o plano lista o que sai"               "jq -e '.modo==\"plano\" and (.remover | index(\".claude/hooks/verify.sh\"))' $W/rm-ida.plano.json"
t "o plano diz o que fica e por quê (D3)" \
  "jq -e '[.preservar[] | select(.arquivo==\"src/comum/CLAUDE.md\" and (.motivo | test(\"editado\")))] | length==1' $W/rm-ida.plano.json"
t "settings.json que não existia sai"     "jq -e '.settings.acao==\"apagar\"' $W/rm-ida.plano.json"

"$RM" "$X" --apply > "$W/rm-ida.feito.json" 2>/dev/null
arvore "$X" | grep -vE '\./src/comum/(CLAUDE\.md|marcado\.js)$' > "$W/rm-ida.depois"
t "a árvore volta ao original byte a byte" "diff $W/rm-ida.orig $W/rm-ida.depois"
t "o CLAUDE.md editado à mão sobrevive"   "cmp -s $X/src/comum/CLAUDE.md $W/rm-ida.custom"
t "marca em código-fonte nunca é tocada"  "cmp -s $X/src/comum/marcado.js $W/rm-ida.marcado"
t "CLAUDE.md raiz alheio intocado (D3)"   "cmp -s $X/CLAUDE.md $F/legado-com-ciclos/CLAUDE.md"
t "não sobra diretório vazio do harness"  "[ ! -e $X/.harness ] && [ ! -e $X/.claude ]"
"$RM" "$X" > "$W/rm-ida.de-novo.json" 2>/dev/null
t "remover de novo não tem o que remover" "jq -e '.nada_a_remover' $W/rm-ida.de-novo.json"

echo "→ remove / settings.json do projeto volta byte a byte"
Y=$W/rm-cust; cp -a "$F/legado-customizado" "$Y"
"$I/plan-install.sh" "$Y" > "$W/rm-cust.plan.json" 2>/dev/null
"$I/gen-config.sh" "$Y" --plan "$W/rm-cust.plan.json" --owner "Dona Eval" --fase 1 >/dev/null 2>&1
t "a instalação mesclou (pré-condição)"   "jq -e 'has(\"_harness\")' $Y/.claude/settings.json"
t "e guardou o original"                  "cmp -s $Y/.harness/settings.antes.json $F/legado-customizado/.claude/settings.json"
"$I/gen-config.sh" "$Y" --plan "$W/rm-cust.plan.json" --owner "Dona Eval" --fase 1 >/dev/null 2>&1
t "reinstalar não troca o original guardado" \
  "cmp -s $Y/.harness/settings.antes.json $F/legado-customizado/.claude/settings.json"
"$RM" "$Y" --apply > "$W/rm-cust.json" 2>/dev/null
t "settings.json restaurado"              "jq -e '.settings.acao==\"restaurar\"' $W/rm-cust.json"
t "byte a byte, com a ordem e a formatação do projeto" \
  "cmp -s $Y/.claude/settings.json $F/legado-customizado/.claude/settings.json"
t "a árvore inteira volta ao fixture"     "diff -r $F/legado-customizado $Y"

echo "→ remove / o que o projeto mudou depois da instalação fica"
Z=$W/rm-depois; cp -a "$F/legado-customizado" "$Z"
"$I/plan-install.sh" "$Z" > "$W/rm-depois.plan.json" 2>/dev/null
"$I/gen-config.sh" "$Z" --plan "$W/rm-depois.plan.json" --owner "Dona Eval" --fase 1 >/dev/null 2>&1
jq '.permissions.deny += ["Bash(rm -rf*)"]' "$Z/.claude/settings.json" > "$W/rm-depois.s" \
  && cp "$W/rm-depois.s" "$Z/.claude/settings.json"
echo "# regra local do time" >> "$Z/.claude/hooks/guard-prod.sh"
"$RM" "$Z" --apply > "$W/rm-depois.json" 2>/dev/null
S=$Z/.claude/settings.json
t "settings.json podado, não restaurado"  "jq -e '.settings.acao==\"podar\"' $W/rm-depois.json"
t "a negação escrita depois sobrevive (A7)" "jq -e '.permissions.deny | index(\"Bash(rm -rf*)\")' $S"
t "as negações do projeto sobrevivem"     "jq -e '[\"Bash(git tag -a v*)\",\"Bash(pnpm etl:*)\",\"mcp__supabase__apply_migration\"] - .permissions.deny == []' $S"
t "as negações do harness saem"           "jq -e '.permissions.deny | index(\"Bash(git tag:*)\") | not' $S"
t "o allow do harness sai"                "jq -e '[.permissions.allow[] | select(test(\"harness|git diff\"))] | length==0' $S"
t "a marca _harness sai"                  "jq -e 'has(\"_harness\") | not' $S"
t "o hook do projeto continua registrado" "grep -q 'meu-guard.sh' $S"
t "hook editado à mão fica no disco (D3)" "grep -q 'regra local do time' $Z/.claude/hooks/guard-prod.sh"
t "e continua registrado: desregistrar desligaria a regra" "grep -q 'hooks/guard-prod.sh' $S"
t "hook intocado sai, e o registro dele junto" \
  "[ ! -e $Z/.claude/hooks/verify.sh ] && ! grep -q 'hooks/verify.sh' $S"
t "o pendente é dito, não silenciado (D4)" \
  "jq -e '[.pendencias[] | select(test(\"guard-prod\"))] | length==1' $W/rm-depois.json"

echo "→ remove / modo B: sai a maquinaria, fica o projeto"
N=$W/rm-novo; mkdir -p "$N"
"$I/scaffold.sh" "$N" --owner "Dona Eval" >/dev/null 2>&1
t "os comandos do scaffold saem com marca" \
  "[ \$(grep -l 'harness-generated:' $N/.claude/commands/{plan,review,stats,ship}.md | wc -l) -eq 4 ]"
t "o /review do scaffold delega ao architect (pré-condição)" "grep -q architect $N/.claude/commands/review.md"
"$RM" "$N" --apply > "$W/rm-novo.json" 2>/dev/null
t "o /review com delegação ao architect sai (marcado e intocado)" \
  "jq -e '.remover | index(\".claude/commands/review.md\")' $W/rm-novo.json"
# Desde o #4 o architect sai com marca nos dois modos: marcado e intocado, sai.
t "o architect marcado e intocado sai" \
  "[ ! -e $N/.claude/agents/architect.md ] && jq -e '.remover | index(\".claude/agents/architect.md\")' $W/rm-novo.json"
t ".harness/ e os hooks saem"             "[ ! -e $N/.harness ] && [ ! -e $N/.claude/hooks ]"
t "o código do scaffold fica"             "[ -f $N/modules/domain/src/invoice.ts ]"
t "settings.json sem hook nem marca do harness" \
  "jq -e '(has(\"_harness\") or has(\"hooks\")) | not' $N/.claude/settings.json"
t "o que fica e cita .harness/ é apontado (C4)" \
  "jq -e '[.pendencias[] | select(test(\"^CLAUDE.md .*C4\"))] | length==1' $W/rm-novo.json"
