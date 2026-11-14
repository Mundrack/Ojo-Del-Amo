import { readFileSync } from "node:fs";
import { beforeEach, describe, expect, it, vi } from "vitest";
import es from "@/messages/es.json";
import en from "@/messages/en.json";

/**
 * La autorización de quien aprueba (filas 3.4 y 3.5, D-d del bloque 3):
 * entra con el correo y la contraseña de quien autoriza en un cliente de
 * Supabase APARTE y en memoria, pide el código solo si la cuenta tiene app
 * (Supabase dice que la sesión puede subir a aal2), llama la RPC con ESE
 * cliente y siempre cierra su sesión. La del navegador (la del cajero) nunca
 * se toca. Con dobles: sin red ni Supabase.
 */
const fakes = vi.hoisted(() => ({
  main: null as unknown,
  isolated: null as unknown,
  created: 0,
  failLoad: false,
}));

vi.mock("@/lib/supabase/lazy-client", () => ({
  loadBrowserClient: async () => fakes.main,
  loadIsolatedClient: async () => {
    if (fakes.failLoad) throw new Error("sin red");
    fakes.created += 1;
    return fakes.isolated;
  },
}));

import { panelSession, withAuthorizer } from "@/lib/services/authorize";
import { cancelOrder } from "@/lib/services/order-adjust";

type AuthError = { name?: string; status?: number };

function mainClient() {
  return {
    auth: {
      getSession: vi.fn(async () => ({
        data: { session: { user: { id: "cajero-1", email: "caja@ci.test" } } },
        error: null,
      })),
      signInWithPassword: vi.fn(),
      signOut: vi.fn(),
    },
    rpc: vi.fn(),
  };
}

function isolatedClient(
  opts: {
    passwordError?: AuthError;
    verifyError?: AuthError;
    nextLevel?: "aal1" | "aal2";
  } = {}
) {
  const calls: string[] = [];
  const rpcArgs: unknown[] = [];
  return {
    calls,
    rpcArgs,
    auth: {
      signInWithPassword: vi.fn(async (c: { email: string }) => {
        calls.push(`signIn:${c.email}`);
        return { data: {}, error: opts.passwordError ?? null };
      }),
      mfa: {
        getAuthenticatorAssuranceLevel: vi.fn(async () => {
          calls.push("aal");
          return {
            data: { currentLevel: "aal1", nextLevel: opts.nextLevel ?? "aal1" },
            error: null,
          };
        }),
        listFactors: vi.fn(async () => ({
          data: {
            all: [
              {
                id: "f-nueva",
                factor_type: "totp",
                status: "verified",
                created_at: "2026-10-14T09:00:00Z",
              },
              {
                id: "f-vieja",
                factor_type: "totp",
                status: "verified",
                created_at: "2026-09-01T09:00:00Z",
              },
            ],
          },
          error: null,
        })),
        challenge: vi.fn(async ({ factorId }: { factorId: string }) => {
          calls.push(`challenge:${factorId}`);
          return { data: { id: "reto-1" }, error: null };
        }),
        verify: vi.fn(async ({ code }: { code: string }) => {
          calls.push(`verify:${code}`);
          return { data: {}, error: opts.verifyError ?? null };
        }),
      },
      signOut: vi.fn(async (o: { scope?: string }) => {
        calls.push(`signOut:${o.scope}`);
        return { error: null };
      }),
      dispose: vi.fn(async () => {
        calls.push("dispose");
      }),
    },
    rpc: vi.fn(async (fn: string, args: unknown) => {
      calls.push(`rpc:${fn}`);
      rpcArgs.push(args);
      return { data: { ok: true }, error: null };
    }),
  };
}

// Una acción autorizada cualquiera (P4c: revertir ya va en dos pasos).
const REVERT = {
  orderId: "pedido-1",
  reasonCode: "customer_request",
  note: "  ",
};

describe("withAuthorizer: la contraseña de quien autoriza, en un cliente aparte", () => {
  let main: ReturnType<typeof mainClient>;
  let isolated: ReturnType<typeof isolatedClient>;
  beforeEach(() => {
    main = mainClient();
    isolated = isolatedClient();
    fakes.main = main;
    fakes.isolated = isolated;
    fakes.created = 0;
    fakes.failLoad = false;
  });

  function expectMainUntouched() {
    expect(main.auth.signInWithPassword).not.toHaveBeenCalled();
    expect(main.auth.signOut).not.toHaveBeenCalled();
    expect(main.rpc).not.toHaveBeenCalled();
  }

  it("sin app: entra con el correo de quien autoriza, llama la RPC con ESE cliente y cierra su sesión", async () => {
    const outcome = await withAuthorizer(
      { email: " duenio@ci.test ", password: "clave" },
      (client) => cancelOrder(client, REVERT)
    );
    expect(outcome).toEqual({ response: { result: { ok: true }, error: null } });
    expect(isolated.calls).toEqual([
      "signIn:duenio@ci.test",
      "aal",
      "rpc:cancel_order",
      "signOut:local",
      "dispose",
    ]);
    // La nota vacía viaja como null.
    expect(isolated.rpcArgs[0]).toEqual({
      p: {
        order_id: "pedido-1",
        reason_code: "customer_request",
        note: null,
      },
    });
    expectMainUntouched();
  });

  it("con la contraseña mala: wrong_password, sin RPC; la sesión aislada se cierra", async () => {
    isolated = isolatedClient({ passwordError: { name: "AuthApiError", status: 400 } });
    fakes.isolated = isolated;
    const outcome = await withAuthorizer({ email: "d@ci.test", password: "x" }, (c) =>
      cancelOrder(c, REVERT)
    );
    expect(outcome).toEqual({ failure: "wrong_password" });
    expect(isolated.calls).toEqual(["signIn:d@ci.test", "signOut:local", "dispose"]);
    expectMainUntouched();
  });

  it("si la cuenta tiene app y falta el código: needs_code, sin RPC", async () => {
    isolated = isolatedClient({ nextLevel: "aal2" });
    fakes.isolated = isolated;
    const outcome = await withAuthorizer({ email: "d@ci.test", password: "x" }, (c) =>
      cancelOrder(c, REVERT)
    );
    expect(outcome).toEqual({ failure: "needs_code" });
    expect(isolated.calls).toEqual([
      "signIn:d@ci.test",
      "aal",
      "signOut:local",
      "dispose",
    ]);
  });

  it("con el código, lo pasa con la app más vieja y llama la RPC", async () => {
    isolated = isolatedClient({ nextLevel: "aal2" });
    fakes.isolated = isolated;
    const outcome = await withAuthorizer(
      { email: "d@ci.test", password: "x", code: "123456" },
      (c) => cancelOrder(c, REVERT)
    );
    expect("response" in outcome).toBe(true);
    expect(isolated.calls).toEqual([
      "signIn:d@ci.test",
      "aal",
      "challenge:f-vieja",
      "verify:123456",
      "rpc:cancel_order",
      "signOut:local",
      "dispose",
    ]);
  });

  it("con el código malo: wrong_code, sin RPC", async () => {
    isolated = isolatedClient({
      nextLevel: "aal2",
      verifyError: { name: "AuthApiError", status: 422 },
    });
    fakes.isolated = isolated;
    const outcome = await withAuthorizer(
      { email: "d@ci.test", password: "x", code: "000000" },
      (c) => cancelOrder(c, REVERT)
    );
    expect(outcome).toEqual({ failure: "wrong_code" });
    expect(isolated.calls.slice(-2)).toEqual(["signOut:local", "dispose"]);
    expect(isolated.calls).not.toContain("rpc:cancel_order");
  });

  it("sin red para descargar el cliente aislado: network, y no se toca nada", async () => {
    fakes.failLoad = true;
    const outcome = await withAuthorizer({ email: "d@ci.test", password: "x" }, (c) =>
      cancelOrder(c, REVERT)
    );
    expect(outcome).toEqual({ failure: "network" });
    expect(fakes.created).toBe(0);
    expectMainUntouched();
  });

  it("panelSession lee la sesión del panel (correo para precargar e id como requested_by) sin tocarla", async () => {
    expect(await panelSession()).toEqual({ email: "caja@ci.test", userId: "cajero-1" });
    expectMainUntouched();
  });
});

describe("los campos de quien autoriza no se guardan en la caja (revisión de P2)", () => {
  // La caja es compartida: si el navegador guardara la contraseña de quien
  // autoriza, cualquiera la autocompletaría después. Sin DOM: se lee el
  // componente, como las pruebas de confirmaciones.
  const source = readFileSync("components/admin/AuthorizeFields.tsx", "utf8");

  it("el correo va sin autocompletar y la contraseña como nueva, con su name y sin gestores", () => {
    expect(source).not.toContain('autoComplete="username"');
    expect(source).not.toContain('autoComplete="current-password"');
    expect(source).toContain('autoComplete="off"');
    expect(source).toContain('autoComplete="new-password"');
    expect(source).toContain('name="authorizer-email"');
    expect(source).toContain('name="authorizer-password"');
    expect(source.match(/data-lpignore="true"/g)).toHaveLength(2);
    expect(source.match(/data-1p-ignore="true"/g)).toHaveLength(2);
  });

  it("la ayuda pide no guardar la contraseña, por clave i18n en español e inglés", () => {
    expect(source).toContain('t("no_save")');
    expect(es.admin.orders.authorize.no_save).toMatch(/No guardes esta contraseña/);
    expect(en.admin.orders.authorize.no_save).toMatch(/Don't save this password/);
  });
});
