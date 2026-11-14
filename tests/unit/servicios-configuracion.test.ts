import { beforeEach, describe, expect, it, vi } from "vitest";

/**
 * Escrituras de Configuración (H31b): `saveAppSettings` se detiene en el
 * primer ajuste que la base rechaza y `failureMessage` muestra el mensaje del
 * servidor tal cual.
 */
const rpc = vi.hoisted(() => vi.fn());
vi.mock("@/lib/supabase/client", () => ({ createClient: () => ({ rpc }) }));

const { failureMessage, saveAppSettings, setAppSetting } =
  await import("@/lib/services/settings");

beforeEach(() => rpc.mockReset());

describe("failureMessage", () => {
  it("es null si la base respondió ok", () => {
    expect(failureMessage({ result: { ok: true }, error: null })).toBeNull();
  });

  it("devuelve el mensaje del servidor sin reescribirlo", () => {
    expect(
      failureMessage({
        result: { ok: false, error: "invalid_input", message: "Fuera de rango." },
        error: null,
      })
    ).toBe("Fuera de rango.");
  });

  it("con un error de red usa el mensaje amable", () => {
    const message = failureMessage({
      result: null,
      error: { name: "TypeError", message: "Failed to fetch" },
    });
    expect(message).toBeTruthy();
    expect(message).not.toContain("Failed to fetch");
  });
});

describe("saveAppSettings", () => {
  it("guarda en orden y se detiene en el primero que la base rechaza", async () => {
    rpc.mockResolvedValueOnce({ data: { ok: true }, error: null }).mockResolvedValueOnce({
      data: { ok: false, error: "invalid_input", message: "Plazo inválido." },
      error: null,
    });
    const res = await saveAppSettings([
      ["a", 1],
      ["b", 2],
      ["c", 3],
    ]);
    expect(rpc).toHaveBeenCalledTimes(2);
    expect(rpc).toHaveBeenNthCalledWith(1, "set_app_setting", { p_key: "a", p_value: 1 });
    expect(failureMessage(res)).toBe("Plazo inválido.");
  });

  it("con todo aceptado responde ok", async () => {
    rpc.mockResolvedValue({ data: { ok: true }, error: null });
    const res = await saveAppSettings([
      ["a", 1],
      ["b", "x"],
    ]);
    expect(rpc).toHaveBeenCalledTimes(2);
    expect(failureMessage(res)).toBeNull();
  });

  it("setAppSetting pasa la clave y el valor tal cual", async () => {
    rpc.mockResolvedValue({ data: { ok: true }, error: null });
    await setAppSetting("admin_mfa_required", true);
    expect(rpc).toHaveBeenCalledWith("set_app_setting", {
      p_key: "admin_mfa_required",
      p_value: true,
    });
  });
});
