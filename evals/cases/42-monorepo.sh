#!/usr/bin/env bash
# Caso: monorepo TS com pacotes (PLAN.md §7, formato 2).
#
# O plano e o audit procuravam módulos em `modules packages apps libs services
# src` e PARAVAM no primeiro diretório-pai que casava. Num monorepo com
# `packages/` e `apps/`, `apps/` ficava fora de boundary.targets, de
# size.targets e do contexto — e o gate reportava verde sobre a metade que
# olhou. Nenhum eval pegava: todo fixture tinha um pai só.
#
# O fixture tem os dois pais, um ciclo ENTRE pacotes (core ↔ billing), um app
# que importa o interior de outro app (admin → web) e um import por nome de
# workspace (`@mono/core`) que só resolve com node_modules/.
MF=$F/monorepo-ts

echo "→ install / monorepo: todo diretório de pacote entra, não só o primeiro"
$I/plan-install.sh "$MF" > "$W/mono.plan.json" 2>/dev/null
t "boundary.targets tem packages E apps" \
  "jq -e '.boundary.targets == [\"packages\",\"apps\"]' $W/mono.plan.json"
t "size.targets tem packages E apps" \
  "jq -e '.size.targets == [\"packages\",\"apps\"]' $W/mono.plan.json"
t "os quatro pacotes são módulos" \
  "jq -e '.modulos == [\"packages/billing\",\"packages/core\",\"apps/admin\",\"apps/web\"]' $W/mono.plan.json"
t "o manifesto promete um CLAUDE.md por pacote" \
  "jq -e '[.manifesto[] | select(.fase==\"3\" and (.caminho | test(\"^(packages|apps)/[^/]+/CLAUDE.md\$\")))] | length == 4' $W/mono.plan.json"
t "plano e audit usam a mesma detecção de alvo" \
  "[ \"\$(jq -c .alvos <($A/module-targets.sh $MF))\" = \"\$(jq -c .boundary.targets $W/mono.plan.json)\" ]"
t "monorepo não muda os alvos de repositório de um pai só" \
  "$I/plan-install.sh $F/legado-com-ciclos 2>/dev/null | jq -e '.boundary.targets == [\"src\"]'"

# A catraca de tamanho é a que não depende de rede: prova que apps/ é medido.
GOD=$W/mono-god
cp -a "$MF" "$GOD"
python3 -c "open('$GOD/apps/admin/src/gigante.ts','w').write(chr(10).join(f'export const l{i} = {i};' for i in range(1,451))+chr(10))"
$I/plan-install.sh "$GOD" > "$W/mono-god.plan.json" 2>/dev/null
t "god file em apps/ entra na catraca de tamanho" \
  "jq -e '.size.acima_do_teto == 1 and .size.maior.arquivo == \"apps/admin/src/gigante.ts\"' $W/mono-god.plan.json"

echo "→ install / monorepo: workspaces sem node_modules são ditos em voz alta"
t "pendência D4 de workspace sem links" \
  "jq -e '[.pendencias[] | select(test(\"D4 → R10: o repositório declara workspaces\"))] | length == 1' $W/mono.plan.json"
WSOK=$W/mono-ws
cp -a "$MF" "$WSOK"; mkdir -p "$WSOK/node_modules/@mono"
# node_modules/ sem os links (install parcial) ainda é piso, não total.
t "node_modules/ sem os links do workspace mantém a pendência" \
  "$I/plan-install.sh $WSOK 2>/dev/null | jq -e '[.pendencias[] | select(test(\"workspaces\"))] | length == 1'"
for p in packages/core packages/billing apps/web apps/admin; do
  ln -s "../../$p" "$WSOK/node_modules/@mono/$(basename $p)"
done
t "com os links do workspace a pendência some" \
  "$I/plan-install.sh $WSOK 2>/dev/null | jq -e '[.pendencias[] | select(test(\"workspaces\"))] | length == 0'"
t "repositório sem workspaces não ganha a pendência" \
  "$I/plan-install.sh $F/legado-com-ciclos 2>/dev/null | jq -e '[.pendencias[] | select(test(\"workspaces\"))] | length == 0'"
t "pnpm-workspace.yaml também conta como workspace" \
  "d=\$(mktemp -d) && cp -a $MF/. \$d && jq 'del(.workspaces)' $MF/package.json > \$d/package.json && printf 'packages:\n  - packages/*\n' > \$d/pnpm-workspace.yaml && $A/module-targets.sh \$d | jq -e '.workspaces.declarados'"

echo "→ install / monorepo: fase 3 escreve um CLAUDE.md por pacote"
MI=$W/mono-inst
cp -a "$MF" "$MI"
$I/plan-install.sh "$MI" > "$W/mono-inst.plan.json" 2>/dev/null
$I/gen-config.sh "$MI" --plan "$W/mono-inst.plan.json" --owner "Dona Eval" --fase 1 > /dev/null 2>&1
t "harness.json leva os dois alvos de fronteira" \
  "jq -e '.boundary.targets == [\"packages\",\"apps\"]' $MI/.harness/harness.json"
t "harness.json leva os dois alvos de tamanho" \
  "jq -e '.size.targets == [\"packages\",\"apps\"]' $MI/.harness/harness.json"
$I/gen-config.sh "$MI" --plan "$W/mono-inst.plan.json" --owner "Dona Eval" --fase 3 > /dev/null 2>&1
for p in packages/core packages/billing apps/web apps/admin; do
  t "CLAUDE.md em $p" "grep -q 'harness-generated:' $MI/$p/CLAUDE.md"
done
t "o CLAUDE.md raiz lista os pacotes de apps/ também" \
  "grep -q '\`apps/admin\`' $MI/CLAUDE.md && grep -q '\`packages/core\`' $MI/CLAUDE.md"

echo "→ audit + gate / monorepo: o grafo é cruzado nos dois pais"
if [[ $rede -eq 1 ]]; then
  t "audit mede packages E apps" \
    "$A/boundary-status.sh $MF 2>/dev/null | jq -e '.alvos == [\"packages\",\"apps\"]'"
  t "o ciclo entre pacotes é achado" \
    "$A/boundary-status.sh $MF 2>/dev/null | jq -e '.por_regra[\"sem-ciclos\"] == 1'"
  t "audit avisa que a contagem é piso sem os links de workspace" \
    "$A/boundary-status.sh $MF 2>&1 >/dev/null | grep -q WORKSPACES_SEM_LINKS"
  # O import admin → web atravessa a fronteira errada. Sem regra de direção o
  # harness não o reprova (HARNESS.md §10: verifica fronteiras, não as desenha),
  # mas tem de VÊ-LO — antes, apps/ nem era cruzado.
  t "o import app → app aparece no CLAUDE.md do pacote" \
    "grep -q 'Hoje importa: .*\`apps/web\`' $MI/apps/admin/CLAUDE.md"
  $I/gen-baseline.sh "$MI" > "$W/mono-inst.f2.json" 2>/dev/null
  t "baseline congela o ciclo entre pacotes" \
    "jq -e '[.[] | select(.regra==\"sem-ciclos\")] | length == 1' $MI/.harness/baseline.json"
  t "gate verde logo depois da instalação" "$MI/.harness/gate-boundaries.sh >/dev/null 2>&1"
  # A prova que o defeito antigo não passaria: ciclo NOVO dentro de apps/.
  printf 'import { y } from "./b";\nexport const x = y;\n' > "$MI/apps/web/src/a.ts"
  printf 'import { x } from "./a";\nexport const y = x;\n' > "$MI/apps/web/src/b.ts"
  t "ciclo novo em apps/ reprova o gate" "! $MI/.harness/gate-boundaries.sh >/dev/null 2>&1"
else
  for n in "audit mede packages E apps" "o ciclo entre pacotes é achado" \
           "audit avisa que a contagem é piso sem os links de workspace" \
           "o import app → app aparece no CLAUDE.md do pacote" \
           "baseline congela o ciclo entre pacotes" "gate verde logo depois da instalação" \
           "ciclo novo em apps/ reprova o gate"; do
    s "$n" "dependency-cruiser indisponível (sem rede)"
  done
fi
