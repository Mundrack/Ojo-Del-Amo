// Edge Function `asset-documents` (G15b, docs/37): sube y abre los documentos
// de un activo fijo (factura, fotos, garantía, acta de baja, denuncia). El
// bucket es privado y no tiene ninguna policy: solo esta función, con la
// clave secreta que inyecta Supabase (regla S14), toca los archivos, y
// siempre después de que la base diga que sí con el JWT de quien llama
// (assets.manage para subir, assets.view y un motivo para abrir).
//   · prepare {asset_id, doc_type, file_name, mime, size}: la fila y una URL
//     firmada para subir;
//   · finalize {id}: el tipo real por los primeros bytes, los metadatos de
//     las fotos fuera y la huella SHA-256. Queda «en revisión» (DR37);
//   · open {id, reason}: la huella en la bitácora y una URL de 60 segundos.
// El camino es el mismo de G10 y G14a: `_shared/private-files.ts`.
import { servePrivateFiles } from "../_shared/private-files.ts";

servePrivateFiles({
  bucket: "asset-documents",
  noun: "el documento del activo",
  rpc: {
    prepare: "asset_document_prepare",
    authorize: "asset_document_finalize_authorize",
    finalize: "asset_document_finalize",
    open: "asset_document_open",
  },
});
