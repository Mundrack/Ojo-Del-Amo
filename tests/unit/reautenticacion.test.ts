import { beforeEach, describe, expect, it, vi } from "vitest";
import {
  needsStrongAuth,
  ownerFactor,
  sessionFailure,
  verifiedByAge,
  type AuthFactorLike,
} from "@/lib/strong-auth-pure";
import { afterDecision, decisionPayload } from "@/lib/legal-params-pure";

/**
 * Reautenticación fuerte (fila 2.5) después de la revisión adversaria: el
 * servicio reautentica en un cliente de Supabase APARTE (REAUTH-01/02) y la
 * sesión del navegador no se toca, salga bien o mal; usa la app más vieja de
 * la cuenta (SA-1); la red no se confunde con «no tienes app» (REAUTH-04); y
 * la consola confirma un cambio grande en el mismo cuadro (REAUTH-03).
 */

/** Los dos clientes falsos: el del navegador y el aislado que se crea en cada intento. */
const fakes = vi.hoisted(() => ({
  main: null as unknown,
  isolated: null as unknown,
  created: 0,
}));

vi.mock("@/lib/supabase/lazy-client", () => ({
  loadBrowserClient: async () => fakes.main,
  loadIsolatedClient: async () => {
    fakes.created += 1;
    return fakes.isolated;
  },
}));

import { checkStrongFactor, strongRpc, withStrongAuth } from "@/lib/services/strong-auth";

type AuthError = { name?: string; status?: number };

const DAY_MS = 86_400_000;
const NOW = Date.parse("2026-10-15T15:00:00Z");
const factor = (
  id: string,
  createdAt: string,
  over: Partial<AuthFactorLike> = {}
): AuthFactorLike => ({
  id,
  factor_type: "totp",
  status: "verified",
  created_at: createdAt,
  ...over,
});
/** La app del dueño (vieja), una segunda más nueva y una sin verificar más vieja aún. */
const FACTORS = [
  factor("f2-nueva", "2026-10-14T09:00:00Z"),
  factor("f1-dueno", "2026-10-01T09:00:00Z"),
  factor("f0-sin-verificar", "2026-09-01T09:00:00Z", { status: "unverified" }),
];

function mainClient(
  opts: {
    email?: string | null;
    sessionError?: AuthError;
    factors?: AuthFactorLike[];
    factorsError?: AuthError;
  } = {}
) {
  const email = opts.email === undefined ? "duenio@ci.test" : opts.email;
  return {
    auth: {
      getSession: vi.fn(async () =>
        opts.sessionError
          ? { data: { session: null }, error: opts.sessionError }
          : { data: { session: email ? { user: { email } } : null }, error: null }
      ),
      mfa: {
        listFactors: vi.fn(async () =>
          opts.factorsError
            ? { data: null, error: opts.factorsError }
            : { data: { all: opts.factors ?? FACTORS }, error: null }
        ),
      },
      signInWithPassword: vi.fn(),
      signOut: vi.fn(),
    },
    rpc: vi.fn(),
  };
}

function isolatedClient(
  opts: { passwordError?: AuthError; verifyError?: AuthError; rpcThrows?: boolean } = {}
) {
  const calls: string[] = [];
  return {
    calls,
    auth: {
      signInWithPassword: vi.fn(async (c: { email: string }) => {
        calls.push(`signIn:${c.email}`);
        return { data: {}, error: opts.passwordError ?? null };
      }),
      mfa: {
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
    rpc: vi.fn(async (fn: string) => {
      calls.push(`rpc:${fn}`);
      if (opts.rpcThrows) throw new Error("sin red");
      return { data: { ok: true }, error: null };
    }),
  };
}

const CREDENTIALS = { password: "clave-de-prueba", code: "123456" };
const changeIt = () =>
  withStrongAuth(CREDENTIALS, (client) =>
    strongRpc(client, "set_automation", { p: { jobname: "zone-stats-daily" } })
  );

describe("reautenticación en un cliente aislado (REAUTH-01/02)", () => {
  let main: ReturnType<typeof mainClient>;
  let isolated: ReturnType<typeof isolatedClient>;
  beforeEach(() => {
    main = mainClient();
    isolated = isolatedClient();
    fakes.main = main;
    fakes.isolated = isolated;
    fakes.created = 0;
  });

  /** La sesión del navegador: solo se lee (correo y factores), nunca se cambia. */
  function expectMainUntouched() {
    expect(main.auth.signInWithPassword).not.toHaveBeenCalled();
    expect(main.auth.signOut).not.toHaveBeenCalled();
    expect(main.rpc).not.toHaveBeenCalled();
  }

  it("sale bien: entra y pasa el código de la app MÁS VIEJA en el cliente aislado, llama la RPC con él y cierra su sesión", async () => {
    const outcome = await changeIt();
    expect(outcome).toEqual({ response: { result: { ok: true }, error: null } });
    expect(isolated.calls).toEqual([
      "signIn:duenio@ci.test",
      "challenge:f1-dueno",
      "verify:123456",
      "rpc:set_automation",
      "signOut:local",
      "dispose",
    ]);
    expectMainUntouched();
  });

  it("con el código malo: wrong_code, sin RPC; la sesión aislada se cierra y la del navegador queda igual", async () => {
    isolated = isolatedClient({ verifyError: { name: "AuthApiError", status: 422 } });
    fakes.isolated = isolated;
    expect(await changeIt()).toEqual({ failure: "wrong_code" });
    expect(isolated.calls).toEqual([
      "signIn:duenio@ci.test",
      "challenge:f1-dueno",
      "verify:123456",
      "signOut:local",
      "dispose",
    ]);
    expectMainUntouched();
  });

  it("con la contraseña mala: wrong_password, sin pedir el código", async () => {
    isolated = isolatedClient({ passwordError: { name: "AuthApiError", status: 400 } });
    fakes.isolated = isolated;
    expect(await changeIt()).toEqual({ failure: "wrong_password" });
    expect(isolated.calls).toEqual(["signIn:duenio@ci.test", "signOut:local", "dispose"]);
    expectMainUntouched();
  });

  it("si la RPC se cae por la red: network, y la sesión aislada se cierra igual", async () => {
    isolated = isolatedClient({ rpcThrows: true });
    fakes.isolated = isolated;
    expect(await changeIt()).toEqual({ failure: "network" });
    expect(isolated.calls.slice(-2)).toEqual(["signOut:local", "dispose"]);
  });

  it("sin red al leer los factores: network (no «no tienes app») y no se crea el cliente aislado (REAUTH-04)", async () => {
    fakes.main = mainClient({
      factorsError: { name: "AuthRetryableFetchError", status: 0 },
    });
    expect(await changeIt()).toEqual({ failure: "network" });
    expect(fakes.created).toBe(0);
  });

  it("sin app verificada: no_factor; sin sesión: no_session; con la sesión ilegible por la red: network", async () => {
    fakes.main = mainClient({ factors: [FACTORS[2]] });
    expect(await changeIt()).toEqual({ failure: "no_factor" });
    fakes.main = mainClient({ email: null });
    expect(await changeIt()).toEqual({ failure: "no_session" });
    fakes.main = mainClient({ sessionError: { name: "AuthRetryableFetchError" } });
    expect(await changeIt()).toEqual({ failure: "network" });
    expect(fakes.created).toBe(0);
  });
});

describe("lo que el cuadro sabe de la app al abrirse (SA-1, REAUTH-04)", () => {
  beforeEach(() => {
    fakes.isolated = isolatedClient();
  });

  it("ok con la app vieja (y cuenta la otra); too_new con una de menos de 24 horas; missing sin app; error sin red", async () => {
    fakes.main = mainClient();
    expect(await checkStrongFactor(NOW)).toEqual({
      status: "ok",
      readyAtMs: Date.parse("2026-10-02T09:00:00Z"),
      others: 1,
    });
    fakes.main = mainClient({ factors: [factor("f9", "2026-10-15T09:00:00Z")] });
    expect(await checkStrongFactor(NOW)).toEqual({
      status: "too_new",
      readyAtMs: Date.parse("2026-10-16T09:00:00Z"),
      others: 0,
    });
    fakes.main = mainClient({ factors: [] });
    expect(await checkStrongFactor(NOW)).toEqual({ status: "missing" });
    fakes.main = mainClient({ factorsError: { name: "AuthRetryableFetchError" } });
    expect(await checkStrongFactor(NOW)).toEqual({ status: "error" });
  });
});

describe("la app que acepta la base (ownerFactor, SA-1)", () => {
  it("la más vieja de las verificadas, aunque haya otra más nueva (que se cuenta para avisarla)", () => {
    expect(ownerFactor(FACTORS)).toEqual({
      id: "f1-dueno",
      readyAtMs: Date.parse("2026-10-01T09:00:00Z") + DAY_MS,
      others: 1,
    });
  });

  it("verifiedByAge ordena las verificadas de la más vieja a la más nueva y deja fuera las demás", () => {
    expect(verifiedByAge(FACTORS).map((f) => f.id)).toEqual(["f1-dueno", "f2-nueva"]);
    expect(
      verifiedByAge([factor("z", "2026-10-03T00:00:00Z"), factor("y", "rara")]).map(
        (f) => f.id
      )
    ).toEqual(["z"]);
  });

  it("si empatan en fecha, la de id menor (como la base); si la más vieja no es TOTP, ninguna", () => {
    const at = "2026-10-01T09:00:00Z";
    expect(ownerFactor([factor("b", at), factor("a", at)])?.id).toBe("a");
    expect(
      ownerFactor([
        factor("p", "2026-09-01T00:00:00Z", { factor_type: "phone" }),
        FACTORS[1],
      ])
    ).toBeNull();
    expect(ownerFactor([])).toBeNull();
    expect(ownerFactor([factor("x", "no es fecha")])).toBeNull();
  });
});

describe("errores de la sesión y respuestas de la base", () => {
  it("la red (o un 5xx) es network; un 401/403 es que la sesión terminó", () => {
    expect(sessionFailure(null)).toBeNull();
    expect(sessionFailure({ name: "AuthRetryableFetchError" })).toBe("network");
    expect(sessionFailure({ name: "AuthApiError", status: 502 })).toBe("network");
    expect(sessionFailure({ name: "AuthApiError", status: 401 })).toBe("no_session");
    expect(sessionFailure({ name: "AuthSessionMissingError", status: 403 })).toBe(
      "no_session"
    );
  });

  it("reauth_required abre el cuadro; lo demás sigue su camino", () => {
    expect(needsStrongAuth({ ok: false, error: "reauth_required", message: "x" })).toBe(
      true
    );
    expect(needsStrongAuth({ ok: false, error: "invalid_input", message: "x" })).toBe(
      false
    );
    expect(needsStrongAuth({ ok: true })).toBe(false);
    expect(needsStrongAuth(null)).toBe(false);
  });
});

describe("la consola confirma el cambio grande en el mismo cuadro (REAUTH-03)", () => {
  const approve = { id: "v1", approve: true, confirmBig: false };

  it("needs_confirmation deja el próximo envío confirmado; otra respuesta no", () => {
    expect(
      afterDecision(approve, { ok: false, error: "needs_confirmation", message: "x" })
    ).toEqual({ ...approve, confirmBig: true });
    expect(
      afterDecision(approve, { ok: false, error: "reauth_required", message: "x" })
    ).toBe(approve);
    expect(afterDecision(approve, { ok: true })).toBe(approve);
    const reject = { ...approve, approve: false };
    expect(
      afterDecision(reject, { ok: false, error: "needs_confirmation", message: "x" })
    ).toBe(reject);
  });

  it("rechazar manda como nota el motivo del cuadro; aprobar, la nota de la fila", () => {
    expect(decisionPayload({ ...approve, confirmBig: true }, "nota", "motivo")).toEqual({
      id: "v1",
      approve: true,
      confirm_big_change: true,
      note: "nota",
    });
    expect(decisionPayload({ ...approve, approve: false }, "", "Mal tecleado")).toEqual({
      id: "v1",
      approve: false,
      confirm_big_change: false,
      note: "Mal tecleado",
    });
  });
});
