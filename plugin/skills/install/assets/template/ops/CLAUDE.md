# ops — deploy e investigação

| ação | stg | prd |
|---|---|---|
| investigar (logs, health, migrations) | livre | livre, read-only |
| deploy | você pode | humano apenas |
| escrever no banco | via migration | nunca por aqui |

- `./ops/investigate.sh <env> [--health|--logs|--migrations|--deploys|--all]` —
  read-only por construção; diagnostique com ele antes de propor fix
- `./ops/deploy.sh stg` — deploy de staging
- `./ops/deploy.sh prd` — bloqueado por hook e permissão. Não contorne: escreva o
  plano de release e entregue ao humano
- Incidente: evidência primeiro (health, logs, último deploy, migration), depois
  uma hipótese dita, só então mudança. Nunca altere stg para testar teoria calada
