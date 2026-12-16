#!/usr/bin/env bash
# Modo B — projeto novo. Copia o template, renomeia os módulos para o domínio
# real e instala a mesma maquinaria de catraca do modo A.
#
#   scaffold.sh <repo> --owner "<nome>" [--ceiling <modo>]
#               [--modules "shared=comum,domain=faturamento,..."]
#
# Só roda em repositório SEM código-fonte. Havendo código, é modo A — e aí vale
# a fronteira de HARNESS.md §1: instalar harness não toca código-fonte.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION="0.3.0"
tpl="$here/../assets/template"

repo=""; owner=""; ceiling="supervisionado"; mapa=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --owner) owner="$2"; shift 2 ;;
    --ceiling) ceiling="$2"; shift 2 ;;
    --modules) mapa="$2"; shift 2 ;;
    -*) echo "argumento desconhecido: $1" >&2; exit 64 ;;
    *) repo="$1"; shift ;;
  esac
done
root="$(cd "${repo:?uso: scaffold.sh <repo> --owner ...}" && pwd)"

# D6 → R6: o dono é obrigatório e não tem default.
[[ -n "$owner" ]] || { echo "FALTA O DONO (D6 → R6). Rode com --owner \"Nome <email>\"." >&2; exit 2; }
case "$ceiling" in assistido|supervisionado|autonomo) ;;
  *) echo "teto inválido: $ceiling" >&2; exit 64 ;; esac

n_src=$(find "$root" \( -name node_modules -o -name .git \) -prune -o \
  -type f \( -name '*.ts' -o -name '*.tsx' -o -name '*.js' -o -name '*.py' -o -name '*.go' \) -print 2>/dev/null | wc -l)
if [[ "$n_src" -gt 0 ]]; then
  echo "RECUSADO: $root já tem $n_src arquivo(s) de código." >&2
  echo "Scaffold escreveria por cima de trabalho existente. Isto é modo A —" >&2
  echo "use plan-install.sh + gen-config.sh, que não tocam código-fonte." >&2
  exit 1
fi

# --- cópia -----------------------------------------------------------------
copiados=(); pulados=()
while IFS= read -r rel; do
  if [[ -e "$root/$rel" ]]; then pulados+=("$rel"); continue; fi
  mkdir -p "$root/$(dirname "$rel")"
  cp -a "$tpl/$rel" "$root/$rel"
  copiados+=("$rel")
done < <(cd "$tpl" && find . -type f -printf '%P\n' | sort)

# --- renomeação dos módulos ------------------------------------------------
# C6 → R7: os nomes vêm do domínio real. É o passo que evita que o projeto
# herde o vocabulário do template e passe a vida com módulo chamado "domain".
renomeados=(); residuo="[]"
if [[ -n "$mapa" ]]; then
  IFS=',' read -ra pares <<<"$mapa"
  for par in "${pares[@]}"; do
    old="${par%%=*}"; new="${par#*=}"
    [[ -n "$old" && -n "$new" && "$old" != "$new" ]] || continue
    [[ -d "$root/modules/$old" ]] || { echo "aviso: modules/$old não existe no template; ignorado." >&2; continue; }
    mv "$root/modules/$old" "$root/modules/$new"
    # Padrões ancorados: caminho, import relativo, nome entre crases, subpasta.
    while IFS= read -r f; do
      sed -i -e "s|modules/$old\\b|modules/$new|g" \
             -e "s|\\.\\./\\.\\./$old/|../../$new/|g" \
             -e "s|\`$old\`|\`$new\`|g" \
             -e "s|\\b$old/\\(ports\\|contracts\\|src\\)\\b|$new/\\1|g" "$f"
      # Alternação de regex na config de fronteira: ^modules/(domain|data|api).
      # Sem esta passada a regra sobrevive apontando para módulo que não existe
      # mais — aparência de fronteira sem fronteira, o pior dos dois mundos.
      sed -i -e "/modules\/(/ s|\\([(|]\\)$old\\([|)]\\)|\\1$new\\2|g" "$f"
      # Prosa dos arquivos que NÓS enviamos: no template estas cinco palavras
      # só aparecem como nome de módulo, então a varredura larga é segura aqui
      # e não seria em repositório alheio. Instrução com nome velho é instrução
      # falsa (C4 → R1), e o CLAUDE.md é o primeiro lugar onde o agente olha.
      case "$f" in *.md) sed -i -e "s|\\b$old\\b|$new|g" "$f" ;; esac
    done < <(grep -rlI "$old" "$root" --exclude-dir=.git --exclude-dir=node_modules 2>/dev/null)
    renomeados+=("modules/$old → modules/$new")
  done
  # O que sobrou é prosa: o script não adivinha, a skill resolve.
  residuo=$(for par in "${pares[@]}"; do
      old="${par%%=*}"; new="${par#*=}"
      [[ "$old" != "$new" ]] || continue
      grep -rnI "\b$old\b" "$root" --exclude-dir=.git --exclude-dir=node_modules 2>/dev/null \
        | sed "s|^$root/||" | head -20
    done | jq -R . | jq -s 'map(select(length>0)) | unique')
fi

# --- maquinaria de catraca -------------------------------------------------
# Um mecanismo só nos dois modos: o gate é script, o hook é só o gatilho (P8).
# Por isso o verify.sh autocontido do template é trocado pelo dirigido por
# config — senão o repositório teria dois gates com respostas diferentes.
mkdir -p "$root/.harness/adapters"
# Os QUATRO hooks vêm dos assets de retrofit, não do template. Havia duas cópias
# divergentes de cada um, e só o verify.sh era trocado aqui: o modo B recebia um
# guard-prod de 27 linhas cuja regra de deploy casava `deploy.sh prd` literal —
# `./ops/deploy.sh --env prd` passava. Política duplicada divergiu, como sempre.
# Telemetria: mesma fonte única do modo A. Um harness que protege sem registrar
# não é auditável, e greenfield é onde a trilha nasce completa desde o dia zero.
for pair in "$here/../assets/gate/boundaries.sh:.harness/gate-boundaries.sh" \
            "$here/../assets/gate/size.sh:.harness/gate-size.sh" \
            "$here/../assets/gate/tests-count.sh:.harness/gate-tests-count.sh" \
            "$here/../assets/telemetry/log.sh:.harness/log.sh" \
            "$here/../assets/telemetry/stats.sh:.harness/stats.sh" \
            "$here/adapters/node.sh:.harness/adapters/node.sh" \
            "$here/../assets/retrofit/hooks/on-edit.sh:.claude/hooks/on-edit.sh" \
            "$here/../assets/retrofit/hooks/verify.sh:.claude/hooks/verify.sh" \
            "$here/../assets/retrofit/hooks/guard-prod.sh:.claude/hooks/guard-prod.sh" \
            "$here/../assets/retrofit/hooks/cleanup.sh:.claude/hooks/cleanup.sh"; do
  src="${pair%%:*}"; dst="${pair#*:}"
  # mkdir antes do redirect: os hooks já não vêm do template, então
  # .claude/hooks/ pode não existir — e `>` para diretório ausente falha calado.
  mkdir -p "$(dirname "$root/$dst")"
  # A marca é reposta, não só removida. Sem ela o gen-config de uma versão
  # futura classifica o arquivo como "existe e não é nosso" e o manda para
  # `pulados` — ou seja, repositório criado pelo modo B nunca receberia
  # atualização de hook ou de gate (D3 → R10). O hash é do corpo sem a linha de
  # marca, igual ao que o gen-config calcula, senão os dois discordariam.
  corpo=$(grep -v 'harness-generated:' "$src" | sed "s/__VERSION__/$VERSION/g")
  sha=$(printf '%s\n' "$corpo" | sha256sum | cut -c1-16)
  primeira=$(head -1 <<<"$corpo")
  if [[ "$primeira" == '#!'* ]]; then
    # Shebang tem de continuar na primeira linha do arquivo.
    { printf '%s\n' "$primeira"
      printf '# harness-generated: %s sha=%s\n' "$VERSION" "$sha"
      tail -n +2 <<<"$corpo"; } > "$root/$dst"
  else
    { printf '# harness-generated: %s sha=%s\n' "$VERSION" "$sha"
      printf '%s\n' "$corpo"; } > "$root/$dst"
  fi
  chmod +x "$root/$dst"
done
echo '[]' > "$root/.harness/baseline.json"
echo '{}' > "$root/.harness/baseline-size.json"
echo '{}' > "$root/.harness/baseline-tests.json"

# Subagentes: a MESMA fonte do modo A (gen-agents.sh), DEPOIS da renomeação —
# os módulos são lidos do disco, com o nome do domínio — e ANTES dos comandos,
# porque o /review só delega ao `architect` se ele já estiver instalado.
agentes=()
while IFS= read -r m; do agentes+=(--modulo "$m"); done \
  < <(cd "$root" && find modules -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort)
if ags=$("$here/gen-agents.sh" "$root" "${agentes[@]+"${agentes[@]}"}" \
      --gate "./.harness/gate-boundaries.sh" --config ".dependency-cruiser.js"); then
  mapfile -t _e < <(jq -r '.escritos[]' <<<"$ags"); copiados+=("${_e[@]+"${_e[@]}"}")
  mapfile -t _p < <(jq -r '.pulados[]' <<<"$ags");  pulados+=("${_p[@]+"${_p[@]}"}")
else
  echo "AVISO: gen-agents.sh falhou; .claude/agents/ ficou vazio." >&2
fi

# Comandos: a MESMA fonte do modo A (gen-commands.sh). O template não tem cópia
# própria de /plan, /review, /stats nem /ship, e não vai ganhar: foi assim que o
# /plan do modo B ficou sem a família E e o /ship sem o gate de tamanho. Roda
# DEPOIS do gen-agents.sh porque o /review depende do estado — o subagente
# `architect` já está no disco, então a delegação entra.
# A lista do /ship é o que o template declara no package.json, os dois gates
# incluídos. `pnpm boundaries`/`pnpm size` seriam o mesmo gate por outro nome;
# citamos o script, como no modo A, para os dois /ship lerem igual.
if cmds=$("$here/gen-commands.sh" "$root" --versao "$VERSION" \
      --verificado "pnpm typecheck" --verificado "pnpm lint" \
      --verificado ".harness/gate-boundaries.sh" --verificado ".harness/gate-size.sh" \
      --verificado ".harness/gate-tests-count.sh" \
      --verificado "pnpm test"); then
  mapfile -t _e < <(jq -r '.escritos[]' <<<"$cmds"); copiados+=("${_e[@]+"${_e[@]}"}")
  mapfile -t _p < <(jq -r '.pulados[]' <<<"$cmds");  pulados+=("${_p[@]+"${_p[@]}"}")
else
  echo "AVISO: gen-commands.sh falhou; .claude/commands/ ficou incompleto." >&2
fi

# A trilha se ignora de dentro de `.harness/`, e não pela raiz: o `.gitignore`
# da raiz não está na fronteira de escrita de HARNESS.md §1. Mesmo mecanismo do
# modo A, um lugar só.
mkdir -p "$root/.harness/log"
printf '# trilha de telemetria do harness: local, nunca versionada.\n*\n!.gitignore\n' \
  > "$root/.harness/log/.gitignore"
copiados+=(".harness/log/.gitignore")

# O CLAUDE.md do template não cita `./.harness/stats.sh`: lá o caminho ainda não
# existe, e comando citado que não existe é instrução falsa (C4 → R1). A linha
# entra aqui, depois de o leitor estar no disco.
if [[ -f "$root/CLAUDE.md" ]] && ! grep -q 'harness/stats.sh' "$root/CLAUDE.md"; then
  sed -i 's|^- `./ops/investigate.sh stg|- `./.harness/stats.sh` — o que o harness barrou, reprovou e congelou\n- `./ops/investigate.sh stg|' \
    "$root/CLAUDE.md"
fi

bcfg=".dependency-cruiser.js"
# Em projeto novo o baseline nasce vazio, e aí o teto de tamanho age como
# limite absoluto — que é o que se pode exigir de greenfield sem custo nenhum.
# Em legado o mesmo número vira catraca. Um só mecanismo, dois regimes.
# Teto, extensões e exclusões vêm do gate, como no modo A. O template é
# TypeScript, mas restringir as extensões aqui faria um .py dentro de modules/
# passar sem ser medido — divergência de política por conveniência.
sz=$("$root/.harness/gate-size.sh" --defaults)
jq -n --arg v "$VERSION" --arg o "$owner" --arg c "$ceiling" --arg bc "$bcfg" \
      --argjson sz "$sz" '
  { harness_version: $v, owner: $o, autonomy_ceiling: $c, anti_loop_tries: 3,
    telemetry: {enabled: true, retention_months: 6},
    formatter: "npx --no-install prettier --write",
    boundary: { adapter: "node", config: $bc, targets: ["modules"] },
    size: ($sz + {targets: ["modules"]}),
    tests: {targets: ["."]},
    gates: { boundaries: true, size: true, tests_count: true,
             lint: "pnpm lint", typecheck: "pnpm typecheck" } }' \
  > "$root/.harness/harness.json"

# A6/A8 → R5: teto sustentado por permissão. O template já traz o allow/deny da
# stack; acrescentamos o gate e, se o teto for mais restritivo, mais negações.
if [[ -f "$root/.claude/settings.json" ]]; then
  extra='[]'
  [[ "$ceiling" == assistido ]] && extra='["Bash(git commit*)","Bash(git push*)"]'
  jq --argjson x "$extra" '
    .permissions.allow = ((.permissions.allow // [])
      + ["Bash(./.harness/gate-boundaries.sh:*)","Bash(./.harness/gate-size.sh:*)",
         "Bash(./.harness/gate-tests-count.sh:*)",
         "Bash(./.harness/stats.sh:*)"] | unique)
    | .permissions.deny = ((.permissions.deny // []) + $x | unique)
    | ._harness = {generated: "'"$VERSION"'"}' \
    "$root/.claude/settings.json" > "$root/.claude/settings.json.tmp" \
    && mv "$root/.claude/settings.json.tmp" "$root/.claude/settings.json" \
    || { rm -f "$root/.claude/settings.json.tmp"
         echo "AVISO: não foi possível acrescentar as permissões do gate a" >&2
         echo ".claude/settings.json. O arquivo do template ficou como estava —" >&2
         echo "confira permissions.allow à mão antes de usar (A8 → R5)." >&2; }
fi

jq -n --argjson c "$(printf '%s\n' "${copiados[@]+"${copiados[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" \
      --argjson p "$(printf '%s\n' "${pulados[@]+"${pulados[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" \
      --argjson r "$(printf '%s\n' "${renomeados[@]+"${renomeados[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" \
      --argjson res "$residuo" --arg v "$VERSION" '
  { modo: "scaffold", versao: $v, copiados: ($c | length), pulados: $p, renomeados: $r,
    residuo_de_prosa: $res,
    proximo_passo: "rode smoke-test.sh: gate que nunca reprovou não é gate (V9 → R3)" }'
