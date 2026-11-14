import { describe, expect, it } from "vitest";
import {
  parseZoneMetric,
  zoneBin,
  zoneBinEdges,
  zoneBounds,
  zoneFocusBounds,
  zoneLegend,
  zoneValue,
  type ZoneCollection,
  type ZoneProperties,
} from "@/lib/zones-pure";

const props = (over: Partial<ZoneProperties>): ZoneProperties => ({
  zone_id: "z",
  name: "Zona",
  kind: "urbana",
  shown: true,
  orders: 5,
  revenue: 100,
  avg_ticket: 20,
  delivery_minutes: null,
  driver_cost: 0,
  delivery_fee: 0,
  peak_hour: null,
  top_items: [],
  customers_frequent: null,
  customers_occasional: null,
  ...over,
});

describe("Sectores (H20): la leyenda y los tramos", () => {
  it("arma cinco tramos por cuantiles, menos si hay menos valores distintos, y ninguno sin valores", () => {
    expect(zoneBinEdges([10, 20, 30, 40, 50, 60, 70, 80, 90, 100])).toEqual([
      20, 40, 60, 80, 100,
    ]);
    expect(zoneBinEdges([5, 5, 5])).toEqual([5]);
    expect(zoneBinEdges([3, 1, 2])).toEqual([1, 2, 3]);
    expect(zoneBinEdges([])).toEqual([]);
  });

  it("da a cada valor su tramo y 0 a un sector sin cifras", () => {
    const edges = [20, 40, 60, 80, 100];
    expect(zoneBin(5, edges)).toBe(1);
    expect(zoneBin(20, edges)).toBe(1);
    expect(zoneBin(21, edges)).toBe(2);
    expect(zoneBin(100, edges)).toBe(5);
    expect(zoneBin(150, edges)).toBe(5);
    expect(zoneBin(null, edges)).toBe(0);
    expect(zoneBin(7, [])).toBe(0);
  });

  it("lee la métrica de la dirección y el valor de un sector (null si no se muestra)", () => {
    expect(parseZoneMetric("orders")).toBe("orders");
    expect(parseZoneMetric(["avg_ticket"])).toBe("avg_ticket");
    expect(parseZoneMetric("billing_id")).toBe("revenue");
    expect(zoneValue(props({}), "revenue")).toBe(100);
    expect(
      zoneValue(props({ shown: false, orders: null, revenue: null }), "orders")
    ).toBeNull();
    expect(zoneLegend([20, 40], (n) => `$${n}`)).toEqual(["≤ $20", "$20 – $40"]);
  });

  it("encuadra todos los polígonos (oeste, sur, este, norte)", () => {
    const collection: ZoneCollection = {
      type: "FeatureCollection",
      features: [
        {
          type: "Feature",
          id: "a",
          geometry: {
            type: "Polygon",
            coordinates: [
              [
                [-78.5, -0.2],
                [-78.4, -0.2],
                [-78.4, -0.1],
                [-78.5, -0.2],
              ],
            ],
          },
          properties: props({}),
        },
        {
          type: "Feature",
          id: "b",
          geometry: {
            type: "MultiPolygon",
            coordinates: [
              [
                [
                  [-78.6, -0.3],
                  [-78.55, -0.3],
                  [-78.55, -0.25],
                ],
              ],
            ],
          },
          properties: props({ zone_id: "b" }),
        },
      ],
    };
    expect(zoneBounds(collection)).toEqual([-78.6, -0.3, -78.4, -0.1]);
    expect(zoneBounds({ type: "FeatureCollection", features: [] })).toBeNull();
    // Mapa por sectores: el mapa se acerca a los sectores con cifras; sin
    // ninguno, encuadra todos.
    const onlyB: ZoneCollection = {
      ...collection,
      features: collection.features.map((f) => ({
        ...f,
        properties: { ...f.properties, shown: f.id === "b" },
      })),
    };
    expect(zoneFocusBounds(onlyB)).toEqual([-78.6, -0.3, -78.55, -0.25]);
    const none: ZoneCollection = {
      ...collection,
      features: collection.features.map((f) => ({
        ...f,
        properties: { ...f.properties, shown: false },
      })),
    };
    expect(zoneFocusBounds(none)).toEqual([-78.6, -0.3, -78.4, -0.1]);
  });
});
