# Instruções para agentes

Fixture de #12. Forma vista em repositórios de terceiro: instruções no
`AGENTS.md`, `CLAUDE.md` como link para ele, e comandos dentro de bloco cercado.

## Comandos

```bash
pnpm install          # embutido do gerenciador: não é afirmação sobre script
pnpm test
pnpm typecheck
pnpm lint             # FALSA: não há script lint
```

- Um arquivo de teste: `pnpm vitest run <arquivo>` (binário de dependência)
- Docs: `pnpm --filter docs build` (script de outro pacote)
- Ferramenta externa: `npx skills add x`
- Corrigir formatação: `pnpm fix`

## Layout

- `packages/nucleo/src/`: o núcleo
- `packages/antigo/`: FALSA — o diretório foi renomeado e a instrução ficou
- `nucleo/mini` é especificador de import, não caminho: não pode ser acusado
