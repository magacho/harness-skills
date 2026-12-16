# ADR 0003 — Instrução de outra ferramenta: relatar e propor, nunca converter

**Status:** aceito

## Contexto
Repositório real chega com instruções de agente de outras ferramentas:
`AGENTS.md`, `.cursorrules`, `.cursor/rules/`, `.github/copilot-instructions.md`,
`.windsurfrules`, `.clinerules`, `GEMINI.md`. Até a 0.3.0 o audit só sabia que
algum deles existia (`other_agent_configs: true`), não lia nenhum, e o `USAGE.md`
os mandava para a lista de *remover* — prescrição sem leitura, contra P7.

Três fatos de plataforma mudam a resposta (Claude Code, dez/2026). O primeiro
foi conferido em fontes secundárias, **não na documentação oficial** — por
exemplo [InfoWorld](https://infoworld.com/article/4224410/claude-code-now-also-accepts-instructions-in-openais-agents-md-format.html)
e [DevOps.com](https://devops.com/claude-code-adds-agents-md-fallback-cutting-instruction-file-sprawl/),
que o datam da versão 2.1.277 e descrevem o modo como configurável em `/config`.
Se a documentação oficial disser outra coisa, ela manda:

- O Claude Code lê `AGENTS.md` **quando não há `CLAUDE.md`** (modo padrão
  `claude-md-or-agents-md`). Havendo `CLAUDE.md`, o `AGENTS.md` só entra se for
  importado com `@AGENTS.md`.
- Os demais arquivos o Claude não lê; a ferramenta deles lê. O mesmo código passa
  a obedecer a duas fontes, e nada as amarra.
- Instalar o harness **cria** um `CLAUDE.md`. Num repositório só com `AGENTS.md`,
  isso faz o Claude deixar de ler o `AGENTS.md` — mudança de comportamento sem
  nenhuma linha alterada no arquivo que a pessoa conhece.

## Decisão
**Relatar e propor.** O harness nunca converte, importa, move ou apaga instrução
de outra ferramenta sem confirmação explícita da pessoa.

1. O audit nomeia cada arquivo, a ferramenta e a **relação** com o `CLAUDE.md`
   (`outras-ferramentas.sh`): `mesmo-arquivo`, `importado`,
   `substitui-claude-md` ou `paralelo`.
2. C4 vale para todos eles: `check-claims.sh` executa as afirmações de cada um e
   acusa a contradição que se mede sem ler prosa — gerenciador de pacote
   divergente do `CLAUDE.md`, com o lockfile como desempate. A comparação é
   sempre **contra o `CLAUDE.md`**: `AGENTS.md` contra `.cursorrules`, por
   exemplo, não é medido, e o relatório não deve sugerir o contrário. O resto da
   contradição é achado de leitura (audit, passo 2.1).
3. **Coexistir é legítimo**: o time pode usar duas ferramentas. O que não é
   legítimo é contradição. Por isso o achado vai para *Corrigir* (contradição,
   afirmação falsa) e nunca para *Remover* por existir.
4. A instalação declara no plano o que a escrita do `CLAUDE.md` muda e deixa a
   escolha com a pessoa — importar `@AGENTS.md`, reconciliar à mão, ou deixar
   como está.

## Alternativas descartadas
- **Consolidar automaticamente** (gerar `CLAUDE.md` a partir do `AGENTS.md`, ou
  apagar o `.cursorrules`): escreve sobre decisão alheia e quebra a outra
  ferramenta do time. Viola P7 e o "nunca instale sem confirmação".
- **Importar `@AGENTS.md` por padrão**: preservaria o que o Claude lê hoje, mas
  também importaria as afirmações falsas e as contradições sem que ninguém as
  visse. Fica como a primeira opção oferecida, não como default silencioso.
- **Ignorar**: é o comportamento anterior, e o pior — instrução concorrente faz o
  agente obedecer a duas regras incompatíveis.

## Consequências
`detect-stack.sh` ganha `instrucoes_de_outras_ferramentas` (lista); o booleano
`other_agent_configs` fica, agora cobrindo todos os arquivos. A saída de
`check-claims.sh` ganha cabeçalho por arquivo e `divergencias=N` quando há mais
de uma fonte; com só o `CLAUDE.md`, é idêntica à anterior.

Custo: a lista de arquivos e a regra de leitura do Claude Code são fato de
plataforma e mudam. Mudou, atualiza `outras-ferramentas.sh` e este ADR.
