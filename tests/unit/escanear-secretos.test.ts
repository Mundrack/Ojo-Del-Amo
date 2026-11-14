import { describe, expect, it, vi } from "vitest";
import {
  PATTERNS,
  scanFile,
  scanText,
  SKIP,
} from "../../scripts/escanear-secretos-pure.mjs";

/**
 * F-353 (S5 y G5 de docs/00): el escáner de secretos que corre en el
 * pre-commit y en `npm run check` reconoce las llaves que usa el proyecto. Las
 * llaves de este archivo son inventadas y se arman por partes: así el archivo
 * no tiene nada con forma de llave y el escáner lo revisa como a cualquier
 * otro, sin excepción.
 */
const FILE = "docs/ejemplo.md";

/** Los nombres de lo que el escáner marca en ese texto. */
function found(text: string): string[] {
  return scanText(text, FILE).map((f) => f.slice(`${FILE}: `.length));
}

const AGE =
  "AGE-SECRET-KEY-1" + "QPZRY9X8GF2TVDW0S3JN54KHCE6MUA7L".repeat(2).slice(0, 58);
const GOOGLE = "AIza" + "Sy" + "A".repeat(30) + "b-_";
const GITHUB = "ghp_" + "A1b2C3d4E5".repeat(3) + "F6g7H8";
const GITHUB_FINE =
  "github_pat_" + "11ABCDEFG".repeat(2) + "0123" + "_" + "x9".repeat(29) + "z";
const RESEND = "re_" + "Ab3dE5gH" + "_" + "N".repeat(12) + "k7" + "Q".repeat(10);
const TELEGRAM = "123456789" + ":AA" + "Hd".repeat(16) + "-";

describe("escáner de secretos: las llaves que faltaban (F-353)", () => {
  it.each([
    ["llave privada de age (abre los respaldos)", AGE],
    ["clave de API de Google", GOOGLE],
    ["token de GitHub", GITHUB],
    ["token fino de GitHub", GITHUB_FINE],
    ["clave de API de Resend", RESEND],
    ["token de bot de Telegram", TELEGRAM],
  ])("marca %s", (name, key) => {
    expect(found(`clave: ${key}\n`)).toContain(name);
    expect(found(`"${key}"`)).toContain(name);
  });

  it("una llave de Google o de Telegram que termina en «-» también se marca", () => {
    expect(GOOGLE.endsWith("_")).toBe(true);
    expect(found(`key=${GOOGLE.slice(0, -1)}-"`)).toContain("clave de API de Google");
    expect(found(`(${TELEGRAM})`)).toContain("token de bot de Telegram");
  });

  it("no marca identificadores ni llaves cortadas", () => {
    expect(found("const measure_restaurante_hogar = 1;")).toEqual([]);
    // Resend: «re_» tiene que empezar la palabra, y su segunda parte es larga.
    expect(found("measure_restaurantes_principalesdelcentro")).toEqual([]);
    expect(found("re_intentos_pendientes")).toEqual([]);
    expect(found("AIza" + "corta")).toEqual([]);
    expect(found("ghp_" + "corta")).toEqual([]);
    expect(found("12345:AA" + "x".repeat(33))).toEqual([]);
    expect(found("AGE-SECRET-KEY-1" + "corta")).toEqual([]);
  });
});

describe("escáner de secretos: variables con un valor en texto plano (F-353)", () => {
  const RULE = "contraseña o clave en texto plano";

  it.each([
    ["con export", "export RESEND_API_KEY=" + RESEND],
    ["un *_TOKEN", "GITHUB_TOKEN=" + GITHUB],
    ["un *_SECRET_KEY", "AGE_SECRET_KEY=" + AGE],
    ["un *_API_KEY", "GEMINI_API_KEY=" + "clave-de-prueba-123"],
    ["con espacios y comillas", "  DB_PASSWORD = 'hunter22hunter22'"],
    ["la firma del SRI", "P12_BASE64=" + "MIIK" + "Qg".repeat(10)],
    ["la clave de la firma", "SRI_P12_PASSWORD=" + "Firma-2026"],
    ["el token del vigilante", "LEGAL_WATCH_TOKEN=" + "abc123def456"],
  ])("marca %s", (_label, line) => {
    expect(found(line)).toContain(RULE);
  });

  it.each([
    ["un marcador <…>", "GEMINI_API_KEY=<tu clave>"],
    ["xxx dentro del valor", "RESEND_API_KEY=re_" + "x".repeat(12)],
    ["otra variable", 'export SUPABASE_JWT_SECRET="$JWT_SECRET"'],
    [
      "un secreto de GitHub Actions",
      "LEGAL_WATCH_TOKEN=${{ secrets.LEGAL_WATCH_TOKEN }}",
    ],
    ["vacía", "ADMIN_PASSWORD="],
    ["comillas vacías", 'ADMIN_PASSWORD=""'],
    ["tres puntos", "ANTHROPIC_API_KEY=..."],
    ["puntos suspensivos", "ANTHROPIC_API_KEY=…"],
    ["asteriscos", "ADMIN_PASSWORD=***"],
    ["corchetes", "ADMIN_PASSWORD=[contraseña]"],
    ["una propiedad de un objeto", "  SUPABASE_JWT_SECRET: ctx.jwtSecret,"],
    // La forma YAML queda fuera a propósito (F-353): la CI local tiene sus
    // contraseñas de prueba así.
    ["la forma YAML", "ADMIN_PASSWORD: Demo-2026-xyz!"],
    ["una constante de código", "const MAX_P12_BASE64 = 200_000;"],
    ["vacía y el valor en la línea de abajo", "ADMIN_PASSWORD=\nOTRA=1"],
  ])("no marca %s", (_label, line) => {
    expect(found(line)).not.toContain(RULE);
  });
});

describe("escáner de secretos: lo que ya marcaba sigue igual", () => {
  it("la clave de Anthropic, la URL de base con contraseña y la clave privada", () => {
    expect(found("sk-ant-" + "api03-" + "a".repeat(24))).toEqual([
      "clave de API de Anthropic",
    ]);
    expect(
      found("postgresql://postgres:" + "Secreta123" + "@db.local:5432/postgres")
    ).toEqual(["URL de base con contraseña"]);
    expect(found("postgresql://postgres:<password>@db.local:5432/postgres")).toEqual([]);
    expect(found("-----BEGIN " + "PRIVATE KEY-----")).toEqual(["clave privada"]);
  });

  it("una cédula con la palabra en la misma línea, con su número de línea", () => {
    const number = "17" + "00000000";
    expect(scanText(`uno\ncédula: ${number}\n`, FILE)).toEqual([
      `${FILE}:2: posible cédula real junto a la palabra cédula`,
    ]);
    expect(scanText(`número ${number}`, FILE)).toEqual([]);
  });

  it("cada patrón tiene un nombre propio: el hallazgo dice cuál fue", () => {
    const names = PATTERNS.map((p) => p.name);
    expect(new Set(names).size).toBe(names.length);
    for (const name of names) expect(name.trim()).not.toBe("");
  });
});

describe("escáner de secretos: qué archivos lee", () => {
  it("un certificado de firma se marca por su nombre, sin leerlo", () => {
    const read = vi.fn(() => "");
    expect(scanFile("certificados/firma.P12", read)).toEqual([
      "certificados/firma.P12: certificado de firma electrónica (.p12/.pfx)",
    ]);
    expect(scanFile("firma.pfx", read)).toHaveLength(1);
    expect(read).not.toHaveBeenCalled();
  });

  it("no lee las dependencias, el build, el lock ni los binarios", () => {
    const read = vi.fn(() => "sk-ant-" + "a".repeat(30));
    for (const rel of [
      "node_modules/x/index.js",
      ".next/server/app.js",
      "package-lock.json",
      "public/hero-parrilla.webp",
    ]) {
      expect(scanFile(rel, read), rel).toEqual([]);
    }
    expect(read).not.toHaveBeenCalled();
    expect(SKIP.some((re) => re.test("scripts/escanear-secretos-pure.mjs"))).toBe(false);
  });

  it("lee el resto y devuelve sus hallazgos; un archivo que no se puede leer no tiene", () => {
    expect(scanFile("lib/x.ts", () => "sk-ant-" + "a".repeat(30))).toEqual([
      "lib/x.ts: clave de API de Anthropic",
    ]);
    expect(scanFile("lib/borrado.ts", () => null)).toEqual([]);
  });
});
