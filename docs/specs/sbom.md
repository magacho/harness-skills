# Especificação — SBOM e catraca de vulnerabilidade

Especificação funcional do que a issue #16 pede: gerar o SBOM do repositório em
que o harness é aplicado — bibliotecas, imagens Docker, pacotes de sistema e
demais componentes de software — e avaliar CVEs sobre ele como gate.

A decisão de desenho está no [ADR 0002](../adr/0002-sbom-e-catraca-de-vulnerabilidade.md).
Este documento é o **como**, em nível funcional: o que a skill faz, onde, com que
entrada e saída, e como se sabe que está pronto. Não cria regra — as regras
propostas na §10 entram no `HARNESS.md` pela issue 1 da §12, na ordem
`INTENT → HARNESS → PLAN` (ADR 0001).

---

## 1. Objetivo e rastreabilidade

| resultado | como este gate o serve |
|---|---|
| **R2** — o erro é descoberto pelo agente | a versão vulnerável que o agente trouxe reprova no mesmo turno, com a versão que corrige |
| **R5** — nada irreversível | o gate aponta a correção e não a aplica; o agente não aceita CVE por conta própria |
| **R6** — o conhecimento acumula | CVE aceita vira registro com motivo e validade, não decisão esquecida |
| **R7** — funciona em legado | o que já existe é congelado; reprova só o que é novo |
| **R9** — custo proporcional | turno só quando manifesto mudou; varredura cara no CI e na cadência |
| **R12** — sobrevive à ferramenta | gate é script; o varredor é trocável pelo normalizador |

## 2. Escopo

| | dentro | fora |
|---|---|---|
| Inventário | dependências declaradas em lockfile/manifesto; imagens Docker; pacotes de SO dentro das imagens; actions de CI; binários catalogáveis no repositório | serviço externo consumido por API; infraestrutura fora do repositório; licenças (o SBOM as carrega, mas nenhum gate as julga agora) |
| Julgamento | CVE/GHSA conhecida, por severidade | malware, typosquatting, proveniência e assinatura (SLSA, Sigstore) |
| Escrita | `.harness/**`, entrada nova em `.harness/harness.json`, `.gitignore` | lockfile, manifesto, Dockerfile, `.github/` — nunca (D2) |
| Reação | reprovar, explicar, apontar a versão que corrige | atualizar dependência, reconstruir imagem, abrir PR de correção |

Fora do escopo **não** é ausência silenciosa: o relatório do `audit` e o fim do
`install` dizem o que não é coberto (D4).

## 3. Alvos do inventário

| alvo | de onde sai | camada | observação |
|---|---|---|---|
| bibliotecas da aplicação | lockfile (`package-lock.json`, `pnpm-lock.yaml`, `yarn.lock`, `poetry.lock`, `requirements*.txt`, `go.sum`, `pom.xml`, `gradle.lockfile`, `Cargo.lock`, …) | turno, CI, cadência | sem lockfile a versão não é resolvida: o componente aparece **sem versão** e conta como lacuna, não como limpo |
| imagem base | linha `FROM` dos `Dockerfile*` | CI, cadência | requer acesso ao registry; credencial nunca no harness (A5) — usa a autenticação do ambiente |
| imagem construída | `sbom.images` na config, ou artefato do build do CI | CI, cadência | inclui pacotes de SO (apk, dpkg, rpm) e o que o build copiou para dentro |
| actions de CI | `.github/workflows/*.yml` | CI, cadência | action referenciada por tag é inventariada com a tag; por SHA, com o SHA |
| runtime declarado | `.nvmrc`, `.python-version`, `engines`, `go` em `go.mod` | CI, cadência | informativo: entra no SBOM, só reprova se o varredor tiver CVE para a versão |
| binários e vendored | arquivos catalogáveis no repositório | CI | o que o gerador não reconhece não entra — e a contagem de "não catalogado" é publicada |

Monorepo: um SBOM por alvo declarado em `sbom.targets`, e a catraca é uma só,
com a origem de cada achado.

## 4. Ferramentas e formato

| papel | default | por quê | alternativa suportada trocando o normalizador |
|---|---|---|---|
| gerador | **Syft** | um binário cobre lockfiles, imagens e pacotes de SO de dezenas de ecossistemas | Trivy (`trivy fs/image --format cyclonedx`) |
| varredor | **Grype** | lê SBOM; base local cacheável, varre sem rede | Trivy (`trivy sbom`), OSV-Scanner (`--sbom`) |
| formato | **CycloneDX JSON** | carrega `purl`, componentes de SO e VEX no mesmo documento | SPDX JSON, só por conversão (`syft convert`) |

Ferramenta ausente é **indisponível**, nunca limpo: o gate sai com código 3 e diz
qual binário falta e como instalar (D4, A4). O harness não instala o Syft nem o
Grype no repositório — instalação de ferramenta é da máquina e do CI.

## 5. Artefatos

| arquivo | conteúdo | versionado? |
|---|---|---|
| `.harness/harness.json → sbom` | configuração (§6) | sim |
| `.harness/vuln-baseline.json` | CVEs aceitas, com motivo e validade (§8) | **sim** — é decisão, e decisão é revisada como código |
| `.harness/gate-vulns.sh` | a catraca (§7) | sim, gerado com marca de versão (D3) |
| `.harness/sbom.sh` | gerador: detecta alvos, chama o Syft, grava o SBOM | sim, gerado com marca de versão |
| `.harness/sbom/*.cdx.json` | SBOM gerado — do working tree e dos commits base, em cache por SHA | **não** — é derivado do commit; vai para `.gitignore`. No CI, publicado como artefato |
| `.harness/ci/sbom.yml` | exemplo de workflow para PR e cadência (§9) | sim — exemplo, não instalado em `.github/` (decisão aberta D-4) |

## 6. Configuração

Nova chave em `.harness/harness.json`, no mesmo arquivo que já guarda teto,
dono e telemetria:

```json
"sbom": {
  "enabled": true,
  "generator": "syft",
  "scanner": "grype",
  "format": "cyclonedx-json",
  "targets": ["."],
  "images": [],
  "fail_on": "high",
  "turn": true,
  "db_max_age_days": 7,
  "accept_max_days": 90
}
```

| chave | default | efeito |
|---|---|---|
| `enabled` | `true` se Syft e Grype estavam presentes na instalação; `false` com motivo se não | `false` faz o gate dizer que está desligado, nunca imprimir "0 CVEs" |
| `targets` | `["."]` ou os pacotes do monorepo | diretórios inventariados |
| `images` | `[]` | imagens construídas a varrer no CI (`registry/nome:tag`) |
| `fail_on` | `high` | limiar: `critical`, `high`, `medium`, `low`. Severidade `unknown` nunca reprova, sempre aparece |
| `turn` | `true` | `false` tira o gate do hook de turno; CI e cadência continuam |
| `db_max_age_days` | `7` | base mais velha que isso: o resultado é rotulado **desatualizado**, e no CI reprova |
| `accept_max_days` | `90` | validade máxima de um aceite; aceite sem `expira` é recusado |

## 7. Comandos e códigos de saída

Todo gate é comando invocável à mão (D5). O hook só o chama.

    .harness/sbom.sh                         gera o SBOM do working tree
    .harness/sbom.sh --rev <sha>             gera o SBOM de um commit (cache por SHA)
    .harness/sbom.sh --image <ref>           gera o SBOM de uma imagem
    .harness/gate-vulns.sh                   catraca: só introduzidas acima do limiar
    .harness/gate-vulns.sh --scope f.txt     só se a sessão tocou manifesto ou lockfile
    .harness/gate-vulns.sh --base <sha>      compara com o SBOM deste commit (default: HEAD no turno, merge-base no PR)
    .harness/gate-vulns.sh --cadence         também divulgadas não triadas e aceites vencidos
    .harness/gate-vulns.sh --json            saída de máquina (lista normalizada)
    .harness/gate-vulns.sh --tighten         remove do baseline o que já não aparece
    .harness/gate-vulns.sh --accept <id> --reason "<texto>" --until AAAA-MM-DD

| saída | significado | bloqueia? |
|---|---|---|
| `0` | nada novo acima do limiar | — |
| `1` | achado novo: introduzida (sempre) ou, com `--cadence`, divulgada não triada / aceite vencido | sim |
| `3` | indisponível: ferramenta ausente, base ausente, `enabled: false` | não — e diz por quê |
| `64` | argumento inválido | — |

São os mesmos códigos do `gate-boundaries.sh`, de propósito: o `verify.sh` trata
os três gates do mesmo jeito.

A mensagem de recusa ensina (A4): componente, versão, CVE, severidade, versão que
corrige e de qual manifesto veio — e, quando há versão mais nova sem a CVE, a
frase "versão possivelmente sugerida de memória; confira a atual".

## 8. Semântica da catraca

**Normalização.** O normalizador traduz a saída do varredor para uma lista, e só
ela é comparada (V8):

```json
{"id": "CVE-2024-0001", "aliases": ["GHSA-xxxx-xxxx-xxxx"],
 "componente": "pkg:npm/exemplo", "versao": "1.2.3",
 "severidade": "high", "corrigida_em": "1.2.4",
 "origem": "package-lock.json"}
```

`componente` é o `purl` sem versão. `id` é o identificador primário do varredor;
os `aliases` impedem que a mesma falha conte duas vezes quando uma base a chama de
CVE e outra de GHSA.

**Chave.** Um achado é conhecido se `(id, componente)` está no baseline. A versão
fica de fora de propósito: subir de `1.2.1` para `1.2.2` ainda vulnerável à mesma
CVE é melhora parcial, e reprová-la puniria a correção.

**Classe.** Para achado que não está no baseline, o SBOM do commit base decide:

| `componente@versao` no SBOM base? | classe | turno / PR | cadência |
|---|---|---|---|
| não | **introduzida** | reprova se `severidade ≥ fail_on` | reprova |
| sim | **divulgada** | informa, nunca reprova | reprova até triagem |

**Baseline.** `.harness/vuln-baseline.json`:

```json
{"aceitas": [
  {"id": "CVE-2023-0002", "componente": "pkg:deb/debian/libexemplo",
   "motivo": "congelado na instalação", "expira": null},
  {"id": "CVE-2024-0003", "componente": "pkg:npm/outro",
   "motivo": "não alcançável: usado só em build", "expira": "2027-03-01"}
]}
```

- Na instalação, tudo o que o varredor acha entra com `motivo: "congelado na
  instalação"` e `expira: null` — é o legado parado (V7).
- Depois da instalação, só entra por `--accept`, com motivo e `expira` até
  `accept_max_days`. Sem os dois, o comando recusa.
- `--tighten` remove o que deixou de aparecer. Encolher é automático; crescer,
  nunca.
- Aceite vencido não some: volta a reprovar na cadência até ser renovado — com
  motivo novo — ou corrigido.
- O baseline não registra quem aceitou: o `git log` já diz, e o harness não
  produz métrica individual (`INTENT` §8).

**Zero medido e zero desconhecido (V13).** Todo resultado sai com: idade da base,
quantidade de componentes, quantidade **sem versão resolvida** e alvos não
inventariados. `0 introduzidas` com 40% dos componentes sem versão é dito assim.

## 9. Comportamento por camada

**`harness:audit` — read-only.** Novo script `sbom-status.sh`: detecta alvos,
verifica se Syft e Grype estão presentes e, se estiverem, gera o SBOM e varre em
diretório temporário **fora do repositório** — o audit não escreve (mesma prova
do eval `10-audit-contexto`). O relatório ganha a seção **Cadeia de suprimento**:
componentes por ecossistema, sem versão resolvida, imagens declaradas, CVEs por
severidade e idade da base. Vai para *adicionar*: a catraca, se não existe; o
lockfile, se falta; a ferramenta, se ausente — dita, não omitida.

**`harness:install` — fase 2.** A catraca de vulnerabilidade é a terceira, ao lado
de fronteira e tamanho: grava `sbom.sh`, `gate-vulns.sh`, a config e o baseline
congelado; acrescenta `.harness/sbom/` ao `.gitignore`. O plano mostra quantas
CVEs serão congeladas antes de pedir confirmação. Ferramenta ausente: instala o
resto, grava `enabled: false` com motivo e diz em voz alta. **Violação plantada
(V9):** o teste de fumaça injeta um achado sintético na entrada do normalizador e
confirma que o gate reprova — prova a comparação sem depender da rede.

**Hook de turno.** `verify.sh` chama `gate-vulns.sh --scope` só se o rastreamento
da sessão (V1) contém manifesto ou lockfile. Base local, sem atualizar
(`GRYPE_DB_AUTO_UPDATE=false`); base ausente é código 3. Imagem nunca é varrida
no turno — `Dockerfile` tocado gera o aviso "imagem será varrida no CI".
Anti-loop (V5) vale como nos outros gates.

**CI, no PR.** Gera o SBOM do head e do merge-base, atualiza a base, varre
`targets` e `images`, reprova introduzida acima do limiar e base mais velha que
`db_max_age_days`. Publica o SBOM como artefato.

**Cadência.** Execução agendada (default semanal) sobre o branch principal com
`--cadence`: reprova divulgada não triada e aceite vencido. Reprovar aqui é o que
impede o achado de terminar em relatório (fracasso nº 4): fica vermelho até o
dono decidir.

**Telemetria (V12).** Evento `gate` com `gate: "vulns"`, veredito, contagens por
classe e severidade e idade da base. Nada de conteúdo de manifesto. `/stats`
passa a mostrar a catraca de vulnerabilidade como as outras duas.

**Modos de fracasso a antecipar.**

| risco | mitigação |
|---|---|
| CVE nova reprova tarefa alheia | classe *divulgada* nunca reprova turno nem PR |
| Turno lento por rede | turno só com base local, só se manifesto mudou |
| Aceite vira lixeira | motivo e validade obrigatórios; vencido volta a reprovar |
| "0 CVEs" sem lockfile ou com base velha | lacuna e idade da base sempre impressas (V13) |
| Agente "corrige" desligando o gate ou aceitando a CVE | `vuln-baseline.json` e `harness.json` com escrita negada ao agente; aceite é do dono (G6) |
| Ferramenta muda formato de saída | normalizador isolado e eval sobre saída bruta gravada, como `depcruise-bruto.json` |

## 10. Regras propostas para o `HARNESS.md`

Entram na issue 1 da §12. Nenhum R novo: todas rastreiam a resultados que já
existem.

**V14 — Inventário gerado do artefato; lacuna declarada.** `→ R6, R12`
O SBOM sai do lockfile e da imagem, nunca de lista mantida à mão. Componente sem
versão resolvida e base velha são declarados junto com o resultado.

**V15 — Vulnerabilidade introduzida reprova; divulgada vai para triagem.** `→ R2, R7`
O gate de turno e de PR reprova só a CVE que a mudança trouxe. CVE nova sobre
componente antigo é da cadência.

**V16 — Aceitar vulnerabilidade é decisão do dono, com motivo e validade.** `→ R6`
O baseline de CVE cresce só por aceite escrito; vencido, volta a reprovar.

**V17 — O gate aponta a correção; não a aplica.** `→ R5`
Não altera lockfile, manifesto nem imagem.

**A10 — Configuração e baseline do gate de vulnerabilidade são escrita negada ao
agente.** `→ R5`
Sem isso o caminho mais curto para a tarefa passar é aceitar a CVE (fracasso
nº 5).

Itens novos no checklist da §12 do `HARNESS.md`:

- [ ] SBOM gerado do artefato; lacuna e idade da base impressas `V14 → R6`
- [ ] CVE introduzida reprova no turno; divulgada não `V15 → R2`
- [ ] Achado sintético injetado reprova `V9 → R3`
- [ ] Todo aceite tem motivo e validade `V16 → R6`
- [ ] Baseline de CVE com escrita negada ao agente `A10 → R5`

Linha nova na §11 (parametrização): *limiar de severidade* — default `high` —
`.harness/harness.json`.

## 11. Decisões em aberto

Cada uma com default proposto (E3). O default vale se ninguém decidir.

| id | decisão | default proposto | bloqueia |
|---|---|---|---|
| D-1 | Syft + Grype ou Trivy como default | Syft + Grype | issues 3 e 4 |
| D-2 | limiar default | `high` | issue 4 |
| D-3 | cadência default | semanal | issue 7 |
| D-4 | o install escreve em `.github/workflows/`? | não: entrega exemplo em `.harness/ci/` e diz onde copiar — escrever fora de `.harness/` exige emenda ao §1 do `PLAN` | issue 7 |
| D-5 | SBOM do merge-base no PR: regerar ou reaproveitar do CI do branch principal | regerar, com cache por SHA | issue 4 |
| D-6 | segurança da cadeia de suprimento merece R próprio no `INTENT`? | não: R2, R5, R6, R7, R9 e R12 cobrem | issue 1 |

## 12. Issues de implementação

Em ordem de dependência. Cada uma é uma PR, com eval (CONTRIBUTING) e entrada no
`CHANGELOG`. O texto abaixo é o corpo da issue, pronto para abrir.

**1 — Normativo: regras V14–V17 e A10 no `HARNESS.md`.**
Escopo: regras da §10, checklist da §12 e parâmetro da §11 do `HARNESS.md`;
`CONFORMIDADE.md` com cada critério marcado *pendente*; contagem de regras no
`README`; ADR 0002 para *aceito*. Fecha D-6.
Aceite: `./scripts/validate.sh` verde, nenhuma regra órfã.
Depende de: nada.

**2 — `harness:audit`: seção Cadeia de suprimento.**
Escopo: `plugin/skills/audit/scripts/sbom-status.sh` e a seção no
`report-template.md`; ferramenta ausente vira item de *adicionar*.
Aceite: eval novo com fixture de lockfile e saída gravada do Syft/Grype; o
`audit` não escreve nada no repositório; sem Syft, o relatório diz
*indisponível*, nunca zero.
Depende de: 1.

**3 — Gerador `sbom.sh`.**
Escopo: `plugin/skills/install/assets/gate/sbom.sh` — detecta os alvos da §3,
gera CycloneDX, cache por SHA em `.harness/sbom/`, `--rev`, `--image`; conta
componentes sem versão e não catalogados.
Aceite: eval sobre fixture com lockfile, sem lockfile e com `Dockerfile`;
ferramenta ausente sai 3 com mensagem.
Depende de: 1.

**4 — Catraca `gate-vulns.sh` e normalizador.**
Escopo: `plugin/skills/install/assets/gate/vulns.sh` com as opções da §7, a
normalização e as classes da §8, `--accept` e `--tighten`; `gen-baseline.sh`
congela o legado.
Aceite: evals offline sobre saída bruta gravada do Grype — introduzida reprova;
divulgada não reprova no turno e reprova com `--cadence`; aceite sem validade é
recusado; aceite vencido reprova; troca de versão ainda vulnerável à mesma CVE
não reprova; `--tighten` só encolhe; alias GHSA/CVE não duplica.
Depende de: 3. Fecha D-1, D-2 e D-5.

**5 — Turno, permissões e telemetria.**
Escopo: `verify.sh` chama o gate só com manifesto tocado; `settings.json` nega ao
agente escrita em `vuln-baseline.json` e `harness.json` (A10); evento `vulns` no
`log.sh`; `stats.sh` e `/stats` mostram a catraca. O retrofit enxerta em hook
editado à mão sem sobrescrever (`PLAN` §6).
Aceite: evals no padrão de `60-catraca-fronteira` e `75-telemetria`; turno sem
manifesto tocado não chama o varredor.
Depende de: 4.

**6 — `harness:install`: fase 2 com a terceira catraca.**
Escopo: `gen-config.sh` grava `sbom`; `plan-install.sh` mostra quantas CVEs serão
congeladas; `.gitignore` ganha `.harness/sbom/`; fumaça com achado sintético
(V9); modo B traz a catraca no scaffold.
Aceite: evals de instalação, de idempotência (D3) e de ferramenta ausente —
`enabled: false` com motivo, resto do harness instalado.
Depende de: 4 e 5.

**7 — CI e cadência.**
Escopo: `.harness/ci/sbom.yml` de exemplo — PR (head × merge-base, base
atualizada, imagens, SBOM publicado como artefato) e execução agendada com
`--cadence`; `USAGE.md` com saída real recapturada.
Aceite: o workflow de exemplo é YAML válido e usa só comandos da §7; o `install`
diz onde copiá-lo.
Depende de: 6. Fecha D-3 e D-4.

## 13. Premissas assumidas e critério de aceitação

**Premissas** (E6 — decididas sem resposta, nada em silêncio):

- O adotante consegue instalar Syft e Grype na máquina e no CI; o harness não os
  vendoriza.
- A base de vulnerabilidades pode ser baixada no CI; no turno, só a local é usada.
- A autenticação de registry é do ambiente, nunca do harness.
- Severidade é a que o varredor reporta; o harness não recalcula CVSS.
- Licença está no SBOM e fora do gate.

**Critério de aceitação da funcionalidade** — o que a revisão final confere:

1. Num legado com dependências vulneráveis, a instalação congela todas e o gate
   passa no primeiro turno.
2. O agente adiciona uma dependência com CVE `high`: o turno reprova e nomeia a
   versão que corrige.
3. Uma CVE nova é publicada sobre dependência antiga: nenhum turno nem PR
   reprova; a cadência reprova até aceite com motivo e validade, ou correção.
4. Sem Syft ou sem base: o gate diz *indisponível*, não imprime zero.
5. Projeto Python, sem adaptador de fronteira, recebe a catraca de
   vulnerabilidade.
6. Nada do gate escreve em lockfile, manifesto, Dockerfile ou `.github/`.
