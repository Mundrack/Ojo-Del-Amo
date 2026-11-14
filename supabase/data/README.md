# Datos geográficos · `supabase/data/`

## `parroquias-quito.geojson`

Las 65 parroquias del Distrito Metropolitano de Quito (32 urbanas y 33
rurales), usadas como zonas de entrega (H15a, DR18).

**Fuente y licencia:** © OpenStreetMap contributors, disponible bajo la
[Open Database License (ODbL) 1.0](https://www.openstreetmap.org/copyright).
Toda pantalla que muestre estos límites (el mapa de H15b, el mapa de
sectores de H20) lleva la atribución «© OpenStreetMap contributors».

**Cómo se armó** (2026-10-11):

1. Overpass API: las relaciones `boundary=administrative` de nivel 8
   (parroquias rurales) y 9 (urbanas) dentro del cantón Quito
   (`relation/113714`), con `out geom`.
2. PostGIS del Supabase local, en una transacción que se revierte: los ways
   `outer` de cada relación se unen con `ST_Polygonize`, se validan con
   `ST_MakeValid` y se simplifican con `ST_SimplifyPreserveTopology` a
   0,00005° (~5 m); 5 decimales en el GeoJSON.
3. Nombres con tildes corregidos a mano donde OpenStreetMap no las trae
   (Alangasí, Calderón, Cumbayá, Nayón…).

**Cómo llega a la base:** `node scripts/generar-zonas.mjs` escribe la
migración `20261011060100_h15a_parroquias_quito.sql` (idempotente, `on
conflict do nothing`). No se edita a mano: si cambian los límites, se
regenera el GeoJSON, se corre el script y se crea una migración nueva.

Prettier no formatea este archivo (`.prettierignore`): va en una sola línea a
propósito.
