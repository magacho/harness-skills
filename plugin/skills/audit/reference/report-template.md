# Relatório de auditoria — <repositório>

Data: <data> · Stack: <stack> · Layout: <layout> · Adaptador: <adaptador>

## Sumário

<Duas ou três frases: em que estado o harness está e qual é a maior alavanca.>

**Maior risco:** <um item>
**Maior ganho barato:** <um item>

## Remover

| item | por quê | regra |
|---|---|---|

## Corrigir

| item | estado atual | estado desejado | regra |
|---|---|---|---|

## Adicionar

| item | por quê | fase |
|---|---|---|

## Instruções falsas encontradas

<Saída de check-claims.sh. Se houver alguma, este é o primeiro item a corrigir:
o agente confia nelas e erra com confiança.>

## Instruções de outras ferramentas

<Uma linha por item de `instrucoes_de_outras_ferramentas`: arquivo, ferramenta,
relação, e o que fazer. Se a lista vier vazia, diga "nenhuma".

| arquivo | ferramenta | o Claude lê? | achados | proposta |
|---|---|---|---|---|

`paralelo` → não; `importado`/`mesmo-arquivo` → sim, como parte do `CLAUDE.md`;
`substitui-claude-md` → sim, **no lugar** dele — e a instalação muda isso.
Achados: as `FALSA` e `DIVERGE` daquele arquivo e as contradições lidas. A
proposta é sempre da pessoa decidir (ADR 0003): corrigir, importar ou manter
separado. Nunca "apagar" por existir.>

## Tamanho do contexto (C5)

<Saída de context-size-status.sh. Um achado por linha de `acima_do_alvo`, com o
número: `src/cobranca/CLAUDE.md — 22 linhas, alvo 15 (+7)`, e a seção que é
documentação disfarçada de instrução e por isso sai. Vai para *Remover*. Se
`estado` for `sem-claude-md`, diga isso — não é "contexto enxuto".>

## Testes

<Saída de test-status.sh. Runner declarado, arquivos e casos de teste, razão
teste/código, cobertura configurada (presença de config, não percentual) e se o
CI roda a suíte. Cada arquivo com `.skip`/`.only` é um achado em *Corrigir*.
Diga o que a catraca de testes congelaria na instalação (`catraca_de_testes`).>

## Fronteiras

<Estado do grafo, ciclos, dimensão do baseline. Se não houver adaptador para a
stack, declarar aqui explicitamente.>

## Trilha

<Saída de telemetry-status.sh, interpretada. O `estado` é o que importa, e os
quatro significam coisas diferentes:

- `medindo` — há trilha. Relate bloqueios por motivo, reprovações por gate e há
  quantos dias ela cobre. Número sem o tamanho da trilha ao lado não diz nada.
- `sem-emissor` — o harness é de uma versão anterior à telemetria. **Não escreva
  "0 bloqueios"**: ninguém estava medindo, e isso é lacuna da instalação, não
  fato sobre o repositório. Vai para *Adicionar*.
- `desligada` — decisão registrada do projeto. Registre e siga; não recomende
  religar sem perguntar.
- `vazia` — ligada e ainda sem evento. Diga isso, não "nada foi bloqueado".

Se `allow_efetivo` vier `false`, o modo predominante é `bypassPermissions` e o
`permissions.allow` daquele repositório não tem efeito algum — só as negações
são honradas. Isso é achado de risco, não rodapé: vai para *Corrigir*.>

## Parâmetros pendentes

- [ ] Teto de autonomia (default: supervisionado)
- [ ] Dono do harness — **obrigatório**
- [ ] Ritmo da catraca

## Conformidade

<Checklist preenchido.>

## Recomendação

<Instalar / instalar parcialmente / não instalar, com uma frase de justificativa.>
