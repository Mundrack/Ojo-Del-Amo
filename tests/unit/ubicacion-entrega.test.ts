import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

/**
 * H15a: los datos de las zonas (parroquias del DMQ, OpenStreetMap) y las
 * reglas que viven en la migración. Las pruebas con la base están en
 * `verify:schema` §8c; aquí se vigila lo que un cambio descuidado rompería.
 */
const GEOJSON = "supabase/data/parroquias-quito.geojson";
const DATA_MIGRATION = "supabase/migrations/20261011060100_h15a_parroquias_quito.sql";
const MIGRATION = "supabase/migrations/20261011060000_h15a_ubicacion_de_entrega.sql";
const URBAN_PARISHES = 32;
const RURAL_PARISHES = 33;

interface Feature {
  properties: { osm_id: string; name: string; kind: string };
  geometry: { type: string; coordinates: unknown[] };
}
const geo = JSON.parse(readFileSync(GEOJSON, "utf8")) as {
  attribution: string;
  features: Feature[];
};
const sql = readFileSync(MIGRATION, "utf8");

function functionBody(name: string): string {
  const start = sql.indexOf(`create or replace function public.${name}(`);
  const end = sql.indexOf("\nrevoke", start);
  return sql.slice(start, end);
}

describe("zonas de entrega (DR18)", () => {
  it("son las 65 parroquias del DMQ, con nombre único y atribución de OpenStreetMap", () => {
    const kinds = geo.features.map((f) => f.properties.kind);
    expect(kinds.filter((k) => k === "urbana")).toHaveLength(URBAN_PARISHES);
    expect(kinds.filter((k) => k === "rural")).toHaveLength(RURAL_PARISHES);
    const names = geo.features.map((f) => f.properties.name);
    expect(new Set(names).size).toBe(names.length);
    expect(names).toContain("Iñaquito");
    expect(names).toContain("Cumbayá");
    expect(geo.attribution).toMatch(/OpenStreetMap.*ODbL/);
    for (const f of geo.features) expect(f.geometry.type).toBe("MultiPolygon");
  });
  it("la migración de datos está al día con el GeoJSON (se genera con scripts/generar-zonas.mjs)", () => {
    const data = readFileSync(DATA_MIGRATION, "utf8");
    expect(data).toContain(`${geo.features.length} parroquias`);
    for (const f of geo.features) expect(data).toContain(`'${f.properties.osm_id}'`);
    expect(data).toContain("on conflict (tenant_id, code) do nothing");
  });
});

describe("create_order y la ubicación (H15a)", () => {
  const body = functionBody("create_order");
  it("solo usa la ubicación en domicilio y con module_mapa encendido, antes de escribir", () => {
    expect(body).toContain("public.is_module_enabled('module_mapa')");
    expect(body).toContain("v_order_type = 'domicilio'");
    const validates = body.indexOf("public.delivery_location_info(");
    const reserves = body.indexOf("for update");
    const writes = body.indexOf("insert into public.order_delivery");
    expect(validates).toBeGreaterThan(0);
    expect(validates).toBeLessThan(reserves);
    expect(writes).toBeGreaterThan(body.indexOf("insert into public.order_items"));
  });
  it("redondea las coordenadas a 4 decimales (~11 m)", () => {
    expect(body).toContain("round(public.try_numeric(v_location->>'lat'), 4)");
    expect(body).toContain("round(public.try_numeric(v_location->>'lng'), 4)");
  });
  it("el mapa público no devuelve ids internos ni la celda", () => {
    const zoneFor = functionBody("delivery_zone_for");
    expect(zoneFor).toContain("'zone', v_info->>'zone_name'");
    expect(zoneFor).not.toMatch(/'zone_id'|'cell_id'/);
    expect(zoneFor).toContain("is_module_enabled('module_mapa')");
  });
});

describe("conservación y derechos (LOPDP)", () => {
  it("las coordenadas se borran al anonimizar y con el job diario; la exportación incluye la entrega", () => {
    expect(sql).toMatch(/after update of anonymized_at on public\.orders/);
    expect(sql).toContain("cron.schedule('delivery-coords-daily'");
    expect(functionBody("clear_old_delivery_coords")).toContain(
      "'contact_retention_days'"
    );
    expect(functionBody("export_my_data")).toContain("'delivery'");
  });
  it("nadie escribe order_delivery ni delivery_zones por REST y anon no las lee", () => {
    for (const table of ["order_delivery", "delivery_zones"]) {
      expect(sql).toContain(`revoke all on public.${table} from anon;`);
      expect(sql).toContain(
        `revoke insert, update, delete on public.${table} from authenticated;`
      );
    }
  });
});
