import { beforeEach, describe, expect, it, vi } from "vitest";

/**
 * «Mis pedidos» con una cuenta sin perfil (F-238, ARQ-15 de docs/11):
 * `loadMyProfile` lo repara una vez con `ensure_my_profile` y vuelve a leer.
 * Next memoriza los GET iguales de un mismo render (dedupe de fetch) y solo
 * deja pasar los que traen su propio `signal`; la base simulada hace lo
 * mismo, así que una relectura sin `signal` recibe la primera respuesta,
 * todavía sin el perfil. Si la lectura falla no se repara nada (C11), y si la
 * reparación falla queda el `logError` con el código, sin datos personales.
 */
const db = vi.hoisted(() => ({
  profile: null as Record<string, unknown> | null,
  repaired: { id: "u1", email: "f238@ci.test", role: "cliente" },
  readError: null as unknown,
  rpc: { data: null as unknown, error: null as unknown },
  rpcCalls: 0,
  // La respuesta que Next guardó en este render para el GET sin `signal`.
  memo: null as { data: unknown; error: unknown } | null,
  logged: [] as { scope: string; code?: string }[],
}));

vi.mock("@/lib/log", () => ({
  logError: (scope: string, _error: unknown, context: { code?: string } = {}) => {
    db.logged.push({ scope, code: context.code });
  },
}));

/** La lectura del perfil, con la memoria de los GET de un render de Next. */
function profileQuery() {
  let signal: AbortSignal | undefined;
  const chain = {
    select: () => chain,
    eq: () => chain,
    abortSignal: (value: AbortSignal) => {
      signal = value;
      return chain;
    },
    maybeSingle: async () => {
      if (!signal && db.memo) return db.memo;
      const response = { data: db.readError ? null : db.profile, error: db.readError };
      if (!signal) db.memo = response;
      return response;
    },
  };
  return chain;
}

vi.mock("@/lib/supabase/server", () => ({
  createClient: async () => ({
    from: () => profileQuery(),
    rpc: async () => {
      db.rpcCalls += 1;
      if ((db.rpc.data as { ok?: boolean } | null)?.ok) db.profile = db.repaired;
      return db.rpc;
    },
  }),
}));

const { loadMyProfile } = await import("@/lib/my-account");

beforeEach(() => {
  db.profile = null;
  db.readError = null;
  db.rpc = { data: { ok: true, created: true }, error: null };
  db.rpcCalls = 0;
  db.memo = null;
  db.logged = [];
});

describe("la cuenta sin perfil en «Mis pedidos» (F-238)", () => {
  it("repara una vez y la relectura trae el perfil en la misma carga, sin la copia memorizada", async () => {
    expect(await loadMyProfile("u1")).toEqual(db.repaired);
    expect(db.rpcCalls).toBe(1);
    expect(db.logged).toEqual([]);
  });

  it("con el perfil ya creado no llama a ensure_my_profile", async () => {
    db.profile = db.repaired;
    expect(await loadMyProfile("u1")).toEqual(db.repaired);
    expect(db.rpcCalls).toBe(0);
  });

  it("si la lectura falla no repara nada: fallo ≠ vacío (C11)", async () => {
    db.readError = { code: "PGRST301", message: "JWT expired" };
    expect(await loadMyProfile("u1")).toBeNull();
    expect(db.rpcCalls).toBe(0);
  });

  it("si la base tampoco puede crearlo (un correo que ya está en otro perfil), queda el logError con su código", async () => {
    db.rpc = {
      data: {
        ok: false,
        error: "internal_error",
        message: "No pudimos completar tu perfil.",
      },
      error: null,
    };
    expect(await loadMyProfile("u1")).toBeNull();
    expect(db.logged).toEqual([{ scope: "mis-pedidos.perfil", code: "internal_error" }]);
  });
});
