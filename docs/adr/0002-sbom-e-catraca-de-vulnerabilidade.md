# ADR 0002 — SBOM gerado do artefato e catraca de vulnerabilidade

**Status:** proposto — aceito quando o mantenedor fechar as decisões em aberto da
[especificação](../specs/sbom.md#11-decisões-em-aberto); a implementação segue as
issues da §12 dela.

## Contexto
O harness verifica o código que o agente escreve, e nada do que o agente
**traz**: biblioteca, imagem base, pacote de sistema dentro da imagem, action de
CI. É a mesma assimetria do §1 do `INTENT` com outro objeto — o agente sugere a
versão que viu no treino com a mesma fluência com que sugere a atual, e a do
treino é, por construção, a que já teve tempo de acumular CVE. O teste passa, o
PR é aprovado, e a vulnerabilidade chega ao review — quando chega — como achado
humano. É R2 falhando.

Duas diferenças tornam o problema diferente das catracas que já existem:

1. **O achado muda sem o código mudar.** Uma CVE publicada hoje contra uma
   dependência de dois anos atrás aparece no próximo turno de uma tarefa que não
   tocou em dependência nenhuma. Gate que reprova isso é o fracasso nº 1 do
   `INTENT` — ruído, gate desligado em duas semanas.
2. **O oráculo precisa de rede.** A base de vulnerabilidades é externa e envelhece.
   Um `0 CVEs` sobre base de três meses é zero desconhecido, não zero medido (V13).

## Decisão
1. **Inventário e julgamento são dois passos.** O SBOM é gerado do artefato —
   lockfile, imagem, diretório — e é determinístico dado o commit. A varredura
   lê o SBOM e depende do dia. Separá-los permite gerar uma vez e varrer de novo
   na cadência, e publicar o inventário sem publicar o julgamento.
2. **Formato canônico CycloneDX JSON**; SPDX só por conversão, quando o adotante
   precisar para conformidade. Um formato só dentro do harness: dois divergiriam
   na primeira correção.
3. **Gerador Syft, varredor Grype, como default — e a catraca é do harness**, não
   do varredor (V8 aplicada a CVE). A saída é normalizada para uma lista de
   achados e comparada com um baseline versionado. Trocar o varredor por Trivy ou
   OSV-Scanner é trocar o normalizador, não a catraca. Não há contrato de
   "adaptador de varredor" escrito: um exemplo só não sustenta abstração
   (fracasso nº 7).
4. **Duas classes de achado, duas reações:**
   - **introduzida** — o componente naquela versão não existia antes da mudança.
     A mudança trouxe a CVE: reprova no turno e no PR, acima do limiar de
     severidade;
   - **divulgada** — o componente já estava lá e a CVE é nova. Não é da tarefa:
     nunca reprova turno nem PR alheio. Vai para a **cadência**, que reprova até o
     dono triar — corrigir, ou aceitar com motivo e validade.
5. **O baseline é a lista de CVEs aceitas, com motivo.** Na instalação, todo o
   legado entra como `congelado na instalação` (V7). Depois disso só entra por
   aceite explícito com data de validade; aceite vencido volta a reprovar na
   cadência. É a única catraca do harness que pode crescer — e cresce apenas por
   decisão escrita, revisada como código (G5).
6. **Lugar na pirâmide:** nada por edição; no turno só quando a sessão tocou
   manifesto ou lockfile, com base local e sem rede; imagem e varredura completa
   no CI; divulgadas na cadência. Custo proporcional ao valor (R9).
7. **O gate não corrige.** Não atualiza dependência, não reconstrói imagem, não
   escreve fora de `.harness/`. Diz a versão que corrige e para.

## Alternativas descartadas
- **Trivy como peça única** (inventário e varredura). Menos peças, mas inventário e
  julgamento num binário só impedem varrer de novo o SBOM do commit antigo sem
  regerá-lo. Continua utilizável trocando o normalizador.
- **OSV-Scanner como default.** Excelente em lockfile, fraco em pacote de sistema
  dentro de imagem — exatamente a metade que a issue pede.
- **`npm audit` e equivalentes por linguagem.** Um por ecossistema, cada um com
  formato e baseline próprios: é a armadilha que a V8 existe para evitar, e não
  cobre imagem.
- **Reprovar toda CVE acima do limiar, sem classes.** Correto no papel; na
  prática toda segunda-feira um PR sem relação com dependência fica vermelho.

## Consequências
É o primeiro gate do harness que **não depende do adaptador de linguagem**: o
Syft cataloga dezenas de ecossistemas. Projeto Python, JVM ou Go — hoje sem
catraca de fronteira — ganha catraca de vulnerabilidade. A cobertura é declarada
por ecossistema, porque catalogar não é o mesmo que resolver versão: componente
sem versão resolvida é lacuna dita em voz alta (D4, V13).

Custo: duas ferramentas externas, uma base que precisa de rede para ser
atualizada, e um tipo de baseline com data de validade. Aceitamos em troca de
R2 sobre o que o agente traz, não só sobre o que ele escreve.

Não cria resultado novo no `INTENT`: R2, R5, R6, R7, R9 e R12 cobrem. Se a revisão do
mantenedor concluir que segurança da cadeia de suprimento merece R próprio, o
`INTENT` muda primeiro e as regras propostas na especificação são revistas.
