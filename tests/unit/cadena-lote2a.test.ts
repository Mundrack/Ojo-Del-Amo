import { describe, expect, it } from "vitest";
import {
  collectFunctionEvents,
  functionHistory,
} from "../../scripts/sql-vigente-pure.mjs";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * La cadena de funciones del lote 2a, al integrarlo (3-nov; D83 y D84,
 * docs/09). Cada frente partió de la misma base (el lote 1 integrado), así
 * que si dos migraciones del lote redefinen la misma función desde la misma
 * versión, la posterior deshace en silencio a la anterior al aplicarlas en
 * orden, sin que nada falle. Solo pasó con `ai_week_input`: u2 la llevó a la
 * v4 (D86, `20261030025000`: los platos por la fecha de venta y solo lo
 * vendido) y u3 a otra v4 (D87, `20261030032000`: las fichas de la
 * competencia), las dos desde la v3. La de u3 se armó sobre la de u2 con una
 * fusión a tres vías de los cuerpos y pasó a v5. Esta prueba lee las
 * migraciones, sin base: fija la cadena, que la vigente conserve los dos
 * cambios y que ninguna otra función del lote tenga dos versiones. Lo que
 * hace la base lo prueban `verificar-ia-datos.sql` (bloque D86) y
 * `verificar-fichas-competencia.sql` §3.
 */
const LOTE_2A_FIRST = "20261030010000";
const LOTE_2A_LAST = "20261030048000";
/** La última del lote 1 (D61 a D84), ya aplicada en la base del dueño. */
const LOTE_1_LAST = "20261029345000";
const stamp = (file: string) => file.slice(0, LOTE_2A_FIRST.length);
const LOTE_2A = migrationFiles.filter(
  (f) => stamp(f) >= LOTE_2A_FIRST && stamp(f) <= LOTE_2A_LAST
);

const V3 = "20261015060000_ia_topes_mensual.sql";
const D86 = "20261030025000_marketing_por_fecha_de_venta.sql";
const D87 = "20261030032000_fichas_de_la_competencia.sql";
const D85 = "20261030020000_ia_nada_se_pierde.sql";

const HEAD = "create or replace function public.ai_week_input(";
/** Las dos líneas de D86 en `ai_week_input`: [la de la v3, la de la v4]. */
const D86_LINES: ReadonlyArray<readonly [string, string]> = [
  [
    "from public.mkt_orders(v_from, v_to, '{}'::jsonb) mo",
    "from public.mkt_orders_by_sale(v_from, v_to, '{}'::jsonb) mo",
  ],
  [
    "join public.order_items oi on oi.order_id = mo.order_id",
    "join public.order_items_sold oi on oi.order_id = mo.order_id",
  ],
];

const events = collectFunctionEvents(
  migrationFiles.map((file) => ({ file, sql: migrationText(file) }))
);

/** Las migraciones que crean o reemplazan una función, en orden. */
function definitions(name: string): string[] {
  return [
    ...new Set(
      events.filter((e) => e.kind === "create" && e.name === name).map((e) => e.file)
    ),
  ];
}

/** El cuerpo de `ai_week_input` en una migración (hasta su primer `revoke`). */
function weekInputIn(file: string): string {
  const sql = migrationText(file);
  const start = sql.lastIndexOf(HEAD);
  return sql.slice(start, sql.indexOf("\nrevoke", start));
}

/** El código sin las líneas que son solo comentario y con los espacios juntos. */
const code = (sql: string) =>
  sql
    .split("\n")
    .filter((l) => !/^\s*--/.test(l))
    .join("\n")
    .replace(/\s+/g, " ")
    .trim();

describe("lote 2a · ninguna función queda pisada por otra migración del lote", () => {
  it("las migraciones del lote van después de las del lote 1 y no repiten número", () => {
    expect(LOTE_2A).toContain(D86);
    expect(LOTE_2A).toContain(D87);
    const stamps = LOTE_2A.map(stamp);
    expect(new Set(stamps).size).toBe(stamps.length);
    const before = migrationFiles.filter((f) => stamp(f) < LOTE_2A_FIRST).at(-1);
    expect(before && stamp(before)).toBe(LOTE_1_LAST);
  });

  it("solo ai_week_input la definen dos migraciones del lote (armada a tres vías, D83 y D84)", () => {
    const byName = new Map<string, Set<string>>();
    for (const e of events) {
      if (e.kind !== "create" || !LOTE_2A.includes(e.file)) continue;
      byName.set(e.name, (byName.get(e.name) ?? new Set()).add(e.file));
    }
    const repeated = [...byName]
      .filter(([, files]) => files.size > 1)
      .map(([name, files]) => [name, [...files]]);
    expect(repeated).toEqual([["public.ai_week_input", [D86, D87]]]);
  });

  it("ai_media_to_remove v2 (D85, la conservación 7/365/90) es la única del lote", () => {
    const chain = definitions("public.ai_media_to_remove");
    expect(chain.filter((f) => LOTE_2A.includes(f))).toEqual([D85]);
  });
});

describe("lote 2a · ai_week_input: v3 → v4 (D86) → v5 (D87)", () => {
  it("la v4 va justo después de la v3 y la v5 justo después de la v4", () => {
    const chain = definitions("public.ai_week_input");
    const at = chain.indexOf(D86);
    expect(at).toBeGreaterThan(0);
    expect(chain.slice(at - 1, at + 2)).toEqual([V3, D86, D87]);
  });

  it("la v4 es la v3 con las dos líneas de D86, y nada más", () => {
    let expected = code(weekInputIn(V3));
    for (const [before, after] of D86_LINES) {
      expect(expected.split(code(before)).length - 1).toBe(1);
      expected = expected.replace(code(before), code(after));
    }
    expect(code(weekInputIn(D86))).toBe(expected);
  });

  it("la vigente conserva las dos líneas de D86 y las fichas de D87", () => {
    const vigente = code(latestFunctionBody("ai_week_input"));
    for (const [before, after] of D86_LINES) {
      expect(vigente).toContain(code(after));
      expect(vigente).not.toContain(code(before));
    }
    expect(vigente).toContain("'competitor_profiles', coalesce((");
  });

  it("el comentario vigente es el de la v5 y nombra las dos decisiones", () => {
    const [signature] = functionHistory(events, "ai_week_input");
    const comment = signature.extras.findLast((e) => e.kind === "comment");
    expect(comment?.file).toBe(D87);
    expect(comment?.text).toMatch(/v5 \(D86 y D87/);
  });
});
