import { readdirSync, readFileSync } from "node:fs";
import type { APIRequestContext } from "@playwright/test";
import { describe, expect, it } from "vitest";
import {
  ALL_CLOSED_HOURS,
  ALL_DAY_HOURS,
  businessPayload,
  CARD_ONLINE,
  driftMessage,
  isAllDay,
  isLocalSupabase,
  PAYMENT_SWITCHES,
  pickSwitches,
  restoreSwitches,
  rpcFailure,
  switchDrift,
  type OwnerCall,
} from "../e2e/estado-global";
import { undoList } from "../e2e/undo";

// Lote 6 (r4): la limpieza de las e2e. Una prueba que se pasa de tiempo ya no
// corre su `finally` con el `request` abierto (corrida 1 del 4-nov,
// competencia-perfil); lo global se devuelve en `afterEach` (undo.ts) y la
// corrida compara al final los interruptores (estado-global.ts).
const request = {} as APIRequestContext;

describe("la lista de pasos para devolver lo que cambió una prueba", () => {
  it("corre del último al primero y queda vacía", async () => {
    const order: string[] = [];
    const undo = undoList();
    undo.push(async () => order.push("módulo"));
    undo.push(async () => order.push("pedido"));
    await undo.run(request);
    expect(order).toEqual(["pedido", "módulo"]);
    await undo.run(request);
    expect(order).toEqual(["pedido", "módulo"]);
  });

  it("corre todos aunque uno falle y después falla con el error", async () => {
    const order: string[] = [];
    const undo = undoList();
    undo.push(async () => order.push("módulo"));
    undo.push(async () => {
      throw new Error("el DELETE no pasó");
    });
    undo.push(async () => order.push("pedido"));
    await expect(undo.run(request)).rejects.toThrow("el DELETE no pasó");
    expect(order).toEqual(["pedido", "módulo"]);
  });

  it("le pasa a cada paso el request del afterEach", async () => {
    const seen: APIRequestContext[] = [];
    const undo = undoList();
    undo.push(async (r) => seen.push(r));
    await undo.run(request);
    expect(seen).toEqual([request]);
  });
});

describe("la red de seguridad de los interruptores de la corrida", () => {
  it("encuentra solo lo que terminó distinto de como empezó", () => {
    expect(
      switchDrift(
        { module_caja: true, module_facturacion: false, module_mapa: true },
        { module_caja: true, module_facturacion: true, module_nuevo: true }
      )
    ).toEqual([
      { key: "module_facturacion", before: false, after: true },
      { key: "module_mapa", before: true, after: undefined },
    ]);
    expect(switchDrift({ module_caja: true }, { module_caja: true })).toEqual([]);
  });

  it("toma solo las formas de pago booleanas de get_payment_options", () => {
    expect(
      pickSwitches(
        {
          card_on_site: false,
          cash_on_pickup: true,
          final_consumer_cap: 50,
          transfer: true,
        },
        PAYMENT_SWITCHES
      )
    ).toEqual({ card_on_site: false, cash_on_pickup: true });
    expect(pickSwitches(null, PAYMENT_SWITCHES)).toEqual({});
  });

  it("el aviso dice cada interruptor y cómo estaba, y nada si no cambió nada", () => {
    expect(driftMessage([], [])).toBeNull();
    const message = driftMessage(
      [{ key: "module_facturacion", before: false, after: true }],
      [{ key: "card_on_site", before: false, after: true }]
    );
    expect(message).toContain("module_facturacion: empezó apagado y terminó encendido");
    expect(message).toContain("card_on_site: empezó apagado y terminó encendido");
  });

  it("si una RPC no devuelve el interruptor, el aviso lo dice en lugar de decir que se devolvió", () => {
    const message =
      driftMessage(
        [{ key: "module_facturacion", before: false, after: true }],
        [{ key: "card_online", before: false, after: true }],
        [
          {
            key: "module_facturacion",
            reason: "Hay comprobantes en cola para el SRI (1)",
          },
        ]
      ) ?? "";
    expect(message).not.toContain("ya se devolvieron");
    expect(message).toContain(
      "module_facturacion: empezó apagado y terminó encendido · no se pudo devolver: Hay comprobantes en cola para el SRI (1)"
    );
    expect(message).toContain("- card_online: empezó apagado y terminó encendido\n");
  });

  it("rpcFailure: null solo con ok true; si no, el message, el error o lo que llegó", () => {
    expect(rpcFailure({ ok: true, key: "module_caja" })).toBeNull();
    expect(
      rpcFailure({ ok: false, error: "forbidden", message: "Solo el administrador…" })
    ).toBe("Solo el administrador…");
    expect(rpcFailure({ ok: false, error: "not_configured" })).toBe("not_configured");
    expect(rpcFailure(null)).toBe("respuesta inesperada: null");
    expect(rpcFailure({ code: "PGRST202" })).toBe(
      'respuesta inesperada: {"code":"PGRST202"}'
    );
  });

  it("restoreSwitches devuelve cada uno de a uno y junta los que la base no aceptó", async () => {
    const calls: [string, object][] = [];
    const call: OwnerCall = async (fn, data) => {
      calls.push([fn, data]);
      if (fn === "update_payment_options" && "card_online" in (data as { p: object }).p)
        return {
          ok: false,
          error: "not_configured",
          message: "Primero guarda las claves de PayPhone",
        };
      if (fn === "set_module_switch") throw new Error("fetch failed");
      return { ok: true };
    };
    const failures = await restoreSwitches(
      [{ key: "module_caja", before: true, after: false }],
      [
        { key: "card_on_site", before: false, after: true },
        { key: "card_online", before: true, after: false },
      ],
      call
    );
    expect(calls).toEqual([
      ["set_module_switch", { p_key: "module_caja", p_enabled: true }],
      ["update_payment_options", { p: { card_on_site: false } }],
      ["update_payment_options", { p: { card_online: true } }],
    ]);
    expect(failures).toEqual([
      { key: "module_caja", reason: "fetch failed" },
      { key: "card_online", reason: "Primero guarda las claves de PayPhone" },
    ]);
  });

  it("sin la sesión del dueño no llama a nada y dice de cada uno que no se devolvió", async () => {
    expect(
      await restoreSwitches(
        [{ key: "module_caja", before: true, after: false }],
        [{ key: "card_online", before: false, after: true }],
        null
      )
    ).toEqual([
      { key: "module_caja", reason: "no se pudo entrar con el admin de las e2e" },
      { key: "card_online", reason: "no se pudo entrar con el admin de las e2e" },
    ]);
  });

  it("la red vigila la tarjeta en línea por lo guardado (service_role), no por get_payment_options", () => {
    expect(PAYMENT_SWITCHES).not.toContain(CARD_ONLINE);
    const setup = readFileSync("tests/e2e/global-setup.ts", "utf8");
    expect(setup).toMatch(/payment_settings\?id=eq\.1&select=\$\{CARD_ONLINE\}/);
    expect(setup).toMatch(/serviceRoleToken\(\)/);
    // Sin token del dueño no se llama a la base con un «Bearer » vacío.
    expect(setup).toMatch(
      /return token \? \(fn, data\) => rpc\(fn, data, token\) : null;/
    );
  });

  it("playwright.config.ts corre la red al empezar y al terminar", () => {
    const config = readFileSync("playwright.config.ts", "utf8");
    expect(config).toMatch(/globalSetup:\s*"\.\/tests\/e2e\/global-setup\.ts"/);
  });
});

/**
 * Lo que cambia interruptores globales: las RPC, la ayuda que apaga
 * Facturación y la que lee un módulo antes de cambiarlo desde la pantalla. Un
 * spec que los usa corre su limpieza en afterEach o afterAll (undo.ts o su
 * propio hook): un `finally` no alcanza si la prueba se pasa de tiempo.
 */
const GLOBAL_SWITCHES =
  /set_module_switch|update_payment_options|invoicingOff\(|moduleIsOn\(|invoicingSeed\(/;

/** Lo que devuelve un interruptor global (o la facturación de prueba entera). */
const GLOBAL_RESTORE =
  /set_module_switch|update_payment_options|restoreInvoicing|\.restore\(\)|set_app_setting/;

/** El cuerpo de cada `finally { … }` del archivo (las llaves se cuentan). */
function finallyBodies(source: string): string[] {
  const bodies: string[] = [];
  const opener = /\bfinally\s*\{/g;
  for (let m = opener.exec(source); m; m = opener.exec(source)) {
    let depth = 1;
    let i = m.index + m[0].length;
    for (; i < source.length && depth > 0; i++) {
      if (source[i] === "{") depth++;
      else if (source[i] === "}") depth--;
    }
    bodies.push(source.slice(m.index + m[0].length, i - 1));
  }
  return bodies;
}

describe("los specs que cambian interruptores globales los devuelven en un hook", () => {
  const specs = readdirSync("tests/e2e").filter((f) => f.endsWith(".spec.ts"));
  const sources = new Map(specs.map((f) => [f, readFileSync(`tests/e2e/${f}`, "utf8")]));
  const touching = specs.filter((f) => GLOBAL_SWITCHES.test(sources.get(f) ?? ""));

  it("hay specs que los cambian (la lista no está vacía)", () => {
    expect(touching.length).toBeGreaterThan(0);
  });

  it("el lector de finally encuentra el cuerpo con sus llaves", () => {
    expect(
      finallyBodies("try { a(); } finally { if (x) { b(); } c(); }\nfinally {d();}")
    ).toEqual([" if (x) { b(); } c(); ", "d();"]);
  });

  it.each(touching)("%s tiene un afterEach o un afterAll", (file) => {
    const source = sources.get(file) ?? "";
    expect(/test\.after(Each|All)\(/.test(source), `${file} no tiene hook`).toBe(true);
  });

  it.each(specs)("%s no devuelve lo global en un finally", (file) => {
    const leaks = finallyBodies(sources.get(file) ?? "").filter((b) =>
      GLOBAL_RESTORE.test(b)
    );
    expect(leaks, `${file}: pasa esa limpieza a test.afterEach (undo.ts)`).toEqual([]);
  });
});

describe("el horario de la corrida (D123)", () => {
  const seed = [0, 1, 2, 3, 4, 5, 6].map((weekday) => ({
    weekday,
    opens_at: weekday === 1 ? "18:00:00" : "12:00:00",
    closes_at: "22:00:00",
    closed: false,
  }));

  it("la ficha va como la pide update_business_profile, con el horario en HH:MM", () => {
    const payload = businessPayload(
      { trade_name: "Ojo", lat: null, founded_year: null },
      [seed[1], { weekday: 2, opens_at: null, closes_at: null, closed: true }]
    );
    expect(payload).toEqual({
      trade_name: "Ojo",
      lat: "",
      lng: "",
      founded_year: "",
      hours: [
        { weekday: 1, closed: false, opens: "18:00", closes: "22:00" },
        { weekday: 2, closed: true, opens: "", closes: "" },
      ],
    });
  });

  it("todo el día son los siete días de 00:00 a 00:00; cerrado, los siete sin horas", () => {
    expect(ALL_DAY_HOURS.map((h) => h.weekday)).toEqual([0, 1, 2, 3, 4, 5, 6]);
    expect(ALL_DAY_HOURS.every((h) => !h.closed && h.opens === "00:00")).toBe(true);
    expect(ALL_CLOSED_HOURS.every((h) => h.closed && h.opens === "")).toBe(true);
    const allDay = seed.map((h) => ({
      ...h,
      opens_at: "00:00:00",
      closes_at: "00:00:00",
    }));
    expect(isAllDay(allDay)).toBe(true);
    expect(isAllDay(seed)).toBe(false);
    expect(isAllDay(allDay.slice(1))).toBe(false);
  });

  it("solo se abre el local en el Supabase local", () => {
    expect(isLocalSupabase("http://127.0.0.1:54321")).toBe(true);
    expect(isLocalSupabase("http://localhost:54321")).toBe(true);
    expect(isLocalSupabase("https://abc.supabase.co")).toBe(false);
    expect(isLocalSupabase("")).toBe(false);
  });
});
