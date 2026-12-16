#!/usr/bin/env bash
# Planeja a instalação. READ-ONLY: não escreve um byte no repositório alvo.
#
# É o "mostre o que vai escrever e espere meu ok". A skill nunca chama
# gen-config.sh sem antes exibir a saída daqui.
#
#   plan-install.sh <repo> [--executar-gates]  → JSON
#
# Sem --executar-gates o plano NÃO roda lint nem typecheck do projeto: rodar é
# executar código do repositório — alheio, em retrofit — e um `tsc` incremental
# escreve `.tsbuildinfo`. Os comandos achados saem como `nao-executado`, a
# pendência diz isso, e a skill pede o ok antes de chamar de novo com a flag
# (decisão do dono, #12).
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
detect="$here/../../audit/scripts/detect-stack.sh"
executar=0; pos=()
for a in "$@"; do
  case "$a" in
    --executar-gates) executar=1 ;;
    -*) echo "argumento desconhecido: $a" >&2; exit 64 ;;
    *) pos+=("$a") ;;
  esac
done
root="${pos[0]:-.}"
root="$(cd "$root" 2>/dev/null && pwd)" || { echo "repo inexistente: ${pos[0]:-.}" >&2; exit 1; }

# Detecção vem do harness:audit — uma implementação só (não reimplementar).
if [[ -x "$detect" ]]; then
  stackjson=$("$detect" "$root")
else
  echo "plan-install: $detect ausente; a detecção é do harness:audit." >&2
  exit 1
fi
stack=$(jq -r '.stack' <<<"$stackjson")
adapter_raw=$(jq -r '.boundary_adapter' <<<"$stackjson")

# Enumeração de arquivo-fonte vem do gate de tamanho, o único lugar do harness
# que decide o que é código e o que é artefato de build. Havia aqui uma segunda
# lista de poda, sem `.next`, `coverage`, `out` e `target`: o plano contava
# artefato como código-fonte, e acusava god file em `.next/`. O mesmo repositório
# tinha duas respostas, e a errada era a que a pessoa lia antes de decidir.
GATE_SIZE="$here/../assets/gate/size.sh"
[[ -x "$GATE_SIZE" ]] || { echo "plan-install: $GATE_SIZE ausente — a medição é dele." >&2; exit 1; }
srcfiles() { "$GATE_SIZE" --measure --root "$root" | cut -f2-; }
n_src=$(srcfiles | wc -l | tr -d ' ')

# ---------------------------------------------------------------- modo
# Modo B (scaffold) só quando NÃO há código-fonte. Havendo código, é modo A por
# definição — e aí vale integralmente a fronteira de HARNESS.md §1: instalar
# harness não toca código-fonte.
if [[ $n_src -eq 0 ]]; then modo="scaffold"; else modo="retrofit"; fi

# ---------------------------------------------------- merece harness?
# Nem todo repositório merece. Script de uso único e protótipo descartável
# pagam a cerimônia e não recebem nada (PLAN.md §7, eval negativo).
razoes=(); merece=true
# Teste é subconjunto do que o gate reconhece como fonte: mesma poda, por
# construção. Antes contava snapshot em `coverage/` como arquivo de teste.
n_test=$(srcfiles | grep -icE '(^|/)[^/]*(test|spec)[^/]*$' || true)
has_ci=$(jq -r '.ci' <<<"$stackjson")
# Só conta commits se $root for a raiz de um repositório — senão estaríamos
# lendo o histórico do repositório de cima e reportando número falso.
n_commits=0
[[ "$(git -C "$root" rev-parse --show-toplevel 2>/dev/null)" == "$root" ]] \
  && n_commits=$(git -C "$root" rev-list --count HEAD 2>/dev/null || echo 0)
base=$(basename "$root")

if [[ $modo == retrofit && $n_src -le 3 && $n_test -eq 0 && $has_ci == false ]]; then
  merece=false
  razoes+=("$n_src arquivo(s) de código, nenhum teste, nenhum CI — cabe inteiro em um contexto")
fi
if [[ "$base" =~ (spike|poc|proto|prototipo|prototype|scratch|sandbox|throwaway|descartavel|rascunho|tmp|temp)([-_.]|$) ]]; then
  merece=false
  razoes+=("o nome do repositório ('$base') anuncia trabalho descartável")
fi
if [[ $modo == retrofit && $n_src -eq 1 ]]; then
  merece=false
  razoes+=("um único arquivo de código: harness custaria mais que o artefato")
fi
if [[ "$merece" == true ]]; then
  if [[ $modo == scaffold ]]; then
    razoes+=("repositório novo: o harness nasce junto com o código, que é quando custa menos")
  else
    razoes+=("$n_src arquivo(s) de código, $n_test de teste, CI=$has_ci — volume justifica a cerimônia")
  fi
fi

# ------------------------------------------------------------- módulos
# Módulos e alvos vêm do harness:audit, como a detecção de stack: o audit e o
# plano tinham cada um o seu laço, e os dois paravam no primeiro diretório-pai
# que casava — num monorepo com packages/ e apps/, apps/ ficava fora de tudo.
MODTARGETS="$here/../../audit/scripts/module-targets.sh"
[[ -x "$MODTARGETS" ]] || { echo "plan-install: $MODTARGETS ausente — a detecção é do harness:audit." >&2; exit 1; }
modjson=$("$MODTARGETS" "$root") || { echo "plan-install: module-targets falhou." >&2; exit 1; }
mapfile -t modulos < <(jq -r '.modulos[]' <<<"$modjson")
mapfile -t alvos < <(jq -r '.alvos[]' <<<"$modjson")
[[ ${#alvos[@]} -eq 0 && $modo == retrofit ]] && alvos+=(".")

# ------------------------------------------------------ gates que passam hoje
# Só entra no gate o que já passa. Ligar gate que reprova trabalho legítimo é o
# modo de fracasso nº 1 do INTENT — e um gate desligado é pior que nenhum.
# O nome do script varia: `test:typecheck` (excalidraw), `typecheck-packages`
# (trpc). Procurar só `typecheck` deixava o gate de fora sem dizer nada (#12).
# Primeiro o nome exato; depois as variações comuns, na ordem.
# O nome vem de chave do package.json alheio e acaba virando comando do gate:
# só passa nome sem nada que o shell interprete (revisão do PR 38).
acha_script() {  # $1 = lint|typecheck → nome do script, ou vazio
  [[ -f "$root/package.json" ]] || return 0
  local tipo="$1"
  if [[ "$tipo" == lint ]]; then
    jq -r '.scripts // {} | keys as $k
      | (["lint"] | map(select(. as $n | $k | index($n)))) | first // empty' "$root/package.json" 2>/dev/null
  else
    jq -r '.scripts // {} | keys as $k
      | ( (["typecheck","type-check","check-types","typecheck:all","types","tsc"] | map(select(. as $n | $k | index($n))))
        + ($k | map(select(test("(^|:)type-?check$|^typecheck[-:]|^check:types$"))) ) )
      | map(select(test("^[A-Za-z0-9:._-]+$"))) | first // empty' "$root/package.json" 2>/dev/null
  fi
}
gate_status() {  # $1 = lint|typecheck
  local tipo="$1" nome cmd=""
  [[ -f "$root/package.json" ]] || { echo "ausente|"; return; }
  nome=$(acha_script "$tipo")
  [[ -n "$nome" ]] || { echo "ausente|"; return; }
  cmd=$(jq -r --arg n "$nome" '.scripts[$n] // empty' "$root/package.json" 2>/dev/null)
  # Script que corrige escreve em disco: não executamos para descobrir (V6).
  if grep -qE '(--fix|--write)' <<<"$cmd"; then echo "escreve|$nome"; return; fi
  local pm; pm=$(jq -r '.package_manager' <<<"$stackjson")
  [[ "$pm" == unknown || "$pm" == go || "$pm" == uv || "$pm" == poetry ]] && pm=npm
  local run="$pm run $nome"
  [[ $executar -eq 1 ]] || { echo "nao-executado|$run"; return; }
  if (cd "$root" && "$pm" run "$nome" >/dev/null 2>&1); then echo "verde|$run"; else echo "vermelho|$run"; fi
}
IFS='|' read -r lint_st lint_cmd <<<"$(gate_status lint)"
IFS='|' read -r tc_st tc_cmd <<<"$(gate_status typecheck)"

# Formatador: só o que o repositório já escolheu.
formatter=""
if [[ -f "$root/package.json" ]] && jq -e '.devDependencies.prettier // .dependencies.prettier' "$root/package.json" >/dev/null 2>&1; then
  formatter="npx --no-install prettier --write"
fi

# --------------------------------------------------- catraca de tamanho
# O teto é o mesmo para todo mundo; o que varia é quanto do repositório já
# passou dele. Esse número aparece no plano ANTES de qualquer escrita, porque é
# ele que a pessoa precisa ver para decidir (R10): 3 arquivos acima do teto é
# uma tarde de trabalho, 300 é uma decisão de roadmap — e nos dois casos a
# catraca congela e para a decadência hoje (V10 → R4,R7).
# Teto, extensões e exclusões canônicos vêm do gate: três cópias divergiram uma
# vez e não vão divergir de novo.
size_def=$("$GATE_SIZE" --defaults)
SIZE_TETO=$(jq -r '.ceiling' <<<"$size_def")

# E a medição roda sobre os MESMOS alvos que o gate vai vigiar depois. Varrer a
# raiz aqui e `targets` lá é como o plano acusava 4 god files num repositório
# que não tinha nenhum.
grandes=$("$GATE_SIZE" --measure --root "$root" \
            --targets "$(IFS=,; echo "${alvos[*]:-.}")" \
          | awk -F'\t' -v c="$SIZE_TETO" '$1 > c' | sort -rn)
n_grandes=$(printf '%s' "$grandes" | grep -c . || true)
maior_n=0; maior_arq=""
if [[ "$n_grandes" -gt 0 ]]; then
  maior_n=$(head -1 <<<"$grandes" | cut -f1)
  maior_arq=$(head -1 <<<"$grandes" | cut -f2-)
fi

# ------------------------------------------------------------- adaptador
adapter=null; adapter_reason=""; bcfg=""
case "$adapter_raw" in
  dependency-cruiser) adapter='"node"'; bcfg=".dependency-cruiser.cjs"
    [[ -f "$root/.dependency-cruiser.js" ]] && bcfg=".dependency-cruiser.js" ;;
  unsupported:*) adapter_reason="stack $stack: gate de fronteira não implementado (${adapter_raw#unsupported:})" ;;
  *) adapter_reason="stack $stack: nenhum adaptador de fronteira conhecido" ;;
esac

# ------------------------------------------------------------ manifesto
# Status por arquivo. 'manual' nunca é sobrescrito (D3 → R10).
st() {
  local p="$root/$1"
  if [[ ! -e "$p" ]]; then echo novo
  elif grep -q 'harness-generated:' "$p" 2>/dev/null; then echo gerado
  else echo manual; fi
}
manifesto=$(jq -n '[]')
add() { manifesto=$(jq -n --argjson m "$manifesto" --arg c "$1" --arg f "$2" --arg s "$(st "$1")" \
          '$m + [{caminho:$c, fase:$f, status:$s}]'); }

if [[ $modo == scaffold ]]; then
  add "CLAUDE.md" scaffold; add ".dependency-cruiser.js" scaffold
  add "eslint.config.js" scaffold
  add ".claude/settings.json" scaffold; add "modules/" scaffold
  add "ops/" scaffold; add "docs/adr/" scaffold
  add ".harness/harness.json" scaffold
else
  for f in .claude/hooks/on-edit.sh .claude/hooks/verify.sh .claude/hooks/guard-prod.sh \
           .claude/hooks/cleanup.sh .claude/agents/architect.md \
           .claude/commands/plan.md .claude/commands/review.md \
           .claude/commands/ship.md .claude/settings.json .harness/harness.json \
           .harness/gate-boundaries.sh .harness/gate-size.sh .harness/gate-tests-count.sh; do add "$f" 1; done
  [[ $adapter != null ]] && { add ".harness/adapters/node.sh" 1; add "$bcfg" 1; }
  [[ $adapter != null ]] && add ".harness/baseline.json" 2
  add ".harness/baseline-size.json" 2
  add ".harness/baseline-tests.json" 2
  add "CLAUDE.md" 3
  for m in "${modulos[@]}"; do add "$m/CLAUDE.md" 3; done
fi

# ------------------------------------------------------------ pendências
pend=()
[[ -f "$root/ops/investigate.sh" ]] || pend+=("A3 → R5: não há script de investigação read-only. O harness instala sem ele; escreva um para a sua stack e o gate de conformidade fecha.")
# Workspace sem os links em node_modules/ já não é pendência: o adaptador mapeia
# import por nome de pacote (@escopo/pacote) para o diretório do pacote pelo nome
# do package.json, e a aresta entra no grafo sem instalar nada (decisão do #12).
[[ $adapter == null ]] && pend+=("D4 → R10: $adapter_reason. Todo o resto instala; o gate de fronteira NÃO fica disponível. A catraca de TAMANHO não depende de adaptador e fica ativa mesmo assim.")
[[ $n_grandes -gt 0 ]] && pend+=("V10 → R4: $n_grandes arquivo(s) já passam de $SIZE_TETO linhas (o maior: $maior_arq, $maior_n). Entram no baseline e param de crescer; reduzi-los é trabalho à parte, nunca requisito da instalação.")
[[ "$lint_st" == vermelho ]] && pend+=("lint reprova hoje ($lint_cmd). Fica FORA do gate de turno — ligá-lo reprovaria trabalho legítimo. Verde o lint e ligue depois.")
[[ "$tc_st" == vermelho ]] && pend+=("typecheck reprova hoje ($tc_cmd). Fica FORA do gate de turno pelo mesmo motivo.")
[[ "$lint_st" == escreve ]] && pend+=("o script 'lint' corrige em disco (--fix/--write). Não entra no gate em lote (V6 → R2).")
[[ "$tc_st" == escreve ]] && pend+=("o script 'typecheck' escreve em disco. Não entra no gate em lote (V6 → R2).")
nao_exec=()
[[ "$lint_st" == nao-executado ]] && nao_exec+=("$lint_cmd")
[[ "$tc_st" == nao-executado ]] && nao_exec+=("$tc_cmd")
if [[ ${#nao_exec[@]} -gt 0 ]]; then
  pend+=("NÃO EXECUTADO: $(printf '%s, ' "${nao_exec[@]}" | sed 's/, $//'). O plano não roda código do projeto sem ok. Peça o ok e rode o plano de novo com --executar-gates; sem isso eles ficam FORA do gate de turno, porque não se sabe se passam hoje.")
fi
# Ausência de typecheck em projeto TypeScript é dita, não silenciada (#12).
if [[ "$tc_st" == ausente ]] && jq -e '.stack == "node-ts"' <<<"$stackjson" >/dev/null 2>&1; then
  pend+=("projeto TypeScript sem script de typecheck reconhecido (procurados: typecheck, type-check, check-types, *:typecheck, typecheck-*). O gate de turno fica sem typecheck. Se o projeto tem um com outro nome, ele pode ser ligado à mão em gates.typecheck no .harness/harness.json.")
fi
# Instrução de outra ferramenta (ADR 0003): a instalação não converte, não
# importa e não apaga. Diz em voz alta o que a escrita do CLAUDE.md muda.
while IFS=$'\t' read -r of_arq of_ferr of_rel; do
  case "$of_rel" in
    substitui-claude-md)
      pend+=("ADR 0003: $of_arq é hoje o que o Claude Code lê, porque não há CLAUDE.md. A fase 3 cria um CLAUDE.md e o $of_arq DEIXA DE SER LIDO pelo Claude — o comportamento muda sem nenhum aviso no repositório. Antes de confirmar, decida com a pessoa: o CLAUDE.md gerado importa @$of_arq, ou o conteúdo é reconciliado à mão. O $of_arq não é tocado.") ;;
    paralelo)
      pend+=("ADR 0003: $of_arq ($of_ferr) é instrução paralela — outra ferramenta lê, o Claude não. A instalação não o toca. Contradição entre ele e o CLAUDE.md faz o mesmo código obedecer a duas regras: o audit mostra onde, e consolidar é decisão da pessoa.") ;;
  esac
done < <(jq -r '.instrucoes_de_outras_ferramentas[]? | [.arquivo, .ferramenta, .relacao] | @tsv' <<<"$stackjson")

# D1 → R8: o harness vive no repositório para que quem clona receba o mesmo
# comportamento. Com .claude/ no .gitignore, hooks e permissões ficam só na
# máquina de quem instalou — e a instalação diria "escrito" do mesmo jeito.
# Visto em 2 de 6 repositórios de terceiro (#12).
if jq -e '.harness.claude_dir_ignorado_pelo_git == true' <<<"$stackjson" >/dev/null 2>&1; then
  pend+=("D1 → R8: o .gitignore deste repositório ignora .claude/. Hooks, permissões e comandos serão escritos mas NÃO versionados: a dupla trava de produção existirá só nesta máquina. Libere ao menos .claude/settings.json, .claude/hooks/ e .claude/commands/ no .gitignore (ex.: '!.claude/settings.json') antes de considerar a instalação entregue.")
fi

# D4 → R10: os gates vigiam os alvos, não a raiz. Código fora deles — o app ao
# lado de packages/, os adapters ao lado de src/ — fica sem catraca nenhuma, e
# isso tem de ser dito antes de instalar, não descoberto depois (#12).
if [[ ${#alvos[@]} -gt 0 && "${alvos[0]}" != "." ]]; then
  fora=$("$GATE_SIZE" --measure --root "$root" | cut -f2- | awk -F/ 'NF>1{print $1}' \
         | grep -vxF -f <(printf '%s\n' "${alvos[@]}") | sort | uniq -c | sort -rn \
         | awk '{printf "%s%s (%s)", (NR>1?", ":""), $2, $1}')
  [[ -n "$fora" ]] && pend+=("D4 → R10: os gates de fronteira e de tamanho vigiam só ${alvos[*]}. Fica de fora, com código: $fora. Se algum desses é código de produto, acrescente-o a boundary.targets e size.targets em .harness/harness.json e regere o baseline.")
fi

jq -n \
  --argjson stack "$stackjson" \
  --arg modo "$modo" \
  --argjson merece "$merece" \
  --argjson razoes "$(printf '%s\n' "${razoes[@]}" | jq -R . | jq -s .)" \
  --argjson modulos "$(printf '%s\n' "${modulos[@]+"${modulos[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" \
  --argjson alvos "$(printf '%s\n' "${alvos[@]+"${alvos[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" \
  --argjson adapter "$adapter" \
  --arg adapter_reason "$adapter_reason" \
  --arg bcfg "$bcfg" \
  --arg lint_st "$lint_st" --arg lint_cmd "$lint_cmd" \
  --arg tc_st "$tc_st" --arg tc_cmd "$tc_cmd" \
  --arg formatter "$formatter" \
  --argjson size_def "$size_def" \
  --argjson n_grandes "$n_grandes" \
  --arg maior_arq "$maior_arq" --argjson maior_n "$maior_n" \
  --argjson n_src "$n_src" --argjson n_test "$n_test" --argjson n_commits "${n_commits:-0}" \
  --argjson manifesto "$manifesto" \
  --argjson pendencias "$(printf '%s\n' "${pend[@]+"${pend[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" \
  '{
     modo: $modo,
     merece_harness: { veredito: $merece, razoes: $razoes },
     repo: ($stack + {arquivos_de_codigo: $n_src, arquivos_de_teste: $n_test, commits: $n_commits}),
     modulos: $modulos,
     boundary: { adapter: $adapter, reason: $adapter_reason, config: $bcfg, targets: $alvos },
     gates_hoje: { lint: {estado:$lint_st, comando:$lint_cmd}, typecheck: {estado:$tc_st, comando:$tc_cmd} },
     formatter: $formatter,
     size: { ceiling: $size_def.ceiling, targets: $alvos,
             extensions: $size_def.extensions, exclude: $size_def.exclude,
             acima_do_teto: $n_grandes,
             maior: (if $maior_arq == "" then null
                     else {arquivo: $maior_arq, linhas: $maior_n} end) },
     manifesto: $manifesto,
     pendencias: $pendencias
   }'
