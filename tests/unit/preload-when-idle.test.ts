import { afterEach, describe, expect, it, vi } from "vitest";
import { preloadWhenIdle } from "@/lib/preload-when-idle";

/**
 * F-232: el cuadro de confirmación y el cajón del celular salen de la carga
 * inicial del panel y se descargan cuando el navegador queda libre, así el
 * primer toque los abre al instante.
 */
describe("preloadWhenIdle", () => {
  afterEach(() => {
    vi.unstubAllGlobals();
    vi.useRealTimers();
  });

  it("sin navegador (el servidor) no descarga nada", () => {
    const load = vi.fn(() => Promise.resolve());
    preloadWhenIdle(load)();
    expect(load).not.toHaveBeenCalled();
  });

  it("descarga cuando el navegador queda libre y se puede cancelar", () => {
    const pending: (() => void)[] = [];
    const cancelIdleCallback = vi.fn();
    vi.stubGlobal("window", {
      requestIdleCallback: (cb: () => void) => pending.push(cb),
      cancelIdleCallback,
    });
    const load = vi.fn(() => Promise.resolve());
    const cancel = preloadWhenIdle(load);
    expect(load).not.toHaveBeenCalled();
    pending[0]();
    expect(load).toHaveBeenCalledOnce();
    cancel();
    expect(cancelIdleCallback).toHaveBeenCalledWith(1);
  });

  it("en Safari, sin requestIdleCallback, espera un momento", () => {
    vi.useFakeTimers();
    vi.stubGlobal("window", { setTimeout, clearTimeout });
    const load = vi.fn(() => Promise.resolve());
    preloadWhenIdle(load);
    expect(load).not.toHaveBeenCalled();
    vi.runAllTimers();
    expect(load).toHaveBeenCalledOnce();
  });

  it("si la descarga falla no rompe nada (se vuelve a pedir al abrir)", async () => {
    vi.useFakeTimers();
    vi.stubGlobal("window", { setTimeout, clearTimeout });
    const load = vi.fn(() => Promise.reject(new Error("sin red")));
    preloadWhenIdle(load);
    vi.runAllTimers();
    await Promise.resolve();
    expect(load).toHaveBeenCalledOnce();
  });
});
