#!/usr/bin/env bash
# Caso: migração entre versões — reinstalar por cima de um harness COMPLETO
# instalado pela 0.2.9 (fixture harness-0.2.9-instalado, gerado por aquela versão).
#
# A idempotência na MESMA versão tem eval em 50-retrofit. Entre versões, o hash
# do corpo muda de propósito, e o caminho "gerado por nós, versão velha,
# intocado → reescreve" só é exercitado com marca de versão realmente antiga.
# O fixture tem dois arquivos gerados e editados à mão depois: guard-prod.sh
# (regra local de Redis) e src/comum/CLAUDE.md (a linha de descrição preenchida).
M=$W/migra; MP=$W/migra.plan.json
VER=$(jq -r .version plugin/.claude-plugin/plugin.json)
VA=0.2.9
cp -a "$F/harness-0.2.9-instalado" "$M"

# sha registrado na marca == sha do corpo sem a marca? (a mesma conta do gen-config)
intocado() {
  local rec cur
  rec=$(grep -o 'sha=[0-9a-f]*' "$1" | head -1 | cut -d= -f2)
  cur=$(grep -v 'harness-generated:' "$1" | sha256sum | cut -c1-16)
  [[ -n "$rec" && "$rec" == "$cur" ]]
}
marca() { grep -q "harness-generated: $1 " "$2"; }
# Todo arquivo que continua com a marca antiga depois da reinstalação foi PULADO
# — e todo pulo tem de estar no relatório (D3 → R10). Pulo calado é o defeito.
pulos_relatados() {
  local f rel
  while IFS= read -r f; do
    rel=${f#"$M"/}
    jq -e --arg r "$rel" '[.pulados[] | select(startswith($r + " "))] | length > 0' "$1" >/dev/null \
      || { echo "pulo não relatado: $rel" >&2; return 1; }
  done < <(grep -rl --exclude-dir=log "harness-generated: $VA " "$M")
}

echo "→ migração / o fixture é um harness 0.2.9 completo"
t "quatro hooks, dois gates, adaptador, marca $VA" \
  "for f in .claude/hooks/{on-edit,verify,guard-prod,cleanup}.sh .harness/gate-{boundaries,size}.sh .harness/adapters/node.sh; do marca $VA $M/\$f || exit 1; done"
t "dois baselines com conteúdo" \
  "jq -e 'length==3' $M/.harness/baseline.json && jq -e 'length==1' $M/.harness/baseline-size.json"
t "CLAUDE.md hierárquico gerado (raiz + 3 módulos)" \
  "[ \$(grep -l 'harness-generated: $VA ' $M/CLAUDE.md $M/src/*/CLAUDE.md | wc -l) -eq 4 ]"
t "e não tem a trilha, que é da 0.3.0"   "[ ! -e $M/.harness/log.sh ]"
t "guard-prod.sh foi editado depois de gerado"  "! intocado $M/.claude/hooks/guard-prod.sh"
t "src/comum/CLAUDE.md também"                   "! intocado $M/src/comum/CLAUDE.md"
t "verify.sh está intocado"                      "intocado $M/.claude/hooks/verify.sh"

echo "→ migração / /harness:version antes de reinstalar"
export CLAUDE_PLUGIN_ROOT="$PWD/plugin"
t "acusa a divergência de versão"   "plugin/scripts/harness-version.sh $M | grep '$VA  ← instalado por outra versão'"
t "e diz que reinstalar é seguro"   "plugin/scripts/harness-version.sh $M | grep idempotente"

echo "→ migração / fase 1 da versão atual por cima"
"$I/plan-install.sh" "$M" > "$MP" 2>/dev/null
"$I/gen-config.sh" "$M" --plan "$MP" --owner "Outra Pessoa" --fase 1 > "$W/migra.f1.json" 2>/dev/null
t "nosso e intocado é reescrito na versão nova" \
  "for f in .claude/hooks/{on-edit,verify,cleanup}.sh .harness/gate-{boundaries,size}.sh .harness/adapters/node.sh; do marca $VER $M/\$f && intocado $M/\$f || exit 1; done"
t "com o conteúdo atual, não só a marca" \
  "diff <(grep -v harness-generated: $M/.claude/hooks/verify.sh) <(grep -v harness-generated: plugin/skills/install/assets/retrofit/hooks/verify.sh | sed 's/__VERSION__/$VER/g')"
t "config de fronteira gerada também migra" \
  "marca $VER $M/.dependency-cruiser.cjs && intocado $M/.dependency-cruiser.cjs"
t "o que a versão nova trouxe entra (trilha)" \
  "[ -x $M/.harness/log.sh ] && [ -x $M/.harness/stats.sh ]"
t "o editado à mão é preservado"    "grep -q 'redis-cli' $M/.claude/hooks/guard-prod.sh"
t "e continua com a marca antiga"   "marca $VA $M/.claude/hooks/guard-prod.sh"
t "o pulo é relatado (D3 → R10)" \
  "jq -e '[.pulados[] | select(startswith(\".claude/hooks/guard-prod.sh \"))] | length==1' $W/migra.f1.json"
t "o editado recebe a trilha por enxerto" \
  "jq -e '.telemetria[] | select(.hook==\"guard-prod.sh\") | .acao==\"instrumentado\"' $W/migra.f1.json"
t "e a regra local continua negando" \
  "echo '{\"tool_input\":{\"command\":\"redis-cli -h s FLUSHALL\"}}' | CLAUDE_PROJECT_DIR=$M $M/.claude/hooks/guard-prod.sh | jq -e '.hookSpecificOutput.permissionDecision==\"deny\"'"
t "comando que já existe é relatado como pulo" \
  "jq -e '[.pulados[] | select(test(\"commands/(plan|review).md\"))] | length==2' $W/migra.f1.json"
t "harness.json passa a dizer a versão nova" "jq -e '.harness_version==\"$VER\"' $M/.harness/harness.json"
t "e mantém o dono registrado (D6)" \
  "jq -e '.owner==\"Dona Antiga <antiga@exemplo>\"' $M/.harness/harness.json"
t "settings: nenhuma negação antiga saiu (A7)" \
  "jq -e -n --slurpfile a $F/harness-0.2.9-instalado/.claude/settings.json --slurpfile b $M/.claude/settings.json '((\$a[0].permissions.deny) - (\$b[0].permissions.deny)) | length==0'"
t "settings: cada hook nosso aparece uma vez só" \
  "jq -e '[.hooks[][] | .hooks[].command] | (length==4 and (unique|length)==4)' $M/.claude/settings.json"
t "settings: marca de versão nova"  "jq -e '._harness.generated==\"$VER\"' $M/.claude/settings.json"

echo "→ migração / fase 3 da versão atual por cima"
"$I/gen-config.sh" "$M" --plan "$MP" --owner "Outra Pessoa" --fase 3 > "$W/migra.f3.json" 2>/dev/null
t "CLAUDE.md raiz é nosso e intocado: reescrito" \
  "marca $VER $M/CLAUDE.md && grep -q 'harness:install $VER' $M/CLAUDE.md"
t "sem proposta ao lado: não havia conflito" "[ ! -e $M/.harness/CLAUDE.md.proposto ]"
t "módulo intocado é reescrito"     "marca $VER $M/src/cobranca/CLAUDE.md && marca $VER $M/src/faturamento/CLAUDE.md"
t "módulo editado é preservado"     "grep -q 'Utilitários puros de data e moeda' $M/src/comum/CLAUDE.md"
t "e o pulo é relatado" \
  "jq -e '[.pulados[] | select(startswith(\"src/comum/CLAUDE.md \"))] | length==1' $W/migra.f3.json"
jq -s '{pulados: (map(.pulados) | add)}' "$W/migra.f1.json" "$W/migra.f3.json" > "$W/migra.pulos.json"
t "todo arquivo que ficou na $VA foi relatado como pulo" "pulos_relatados $W/migra.pulos.json"

# Config do projeto que só cita a marca num comentário continua do projeto.
CC=$W/migra-cita; cp -a "$F/harness-0.2.9-instalado" "$CC"
printf '// nota: arquivos com harness-generated: são do plugin\nmodule.exports = {forbidden: []};\n' > "$CC/.dependency-cruiser.cjs"
cp "$CC/.dependency-cruiser.cjs" "$W/migra-cita.cfg"
"$I/gen-config.sh" "$CC" --plan "$MP" --owner x --fase 1 > "$W/migra-cita.f1.json" 2>/dev/null
t "config que só cita a marca não é tratada como nossa" "cmp -s $CC/.dependency-cruiser.cjs $W/migra-cita.cfg"
t "e o pulo é relatado" \
  "jq -e '[.pulados[] | select(startswith(\".dependency-cruiser.cjs \"))] | length==1' $W/migra-cita.f1.json"
# O mesmo vale para qualquer arquivo que write_marked escreve, não só a config.
printf '#!/bin/sh\n# copiado de um exemplo com harness-generated: no topo\nexit 0\n' > "$CC/.claude/hooks/verify.sh"
cp "$CC/.claude/hooks/verify.sh" "$W/migra-cita.verify"
"$I/gen-config.sh" "$CC" --plan "$MP" --owner x --fase 1 > "$W/migra-cita.f1b.json" 2>/dev/null
t "hook do projeto que só cita a marca não é reescrito" "cmp -s $CC/.claude/hooks/verify.sh $W/migra-cita.verify"
t "e o pulo é relatado como 'não é nosso'" \
  "jq -e '[.pulados[] | select(startswith(\".claude/hooks/verify.sh \") and test(\"não é nosso\"))] | length==1' $W/migra-cita.f1b.json"

echo "→ migração / catraca preexistente não afrouxa (V7 → R7)"
bf=$(sha256sum < "$M/.harness/baseline.json"); bs=$(sha256sum < "$M/.harness/baseline-size.json")
if [[ $rede -eq 1 ]]; then
  "$I/gen-baseline.sh" "$M" > "$W/migra.f2.json" 2>/dev/null
  t "fase 2 de novo: os dois baselines ficam iguais" \
    "[ \"\$(sha256sum < $M/.harness/baseline.json)\" = '$bf' ] && [ \"\$(sha256sum < $M/.harness/baseline-size.json)\" = '$bs' ]"
  echo 'export const solto = 1;' > "$M/src/comum/solto.js"
  t "violação nova: a fase 2 recusa"  "! $I/gen-baseline.sh $M"
  t "e o baseline de fronteira não cresce" "[ \"\$(sha256sum < $M/.harness/baseline.json)\" = '$bf' ]"
  rm -f "$M/src/comum/solto.js"
else
  s "fase 2 de novo mantém os baselines" "sem rede para o dependency-cruiser"
  s "violação nova: a fase 2 recusa" "sem rede para o dependency-cruiser"
  s "e o baseline de fronteira não cresce" "sem rede para o dependency-cruiser"
fi
# A de tamanho roda primeiro e não depende de rede.
printf 'const extra%s = 1;\n' 1 2 3 >> "$M/src/cobranca/gigante.js"
t "arquivo congelado cresceu: a fase 2 recusa" "! $I/gen-baseline.sh $M"
t "e o baseline de tamanho não afrouxa" "[ \"\$(sha256sum < $M/.harness/baseline-size.json)\" = '$bs' ]"
python3 -c "import sys; p=sys.argv[1]; l=open(p).readlines(); open(p,'w').writelines(l[:-3])" "$M/src/cobranca/gigante.js"

echo "→ migração / depois de migrado"
h1=$(find "$M" -type f -not -path '*/.harness/log/*' -exec sha256sum {} \; | sort -k2 | sha256sum)
"$I/gen-config.sh" "$M" --plan "$MP" --owner "Outra Pessoa" --fase 1 >/dev/null 2>&1
"$I/gen-config.sh" "$M" --plan "$MP" --owner "Outra Pessoa" --fase 3 >/dev/null 2>&1
h2=$(find "$M" -type f -not -path '*/.harness/log/*' -exec sha256sum {} \; | sort -k2 | sha256sum)
t "reinstalar de novo não altera nada" "[ '$h1' = '$h2' ]"
t "/harness:version não acusa mais divergência" \
  "! plugin/scripts/harness-version.sh $M | grep 'outra versão'"
unset CLAUDE_PLUGIN_ROOT
