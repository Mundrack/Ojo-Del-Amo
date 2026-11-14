import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { beforeEach, describe, expect, expectTypeOf, it, vi } from "vitest";
import type { Json } from "@/lib/database.types";
import type { IsolatedClient } from "@/lib/services/isolated-auth";

/**
 * D108 (F-357): las RPC del navegador pasan por una sola puerta tipada,
 * `lib/services/rpc.ts`. Tres partes:
 * - los tipos: `expectTypeOf` no hace nada al correr; lo revisa `tsc` en
 *   `npm run typecheck` (tsconfig incluye las pruebas). Un nombre que no
 *   existe, una RPC que no devuelve jsonb o un argumento que falta no
 *   compilan, también en `strongRpc` y `authorizedRpc`;
 * - la ejecución, con el cliente del navegador de mentira (como
 *   `servicios-configuracion.test.ts`): el nombre y los argumentos llegan tal
 *   cual, la respuesta vuelve tal cual y nada se atrapa;
 * - una guarda sobre `lib/services`: un solo `ServiceResult` y ningún
 *   servicio apaga los tipos de una RPC, salvo los que esperan al lote 5.
 */
const browser = vi.hoisted(() => ({ rpc: vi.fn() }));
vi.mock("@/lib/supabase/client", () => ({ createClient: () => browser }));

import {
  callRpc,
  failureMessage,
  rpcWith,
  type JsonRpcName,
  type RpcArgs,
} from "@/lib/services/rpc";
import * as settings from "@/lib/services/settings";
import { strongRpc } from "@/lib/services/strong-auth";
import { authorizedRpc } from "@/lib/services/authorize";

beforeEach(() => browser.rpc.mockReset());

describe("los tipos de la puerta (D108; los revisa tsc)", () => {
  it("solo acepta RPC que existen y devuelven jsonb", () => {
    expectTypeOf<"no_such_rpc">().not.toExtend<JsonRpcName>();
    expectTypeOf<"no_such_rpc">().not.toExtend<Parameters<typeof strongRpc>[1]>();
    // Devuelve un booleano: no puede responder {ok, …}.
    expectTypeOf<"accounting_module_enabled">().not.toExtend<JsonRpcName>();
    // authorizedRpc sigue limitada a las RPC de quien autoriza.
    expectTypeOf<"acct_save_settings">().not.toExtend<
      Parameters<typeof authorizedRpc>[1]
    >();
  });

  it("los argumentos son exactamente los de los tipos generados", () => {
    expectTypeOf(callRpc<"acct_delete_draft">)
      .parameter(1)
      .toEqualTypeOf<{ p_id: string }>();
    expectTypeOf(strongRpc<"set_app_setting">)
      .parameter(2)
      .toEqualTypeOf<{ p_key: string; p_reason?: string; p_value: Json }>();
    expectTypeOf(authorizedRpc<"cancel_order">)
      .parameter(2)
      .toEqualTypeOf<{ p: Json }>();
    // Sin p_value no son sus argumentos: una llamada así no compila.
    expectTypeOf<{ p_key: string }>().not.toExtend<RpcArgs<"set_app_setting">>();
  });
});

describe("callRpc (D108)", () => {
  it("pasa el nombre y los argumentos tal cual, en dos argumentos, con el cliente del navegador", async () => {
    browser.rpc.mockResolvedValue({ data: { ok: true, id: "r1" }, error: null });
    const res = await callRpc("acct_delete_draft", { p_id: "a1" });
    expect(browser.rpc.mock.calls).toEqual([["acct_delete_draft", { p_id: "a1" }]]);
    expect(res).toEqual({ result: { ok: true, id: "r1" }, error: null });
  });

  it("devuelve el {ok:false, error, message} de la base sin tocarlo y failureMessage da su message", async () => {
    const refusal = {
      ok: false,
      error: "period_closed",
      message: "El mes está cerrado.",
    };
    browser.rpc.mockResolvedValue({ data: refusal, error: null });
    const res = await callRpc("acct_save_settings", { p: {} });
    expect(res.result).toBe(refusal);
    expect(failureMessage(res)).toBe("El mes está cerrado.");
  });

  it("sin datos: result null, el error de PostgREST tal cual y failureMessage sin el texto técnico", async () => {
    const error = { code: "XX000", message: "tuple concurrently updated" };
    browser.rpc.mockResolvedValue({ data: null, error });
    const res = await callRpc("acct_save_settings", { p: {} });
    expect(res.result).toBeNull();
    expect(res.error).toBe(error);
    expect(failureMessage(res)).toBeTruthy();
    expect(failureMessage(res)).not.toContain("tuple concurrently updated");
  });
});

describe("rpcWith (D108)", () => {
  it("usa el cliente que recibe, no el del navegador", async () => {
    const rpc = vi.fn().mockResolvedValue({ data: { ok: true }, error: null });
    const isolated = { rpc } as unknown as IsolatedClient;
    const res = await rpcWith(isolated, "set_app_setting", { p_key: "k", p_value: 1 });
    expect(rpc.mock.calls).toEqual([["set_app_setting", { p_key: "k", p_value: 1 }]]);
    expect(browser.rpc).not.toHaveBeenCalled();
    expect(res).toEqual({ result: { ok: true }, error: null });
  });

  it("no atrapa: si el cliente lanza, la promesa se rechaza (withStrongAuth responde network)", async () => {
    const rpc = vi.fn().mockRejectedValue(new Error("sin red"));
    const isolated = { rpc } as unknown as IsolatedClient;
    await expect(
      rpcWith(isolated, "set_app_setting", { p_key: "k", p_value: 1 })
    ).rejects.toThrow("sin red");
  });
});

describe("un solo ServiceResult y un solo failureMessage (D108)", () => {
  const DIR = "lib/services";
  const services = readdirSync(DIR)
    .filter((f) => f.endsWith(".ts"))
    .sort()
    .map((f) => ({ file: f, src: readFileSync(join(DIR, f), "utf8") }));

  it("el failureMessage de Configuración es el mismo de rpc.ts", () => {
    expect(settings.failureMessage).toBe(failureMessage);
  });

  it("ServiceResult se define solo en rpc.ts", () => {
    const defines = /^export (interface|type) ServiceResult\b/m;
    expect(services.filter((s) => defines.test(s.src)).map((s) => s.file)).toEqual([
      "rpc.ts",
    ]);
  });

  /**
   * Los servicios de nómina y sucursales que todavía tienen su `call()` con
   * los tipos apagados: esperan a que se fusione el lote 5, que corre en esas
   * áreas. D108: esta lista solo se achica; quien migre uno lo quita de aquí.
   */
  const PENDING = [
    "annual.ts",
    "branches.ts",
    "cash.ts",
    "rrhh-documents.ts",
    "rrhh.ts",
    "sri.ts",
  ];

  it("ningún otro servicio apaga los tipos de una RPC", () => {
    const off = [/\bas never\b/, /\bfn as "/, /^async function call\(/m];
    const found = services
      .filter((s) => off.some((pattern) => pattern.test(s.src)))
      .map((s) => s.file);
    expect(found).toEqual(PENDING);
  });
});
