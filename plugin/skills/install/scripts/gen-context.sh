#!/usr/bin/env bash
# Fase 3 do gen-config.sh: descreve o contexto do repositório num CLAUDE.md
# hierárquico — raiz enxuta + um CLAUDE.md por módulo EXISTENTE.
#
# Não é porta de entrada. A interface pública continua sendo
#   gen-config.sh <repo> --plan <plan.json> --owner "<nome>" --fase 3
# e é o gen-config.sh que SOURCE este arquivo. A divisão é por responsabilidade:
# lá se instala a maquinaria; aqui se descreve o contexto. O que os dois
# compartilham (leitura do plano, dono e teto já registrados, escrita marcada,
# relatório) fica lá, num lugar só.
#
# Contrato com quem faz o source: root, plan, VERSION, owner, ceiling, adapter,
# bcfg, targets, modulos, size_cfg, tc_cmd, lint_cmd, write_marked, escritos e
# pulados já definidos.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  echo "gen-context.sh não roda sozinho: use gen-config.sh <repo> --plan <json> --owner <nome> --fase 3" >&2
  exit 64
fi

gerar_contexto() {
  nome=$(basename "$root")
  stack=$(jq -r '.repo.stack' "$plan")

  # Grafo real, para descrever o que cada módulo HOJE importa. Descritivo,
  # nunca prescritivo (P7/C6 → R7): não comparamos com template nenhum.
  graph="{}"; graph_ok=0
  # Pacote de workspace importado pelo NOME (`@acme/core`) só resolve para o
  # diretório com os links instalados, e às vezes nem assim (condição de export
  # própria). Sem resolver, a ferramenta registra o especificador cru e o módulo
  # saía descrito como "não importa nenhum outro módulo" — afirmação falsa
  # escrita pelo próprio instalador, vista num monorepo pnpm real (#12). O nome
  # de cada módulo vem do package.json dele; casa por nome ou nome/subcaminho.
  ws="{}"
  for m in ${modulos[@]+"${modulos[@]}"}; do
    n=$(jq -r '.name // empty' "$root/$m/package.json" 2>/dev/null) || n=""
    [[ -n "$n" ]] && ws=$(jq --arg n "$n" --arg m "$m" '. + {($n): $m}' <<<"$ws")
  done
  if [[ -n "$adapter" && -f "$root/$bcfg" && ${#targets[@]} -gt 0 ]]; then
    raw=$("$root/.harness/adapters/$adapter.sh" run "$root" "$bcfg" "${targets[@]}" 2>/dev/null) \
      && graph=$(jq --argjson ws "$ws" --argjson mods "$(printf '%s\n' "${modulos[@]+"${modulos[@]}"}" | jq -R . | jq -s 'map(select(length>0))')" '
        def owner($p): ($mods | map(select(. as $mod | $p | startswith($mod + "/"))) | first // null);
        def wsowner($s): ($ws | to_entries | map(select(. as $e | $s == $e.key or ($s | startswith($e.key + "/")))) | first | .value // null);
        [ .modules[]? | . as $m | ($m.dependencies // [])[]
          | { de: owner($m.source), para: (owner(.resolved) // wsowner(.module)) } ]
        | map(select(.de != null and .para != null and .de != .para))
        | group_by(.de) | map({key: .[0].de, value: (map(.para) | unique)}) | from_entries' <<<"$raw" 2>/dev/null) \
      && graph_ok=1 || graph="{}"
  fi

  {
    echo "# $nome"
    echo
    echo "$stack. Instalado por harness:install $VERSION — teto de autonomia:"
    echo "\`$ceiling\`, dono: $owner (\`.harness/harness.json\`)."
    echo
    echo "## Comandos"
    # C4 → R1: só entra comando que foi EXECUTADO e passou na hora da instalação.
    [[ -n "$tc_cmd" ]]   && echo "- \`$tc_cmd\` — zero erro"
    [[ -n "$lint_cmd" ]] && echo "- \`$lint_cmd\`"
    if [[ -n "$adapter" ]]; then
      echo "- \`./.harness/gate-boundaries.sh\` — fronteiras, falha só no que é novo"
      echo "- \`./.harness/gate-boundaries.sh --tighten\` — remove do baseline o já resolvido"
    fi
    if [[ -n "$size_cfg" ]]; then
      teto=$(jq -r '.ceiling' <<<"$size_cfg")
      echo "- \`./.harness/gate-size.sh\` — tamanho: arquivo acima de $teto linhas não cresce"
      echo "- \`./.harness/gate-size.sh --tighten\` — baixa o baseline dos que encolheram"
    fi
    echo "- \`./.harness/gate-tests-count.sh\` — casos de teste não somem, não são pulados nem focados"
    echo "- \`./.harness/gate-tests-count.sh --tighten\` — trava o novo patamar depois de acrescentar teste"
    # A fase 1 sempre instala o leitor, então esta linha nunca é afirmação falsa.
    echo "- \`./.harness/stats.sh\` — o que o harness barrou, reprovou e congelou"
    [[ -f "$root/ops/investigate.sh" ]] && echo "- \`./ops/investigate.sh\` — investigação read-only"
    echo
    if [[ ${#modulos[@]} -gt 0 ]]; then
      echo "## Módulos"
      echo
      for m in "${modulos[@]}"; do echo "- \`$m\`"; done
      echo
      echo "Cada um tem seu \`CLAUDE.md\`. Leia o do módulo antes de editar dentro dele."
      echo
    fi
    echo "## Nunca"
    echo "- Escrever em produção. Prod é read-only para você: investigar sim, alterar não"
    echo "- Commitar \`.env*\` ou qualquer credencial"
    echo "- Editar migration já aplicada — criar nova"
    if [[ -n "$adapter" ]]; then
      echo "- Adicionar violação ao baseline para o gate passar. O baseline só encolhe"
      echo "- Import novo entre módulos sem ADR em \`docs/adr/\`"
    fi
    if [[ -n "$size_cfg" ]]; then
      echo "- Fazer crescer arquivo que já está acima do teto de tamanho. Se a"
      echo "  mudança cabe lá, ela cabe num arquivo novo com responsabilidade própria"
      echo "- Partir arquivo em \`-parte2\` para passar no gate: satisfaz o número e"
      echo "  piora o código. Parta por responsabilidade ou não parta"
    fi
    echo
    echo "## Antes de começar"
    echo "Quando a tarefa for irreversível ou de blast radius largo — migration,"
    echo "mudança de contrato, dado em produção — pergunte antes de escrever."
    echo "Perguntas em lote, com um default proposto para cada uma. Entregue as"
    echo "premissas assumidas e o critério de aceitação por escrito. Tarefa"
    echo "pequena e reversível não merece pergunta alguma."
    echo
    echo "## Ao terminar uma tarefa"
    echo "Um hook roda os gates sobre os arquivos desta sessão. Se reportar erro,"
    echo "corrija antes de dizer que terminou — não é opcional, e não é sobre"
    echo "trabalho de outra pessoa."
  } > "$root/.harness/.claude-md.tmp"
  antes=${#pulados[@]}
  write_marked "CLAUDE.md" "<!--" "-->" < "$root/.harness/.claude-md.tmp"
  if [[ ${#pulados[@]} -gt $antes ]]; then
    # D3 manda não sobrescrever. Mas o CLAUDE.md que já existe é justamente
    # onde mora a instrução falsa: deixamos a proposta ao lado, para merge
    # humano, em vez de engolir o achado.
    mv "$root/.harness/.claude-md.tmp" "$root/.harness/CLAUDE.md.proposto"
    escritos+=(".harness/CLAUDE.md.proposto — o CLAUDE.md atual não é nosso; compare e faça o merge à mão")
  fi
  rm -f "$root/.harness/.claude-md.tmp"

  for m in "${modulos[@]}"; do
    deps=$(jq -r --arg m "$m" '.[$m] // [] | map("`" + . + "`") | join(", ")' <<<"$graph")
    {
      echo "# $m"
      echo
      echo "<!-- uma linha: o que este módulo faz. Preencha — o gerador não sabe. -->"
      echo
      echo "- Possui: \`$m/**\`"
      if [[ -n "$adapter" && $graph_ok -eq 1 ]]; then
        if [[ -n "$deps" ]]; then
          echo "- Hoje importa: $deps — descrito do grafo real, não prescrito"
        else
          echo "- Hoje importa: nenhum outro módulo deste repositório"
        fi
        echo "- Nunca importa: ciclo (a única direção proibida hoje). Import novo"
        echo "  para fora da lista acima é mudança de fronteira: ADR em \`docs/adr/\`"
      elif [[ -n "$adapter" ]]; then
        # O grafo não pôde ser lido nesta geração. Escrever "não importa nada"
        # seria afirmação falsa — e instrução falsa é pior que ausente (C4).
        echo "- Hoje importa: NÃO APURADO — o gate de fronteira não conseguiu ler"
        echo "  o grafo nesta geração. Rode \`./.harness/gate-boundaries.sh\` e regere"
        echo "- Nunca importa: ciclo (a única direção proibida hoje)"
      else
        echo "- Hoje importa: não apurado — esta stack não tem adaptador de fronteira"
        echo "- Nunca importa: nenhuma regra de direção é verificável aqui ainda"
      fi
    } > "$root/.harness/.claude-md.tmp"
    write_marked "$m/CLAUDE.md" "<!--" "-->" < "$root/.harness/.claude-md.tmp"
    rm -f "$root/.harness/.claude-md.tmp"
  done
}
