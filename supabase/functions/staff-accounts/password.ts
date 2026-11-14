/**
 * Contraseñas de las cuentas del personal (G04). Puro y sin dependencias:
 * lo usan la Edge Function (Deno) y las pruebas unitarias (Node).
 */

/** Sin caracteres que se confunden al dictarlos (0/O, 1/l/I). */
const UPPER = "ABCDEFGHJKLMNPQRSTUVWXYZ";
const LOWER = "abcdefghijkmnopqrstuvwxyz";
const DIGITS = "23456789";
const ALPHABET = UPPER + LOWER + DIGITS;
/** Cuatro grupos de cuatro, separados por guiones: 19 caracteres. */
const GROUPS = 4;
const GROUP_SIZE = 4;

/** Mínimo de la contraseña que elige la persona (Auth exige 10 en local). */
export const MIN_PASSWORD_LENGTH = 10;
const MAX_PASSWORD_LENGTH = 72;

function pick(chars: string, random: number): string {
  return chars[random % chars.length];
}

/**
 * Contraseña temporal aleatoria (Web Crypto), legible para dictarla, con al
 * menos una mayúscula, una minúscula y un número. Se muestra una sola vez y
 * no se guarda en ningún lado.
 */
export function temporaryPassword(): string {
  const size = GROUPS * GROUP_SIZE;
  const bytes = new Uint32Array(size);
  crypto.getRandomValues(bytes);
  const chars = Array.from(bytes, (b) => pick(ALPHABET, b));
  // Garantiza las tres clases en posiciones distintas.
  chars[0] = pick(UPPER, bytes[0]);
  chars[5] = pick(LOWER, bytes[5]);
  chars[10] = pick(DIGITS, bytes[10]);
  const groups: string[] = [];
  for (let i = 0; i < size; i += GROUP_SIZE)
    groups.push(chars.slice(i, i + GROUP_SIZE).join(""));
  return groups.join("-");
}

/**
 * Revisa la contraseña que la persona elige en su primer ingreso. Devuelve
 * el motivo en español o null si sirve. Auth vuelve a validarla.
 */
export function passwordProblem(password: unknown, temporary?: string): string | null {
  if (typeof password !== "string") return "Escribe una contraseña.";
  if (password.length < MIN_PASSWORD_LENGTH)
    return `La contraseña necesita al menos ${MIN_PASSWORD_LENGTH} caracteres.`;
  if (password.length > MAX_PASSWORD_LENGTH)
    return `La contraseña puede tener hasta ${MAX_PASSWORD_LENGTH} caracteres.`;
  if (!/[A-Za-zÁÉÍÓÚáéíóúÑñ]/.test(password) || !/[0-9]/.test(password))
    return "Usa letras y números.";
  if (temporary && password === temporary)
    return "Elige una contraseña distinta de la temporal.";
  return null;
}
