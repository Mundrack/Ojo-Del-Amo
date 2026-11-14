import { describe, expect, it } from "vitest";
import { stepIndex, stepsFor, timeline } from "@/lib/tracking-steps-pure";

/** Línea de tiempo del seguimiento (H31b). */
describe("stepsFor", () => {
  it("cada tipo de pedido tiene sus pasos", () => {
    expect(stepsFor("domicilio")).toEqual([
      "received",
      "preparing",
      "on_the_way",
      "delivered",
    ]);
    expect(stepsFor("para_llevar")).toEqual([
      "received",
      "preparing",
      "ready_for_pickup",
      "delivered",
    ]);
    expect(stepsFor("restaurante")).toEqual(["received", "preparing", "at_your_table"]);
  });
});

describe("stepIndex", () => {
  it("ubica cada estado de cocina", () => {
    expect(stepIndex("nueva", 4)).toBe(0);
    expect(stepIndex("pendiente", 4)).toBe(0);
    expect(stepIndex("preparando", 4)).toBe(1);
    expect(stepIndex("motorizado", 4)).toBe(2);
    expect(stepIndex("retirada", 4)).toBe(2);
    expect(stepIndex("entregado", 4)).toBe(3);
    expect(stepIndex("entregado", 3)).toBe(2);
    expect(stepIndex("pagada", 3)).toBe(2);
    expect(stepIndex("raro", 4)).toBe(0);
  });
});

describe("timeline", () => {
  it("marca lo hecho, lo actual y el final", () => {
    expect(timeline("domicilio", "motorizado")).toEqual([
      { key: "received", done: true, current: false, finished: false },
      { key: "preparing", done: true, current: false, finished: false },
      { key: "on_the_way", done: false, current: true, finished: false },
      { key: "delivered", done: false, current: false, finished: false },
    ]);
    const served = timeline("restaurante", "entregado");
    expect(served.at(-1)).toEqual({
      key: "at_your_table",
      done: false,
      current: true,
      finished: true,
    });
  });
});
