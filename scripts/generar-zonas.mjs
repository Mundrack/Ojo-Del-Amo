#!/usr/bin/env node
/**
 * Genera la migración de datos de las zonas de entrega (H15a, DR18) a partir
 * de `supabase/data/parroquias-quito.geojson`: las 65 parroquias del Distrito
 * Metropolitano de Quito (32 urbanas y 33 rurales) tomadas de OpenStreetMap
 * (© OpenStreetMap contributors, ODbL 1.0). La migración es idempotente
 * (`on conflict do nothing`) y no destructiva: no pisa una zona que el dueño
 * haya desactivado.
 *
 *   node scripts/generar-zonas.mjs
 *
 * Cómo se armó el GeoJSON está en `supabase/README.md` («Zonas de entrega»).
 */
import { readFileSync, writeFileSync } from "node:fs";

const SOURCE = "supabase/data/parroquias-quito.geojson";
const TARGET = "supabase/migrations/20261011060100_h15a_parroquias_quito.sql";
const KINDS = new Set(["urbana", "rural"]);
const CODE_RE = /^relation\/[0-9]{1,15}$/;

const geo = JSON.parse(readFileSync(SOURCE, "utf8"));
const quote = (s) => `'${String(s).replace(/'/g, "''")}'`;

const rows = geo.features.map((f) => {
  const { osm_id: code, name, kind } = f.properties;
  if (!CODE_RE.test(code) || !KINDS.has(kind) || !name) {
    throw new Error(`Zona con datos inválidos: ${JSON.stringify(f.properties)}`);
  }
  if (f.geometry?.type !== "MultiPolygon")
    throw new Error(`${name}: se esperaba MultiPolygon`);
  return `(${quote(code)}, ${quote(name)}, ${quote(kind)},\n extensions.ST_SetSRID(extensions.ST_GeomFromGeoJSON(${quote(JSON.stringify(f.geometry))}), 4326))`;
});

const sql = `-- =====================================================================
-- H15a · Zonas de entrega: parroquias del DMQ (datos, DR18)
-- GENERADO por scripts/generar-zonas.mjs desde ${SOURCE}. No editar a mano.
-- ${geo.attribution}
-- ${geo.source}
-- ${rows.length} parroquias. Idempotente: on conflict do nothing (no pisa
-- una zona que el dueño haya desactivado).
-- =====================================================================
insert into public.delivery_zones (code, name, kind, geom) values
${rows.join(",\n")}
on conflict (tenant_id, code) do nothing;
`;
writeFileSync(TARGET, sql);
console.log(`${TARGET}: ${rows.length} zonas, ${sql.length} caracteres`);
