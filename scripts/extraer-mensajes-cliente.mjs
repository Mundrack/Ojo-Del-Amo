// Copia pequeña de messages/*.json para el código de cliente que no puede
// usar el proveedor de next-intl (H33): `friendlyError` del panel y la página
// de error global. Importar el JSON entero metía ~45 kB (gzip) en el
// JavaScript inicial de todas las páginas. La fuente sigue siendo
// messages/*.json; `mensajes-en-cliente.test.ts` falla si la copia se atrasa.
// Desde B7.6 (F-107) lleva los errores de los siete idiomas: el panel los
// muestra en el suyo.
// Uso: npm run i18n:cliente
import { readFileSync, writeFileSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { LOCALES } from "../i18n/config.ts";

export const CLIENT_MESSAGES_FILE = "lib/i18n/client-messages.json";

/** Los textos planos de `errors.*` de un idioma (sin los grupos anidados). */
const flatErrors = (tree) =>
  Object.fromEntries(
    Object.entries(tree.errors).filter(([, value]) => typeof value === "string")
  );

/**
 * Lo que usa el cliente, por idioma: `errors.*` (solo los planos) en todos y
 * `error_page.*` en español e inglés (la página de error global).
 */
export function clientMessages(byLocale) {
  return Object.fromEntries(
    Object.entries(byLocale).map(([locale, tree]) => [
      locale,
      locale === "es" || locale === "en"
        ? { errors: flatErrors(tree), error_page: tree.error_page }
        : { errors: flatErrors(tree) },
    ])
  );
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const read = (locale) => JSON.parse(readFileSync(`messages/${locale}.json`, "utf8"));
  const data = clientMessages(Object.fromEntries(LOCALES.map((l) => [l, read(l)])));
  writeFileSync(CLIENT_MESSAGES_FILE, `${JSON.stringify(data, null, 2)}\n`);
  console.log(`Escrito ${CLIENT_MESSAGES_FILE}`);
}
