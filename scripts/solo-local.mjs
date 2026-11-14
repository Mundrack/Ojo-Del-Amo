/**
 * Regla B13 (docs/00): un script que escribe en la base o gasta la IA del
 * servidor solo lo hace en el Supabase de esta máquina, salvo que se le pida
 * a propósito con --allow-remote (contra producción, con permiso del dueño).
 * `.env.local` puede apuntar a producción: sin esta guardia, `npm run
 * i18n:carta -- en` escribía allí después del ingreso (F-176).
 */
const LOCAL_HOSTS = new Set(["127.0.0.1", "localhost"]);

/** true si la URL es del Supabase de esta máquina. */
export function isLocalSupabase(url) {
  try {
    return LOCAL_HOSTS.has(new URL(url).hostname);
  } catch {
    return false;
  }
}

/** El host de la URL para el mensaje, o la URL tal cual si no se puede leer. */
function hostOf(url) {
  try {
    return new URL(url).host;
  } catch {
    return String(url);
  }
}

/** Sale con 1 si la base no es local y no vino --allow-remote. */
export function assertLocalOrAllowed(url, args = process.argv) {
  if (isLocalSupabase(url) || args.includes("--allow-remote")) return;
  console.error(
    `La base ${hostOf(url)} no es local: agrega --allow-remote (regla B13; contra producción, con permiso del dueño).`
  );
  process.exit(1);
}
