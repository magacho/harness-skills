// Importa o pacote vizinho pelo NOME, como num workspace real. Sem
// node_modules, o adaptador mapeia o nome para packages/b pelo package.json.
import { b } from "@acme/b";
import { util } from "@acme/b/util";
export const a = () => b() + util();
