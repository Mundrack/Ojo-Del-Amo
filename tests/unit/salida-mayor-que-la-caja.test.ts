import { describe, expect, it } from "vitest";
import {
  collectFunctionEvents,
  functionHistory,
} from "../../scripts/sql-vigente-pure.mjs";
import es from "@/messages/es.json";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D118 §2 (lote 6, 4-nov; revisión del frente de caja): una salida o un
 * retiro que dejaría lo esperado del turno bajo 0 lo autoriza otra persona,
 * aunque no pase el umbral. Con 42,00 esperados, un retiro de 45 pasaba sin
 * autorización y lo esperado quedaba en -3,00 (ensayo I5 del revisor).
 * `register_cash_movement` v4 (migración 20261104135000) es la v3 de F-137
 * con un bloque, una variable y un dato más en la bitácora, y nada más. Lo
 * que hace lo prueba `scripts/sql/verificar-caja-retiros.sql` §3.
 */
const NEW = "20261104135000_salida_mayor_que_la_caja_se_autoriza.sql";
/** La v3 (F-137). */
const BEFORE = "20261027230000_retiros_del_turno_y_fondo.sql";

/** Lo único que cambia (sin contar comentarios), en orden. */
const CHANGES: [before: string, after: string][] = [
  [
    "v_summed boolean := false; v_id uuid;",
    "v_summed boolean := false; v_over boolean := false; v_id uuid;",
  ],
  [
    "v_needs := v_summed; end if;",
    `v_needs := v_summed; end if;
     if not v_needs and v_kind in ('out', 'withdrawal') then
       v_over := coalesce(public.cash_expected(v_session.id), 0) - round(v_amount, 2) < 0;
       v_needs := v_over;
     end if;`,
  ],
  ["'summed', v_summed));", "'summed', v_summed, 'over_expected', v_over));"],
];

/** El cuerpo de una función en una migración dada (hasta su primer `revoke`). */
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

/** El cuerpo de antes con los cambios aplicados (cada «antes» aparece una vez). */
function applied(body: string, changes: [string, string][]): string {
  let out = code(body);
  for (const [before, after] of changes) {
    const snippet = code(before);
    expect(out.split(snippet).length - 1, snippet).toBe(1);
    out = out.replace(snippet, () => code(after));
  }
  return out;
}

const events = collectFunctionEvents(
  migrationFiles.map((file) => ({ file, sql: migrationText(file) }))
);

describe("register_cash_movement v4 (D118 §2): una salida mayor que la caja se autoriza", () => {
  it("la vigente es la de la migración nueva y la anterior es la v3 de F-137", () => {
    const files = migrationFiles.filter((f) =>
      migrationText(f).includes(
        "create or replace function public.register_cash_movement("
      )
    );
    expect(files.slice(-2)).toEqual([BEFORE, NEW]);
    const [signature, ...others] = functionHistory(events, "register_cash_movement");
    expect(others).toHaveLength(0);
    expect(signature.definition?.file).toBe(NEW);
    expect(code(latestFunctionBody("register_cash_movement"))).toBe(
      code(bodyIn(NEW, "register_cash_movement"))
    );
  });

  it("es la v3 con su bloque después de la suma de F-137, y nada más", () => {
    expect(code(bodyIn(NEW, "register_cash_movement"))).toBe(
      applied(bodyIn(BEFORE, "register_cash_movement"), CHANGES)
    );
  });

  it("la respuesta no dice cuánto hay: sigue con ok, id, needs_approval y summed", () => {
    expect(code(latestFunctionBody("register_cash_movement"))).toContain(
      "return jsonb_build_object('ok', true, 'id', v_id, 'needs_approval', v_needs, 'summed', v_summed);"
    );
  });

  it("los mismos permisos, SECURITY DEFINER con search_path, y el comentario con D118", () => {
    const body = latestFunctionBody("register_cash_movement");
    expect(body).toMatch(/language plpgsql security definer\s+set search_path = public/);
    const sql = migrationText(NEW);
    expect(sql).toContain(
      "revoke all on function public.register_cash_movement(jsonb) from public, anon;"
    );
    expect(sql).toContain(
      "grant execute on function public.register_cash_movement(jsonb) to authenticated;"
    );
    const [signature] = functionHistory(events, "register_cash_movement");
    const comment = signature.extras.findLast((e) => e.kind === "comment");
    expect(comment?.file).toBe(NEW);
    expect(comment?.text).toContain("D118 §2");
  });

  it("la pantalla del turno lo dice sin decir el monto", () => {
    const hint = es.admin.management.cash.approval_hint;
    expect(hint).toContain("mayor que lo que debería haber en la caja");
    expect(hint.split("{amount}").length - 1).toBe(2);
  });
});
