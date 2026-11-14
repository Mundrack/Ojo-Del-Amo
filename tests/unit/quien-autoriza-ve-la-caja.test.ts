import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  collectFunctionEvents,
  functionHistory,
} from "../../scripts/sql-vigente-pure.mjs";
import es from "@/messages/es.json";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D118 §2, quien autoriza (lote 6, 4-nov; verificación del frente de caja):
 * register_cash_movement v4 pide autorización para una salida o un retiro
 * que dejaría lo esperado del turno bajo 0 y deja la decisión a quien
 * autoriza, pero su lista solo traía el monto, el tipo, el motivo, la caja,
 * quién y la hora. `my_cash_context` v4 (migración 20261104137000) es la v3
 * de F-154 con un dato más en cada fila pendiente (`over_expected`), y nada
 * más. Lo que hace lo prueba `scripts/sql/verificar-caja-retiros.sql` §4.
 */
const NEW = "20261104137000_quien_autoriza_ve_si_la_caja_queda_bajo_cero.sql";
/** La v3 (F-154). */
const BEFORE = "20261027290000_supervisar_la_caja.sql";

/** Lo único que cambia (sin contar comentarios). */
const BEFORE_ROW = "'by', pr.email, 'register_name', r.name)";
const AFTER_ROW = `'by', pr.email, 'register_name', r.name,
  'over_expected', m.kind in ('out', 'withdrawal')
                   and coalesce(public.cash_expected(s.id), 0) - m.amount < 0)`;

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

const events = collectFunctionEvents(
  migrationFiles.map((file) => ({ file, sql: migrationText(file) }))
);

describe("my_cash_context v4 (D118 §2): quien autoriza ve si la caja queda bajo 0", () => {
  it("la vigente es la de la migración nueva y la anterior es la v3 de F-154", () => {
    const files = migrationFiles.filter((f) =>
      migrationText(f).includes("create or replace function public.my_cash_context(")
    );
    expect(files.slice(-2)).toEqual([BEFORE, NEW]);
    const [context, ...others] = functionHistory(events, "my_cash_context");
    expect(others).toHaveLength(0);
    expect(context.definition?.file).toBe(NEW);
    expect(code(latestFunctionBody("my_cash_context"))).toBe(
      code(bodyIn(NEW, "my_cash_context"))
    );
  });

  it("es la v3 con over_expected en cada fila pendiente, y nada más", () => {
    const before = code(bodyIn(BEFORE, "my_cash_context"));
    expect(before.split(code(BEFORE_ROW)).length - 1).toBe(1);
    expect(code(bodyIn(NEW, "my_cash_context"))).toBe(
      before.replace(code(BEFORE_ROW), () => code(AFTER_ROW))
    );
  });

  it("la caja sigue sin lo esperado: el turno propio no lo trae", () => {
    const body = code(latestFunctionBody("my_cash_context"));
    const session = body.slice(body.indexOf("'session'"), body.indexOf("'approvals'"));
    expect(session).not.toMatch(/expected/);
    expect(body).toContain("and m.created_by <> v_uid");
    expect(body).toContain("public.has_permission('cash.supervise', s.branch_id)");
  });

  it("los mismos permisos, SECURITY DEFINER con search_path, y el comentario con D118", () => {
    const body = latestFunctionBody("my_cash_context");
    expect(body).toMatch(
      /language plpgsql stable security definer\s+set search_path = public/
    );
    const sql = migrationText(NEW);
    expect(sql).toContain(
      "revoke all on function public.my_cash_context() from public, anon;"
    );
    expect(sql).toContain(
      "grant execute on function public.my_cash_context() to authenticated;"
    );
    const [context] = functionHistory(events, "my_cash_context");
    const comment = context.extras.findLast((e) => e.kind === "comment");
    expect(comment?.file).toBe(NEW);
    expect(comment?.text).toContain("D118 §2");
  });

  it("la lista de lo pendiente lo muestra con su texto, sin el monto de lo esperado", () => {
    const panel = readFileSync("components/admin/cash/ApprovalsPanel.tsx", "utf8");
    expect(panel).toContain("{a.over_expected && (");
    expect(panel).toContain('t("approval_over_expected")');
    const text = es.admin.management.cash.approval_over_expected;
    expect(text).toContain("bajo 0");
    expect(text).not.toMatch(/\{[a-z_]+\}/);
  });
});
