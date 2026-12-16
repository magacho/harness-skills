import { centavos } from "../../core/src/money";
import { taxa } from "../../core/src/taxa";
export function faturar(v: number): number { return centavos(v) + (v > 1e9 ? taxa(0) : 0); }
