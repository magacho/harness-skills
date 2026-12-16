// Importa o pacote vizinho pelo NOME, como num workspace real. Sem
// node_modules o nome não resolve para packages/b.
import { b } from "@acme/b";
import { util } from "@acme/b/util";
export const a = () => b() + util();
