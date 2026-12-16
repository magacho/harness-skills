#!/usr/bin/env bash
# Caso: o subagente `architect` é instalado nos dois modos, de uma fonte só, com
# a fronteira do repositório real e não a do template (#4).

legado_instalado agA
AA=$W/agA/.claude/agents/architect.md
mkdir -p "$W/agB"
$I/scaffold.sh "$W/agB" --owner "Dona Eval <eval@exemplo>" \
  --modules "data=persistencia,domain=faturamento" > /dev/null 2>&1
AB=$W/agB/.claude/agents/architect.md

echo "→ agentes: o architect existe nos dois modos"
t "modo A instala .claude/agents/architect.md" "[ -f $AA ]"
t "modo B instala .claude/agents/architect.md" "[ -f $AB ]"
t "e o relatório do modo A diz que escreveu" \
  "jq -e '.escritos | index(\".claude/agents/architect.md\")' $W/agA.f1.json"
t "uma fonte só: o template não tem cópia própria" \
  "[ -z \"\$(find $T -path '*agents/*')\" ]"

echo "→ agentes: a fronteira é a do repositório, não a do template (C6, P7 → R7)"
for m in $(jq -r '.modulos[]' $W/agA.plan.json); do
  t "modo A cita o módulo real $m" "grep -qF '\`$m\`' $AA"
done
t "modo A não herda vocabulário do template" \
  "! grep -qE 'modules/(data|domain|api|web|shared)|api/contracts|\\.dependency-cruiser\\.js\\b' $AA"
t "modo A aponta a REGRA para a config real de fronteira" \
  "grep -qF \"\$(jq -r '.boundary.config' $W/agA.plan.json)\" $AA"
t "modo B usa os nomes renomeados" \
  "grep -qF '\`modules/persistencia\`' $AB && grep -qF '\`modules/faturamento\`' $AB"
t "e não sobra o nome velho" "! grep -qE 'modules/(data|domain)\\b' $AB"
t "nenhum placeholder vaza" "! grep -q '{{' $AA $AB"

echo "→ agentes: read-only por permissão, propõe e declara o que não repete (G2, G3, G6)"
for a in $AA $AB; do
  m=$(basename "$(dirname "$(dirname "$(dirname "$a")")")")
  t "$m: ferramentas sem escrita nem shell" \
    "grep -qx 'tools: Read, Grep, Glob' $a"
  t "$m: declara o que não repete" "grep -q 'NÃO repete' $a && grep -q 'gate-boundaries.sh' $a"
  t "$m: nunca emenda o harness" "grep -q 'nunca são editados por você' $a"
done

echo "→ agentes: sem adaptador de fronteira, o agente diz que o ciclo é dele"
mkdir -p "$W/agC"
$I/gen-agents.sh "$W/agC" > /dev/null 2>&1
t "não cita gate que não existe (C4)" "! grep -q 'gate-boundaries' $W/agC/.claude/agents/architect.md"
t "não inventa módulo" "grep -q 'não identificou módulos' $W/agC/.claude/agents/architect.md"

echo "→ agentes: agente do projeto continua mandando"
mkdir -p "$W/agD/.claude/agents"
echo 'meu arquiteto' > "$W/agD/.claude/agents/architect.md"
$I/gen-agents.sh "$W/agD" > "$W/agD.json" 2>/dev/null
t "architect.md existente não é sobrescrito" "grep -qx 'meu arquiteto' $W/agD/.claude/agents/architect.md"
t "e o pulo é relatado" "jq -e '.pulados | any(test(\"architect.md\"))' $W/agD.json"

echo "→ agentes: marca de versão, atualização e manifesto (D3 → R10)"
t "o plano declara o agente entre os arquivos da fase 1" \
  "grep -qF '.claude/agents/architect.md' $W/agA.plan.json"
t "o agente leva marca harness-generated logo após o frontmatter" \
  "awk '/^---\$/ && ++n==2 {getline; exit !(\$0 ~ /harness-generated: /)}' $AA"
t "sem model fixo: o projeto escolhe o custo" "! grep -q '^model:' $AA"
mkdir -p "$W/agF"
$I/gen-agents.sh "$W/agF" > /dev/null 2>&1
$I/gen-agents.sh "$W/agF" > "$W/agF.json" 2>/dev/null
t "reinstalar atualiza o agente nosso e intocado" \
  "jq -e '.escritos | index(\".claude/agents/architect.md\")' $W/agF.json"
echo '- regra local' >> "$W/agF/.claude/agents/architect.md"
$I/gen-agents.sh "$W/agF" > "$W/agF2.json" 2>/dev/null
t "editado à mão depois de gerado, é preservado" \
  "grep -qx -- '- regra local' $W/agF/.claude/agents/architect.md"
t "e o pulo diz por quê" "jq -e '.pulados | any(test(\"customização preservada\"))' $W/agF2.json"

echo "→ agentes: citar subagente inexistente é instrução falsa (C4 → R1)"
t "instalado, o check-claims aceita a delegação do /review" \
  "{ $A/check-claims.sh $W/agA || true; } | grep -q 'OK    subagente architect'"
rm -f "$AA"
t "sem o agente, a mesma delegação reprova" "! $A/check-claims.sh $W/agA"
t "e diz qual agente falta" "{ $A/check-claims.sh $W/agA || true; } | grep -q 'FALSA subagente architect'"
mkdir -p "$W/agE/.claude/commands"
printf 'Delegue ao subagente `Explore`.\n' > "$W/agE/.claude/commands/x.md"
t "agente embutido do Claude Code não é falso" "$A/check-claims.sh $W/agE"
