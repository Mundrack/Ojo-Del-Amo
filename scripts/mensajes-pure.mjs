/**
 * Leer y reescribir los archivos de messages/ igual en todos los scripts de
 * idiomas (`i18n:check`, `i18n:add`/`i18n:sync`, `i18n:completar`): el árbol
 * de es.json manda la forma y el orden; los pendientes van en orden alfabético.
 */
import { renameSync, writeFileSync } from "node:fs";

/**
 * Escribe un JSON de una vez: primero a `<archivo>.tmp` y después lo
 * renombra, así un corte no deja el archivo a medias (revisión adversaria de
 * B7).
 */
export function writeJsonAtomic(path, value) {
  const tmp = `${path}.tmp`;
  writeFileSync(tmp, JSON.stringify(value, null, 2) + "\n", "utf8");
  renameSync(tmp, path);
}

/** `{a: {b: "x"}}` → Map("a.b" → "x"); las listas usan índices numéricos. */
export function flatten(value, prefix = "", out = new Map()) {
  for (const [key, child] of Object.entries(value)) {
    const path = prefix ? `${prefix}.${key}` : key;
    if (child && typeof child === "object") flatten(child, path, out);
    else out.set(path, child);
  }
  return out;
}

/** Reconstruye la forma de es.json (objetos y listas, en su orden) con los textos del mapa. */
export function rebuild(source, flat, prefix = "") {
  if (Array.isArray(source))
    return source.map((v, i) => rebuild(v, flat, `${prefix}.${i}`));
  if (source && typeof source === "object") {
    return Object.fromEntries(
      Object.entries(source).map(([k, v]) => [
        k,
        rebuild(v, flat, prefix ? `${prefix}.${k}` : k),
      ])
    );
  }
  return flat.get(prefix) ?? source;
}

/** Un objeto con sus claves en orden alfabético (como se guardan los pendientes). */
export function sortedObject(obj) {
  return Object.fromEntries(Object.entries(obj).sort(([a], [b]) => a.localeCompare(b)));
}
