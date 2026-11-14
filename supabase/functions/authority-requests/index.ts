// Edge Function `authority-requests` (G06, docs/21 G06): el PDF (o la foto)
// del oficio de una autoridad en un bucket privado sin policies. El mismo
// camino de G10 (`_shared/private-files.ts`): la base decide con el JWT de
// quien llama (permiso `customers.export` para subir y `customers.view` con
// motivo para abrir) y recién entonces la función firma la subida o la
// lectura (60 s). La exportación de datos no pasa por aquí: es la RPC
// `authority_request_export`, que exige MFA.
import { servePrivateFiles } from "../_shared/private-files.ts";

servePrivateFiles({
  bucket: "authority-requests",
  noun: "el oficio",
  rpc: {
    prepare: "authority_file_prepare",
    authorize: "authority_file_finalize_authorize",
    finalize: "authority_file_finalize",
    open: "authority_file_open",
  },
});
