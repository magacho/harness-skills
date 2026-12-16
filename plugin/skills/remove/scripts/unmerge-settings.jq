# O inverso de merge-settings.jq — tira do settings.json o que o harness pôs, e
# só isso.
#
#   jq -n -f unmerge-settings.jq --slurpfile a <atual.json> \
#      --slurpfile h <settings.harness.json | /dev/null> \
#      --slurpfile o <settings.antes.json   | /dev/null> --argjson antes_conhecido <bool> \
#      --argjson saem '["on-edit.sh", ...]'
#
# Devolve {resultado, igual_antes, vazio, mudou}. Quem decide o que escrever é
# o remove.sh; aqui só se calcula.
#
# Quatro regras, cada uma por um modo de perda real:
#
#   _harness      sai sempre: é a nossa marca no arquivo
#   hooks         sai a entrada que aponta para um hook nosso QUE SAI. Hook
#                 editado à mão fica no disco e fica registrado: desregistrá-lo
#                 desligaria em silêncio uma regra que o projeto escreveu
#   allow         sai o que nós acrescentamos e o projeto não tinha; e o que
#                 aponta para ./.harness/, que é nosso por construção
#   deny          sai o que nós acrescentamos e o projeto não tinha — SÓ quando
#                 o estado anterior é conhecido. Sem ele, apagar uma negação
#                 pode apagar a que já era do projeto: autonomia se restringe,
#                 nunca se afrouxa (A7 → R5). Na dúvida, a negação fica.

def sai_hook($saem):
  [ .hooks[]?.command? // empty ]
  | any(. as $c | $saem | any(. as $n | $c | endswith("/.claude/hooks/" + $n)));

# Comparação com o original: o merge ordena e deduplica permissions (unique) e
# descarta lista vazia. A ordem dentro dessas listas é a única coisa que o
# merge apaga de forma irrecuperável, então é a única que a comparação ignora.
def norm:
  (if (.permissions | type) == "object"
   then .permissions |= (with_entries(select(.value | length > 0))
                         | map_values(if type == "array" then unique else . end))
   else . end)
  | (if .permissions == {} then del(.permissions) else . end)
  | (if (.hooks | type) == "object"
     then .hooks |= with_entries(select(.value | length > 0)) else . end)
  | (if .hooks == {} then del(.hooks) else . end);

($a[0] // {}) as $atual
| ($h[0] // null) as $har
| (if $antes_conhecido then ($o[0] // {}) else null end) as $antes
| ($har.permissions.allow // []) as $har_allow
| ($har.permissions.deny  // []) as $har_deny

| ($atual
   | del(._harness)
   | if (.hooks | type) == "object"
     then .hooks |= map_values(map(select(sai_hook($saem) | not)))
     else . end
   | if (.permissions | type) == "object" then
       (if (.permissions.allow | type) == "array" then
          .permissions.allow -= ( ( $har_allow
                                    + [ .permissions.allow[] | strings
                                        | select(test("\\./\\.harness/")) ]
                                    | if $antes == null then map(select(test("\\./\\.harness/"))) else . end )
                                  - ($antes.permissions.allow // []) )
        else . end)
       | (if (.permissions.deny | type) == "array" and $antes != null then
            .permissions.deny -= ($har_deny - ($antes.permissions.deny // []))
          else . end)
     else . end
   | norm
  ) as $r

| { resultado: $r,
    igual_antes: ($antes != null and ($r == ($antes | norm))),
    vazio: ($r == {}),
    mudou: ($r != ($atual | norm)),
    # Sem estado anterior, as negações que talvez sejam nossas ficam e vão para
    # o relatório — com o registro do que mesclamos, só as que coincidem com ele.
    deny_a_conferir: (if $antes != null then []
                      else ($r.permissions.deny // [])
                           | if $har != null then map(select(. as $d | $har_deny | index($d) != null))
                             else . end
                      end) }
