import { describe, expect, it } from "vitest";
import {
  barrioOfAddress,
  DEMO_BARRIOS,
  DEMO_JITTER_DEG,
  demoLocationFor,
  pickDemoBarrio,
} from "@/lib/demo/locations";
import { hashSeed, Rng } from "@/lib/demo/rng";

/**
 * Ubicaciones de demostración (mapa por sectores, 2026-10-15): el pin de
 * cada invitado de la semilla cae cerca de un punto base de su barrio (del
 * norte de Quito), es siempre el mismo para la misma clave y no cambia los
 * pedidos de la semilla. Que cada punto base y su desvío caen en su
 * parroquia lo comprueba `verify:schema` contra los polígonos reales.
 *
 * F-18 (docs/41): «quitar de la base la exención de la semilla R37 y retirar
 * su sembrador; B5 (demo:operacion) la reemplaza». Con el sembrador se
 * retiró `scripts/demo-ubicaciones.mjs` (y las RPC `demo_*` que llamaba), así
 * que se quitaron sus pruebas («plan del script de ubicaciones») y la lógica
 * que solo él usaba (`planDemoLocations`, `demoLocatedIds`).
 */
const EPS = 1e-9;
const PIN_SCALE = 10_000;

/** true si el pin está a lo sumo a un desvío de algún punto base del barrio. */
function nearBarrio(pin: { lat: number; lng: number }, barrio: string): boolean {
  const b = DEMO_BARRIOS.find((x) => x.name === barrio);
  // El redondeo a 4 decimales puede sumar media diezmilésima.
  const max = DEMO_JITTER_DEG + 0.5 / PIN_SCALE + EPS;
  return Boolean(
    b?.points.some(
      ([lat, lng]) => Math.abs(pin.lat - lat) <= max && Math.abs(pin.lng - lng) <= max
    )
  );
}

describe("ubicaciones de demostración", () => {
  it("la misma clave da siempre el mismo pin, con 4 decimales y de origen «pin»", () => {
    const a = demoLocationFor("0991234567");
    expect(demoLocationFor("0991234567")).toEqual(a);
    expect(a.source).toBe("pin");
    expect(Math.round(a.lat * PIN_SCALE) / PIN_SCALE).toBe(a.lat);
    expect(Math.round(a.lng * PIN_SCALE) / PIN_SCALE).toBe(a.lng);
    expect(demoLocationFor("0997654321")).not.toEqual(a);
  });

  it("respeta el barrio pedido y, sin él, cae en uno de los del norte", () => {
    for (let i = 0; i < 200; i++) {
      const key = `09${String(i).padStart(8, "0")}`;
      expect(nearBarrio(demoLocationFor(key, "Ponceano"), "Ponceano"), key).toBe(true);
      const free = demoLocationFor(key);
      expect(
        DEMO_BARRIOS.some((b) => nearBarrio(free, b.name)),
        key
      ).toBe(true);
    }
  });

  it("todos los barrios salen alguna vez y Carcelén, el del local, es el que más", () => {
    const counts = new Map<string, number>();
    for (let i = 0; i < 2000; i++) {
      const pin = demoLocationFor(`clave-${i}`);
      const barrio = DEMO_BARRIOS.find((b) => nearBarrio(pin, b.name))!.name;
      counts.set(barrio, (counts.get(barrio) ?? 0) + 1);
    }
    expect([...counts.keys()].sort()).toEqual(DEMO_BARRIOS.map((b) => b.name).sort());
    const top = [...counts].sort((a, b) => b[1] - a[1])[0][0];
    expect(top).toBe("Carcelén");
  });

  it("elegir el barrio usa una sola tirada: la semilla da los mismos pedidos que antes", () => {
    const a = new Rng(hashSeed("x"));
    const b = new Rng(hashSeed("x"));
    pickDemoBarrio(a);
    b.next();
    expect(a.next()).toBe(b.next());
  });

  it("lee el barrio al final de la dirección de la semilla", () => {
    expect(barrioOfAddress("Av. Amazonas N12-34, Carcelén")).toBe("Carcelén");
    expect(barrioOfAddress("Calle X, Comité del Pueblo")).toBe("Comité del Pueblo");
    expect(barrioOfAddress("Av. de los Shyris N1-2, La Carolina")).toBeUndefined();
    expect(barrioOfAddress(null)).toBeUndefined();
  });
});
