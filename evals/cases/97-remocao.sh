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

echo "→ remove / instalação anterior ao registro (0.3.0): na dúvida, a negação fica"
V=$W/rm-velho; cp -a "$F/legado-customizado" "$V"
"$I/plan-install.sh" "$V" > "$W/rm-velho.plan.json" 2>/dev/null
"$I/gen-config.sh" "$V" --plan "$W/rm-velho.plan.json" --owner "Dona Eval" --fase 1 >/dev/null 2>&1
# Simula a 0.3.0: sem o estado anterior, sem o registro do que foi mesclado, e
# comandos sem marca.
rm -f "$V"/.harness/settings.antes.* "$V/.harness/settings.harness.json"
sed -i '/harness-generated:/d' "$V"/.claude/commands/*.md
"$RM" "$V" --apply > "$W/rm-velho.json" 2>/dev/null
t "as negações que podem ser nossas ficam (A7)" \
  "jq -e '.permissions.deny | index(\"Bash(git tag:*)\")' $V/.claude/settings.json"
t "e são ditas, não silenciadas (D4)" \
  "jq -e '[.pendencias[] | select(test(\"negações\") and test(\"git tag:\"))] | length==1' $W/rm-velho.json"
t "o allow que aponta para .harness/ sai assim mesmo" \
  "! grep -q 'harness/' $V/.claude/settings.json"
t "comando sem marca fica no disco" "[ -f $V/.claude/commands/plan.md ] && [ -f $V/.claude/commands/ship.md ]"
t "e cada um vai para pendencias" \
  "[ \$(jq '[.pendencias[] | select(test(\"sem marca\"))] | length' $W/rm-velho.json) -eq 4 ]"

echo "→ remove / estado anterior conhecido, projeto escreveu depois"
P=$W/rm-novo-settings; cp -a "$F/legado-com-ciclos" "$P"
"$I/plan-install.sh" "$P" > "$W/rm-ns.plan.json" 2>/dev/null
"$I/gen-config.sh" "$P" --plan "$W/rm-ns.plan.json" --owner "Dona Eval" --fase 1 >/dev/null 2>&1
jq '.permissions.allow += ["Bash(make test:*)"]' "$P/.claude/settings.json" > "$W/rm-ns.s" \
  && cp "$W/rm-ns.s" "$P/.claude/settings.json"
"$RM" "$P" --apply > "$W/rm-ns.json" 2>/dev/null
t "settings.json que não existia, mas ganhou entrada do projeto, é podado" \
  "jq -e '.settings.acao==\"podar\"' $W/rm-ns.json"
t "e só a entrada do projeto sobra" \
  "jq -e '. == {permissions: {allow: [\"Bash(make test:*)\"]}}' $P/.claude/settings.json"

echo "→ remove / o teto mudou entre instalações"
T=$W/rm-teto; cp -a "$F/legado-com-ciclos" "$T"
"$I/plan-install.sh" "$T" > "$W/rm-teto.plan.json" 2>/dev/null
"$I/gen-config.sh" "$T" --plan "$W/rm-teto.plan.json" --owner "Dona Eval" --ceiling assistido --fase 1 >/dev/null 2>&1
jq '.autonomy_ceiling = "autonomo"' "$T/.harness/harness.json" > "$W/rm-teto.h" && cp "$W/rm-teto.h" "$T/.harness/harness.json"
"$I/gen-config.sh" "$T" --plan "$W/rm-teto.plan.json" --owner "Dona Eval" --fase 1 >/dev/null 2>&1
"$RM" "$T" --apply > "$W/rm-teto.json" 2>/dev/null
t "a negação do teto antigo também sai: o registro acumula" "[ ! -e $T/.claude/settings.json ]"

echo "→ install / /ship: o do projeto fica, o legado é regerado com marca"
Q=$W/rm-ship; cp -a "$F/legado-com-ciclos" "$Q"; mkdir -p "$Q/.claude/commands"
printf -- '---\ndescription: o nosso ship\n---\nfaça do nosso jeito\n' > "$Q/.claude/commands/ship.md"
"$I/gen-commands.sh" "$Q" > "$W/rm-ship.json" 2>/dev/null
t "/ship do projeto não é sobrescrito (D3)" "grep -q 'do nosso jeito' $Q/.claude/commands/ship.md"
t "e o pulo é relatado" "jq -e '.pulados | any(test(\"ship.md\"))' $W/rm-ship.json"
rm "$Q/.claude/commands/ship.md"
"$I/gen-commands.sh" "$Q" --verificado "npm test" >/dev/null 2>&1
sed -i '/harness-generated:/d' "$Q/.claude/commands/ship.md"      # como a 0.3.0 deixava
"$I/gen-commands.sh" "$Q" --verificado ".harness/gate-size.sh" >/dev/null 2>&1
t "/ship legado (sem marca, intocado) é regerado" \
  "grep -q 'harness-generated:' $Q/.claude/commands/ship.md && grep -q 'gate-size' $Q/.claude/commands/ship.md"
sed -i '/harness-generated:/d; s/Não faça push/Nunca faça push/' "$Q/.claude/commands/ship.md"
"$I/gen-commands.sh" "$Q" --verificado "npm test" >/dev/null 2>&1
t "/ship legado editado fica" "grep -q 'Nunca faça push' $Q/.claude/commands/ship.md"
