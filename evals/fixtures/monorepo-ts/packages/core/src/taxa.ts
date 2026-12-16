// Ciclo entre pacotes: core → billing → core.
import { faturar } from "../../billing/src/faturar";
export function taxa(v: number): number { return faturar(v) * 0.01; }
