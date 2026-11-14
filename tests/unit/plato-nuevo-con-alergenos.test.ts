import { beforeEach, describe, expect, it, vi } from "vitest";

/**
 * D59 (F-319): un plato nuevo nace oculto y se muestra recién con sus
 * alérgenos guardados (`saveMenuItem`). Si la segunda llamada falla, queda
 * oculto (nunca a la venta sin sus alérgenos) y vuelve su id para reintentar
 * sobre él; editar un plato que ya existe no cambia. Con un cliente de
 * Supabase de mentira que anota cada llamada, como `authorize.test.ts`: sin
 * red ni base. La carta pública solo ve lo activo (`menu_items_select_public`).
 */
type Call =
  | { op: "insert"; row: Record<string, unknown> }
  | { op: "update"; row: Record<string, unknown>; filters: [string, unknown][] }
  | { op: "rpc"; fn: string };

const fake = vi.hoisted(() => ({
  calls: [] as unknown[],
  insertError: null as unknown,
  allergenResult: { data: { ok: true }, error: null } as {
    data: unknown;
    error: unknown;
  },
  refreshed: 0,
}));

vi.mock("@/lib/supabase/lazy-client", () => ({
  loadBrowserClient: async () => fakeClient(),
}));
vi.mock("@/app/actions/menu", () => ({
  refreshPublicMenu: async () => {
    fake.refreshed += 1;
    return { ok: true };
  },
}));

import { saveMenuItem, type MenuItemPayload } from "@/lib/services/menu";

const NEW_ID = "3f1c9a52-1b2c-4d5e-8f90-123456789abc";

/** Un UPDATE encadenable (`.eq`, `.select`) que también se puede esperar. */
function updateChain(row: Record<string, unknown>) {
  const filters: [string, unknown][] = [];
  fake.calls.push({ op: "update", row, filters });
  const result = { data: [{ id: NEW_ID }], error: null };
  const chain = {
    eq(column: string, value: unknown) {
      filters.push([column, value]);
      return chain;
    },
    select: async () => result,
    then: (resolve: (r: typeof result) => unknown) => resolve(result),
  };
  return chain;
}

function fakeClient() {
  return {
    from: (table: string) => {
      expect(table).toBe("menu_items");
      return {
        insert: (row: Record<string, unknown>) => {
          fake.calls.push({ op: "insert", row });
          return {
            select: () => ({
              single: async () =>
                fake.insertError
                  ? { data: null, error: fake.insertError }
                  : { data: { id: NEW_ID }, error: null },
            }),
          };
        },
        update: (row: Record<string, unknown>) => updateChain(row),
      };
    },
    rpc: async (fn: string) => {
      fake.calls.push({ op: "rpc", fn });
      return fake.allergenResult;
    },
  };
}

const calls = () => fake.calls as Call[];
const payload = (isActive: boolean) =>
  ({
    name: "Plato e2e",
    category: "especialidades",
    price: 9.5,
    is_active: isActive,
  }) as MenuItemPayload;

beforeEach(() => {
  fake.calls = [];
  fake.insertError = null;
  fake.allergenResult = { data: { ok: true }, error: null };
  fake.refreshed = 0;
});

describe("saveMenuItem: un plato nuevo nace oculto hasta tener sus alérgenos (D59, F-319)", () => {
  it("se crea oculto, guarda los alérgenos y después se muestra", async () => {
    const r = await saveMenuItem(null, payload(true), ["gluten"]);
    expect(r).toEqual({ id: NEW_ID, error: null });
    expect(calls().map((c) => c.op)).toEqual(["insert", "rpc", "update"]);
    expect(calls()[0]).toMatchObject({
      op: "insert",
      row: { is_active: false, name: "Plato e2e" },
    });
    expect(calls()[1]).toMatchObject({ fn: "save_menu_item_allergens" });
    expect(calls()[2]).toEqual({
      op: "update",
      row: { is_active: true },
      filters: [["id", NEW_ID]],
    });
    expect(fake.refreshed).toBe(1);
  });

  it("si los alérgenos fallan, queda oculto y vuelve su id con el error de la base", async () => {
    fake.allergenResult = {
      data: { ok: false, message: "Ese alérgeno no existe." },
      error: null,
    };
    const r = await saveMenuItem(null, payload(true), ["gluten"]);
    expect(r.id).toBe(NEW_ID);
    expect(r.error).toMatchObject({ message: "Ese alérgeno no existe." });
    expect(calls().map((c) => c.op)).toEqual(["insert", "rpc"]);
    expect(calls()[0]).toMatchObject({ row: { is_active: false } });
  });

  it("si la red corta la segunda llamada, tampoco se muestra", async () => {
    fake.allergenResult = { data: null, error: { message: "Failed to fetch" } };
    const r = await saveMenuItem(null, payload(true), []);
    expect(r).toMatchObject({ id: NEW_ID, error: { message: "Failed to fetch" } });
    expect(calls().some((c) => c.op === "update")).toBe(false);
  });

  it("uno que el dueño crea oculto queda oculto", async () => {
    await saveMenuItem(null, payload(false), []);
    expect(calls().map((c) => c.op)).toEqual(["insert", "rpc"]);
    expect(calls()[0]).toMatchObject({ row: { is_active: false } });
  });

  it("si el alta falla no hay plato: ni alérgenos ni id", async () => {
    fake.insertError = { code: "23514", message: "check" };
    const r = await saveMenuItem(null, payload(true), ["gluten"]);
    expect(r.id).toBeNull();
    expect(calls().map((c) => c.op)).toEqual(["insert"]);
  });

  it("reintentar sobre el que ya se creó lo actualiza (no crea otro), oculto hasta los alérgenos", async () => {
    const r = await saveMenuItem(NEW_ID, payload(true), ["gluten"], undefined, true);
    expect(r).toEqual({ id: NEW_ID, error: null });
    expect(calls().map((c) => c.op)).toEqual(["update", "rpc", "update"]);
    expect(calls()[0]).toMatchObject({
      row: { is_active: false },
      filters: [["id", NEW_ID]],
    });
    expect(calls()[2]).toMatchObject({ row: { is_active: true } });
  });

  it("editar un plato que ya existe no lo oculta ni lo vuelve a mostrar", async () => {
    const r = await saveMenuItem(NEW_ID, payload(true), ["gluten"]);
    expect(r).toEqual({ id: NEW_ID, error: null });
    expect(calls().map((c) => c.op)).toEqual(["update", "rpc"]);
    expect(calls()[0]).toMatchObject({ row: { is_active: true } });
  });
});
