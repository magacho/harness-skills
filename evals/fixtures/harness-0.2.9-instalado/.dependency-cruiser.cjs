// harness-generated: 0.2.9 sha=5fef03f75ddcd492
/**
 * Fronteiras de módulo — gerado por harness:install.
 *
 * Este arquivo começa com o mínimo verificável: ciclos e órfãos. Regra de
 * direção entre módulos é decisão de arquitetura, não de instalação — some
 * uma por vez, cada uma com ADR em docs/adr/.
 *
 * Alvos: src
 */
module.exports = {
  forbidden: [
    {
      name: "sem-ciclos",
      severity: "error",
      comment: "Ciclo é a maior causa de código emaranhado.",
      from: {},
      to: { circular: true },
    },
    {
      name: "sem-orfaos",
      severity: "warn",
      comment: "Módulo que ninguém importa: ou é entrypoint, ou é código morto.",
      from: { orphan: true, pathNot: "\\.d\\.ts$" },
      to: {},
    },
  ],
  options: {
    doNotFollow: { path: "node_modules" },
    // Sem isto o dependency-cruiser 18 não resolve import TypeScript sem
    // extensão ("./invoice"): registra o especificador cru, a regra de direção
    // não casa, e o import vira violação fantasma. A 16 resolvia sozinha.
    enhancedResolveOptions: {
      extensions: [".ts", ".tsx", ".d.ts", ".mts", ".cts", ".js", ".jsx", ".mjs", ".cjs", ".json"],
    },
    // A catraca é do harness, não da ferramenta (V8 → R7,R12): a comparação
    // com o baseline vive em .harness/gate-boundaries.sh, e não em
    // knownViolations. Baseline nativo é otimização, nunca requisito.
  },
};
