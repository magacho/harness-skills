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
  # Decisão do #12: @acme/b é mapeado para packages/b pelo nome do package.json,
  # sem node_modules/. Antes ficavam 2 imports fora do grafo.
  t "import pelo nome do pacote entra no grafo" \
    "$A/boundary-status.sh $MW 2>/dev/null | jq -e '.imports_internos_nao_resolvidos==0'"
  t "e não há aviso de grafo parcial" \
    "! $A/boundary-status.sh $MW 2>&1 >/dev/null | grep -qE 'WORKSPACES_SEM_LINKS|GRAFO_PARCIAL'"
  MC=$W/terc-ciclo; cp -a $F/monorepo-workspace "$MC"
  printf 'import { a } from "@acme/a";\nexport const b = () => a;\n' >> "$MC/packages/b/src/index.js"
  t "ciclo entre pacotes pelo nome é achado" \
    "$A/boundary-status.sh $MC 2>/dev/null | jq -e '.por_regra[\"sem-ciclos\"] >= 1'"
  t "e o que fica fora do grafo" \
    "$A/boundary-status.sh $MW 2>/dev/null | jq -e '.fora_do_grafo.app==1'"
  # Antes: packages/a/CLAUDE.md dizia "nenhum outro módulo deste repositório"
  # — afirmação falsa escrita pelo próprio instalador.
  $I/gen-config.sh "$MW" --plan "$W/terc-ws.plan.json" --owner "Dona Eval" --fase 1 >/dev/null 2>&1
  $I/gen-config.sh "$MW" --plan "$W/terc-ws.plan.json" --owner "Dona Eval" --fase 3 >/dev/null 2>&1
  t "CLAUDE.md do módulo diz o import real"   "grep -q 'Hoje importa: .packages/b.' $MW/packages/a/CLAUDE.md"
  t "e não diz que não importa nada"          "! grep -q 'nenhum outro módulo' $MW/packages/a/CLAUDE.md"
else
  for n in "import pelo nome do pacote entra no grafo" "e não há aviso de grafo parcial" \
           "ciclo entre pacotes pelo nome é achado" "e o que fica fora do grafo" \
           "CLAUDE.md do módulo diz o import real" "e não diz que não importa nada"; do
    s "$n" "dependency-cruiser indisponível (sem rede)"
  done
fi

# ---------------------------------------------------------------------------
# Decisões do dono sobre o que o relatório deixou em aberto (2026-12-16).
# ---------------------------------------------------------------------------
echo "→ decisões / o plano não roda código do projeto sem ok"
PX=$W/terc-exec; cp -a $F/legado-com-ciclos "$PX"
jq '.scripts.lint = "touch rodou-lint && echo ok" | .scripts["test:typecheck"] = "touch rodou-tc" | del(.scripts.typecheck)' \
  "$PX/package.json" > "$PX/p.json" && mv "$PX/p.json" "$PX/package.json"
$I/plan-install.sh "$PX" > "$W/terc-exec.plan.json" 2>/dev/null
t "sem --executar-gates nada do projeto roda"  "[ ! -e $PX/rodou-lint ] && [ ! -e $PX/rodou-tc ]"
t "e os comandos saem como nao-executado"      "jq -e '.gates_hoje.lint.estado==\"nao-executado\" and .gates_hoje.typecheck.estado==\"nao-executado\"' $W/terc-exec.plan.json"
t "e a pendência pede o ok"                    "jq -e '[.pendencias[] | select(test(\"NÃO EXECUTADO\") and test(\"--executar-gates\"))] | length==1' $W/terc-exec.plan.json"
t "não executado fica fora do gate"            "cp -a $PX $W/terc-exec2 && $I/gen-config.sh $W/terc-exec2 --plan $W/terc-exec.plan.json --owner Dona --fase 1 >/dev/null 2>&1 && jq -e '.gates.lint==null and .gates.typecheck==null' $W/terc-exec2/.harness/harness.json"
$I/plan-install.sh "$PX" --executar-gates > "$W/terc-exec3.plan.json" 2>/dev/null
t "com o ok, roda e mede"                      "[ -e $PX/rodou-lint ] && jq -e '.gates_hoje.lint.estado==\"verde\"' $W/terc-exec3.plan.json"
rm -f "$PX/rodou-lint" "$PX/rodou-tc"

echo "→ decisões / typecheck com outro nome é achado; ausência é dita"
t "acha test:typecheck"                        "jq -e '.gates_hoje.typecheck.comando | endswith(\"test:typecheck\")' $W/terc-exec.plan.json"
PT=$W/terc-semtc; cp -a $F/ts-com-ciclo "$PT"
jq 'del(.scripts.typecheck)' "$PT/package.json" > "$PT/p.json" && mv "$PT/p.json" "$PT/package.json"
t "projeto TS sem typecheck vira pendência" \
  "$I/plan-install.sh $PT | jq -e '[.pendencias[] | select(test(\"sem script de typecheck\"))] | length==1'"

echo "→ decisões / arquivo gerado fica fora da medição, e é listado"
PG=$W/terc-gerado; cp -a $F/legado-com-ciclos "$PG"
python3 -c "open('$PG/src/cobranca/gerado.js','w').write('// Code generated by tool. DO NOT EDIT.\n'+chr(10).join(['x']*500)+chr(10))"
t "gerado não conta como god file"             "$A/size-status.sh $PG | jq -e '.acima_do_teto==0'"
t "e aparece em excluidos_gerados"             "$A/size-status.sh $PG | jq -e '.excluidos_gerados[0].arquivo==\"src/cobranca/gerado.js\"'"
t "plano conta o mesmo"                         "$I/plan-install.sh $PG | jq -e '.size.acima_do_teto==0'"
# A marca não solta o que o baseline já segura.
legado_instalado terc-ger-base --god >/dev/null 2>&1
GB=$W/terc-ger-base; $I/gen-baseline.sh "$GB" >/dev/null 2>&1
sed -i '1i // @generated' "$GB/src/cobranca/gigante.js"; echo 'const mais = 1;' >> "$GB/src/cobranca/gigante.js"
t "marca nova não solta arquivo do baseline"   "! $GB/.harness/gate-size.sh"
python3 -c "open('$GB/src/cobranca/novo.js','w').write('// @generated\n'+chr(10).join(['x']*500)+chr(10))"
git -C "$GB" checkout -q -- . 2>/dev/null || python3 -c "
import re;p='$GB/src/cobranca/gigante.js';s=open(p).read().replace('// @generated\n','',1);s=s.replace('const mais = 1;\n','');open(p,'w').write(s)"
t "gerado novo passa, mas é dito"              "o=\$($GB/.harness/gate-size.sh 2>&1); grep -q 'GERADO fora da catraca: src/cobranca/novo.js' <<<\"\$o\""

echo "→ decisões / CLAUDE.md e AGENTS.md de módulo são verificados (C4)"
PM=$W/terc-modulo; cp -a $F/monorepo-workspace "$PM"
jq '.scripts={"test":"node -e 0"}' "$PM/packages/b/package.json" > "$PM/p.json" && mv "$PM/p.json" "$PM/packages/b/package.json"
printf '# b\nRode `npm run build` e `npm test`. Veja `src/util.js`, `packages/a/` e `src/sumiu.js`.\n' > "$PM/packages/b/AGENTS.md"
ln -s AGENTS.md "$PM/packages/b/CLAUDE.md"
"$A/check-claims.sh" "$PM" > "$W/terc-modulo.out" 2>&1; echo "rc=$?" >> "$W/terc-modulo.out"
t "arquivo de módulo é verificado"             "grep -q '^== packages/b/AGENTS.md (módulo)' $W/terc-modulo.out"
t "e o link CLAUDE.md → AGENTS.md conta uma vez" "[ \$(grep -c '^== packages/b/' $W/terc-modulo.out) -eq 1 ]"
t "script contra o package.json do módulo"     "grep -q '^OK    npm test' $W/terc-modulo.out && grep -q '^FALSA npm run build' $W/terc-modulo.out"
t "caminho relativo ao módulo"                 "grep -q '^OK    src/util.js' $W/terc-modulo.out && grep -q '^FALSA src/sumiu.js' $W/terc-modulo.out"
t "caminho relativo à raiz também vale"        "grep -q '^OK    packages/a/' $W/terc-modulo.out"
t "afirmação falsa de módulo reprova"          "grep -q '^rc=3' $W/terc-modulo.out"
mkdir -p "$PM/node_modules/dep" "$PM/dist"
printf 'Rode `npm run inexistente`.\n' > "$PM/node_modules/dep/AGENTS.md"
printf 'Rode `npm run inexistente`.\n' > "$PM/dist/CLAUDE.md"
t "node_modules/ e dist/ da raiz ficam de fora" \
  "! $A/check-claims.sh $PM 2>&1 | grep -qE '^== (node_modules|dist)/'"

echo "→ decisões / nome de script hostil não vira comando"
PH=$W/terc-hostil; cp -a $F/legado-com-ciclos "$PH"
jq '.scripts |= with_entries(select(.key != "typecheck")) | .scripts["typecheck-;touch pwned;"]="true"' \
  "$PH/package.json" > "$PH/p.json" && mv "$PH/p.json" "$PH/package.json"
$I/plan-install.sh "$PH" --executar-gates > "$W/terc-hostil.plan.json" 2>/dev/null
t "chave hostil não é escolhida"               "jq -e '.gates_hoje.typecheck.comando | (. == null or . == \"\" or (test(\"pwned\") | not))' $W/terc-hostil.plan.json"
t "e nada roda fora do script"                 "[ ! -e $PH/pwned ] && [ ! -e pwned ]"

echo "→ decisões / módulo que é link para a instrução da raiz conta uma vez"
PL=$W/terc-link-raiz; cp -a $F/monorepo-workspace "$PL"
printf '# raiz\nVeja `packages/a/`.\n' > "$PL/AGENTS.md"
ln -s ../../AGENTS.md "$PL/packages/a/CLAUDE.md"
t "link de módulo para a raiz não repete a verificação" \
  "! $A/check-claims.sh $PL 2>&1 | grep -q '^== packages/a/'"

