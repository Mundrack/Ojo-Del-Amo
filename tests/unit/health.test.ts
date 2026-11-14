import { describe, expect, it, vi } from "vitest";
import {
  databaseResponds,
  HEALTH_TTL_MS,
  healthResponse,
  makeHealthChecker,
} from "@/lib/health-pure";

/**
 * B4.3 del plan de cierre: `/api/health` para medir la disponibilidad. La
 * base caída o lenta no se puede provocar en una e2e: aquí la respuesta de
 * la base es un `fetch` simulado.
 */
const URL = "http://127.0.0.1:54321";
const KEY = "clave-publica";

describe("la salud de la app", () => {
  it("la base responde: consulta una lectura pública con la clave anónima", async () => {
    const fetchFn = vi.fn(async () => new Response("{}", { status: 200 }));
    expect(
      await databaseResponds(fetchFn as unknown as typeof fetch, `${URL}/`, KEY)
    ).toBe(true);
    const [target, init] = fetchFn.mock.calls[0] as unknown as [string, RequestInit];
    expect(target).toBe(`${URL}/rest/v1/rpc/get_module_switches`);
    expect(init.method).toBe("POST");
    expect((init.headers as Record<string, string>).apikey).toBe(KEY);
  });

  it("la base caída, con error o sin respuesta a tiempo cuenta como caída", async () => {
    const down = vi.fn(async () => new Response("caída", { status: 503 }));
    const broken = vi.fn(async () => {
      throw new TypeError("fetch failed");
    });
    const slow = vi.fn(
      (_url: string, init?: RequestInit) =>
        new Promise<Response>((_resolve, reject) => {
          init?.signal?.addEventListener("abort", () => reject(new Error("timeout")));
        })
    );
    expect(await databaseResponds(down as unknown as typeof fetch, URL, KEY)).toBe(false);
    expect(await databaseResponds(broken as unknown as typeof fetch, URL, KEY)).toBe(
      false
    );
    expect(await databaseResponds(slow as unknown as typeof fetch, URL, KEY, 20)).toBe(
      false
    );
  });

  it("responde 200 con ok o 503 sin ok, con la versión y la hora y nada más", () => {
    const now = new Date("2026-10-23T15:00:00Z");
    expect(healthResponse(true, "abc1234", now)).toEqual({
      status: 200,
      body: { ok: true, db: "ok", version: "abc1234", time: "2026-10-23T15:00:00.000Z" },
    });
    expect(healthResponse(false, "local", now)).toEqual({
      status: 503,
      body: {
        ok: false,
        db: "caida",
        version: "local",
        time: "2026-10-23T15:00:00.000Z",
      },
    });
  });

  it("dos llamadas en 30 s hacen una sola consulta; después de 30 s, otra", async () => {
    const check = vi.fn(async () => true);
    const healthy = makeHealthChecker(check);
    expect(await healthy(0)).toBe(true);
    expect(await healthy(HEALTH_TTL_MS - 1)).toBe(true);
    expect(check).toHaveBeenCalledTimes(1);
    expect(await healthy(HEALTH_TTL_MS)).toBe(true);
    expect(check).toHaveBeenCalledTimes(2);
  });
});
