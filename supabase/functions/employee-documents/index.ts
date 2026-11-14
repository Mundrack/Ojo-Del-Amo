// Edge Function `employee-documents` (G10, docs/21): sube y abre los
// documentos del empleado. El bucket es privado y no tiene ninguna policy:
// solo esta función, con la clave secreta que inyecta Supabase (regla S14),
// toca los archivos, y siempre después de que la base diga que sí con el JWT
// de quien llama (permiso del tipo, acuerdo de confidencialidad, motivo).
//   · prepare {employee_id, type_id, file_name, mime, size, …}: la fila y una
//     URL firmada para subir;
//   · finalize {id}: el tipo real por los primeros bytes, los metadatos de
//     las fotos fuera y la huella SHA-256. Queda «en revisión» (DR37);
//   · open {id, reason}: la huella en la bitácora y una URL de 60 segundos.
// El camino es el mismo de los comprobantes de G14a (`compliance-files`):
// `_shared/private-files.ts`.
import { servePrivateFiles } from "../_shared/private-files.ts";

servePrivateFiles({
  bucket: "employee-documents",
  noun: "el documento",
  rpc: {
    prepare: "employee_document_prepare",
    authorize: "employee_document_finalize_authorize",
    finalize: "employee_document_finalize",
    open: "employee_document_open",
  },
});
