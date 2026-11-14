import { describe, expect, it } from "vitest";
import es from "@/messages/es.json";
import en from "@/messages/en.json";
import {
  ORDER_ACTIONS,
  ORDER_REASONS,
  REASON_NOTE_MAX,
  REASON_NOTE_MIN,
  reasonChoiceOk,
} from "@/lib/order-reasons-pure";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * Los motivos de la lista (filas 3.4 y 3.5, D-e del bloque 3): la tabla
 * `order_action_reasons` que siembra la migración 20261016020000 es la que
 * manda; el panel la espeja en `lib/order-reasons-pure.ts` y la nombra con
 * `admin.orders.reasons.<código>`. Si una de las tres listas cambia sola,
 * esta prueba falla.
 */
interface SeededReason {
  action: string;
  code: string;
  sort: number;
  needsNote: boolean;
}

/** Las filas del último `insert into public.order_action_reasons` de las migraciones. */
function seededReasons(): SeededReason[] {
  for (const file of [...migrationFiles].reverse()) {
    const sql = migrationText(file);
    const start = sql.lastIndexOf("insert into public.order_action_reasons");
    if (start < 0) continue;
    const block = sql.slice(start, sql.indexOf("on conflict", start));
    return [...block.matchAll(/\('([a-z]+)', '([a-z_]+)', (\d+), (true|false)\)/g)].map(
      (m) => ({
        action: m[1],
        code: m[2],
        sort: Number(m[3]),
        needsNote: m[4] === "true",
      })
    );
  }
  throw new Error("ninguna migración siembra order_action_reasons");
}

describe("motivos de la lista (order_action_reasons)", () => {
  const seeded = seededReasons();

  it("la migración y el espejo del panel tienen las mismas acciones, códigos, orden y nota", () => {
    for (const action of ORDER_ACTIONS) {
      const fromSql = seeded
        .filter((r) => r.action === action)
        .sort((a, b) => a.sort - b.sort)
        .map((r) => ({ code: r.code, needsNote: r.needsNote }));
      expect(fromSql, action).toEqual(ORDER_REASONS[action]);
    }
    expect(new Set(seeded.map((r) => r.action))).toEqual(new Set(ORDER_ACTIONS));
  });

  it("el CHECK de la tabla acepta justo esas acciones (el último que la cambia)", () => {
    // Lo creó 20261016020000 en la columna; B6.6 lo rehace con su nombre.
    const patterns = [
      /order_action_reasons_action_check\s+check \(action in \(([^)]+)\)\)/,
      /action\s+text not null check \(action in \(([^)]+)\)\)/,
    ];
    const check = [...migrationFiles]
      .reverse()
      .map((f) => migrationText(f))
      .filter((sql) => sql.includes("order_action_reasons"))
      .map((sql) => patterns.map((p) => sql.match(p)?.[1]).find(Boolean))
      .find(Boolean);
    expect(check?.match(/'([a-z]+)'/g)?.map((s) => s.slice(1, -1))).toEqual([
      ...ORDER_ACTIONS,
    ]);
  });

  it("cada código tiene su texto en español y en inglés, y no sobra ninguno", () => {
    const codes = [...new Set(seeded.map((r) => r.code))].sort();
    expect(Object.keys(es.admin.orders.reasons).sort()).toEqual(codes);
    expect(Object.keys(en.admin.orders.reasons).sort()).toEqual(codes);
  });

  it("«Otro motivo» pide una nota de 3 a 300 caracteres, como order_reason_ok", () => {
    const body = latestFunctionBody("order_reason_ok");
    expect(body).toContain(`c_note_min constant int := ${REASON_NOTE_MIN}`);
    expect(body).toContain(`c_note_max constant int := ${REASON_NOTE_MAX}`);
    expect(reasonChoiceOk("revert", "other", "ok")).toBe(false);
    expect(reasonChoiceOk("revert", "other", "  Se cobró la mesa equivocada  ")).toBe(
      true
    );
    expect(reasonChoiceOk("revert", "marked_by_mistake", "")).toBe(true);
    expect(
      reasonChoiceOk("revert", "marked_by_mistake", "x".repeat(REASON_NOTE_MAX + 1))
    ).toBe(false);
    // Un código de otra acción no vale.
    expect(reasonChoiceOk("revert", "customer_request", "")).toBe(false);
    expect(reasonChoiceOk("revert", "no_existe", "")).toBe(false);
  });
});
