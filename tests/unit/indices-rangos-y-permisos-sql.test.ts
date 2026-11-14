import { describe, expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * Frente E9 del lote 2b («La base: índices, rangos y permisos por omisión»).
 * Esta prueba no necesita base: lee las migraciones y cuida su forma. Lo que
 * hace la base lo prueba `scripts/sql/verificar-indices-rangos-y-permisos.sql`.
 *
 * F-367 (migración 20261030175000): `jobs_dispatch` v12 es la v11 de F-336
 * (20261029325000) con un solo cambio, en la rama `receipt-cleanup`: encola
 * antes las capturas sin usar y mira también los archivos de facturas de
 * prueba sin factura.
 *
 * D106 (migración 20261030170000, §1 y §2): `anon` no recibe nada por
 * omisión. Ninguna migración de después vuelve a darle, por omisión, SELECT en
 * las tablas o algo en las secuencias, ni un privilegio sobre una secuencia
 * (la puerta de verdad es `verify:privileges`, contra el catálogo).
 */
const V11 = "20261029325000_despertador_sin_token_avisa.sql";
const F367 = "20261030175000_despertador_mira_capturas_sin_usar_y_facturas_de_prueba.sql";
const D106 = "20261030170000_indices_rangos_y_anon_sin_privilegios_por_omision.sql";

/** El cuerpo de una función en una migración dada (hasta su primer `revoke`, como `latestFunctionBody`). */
function bodyIn(file: string, name: string): string {
  const sql = migrationText(file);
  const start = sql.lastIndexOf(`create or replace function public.${name}(`);
  if (start < 0) throw new Error(`${file} no define ${name}`);
  const end = sql.indexOf("\nrevoke", start);
  return sql.slice(start, end < 0 ? undefined : end);
}

/** El código sin las líneas que son solo comentario y con los espacios juntos. */
function code(sql: string): string {
  return sql
    .split("\n")
    .filter((line) => !/^\s*--/.test(line))
    .join("\n")
    .replace(/\s+/g, " ")
    .trim();
}

/** El trozo de `text` entre `from` (incluido) y `to` (incluido); falla si falta alguno. */
function between(text: string, from: string, to: string): string {
  const start = text.indexOf(from);
  const end = text.indexOf(to, start);
  if (start < 0 || end < 0) throw new Error(`no está «${from}» … «${to}»`);
  return text.slice(start, end + to.length);
}

const BRANCH = "if p_function = 'receipt-cleanup'";
/** Lo que la limpieza diaria ya miraba antes de F-367 (F-124 y B8.8). */
const BEFORE = [
  "not exists (select 1 from public.receipt_cleanup_queue where processed_at is null)",
  "jsonb_array_length(public.invoices_expired(1)) = 0",
  "jsonb_array_length(public.employee_documents_to_remove(1)) = 0",
  "jsonb_array_length(public.compliance_receipts_to_remove(1)) = 0",
  "jsonb_array_length(public.asset_documents_to_remove(1)) = 0",
  "jsonb_array_length(public.authority_files_to_remove(1)) = 0",
  "jsonb_array_length(public.ai_media_to_remove(1)) = 0",
];

describe("F-367: el despertador de la limpieza diaria (20261030175000)", () => {
  const v12 = () => code(bodyIn(F367, "jobs_dispatch"));
  /** La rama de la limpieza diaria de la v12: encolar, decidir y salir. */
  const branch12 = () =>
    between(
      v12(),
      `${BRANCH} then perform public.receipts_enqueue_orphans();`,
      "return; end if; end if;"
    );

  it("la v12 es la vigente", () => {
    expect(code(latestFunctionBody("jobs_dispatch"))).toBe(v12());
  });

  it("encola las capturas sin usar antes de decidir y mira los archivos de facturas de prueba", () => {
    const branch = branch12();
    expect(branch.indexOf("perform public.receipts_enqueue_orphans();")).toBeLessThan(
      branch.indexOf("if not exists")
    );
    expect(branch).toContain("jsonb_array_length(public.invoice_orphan_files(1)) = 0");
    // Lo de antes sigue: verificar-ia-medios.sql §7 busca tres de estos nombres.
    for (const part of BEFORE) expect(branch).toContain(part);
  });

  it("lo demás de la función queda igual que en la v11", () => {
    const v11 = code(bodyIn(V11, "jobs_dispatch"));
    const branch11 = between(v11, BRANCH, "return; end if;");
    expect(v12().replace(branch12(), "<rama>")).toBe(v11.replace(branch11, "<rama>"));
  });

  it("sigue interna: revoke de public, anon y authenticated, sin grant", () => {
    const sql = migrationText(F367);
    expect(sql).toContain(
      "revoke all on function public.jobs_dispatch(text) from public, anon, authenticated;"
    );
    expect(sql).not.toMatch(/grant execute on function public\.jobs_dispatch/);
  });
});

describe("D106: anon sin privilegios por omisión (20261030170000)", () => {
  it("la migración revoca las secuencias y el SELECT sin policy, y sus privilegios por omisión", () => {
    const sql = code(migrationText(D106));
    expect(sql).toContain("revoke all on sequence %s from public, anon");
    expect(sql).toContain("revoke select on table %s from public, anon");
    expect(sql).toContain(
      "alter default privileges for role postgres in schema public revoke all on sequences from anon;"
    );
    expect(sql).toContain(
      "alter default privileges for role postgres in schema public revoke select on tables from anon;"
    );
  });

  it("ninguna migración de después se los vuelve a dar a anon", () => {
    const later = migrationFiles.filter((file) => file > D106);
    for (const file of later) {
      const sql = code(migrationText(file)).toLowerCase();
      expect(sql, file).not.toMatch(
        /alter default privileges[^;]*\bgrant\b[^;]*\bto\b[^;]*\banon\b/
      );
      expect(sql, file).not.toMatch(
        /\bgrant\b[^;]*\bon\s+(all\s+)?sequences?\b[^;]*\banon\b/
      );
    }
  });
});
