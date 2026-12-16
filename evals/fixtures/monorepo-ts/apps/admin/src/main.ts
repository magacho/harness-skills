// Fronteira errada: app importa o interior de OUTRO app. Código compartilhado
// mora em packages/; app nenhum é dependência de outro.
import { MOEDA } from "../../web/src/config";
import { centavos } from "@mono/core";
console.log(MOEDA, centavos(1));
