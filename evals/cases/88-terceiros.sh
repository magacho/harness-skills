#!/usr/bin/env bash
# Caso: achados de repositório de terceiro (#12). O harness rodou em seis
# repositórios open-source que ninguém do harness escreveu — excalidraw, hono,
# trpc, zod (TypeScript), flask (Python), cobra (Go). Cada achado abaixo nasceu
# lá e virou fixture sintética com a mesma FORMA, sem copiar o conteúdo deles.
# Relatório: docs/validacao/terceiros-2026-12.md.

echo "→ terceiros / check-claims lê o que o repositório de verdade escreve (C4)"
TA=$F/terceiro-agents-md
# Antes: CLAUDE.md como link para AGENTS.md e comandos em bloco cercado davam
# "verificadas=2" num arquivo de 20 comandos, ou SEM_AFIRMACOES — e o relatório
# dizia "nada falso" sobre o que nem foi lido.
t "comando em bloco cercado é verificado"     "{ $A/check-claims.sh $TA || true; } | grep -q '^FALSA pnpm lint'"
t "caminho citado sem ./ é verificado"        "{ $A/check-claims.sh $TA || true; } | grep -q '^FALSA packages/antigo/'"
t "e o que existe passa"                      "{ $A/check-claims.sh $TA || true; } | grep -q '^OK    packages/nucleo/src/'"
t "acha exatamente as 2 falsas"               "{ $A/check-claims.sh $TA || true; } | grep -q 'falsas=2 '"
t "e sai 3"                                   "$A/check-claims.sh $TA >/dev/null; [ \$? -eq 3 ]"
t "pnpm install não é afirmação falsa"        "! { $A/check-claims.sh $TA || true; } | grep -q 'pnpm install'"
# Decisão fixada: npm test/start sem script é FALSA — o padrão do npm sai com erro.
NT=$W/npm-test; mkdir -p "$NT"; echo '{"scripts":{}}' > "$NT/package.json"; printf -- '- `npm test`\n' > "$NT/CLAUDE.md"
t "npm test sem script é FALSA"               "{ $A/check-claims.sh $NT || true; } | grep -q '^FALSA npm test'"
printf -- '- `npm view foo`\n- `npm pkg get name`\n' >> "$NT/CLAUDE.md"
t "subcomando do npm não é FALSA"             "{ $A/check-claims.sh $NT || true; } | grep -q '^NAO_VERIFICADA npm view'"
t "e só o npm test conta como falsa"          "{ $A/check-claims.sh $NT || true; } | grep -q 'falsas=1 '"
t "binário de dependência não é FALSA"        "{ $A/check-claims.sh $TA || true; } | grep -q '^NAO_VERIFICADA pnpm vitest'"
t "script de outro pacote não é FALSA"        "{ $A/check-claims.sh $TA || true; } | grep -q '^NAO_VERIFICADA pnpm --filter'"
t "comando não verificável é declarado (D4)"  "{ $A/check-claims.sh $TA || true; } | grep -q 'nao_verificadas=3'"
t "especificador de import não vira caminho"  "! { $A/check-claims.sh $TA || true; } | grep -q 'nucleo/mini'"
# Só AGENTS.md, sem CLAUDE.md: antes era SEM_CLAUDE_MD e fim.
SO=$W/so-agents; mkdir -p "$SO"; cp $TA/package.json $TA/AGENTS.md "$SO/"; cp -a $TA/packages "$SO/"
t "AGENTS.md sozinho é lido"                  "{ $A/check-claims.sh $SO || true; } | grep -q '^== AGENTS.md'"
t "e as falsas dele aparecem"                 "! $A/check-claims.sh $SO"
# Link: o mesmo arquivo uma vez só, senão cada afirmação contaria duas vezes.
t "CLAUDE.md→AGENTS.md não conta em dobro"    "[ \$({ $A/check-claims.sh $TA || true; } | grep -c '^FALSA pnpm lint') -eq 1 ]"

echo "→ terceiros / o alcance dos gates é dito, não descoberto depois (D4)"
MW=$W/terc-ws; cp -a $F/monorepo-workspace "$MW"
$I/plan-install.sh "$MW" > "$W/terc-ws.plan.json" 2>/dev/null
t "plano declara código fora dos alvos"       "jq -e '[.pendencias[] | select(test(\"vigiam só packages\") and test(\"app\"))] | length==1' $W/terc-ws.plan.json"
t "audit e plano contam o mesmo god file" \
  "python3 -c \"open('$MW/packages/b/src/god.js','w').write(chr(10).join(['x']*450)+chr(10)); open('$MW/app/god.js','w').write(chr(10).join(['x']*450)+chr(10))\" \
   && $I/plan-install.sh $MW > $W/terc-ws.plan2.json 2>/dev/null \
   && [ \$($A/size-status.sh $MW | jq .acima_do_teto_nos_alvos) = \$(jq .size.acima_do_teto $W/terc-ws.plan2.json) ] \
   && $A/size-status.sh $MW | jq -e '.acima_do_teto==2 and .acima_do_teto_nos_alvos==1'"
rm -f "$MW/packages/b/src/god.js" "$MW/app/god.js"
t "teste grande é contado à parte" \
  "mkdir -p $MW/packages/b/test && python3 -c \"open('$MW/packages/b/test/b.test.js','w').write(chr(10).join(['x']*450)+chr(10))\" \
   && $A/size-status.sh $MW | jq -e '.acima_do_teto_em_teste==1'"
rm -rf "$MW/packages/b/test"
t "module-targets.sh é a regra única"         "grep -q module-targets.sh $I/plan-install.sh && grep -q module-targets.sh $A/size-status.sh && grep -q module-targets.sh $A/boundary-status.sh"

echo "→ terceiros / .claude/ ignorado pelo git (D1)"
MG=$W/terc-git; cp -a $F/monorepo-workspace "$MG"
git -C "$MG" init -q 2>/dev/null
t "detect-stack vê .claude/ ignorado"         "$A/detect-stack.sh $MG | jq -e '.harness.claude_dir_ignorado_pelo_git==true'"
t "e não acusa quando não é"                  "$A/detect-stack.sh $T | jq -e '.harness.claude_dir_ignorado_pelo_git==false'"
$I/plan-install.sh "$MG" > "$W/terc-git.plan.json" 2>/dev/null
t "plano avisa antes de escrever"             "jq -e '[.pendencias[] | select(test(\"D1\") and test(\"gitignore\"))] | length==1' $W/terc-git.plan.json"
$I/gen-config.sh "$MG" --plan "$W/terc-git.plan.json" --owner "Dona Eval" --fase 1 > "$W/terc-git.f1.json" 2>/dev/null
t "instalação lista o que escreveu e o git ignora" \
  "jq -e '.ignorados_pelo_git | index(\".claude/settings.json\") != null' $W/terc-git.f1.json"
t "e fala D1 em voz alta"                     "jq -e '.aviso | test(\"D1\")' $W/terc-git.f1.json"
# Reinstalação: settings.json já existe, a entrada vira ".claude/settings.json
# (merge)" e o sufixo escondia justo o arquivo da dupla trava (revisão do #31).
$I/gen-config.sh "$MG" --plan "$W/terc-git.plan.json" --owner "Dona Eval" --fase 1 > "$W/terc-git.f1b.json" 2>/dev/null
t "settings.json mesclado também é acusado" \
  "jq -e '.ignorados_pelo_git | index(\".claude/settings.json\") != null' $W/terc-git.f1b.json"
t "sem .gitignore hostil, sem aviso" \
  "cp -a $F/legado-com-ciclos $W/lc-git && git -C $W/lc-git init -q && $I/plan-install.sh $W/lc-git > $W/lc-git.plan.json 2>/dev/null \
  && $I/gen-config.sh $W/lc-git --plan $W/lc-git.plan.json --owner Dona --fase 1 | jq -e 'has(\"ignorados_pelo_git\") | not'"

echo "→ terceiros / import de pacote do workspace pelo nome (C4)"
if [[ $rede -eq 1 ]]; then
  t "boundary-status declara o grafo parcial" \
    "$A/boundary-status.sh $MW 2>/dev/null | jq -e '.imports_internos_nao_resolvidos==2'"
  t "e diz em voz alta" \
    "$A/boundary-status.sh $MW 2>&1 >/dev/null | grep -qE 'WORKSPACES_SEM_LINKS|GRAFO_PARCIAL'"
  t "e o que fica fora do grafo" \
    "$A/boundary-status.sh $MW 2>/dev/null | jq -e '.fora_do_grafo.app==1'"
  # Antes: packages/a/CLAUDE.md dizia "nenhum outro módulo deste repositório"
  # — afirmação falsa escrita pelo próprio instalador.
  $I/gen-config.sh "$MW" --plan "$W/terc-ws.plan.json" --owner "Dona Eval" --fase 1 >/dev/null 2>&1
  $I/gen-config.sh "$MW" --plan "$W/terc-ws.plan.json" --owner "Dona Eval" --fase 3 >/dev/null 2>&1
  t "CLAUDE.md do módulo diz o import real"   "grep -q 'Hoje importa: .packages/b.' $MW/packages/a/CLAUDE.md"
  t "e não diz que não importa nada"          "! grep -q 'nenhum outro módulo' $MW/packages/a/CLAUDE.md"
else
  for n in "boundary-status declara o grafo parcial" "e diz em voz alta" "e o que fica fora do grafo" \
           "CLAUDE.md do módulo diz o import real" "e não diz que não importa nada"; do
    s "$n" "dependency-cruiser indisponível (sem rede)"
  done
fi
