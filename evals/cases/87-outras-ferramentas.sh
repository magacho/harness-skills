#!/usr/bin/env bash
# Caso: repositório com harness de OUTRA ferramenta (AGENTS.md, .cursorrules) —
# o audit nomeia, aplica C4 aos dois e acusa a contradição; a instalação avisa e
# não converte nem apaga nada (ADR 0003). Sourced por run.sh.

OF=$F/outra-ferramenta

echo "→ audit / instrução de outra ferramenta: achado nomeado"
t "detect-stack nomeia o AGENTS.md" \
  "$A/detect-stack.sh $OF | jq -e '.instrucoes_de_outras_ferramentas | any(.arquivo == \"AGENTS.md\" and .ferramenta == \"agents-md\")'"
t "detect-stack nomeia o .cursorrules" \
  "$A/detect-stack.sh $OF | jq -e '.instrucoes_de_outras_ferramentas | any(.arquivo == \".cursorrules\" and .ferramenta == \"cursor\")'"
t "com CLAUDE.md sem import, os dois são paralelos (o Claude não os lê)" \
  "$A/detect-stack.sh $OF | jq -e '[.instrucoes_de_outras_ferramentas[].relacao] | all(. == \"paralelo\")'"
t "o booleano antigo continua respondendo" \
  "$A/detect-stack.sh $OF | jq -e '.harness.other_agent_configs == true'"
t "repo sem outra ferramenta: lista vazia, não ausente" \
  "$A/detect-stack.sh $F/sem-harness | jq -e '.instrucoes_de_outras_ferramentas == [] and .harness.other_agent_configs == false'"

# A relação depende de quem lê. Cada uma muda o que o relatório recomenda.
RL=$W/relacoes
mkdir -p "$RL/imp" "$RL/so-agents" "$RL/link" "$RL/cursor-dir/.cursor/rules"
printf '# x\n\n@AGENTS.md\n' > "$RL/imp/CLAUDE.md"; echo '# a' > "$RL/imp/AGENTS.md"
echo '# a' > "$RL/so-agents/AGENTS.md"
echo '# a' > "$RL/link/AGENTS.md"; ln -s AGENTS.md "$RL/link/CLAUDE.md"
echo '# x' > "$RL/cursor-dir/CLAUDE.md"; echo 'regra' > "$RL/cursor-dir/.cursor/rules/estilo.mdc"
t "CLAUDE.md com @AGENTS.md: importado" \
  "$A/detect-stack.sh $RL/imp | jq -e '.instrucoes_de_outras_ferramentas[0].relacao == \"importado\"'"
t "AGENTS.md sem CLAUDE.md: o Claude Code o lê no lugar" \
  "$A/detect-stack.sh $RL/so-agents | jq -e '.instrucoes_de_outras_ferramentas[0].relacao == \"substitui-claude-md\"'"
t "CLAUDE.md como link para o AGENTS.md: mesmo arquivo" \
  "$A/detect-stack.sh $RL/link | jq -e '.instrucoes_de_outras_ferramentas[0].relacao == \"mesmo-arquivo\"'"
t "regras do Cursor em diretório entram arquivo a arquivo" \
  "$A/detect-stack.sh $RL/cursor-dir | jq -e '.instrucoes_de_outras_ferramentas[0].arquivo == \".cursor/rules/estilo.mdc\"'"

echo "→ audit / check-claims aplica C4 fora do CLAUDE.md"
t "reprova o fixture"                       "! $A/check-claims.sh $OF"
t "acusa a falsa do AGENTS.md"              "{ $A/check-claims.sh $OF || true; } | grep -q 'FALSA npm run e2e'"
t "acusa a falsa do .cursorrules"           "{ $A/check-claims.sh $OF || true; } | grep -q 'FALSA yarn build'"
t "diz de qual arquivo cada achado veio"    "{ $A/check-claims.sh $OF || true; } | grep -q '^== AGENTS.md (paralelo)'"
t "acusa a contradição com o CLAUDE.md"     "{ $A/check-claims.sh $OF || true; } | grep -q 'DIVERGE AGENTS.md usa npm; CLAUDE.md usa pnpm'"
t "e aponta o lockfile como desempate"      "{ $A/check-claims.sh $OF || true; } | grep -q 'lockfile: pnpm-lock.yaml'"
t "conta exatamente 2 falsas e 2 divergências" \
  "{ $A/check-claims.sh $OF || true; } | grep -q 'falsas=2 divergencias=2'"
t "AGENTS.md sem CLAUDE.md ainda é verificado" \
  "printf -- '- \`npm run nada\`\n' > $RL/so-agents/AGENTS.md; echo '{}' > $RL/so-agents/package.json; { $A/check-claims.sh $RL/so-agents || true; } | grep -q 'FALSA npm run nada'"
t "link simbólico não é verificado duas vezes" \
  "printf -- '- \`./nao-existe.sh\`\n' > $RL/link/AGENTS.md; [ \$({ $A/check-claims.sh $RL/link || true; } | grep -c 'FALSA') -eq 1 ]"

# Regressão (revisão do PR #27): comando nativo do gerenciador era lido como
# script do package.json — `npm install` saía FALSA, agora em todo arquivo.
NV=$W/nativos
mkdir -p "$NV"; echo '{"scripts":{"test":"x"}}' > "$NV/package.json"
printf -- '- `pnpm install`\n- `pnpm test`\n' > "$NV/CLAUDE.md"
printf -- '- `pnpm install`\n- `pnpm dlx tsx a.ts`\n- `pnpm add -D x`\n' > "$NV/AGENTS.md"
t "comando nativo do gerenciador não é instrução falsa" "$A/check-claims.sh $NV"
t "mas atalho de script continua verificado (npm test sem scripts.test)" \
  "printf -- '- \`npm test\`\n' > $RL/link/AGENTS.md; echo '{}' > $RL/link/package.json; { $A/check-claims.sh $RL/link || true; } | grep -q 'FALSA npm test'"
printf -- '- `npm install`\n' > "$NV/.cursorrules"
t "e gerenciador divergente num comando nativo ainda é contradição" \
  "{ $A/check-claims.sh $NV || true; } | grep -q 'DIVERGE .cursorrules usa npm'"

# Regressão (revisão do PR #27): sem afirmação verificável, o script saía com
# SEM_AFIRMACOES antes de olhar a divergência — e a engolia.
SN=$W/so-nativos
mkdir -p "$SN"; echo '{}' > "$SN/package.json"; : > "$SN/pnpm-lock.yaml"
printf -- '- `pnpm install`\n' > "$SN/CLAUDE.md"; printf -- '- `npm install`\n' > "$SN/AGENTS.md"
t "só comando nativo, gerenciador divergente: reprova" "! $A/check-claims.sh $SN"
t "e acusa o DIVERGE em vez de SEM_AFIRMACOES" \
  "{ $A/check-claims.sh $SN || true; } | grep -q 'DIVERGE AGENTS.md usa npm'"
printf -- '- `pnpm install`\n' > "$SN/AGENTS.md"
t "só comando nativo, mesmo gerenciador: SEM_AFIRMACOES" "$A/check-claims.sh $SN | grep -q SEM_AFIRMACOES"

echo "→ install / não converte nem apaga (ADR 0003)"
OI=$W/outra-instalada
cp -a "$F/legado-com-ciclos" "$OI"; cp "$OF/AGENTS.md" "$OF/.cursorrules" "$OI/"
antes=$(cat "$OI/AGENTS.md" "$OI/.cursorrules" | sha256sum)
"$I/plan-install.sh" "$OI" > "$W/outra.plan.json" 2>/dev/null
t "o plano avisa da instrução paralela" \
  "jq -e '.pendencias | any(test(\"AGENTS.md .*paralela\"))' $W/outra.plan.json"
for fase in 1 2 3; do
  "$I/gen-config.sh" "$OI" --plan "$W/outra.plan.json" --owner "Dona Eval" --fase $fase >/dev/null 2>&1
done
t "fases 1–3 não tocam AGENTS.md nem .cursorrules" \
  "[ \"\$(cat $OI/AGENTS.md $OI/.cursorrules | sha256sum)\" = '$antes' ]"
t "e o CLAUDE.md não ganha import sem confirmação" \
  "! grep -rq '@AGENTS.md' $OI/CLAUDE.md $OI/.harness/CLAUDE.md.proposto"

SA=$W/so-agents-instalar
cp -a "$F/legado-com-ciclos" "$SA"; rm -f "$SA/CLAUDE.md"; cp "$OF/AGENTS.md" "$SA/"
"$I/plan-install.sh" "$SA" > "$W/so-agents.plan.json" 2>/dev/null
t "sem CLAUDE.md, o plano avisa que o AGENTS.md deixa de ser lido" \
  "jq -e '.pendencias | any(test(\"AGENTS.md DEIXA DE SER LIDO\"))' $W/so-agents.plan.json"
