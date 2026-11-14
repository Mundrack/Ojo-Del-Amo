import { beforeEach, describe, expect, it, vi } from "vitest";

/**
 * D95 (F-267): el paso de la cocina va con la precondición de lo que vio la
 * pantalla, el estado y la revisión de los platos (`items_revision`), y la
 * base no cambia nada si ya es otra: `changed` es false y la tarjeta avisa
 * «cambió en otra pantalla». Un rechazo de la base (D52) vuelve en `error`.
 * Con un cliente de Supabase de mentira que anota cada filtro, como
 * `plato-nuevo-con-alergenos.test.ts`: sin red ni base.
 */
const fake = vi.hoisted(() => ({
  updates: [] as { table: string; row: Record<string, unknown> }[],
  filters: [] as [string, unknown][],
  selected: [] as string[],
  result: { data: [{ id: "x" }] as unknown[] | null, error: null as unknown },
}));

vi.mock("@/lib/supabase/lazy-client", () => ({
  loadBrowserClient: async () => ({
    from: (table: string) => ({
      update: (row: Record<string, unknown>) => {
        fake.updates.push({ table, row });
        const chain = {
          eq(column: string, value: unknown) {
            fake.filters.push([column, value]);
            return chain;
          },
          select: async (columns: string) => {
            fake.selected.push(columns);
            return fake.result;
          },
        };
        return chain;
      },
    }),
  }),
}));

import { updateOrderStatus } from "@/lib/services/order-admin";

const ORDER_ID = "6b0f4b1e-2c3d-4e5f-8a9b-0c1d2e3f4a5b";
/** La revisión de los platos que vio la pantalla. */
const SEEN_REVISION = 3;

beforeEach(() => {
  fake.updates.length = 0;
  fake.filters.length = 0;
  fake.selected.length = 0;
  fake.result = { data: [{ id: ORDER_ID }], error: null };
});

describe("updateOrderStatus (D95): la cocina con la revisión de los platos", () => {
  it("cambia solo el estado, con el estado y la revisión que vio la pantalla", async () => {
    const res = await updateOrderStatus(
      ORDER_ID,
      "preparando",
      "entregado",
      SEEN_REVISION
    );
    expect(fake.updates).toEqual([{ table: "orders", row: { status: "entregado" } }]);
    expect(fake.filters).toEqual([
      ["id", ORDER_ID],
      ["status", "preparando"],
      ["items_revision", SEEN_REVISION],
    ]);
    expect(fake.selected).toEqual(["id"]);
    expect(res).toEqual({ changed: true, error: null });
  });

  it("si otra pantalla le agregó o rehízo un plato, la base no cambia nada: changed false", async () => {
    fake.result = { data: [], error: null };
    expect(
      await updateOrderStatus(ORDER_ID, "preparando", "entregado", SEEN_REVISION)
    ).toEqual({ changed: false, error: null });
  });

  it("un rechazo de la base vuelve como error, para mostrar su mensaje (D52)", async () => {
    const error = { code: "P0001", message: "La cocina va en orden: …" };
    fake.result = { data: null, error };
    expect(await updateOrderStatus(ORDER_ID, "nueva", "entregado", 0)).toEqual({
      changed: false,
      error,
    });
  });
});
