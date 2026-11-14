// Lógica pura del escaneo de secretos y datos personales (docs/00, S5 y G5):
// los patrones y la revisión de un archivo, sin leer el disco ni preguntarle a
// git, para probarla en tests/unit/escanear-secretos.test.ts. Lo que lista los
// archivos, los lee y sale con código 1 vive en scripts/escanear-secretos.mjs.
//
// Un falso positivo se corrige afinando el patrón, nunca con una lista blanca
// de hallazgos (B8 del plan de arreglos del 29-oct-2026). Los patrones están
// escritos para no coincidir con su propio texto: este archivo también se
// revisa.

/**
 * Variables que guardan un secreto. Además de estos nombres, cualquiera que
 * termine en `_API_KEY`, `_SECRET_KEY`, `_PRIVATE_KEY`, `_SERVICE_ROLE_KEY`,
 * `_TOKEN`, `_SECRET` o `_PASSWORD` (F-353), y la firma del SRI y su clave
 * (`P12_BASE64`, `P12_PASSWORD`, también con `SRI_` delante).
 */
const SECRET_VARIABLES = [
  "ADMIN_PASSWORD",
  "DB_PASSWORD",
  "SUPABASE_SERVICE_ROLE_KEY",
  "SUPABASE_JWT_SECRET",
  "ANTHROPIC_API_KEY",
  "(?:SRI_)?P12_[A-Z0-9_]+",
  "RESEND_API_KEY",
  "LEGAL_WATCH_TOKEN",
  "JOBS_DISPATCH_TOKEN",
  "TEST_CLIENT_PASSWORD",
  "LOCAL_ADMIN_PASSWORD",
  "[A-Z][A-Z0-9_]*_(?:API_KEY|SECRET_KEY|PRIVATE_KEY|SERVICE_ROLE_KEY|TOKEN|SECRET|PASSWORD)",
].join("|");

/**
 * Lo que no es un valor sino su marcador de posición: `<tu clave>`, `[clave]`,
 * `***`, `$VAR` o `${VAR}`, `xxx` (también dentro, como `re_xxxx`), `...`,
 * `…`, comillas vacías o nada.
 */
const PLACEHOLDER = String.raw`(?!<|\[|\*|\$|x{3,}|\.\.\.|…|["']|$)(?!\S*x{3,})`;

/** Ni letra, ni cifra, ni `_` ni `-` (el borde de una llave que puede terminar en `-`). */
const NOT_KEY_CHAR = "(?![A-Za-z0-9_-])";

/** Cada patrón con su nombre, que es lo que dice el hallazgo. */
export const PATTERNS = [
  { name: "clave secreta de Supabase", re: /sb_secret_[A-Za-z0-9_-]{10,}/ },
  {
    name: "token JWT",
    re: /\beyJ[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{10,}/,
  },
  {
    // Se ignoran marcadores de posición: <password>, [password], ***, xxx, ${VAR}
    name: "URL de base con contraseña",
    re: /postgres(?:ql)?:\/\/[^:\s/]+:(?!<|\[|\*|\$|x{3,}|PASSWORD|CONTRASE)[^@\s]+@/,
  },
  { name: "clave privada", re: /-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----/ },
  {
    name: "contraseña o clave en texto plano",
    // Una línea que asigna un valor, también con `export`. Los espacios se
    // buscan solo en la misma línea: una variable vacía seguida de otra línea
    // no es un secreto. La forma YAML (`NOMBRE: valor`) no entra: marcaría
    // las contraseñas de prueba de la CI local (F-353).
    re: new RegExp(
      String.raw`^[ \t]*(?:export[ \t]+)?(?:${SECRET_VARIABLES})[ \t]*=[ \t]*["']?${PLACEHOLDER}\S+`,
      "m"
    ),
  },
  { name: "clave de API de Anthropic", re: /sk-ant-[A-Za-z0-9_-]{20,}/ },
  {
    // F-243: la llave que abre todos los respaldos cifrados.
    name: "llave privada de age (abre los respaldos)",
    re: /AGE-SECRET-KEY-1[0-9A-Z]{50,}/,
  },
  {
    name: "clave de API de Google",
    re: new RegExp(String.raw`\bAIza[0-9A-Za-z_-]{35}${NOT_KEY_CHAR}`),
  },
  { name: "token de GitHub", re: /\bgh[pousr]_[A-Za-z0-9]{36}\b/ },
  { name: "token fino de GitHub", re: /\bgithub_pat_[A-Za-z0-9_]{40,}\b/ },
  // Con `\b` delante: `measure_restaurante_hogar` no coincide.
  { name: "clave de API de Resend", re: /\bre_[A-Za-z0-9]{8,}_[A-Za-z0-9]{16,}\b/ },
  {
    name: "token de bot de Telegram",
    re: new RegExp(String.raw`\b[0-9]{8,10}:AA[A-Za-z0-9_-]{33}${NOT_KEY_CHAR}`),
  },
];

/**
 * Cédula ecuatoriana (10 dígitos que empiezan por provincia 01-24 o 30) en la
 * misma línea que la palabra cédula / holder_id / billing_id.
 */
const CEDULA_LINE = /c[eé]dula|holder_id|billing_id/i;
const CEDULA_NUMBER = /\b(?:0[1-9]|1[0-9]|2[0-4]|30)[0-9]{8}\b/;

/**
 * La firma electrónica del SRI nunca se versiona: se carga cifrada desde el
 * panel (Configuración → Facturación, docs/21).
 */
const SIGNATURE_FILE = /\.(p12|pfx)$/i;

/** Lo que no se lee: dependencias, el build, el lock y los binarios. */
export const SKIP = [
  /^node_modules\//,
  /^\.next\//,
  /^package-lock\.json$/,
  /\.(png|jpg|jpeg|webp|gif|ico|pdf|docx|woff2?)$/i,
];

/**
 * Los hallazgos de un texto: un patrón por archivo (`ruta: nombre`) y cada
 * línea con una cédula junto a la palabra (`ruta:línea: …`).
 * @param {string} text el contenido del archivo
 * @param {string} rel su ruta en el repositorio, con `/`
 * @returns {string[]}
 */
export function scanText(text, rel) {
  const findings = PATTERNS.filter(({ re }) => re.test(text)).map(
    ({ name }) => `${rel}: ${name}`
  );
  text.split("\n").forEach((line, i) => {
    if (CEDULA_LINE.test(line) && CEDULA_NUMBER.test(line)) {
      findings.push(`${rel}:${i + 1}: posible cédula real junto a la palabra cédula`);
    }
  });
  return findings;
}

/**
 * Los hallazgos de un archivo: un certificado de firma se marca por su nombre,
 * sin leerlo; lo de SKIP no se lee; el resto, por su texto.
 * @param {string} rel la ruta en el repositorio, con `/`
 * @param {() => string | null} read devuelve el texto, o null si no es un archivo legible
 * @returns {string[]}
 */
export function scanFile(rel, read) {
  if (SIGNATURE_FILE.test(rel)) {
    return [`${rel}: certificado de firma electrónica (.p12/.pfx)`];
  }
  if (SKIP.some((re) => re.test(rel))) return [];
  const text = read();
  return text === null ? [] : scanText(text, rel);
}
