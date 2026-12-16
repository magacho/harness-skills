---
name: remove
description: Remove o harness de um repositório — hooks, gates, telemetria, comandos, CLAUDE.md gerados e as entradas do harness no settings.json — e devolve a árvore ao estado anterior à instalação. Use quando o usuário pedir para desinstalar, remover, tirar, desfazer ou reverter o harness, quiser saber como sair depois de instalar, ou quiser reinstalar do zero. Só apaga o que a marca de versão prova que é nosso e está intocado; o que foi editado à mão fica e é relatado. Nunca remove sem confirmação.
---

# harness:remove

O inverso do `harness:install`, com a mesma regra que a instalação respeita: **só
sai o que é nosso e está como deixamos** (D3 → R10). Quem hesita em instalar
hesita porque não sabe como sair; esta skill é a porta de saída.

Base normativa: `docs/HARNESS.md` §1 (fronteira) e D3 (marca de versão).

## Princípio

**A skill decide; o script executa.** A classificação de cada arquivo é
determinística e vive em `scripts/`. Não apague nada à mão a partir de uma
leitura sua do repositório: é assim que se apaga o que o time editou.

A prova de que um arquivo é nosso é a marca que a instalação escreve,
`harness-generated: <versão> sha=<hash do corpo sem a linha de marca>`:

| marca | hash | significado | ação |
|---|---|---|---|
| presente | bate | gerado por nós, intocado | sai |
| presente | divergiu | gerado por nós e editado depois | **fica**, relatado |
| ausente | — | não é nosso | nunca tocado |

## 1. O manifesto — read-only

```bash
./scripts/remove.sh <repo>
```

Sai um JSON com `remover`, `settings`, `preservar` e `pendencias`. **Mostre os
quatro e espere o ok.** Nenhum arquivo muda antes disso — vale o mesmo que na
instalação.

- **`remover`** — o que sai. Inclui o estado do harness em `.harness/`
  (`harness.json`, baselines, trilha de telemetria). Se houver trilha, diga
  quantos arquivos são: ela é local e não versionada, e não volta.
- **`settings`** — o que acontece com `.claude/settings.json`, que é o único
  arquivo que a instalação **altera** em vez de criar. Leia a `acao`:
  - `restaurar` — volta byte a byte ao que era antes da instalação;
  - `apagar` — não existia antes e só tem entradas nossas;
  - `podar` — saem só as entradas do harness: `_harness`, os hooks que saem,
    o `allow` que acrescentamos, e as negações que acrescentamos **quando o
    estado anterior é conhecido**. O resto do arquivo, inclusive o que o
    projeto escreveu depois da instalação, fica;
  - `manter` — nada nosso ali.
- **`preservar`** — gerado por nós e editado depois, ou dentro de `.harness/`
  sem ser nosso. Diga quais e por quê; não insista.
- **`pendencias`** — leia em voz alta, uma por uma (D4 → R10). Três são
  comuns e pedem decisão da pessoa:
  - **hook editado à mão** fica no disco **e registrado** no `settings.json`:
    desregistrá-lo desligaria em silêncio uma regra que o time escreveu. Sem
    `.harness/` ele degrada para no-op onde dependia dele;
  - **negação mantida** em instalação anterior ao registro do estado original:
    sem ele não há como saber se a negação já era do projeto, e apagá-la
    afrouxaria uma trava (A7 → R5). Na dúvida, a negação fica;
  - **arquivo que fica e cita `.harness/`** — vira instrução falsa no instante
    da remoção (C4 → R1). Ofereça tirar a referência com a pessoa.

## 2. Remover

```bash
./scripts/remove.sh <repo> --apply
```

Mesma saída, com `modo: "aplicado"`. Diretório que ficou vazio por causa da
remoção sai junto; nenhum outro.

Rodar de novo é seguro: sai `nada_a_remover: true` e nada muda.

## Limites

- **Nunca remova sem confirmação.** Mostre o manifesto, espere o ok.
- **Nunca toca código-fonte**, baseline de ferramenta de terceiro, nem
  `docs/adr/` — nem quando carregam a marca. A remoção só olha o que
  `HARNESS.md` §1 autoriza: `CLAUDE.md`, `.claude/**`, `.harness/**` e a config
  de fronteira que a instalação registrou.
- **Nunca apaga o `settings.json` inteiro** só por ter entradas nossas: as
  permissões podem ser do projeto.
- **No modo B** sai a maquinaria do harness, não o scaffold: o código de
  exemplo, o `CLAUDE.md` e os comandos do template não têm marca e são do
  projeto desde o primeiro commit.
- **Não contorne o que ficou.** Arquivo preservado é a regra funcionando.
  Se a pessoa quiser apagá-lo, ela apaga — com a lista na mão.
