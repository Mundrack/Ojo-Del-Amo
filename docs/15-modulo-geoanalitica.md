# 15 · Módulo: geoanalítica de domicilios

**Estado:** propuesta de diseño · **Prioridad:** segunda de los módulos ·
**Depende de:** pedidos a domicilio (doc 03), finanzas (doc 17 para ingreso por zona)

> **Estado (2026-10-11):** la parte de la base está hecha (H15a):
> PostGIS, `delivery_zones` con las 65 parroquias del DMQ (OpenStreetMap,
> ODbL), `order_delivery` con coordenadas redondeadas a ~11 m, celda de
> 0,005° (~550 m, `ST_SnapToGrid`: la extensión H3 no está disponible en
> Supabase), `create_order` con ubicación opcional detrás de `module_mapa` y
> el borrado de coordenadas a los 90 días. El mapa del checkout y del panel
> también está hecho (H15b): MapLibre 6.11.2 con los mosaicos de
> OpenFreeMap (DR17, sin Google ni claves), cargado en diferido, pin
> arrastrable y «Usar mi ubicación». Sigue apagado hasta publicar la política
> v1.1 (`docs/33`) y la prueba del dueño. Faltan las tarifas por zona (H17) y
> los mapas de marketing (H20). Sin buscador (Photon era opcional). Diferencias con este
> diseño: no se guarda `place_id` (no hay geocodificador con clave) y la
> celda es una malla cuadrada, no H3.

## Qué verá el dueño (y marketing)

- Un **mapa de calor** de a dónde se envía: por semana, mes o rango.
- **Por zona**: pedidos, ingreso, ticket promedio, platos más vendidos, hora
  pico, tiempo hasta "entregado".
- **Comparativas**: zonas que crecen o caen; qué plato se vende en qué zona
  (p. ej. "las hamburguesas dominan en el norte, los cortes en el centro").
- **Tarifa de envío por zona o distancia**, informada al cliente **antes** de
  pagar (hoy `delivery_fee` existe pero no se calcula: hallazgo ETI/ARQ).
- Exportación CSV para el análisis de marketing y para la tesis.

## Cómo se captura la ubicación

```mermaid
sequenceDiagram
  participant C as Cliente
  participant UI as Checkout (domicilio)
  participant G as Geocodificación
  participant DB as Supabase
  C->>UI: escribe la dirección (o usa "mi ubicación")
  UI->>G: dirección → lat/lng (autocompletado)
  G-->>UI: coordenadas + referencia
  UI-->>C: mapa de confirmación + costo de envío por zona
  C->>UI: confirma
  UI->>DB: create_order(... delivery: {lat, lng, place_id})
  DB->>DB: asigna zona y calcula delivery_fee en el servidor
```

| Proveedor | Costo | Nota |
| --- | --- | --- |
| **OpenStreetMap / Nominatim + MapLibre** | Gratis | Buena cobertura urbana en Quito; límite de uso de Nominatim público (1 req/s) → usar un proveedor hospedado (p. ej. LocationIQ, plan gratuito) o cachear |
| Google Maps Platform (Places + Geocoding) | Crédito mensual gratuito, luego de pago | Mejor autocompletado; requiere tarjeta y claves con restricción de dominio |
| Mapbox | Plan gratuito amplio | Buen equilibrio; estilos de mapa propios |

**Propuesta:** MapLibre (render) + un geocodificador con plan gratuito; la
clave nunca va en el repo y se restringe por dominio.

> **Estado (2026-10-13):** hecho en H15a (zonas y ubicación de entrega),
> H15b (el mapa del checkout) y H20 (el mapa de sectores coloreado, la
> vista materializada `zone_daily_stats`, la comparativa por sector y la
> dimensión «sector» del Explorador). Lo que sigue en este documento es el
> diseño original; `docs/02` y `docs/21` tienen lo que quedó: una celda de
> 0,005° en vez de H3 y un solo degradado por métrica en vez de un tono por
> filtro.

> **Estado (2026-10-15) · mapa por sectores** (pedido del dueño: «no me sale
> el mapa por sectores… sería bueno que el filtro de arriba se muestre en el
> mapa por persona, sectores, plato y demás… veo el mapa pero no muestra la
> información»; rama `fase/mapa-sectores`, migración `20261015110000`, con la
> revisión adversaria de dos revisores corregida). Según el diagnóstico del
> 15-oct, en producción había 326 domicilios de la semilla de demostración
> (R37) y ninguno con ubicación: la semilla nunca mandó el pin (en el
> Supabase local se reprodujo igual: 342 domicilios de la semilla, 0 con
> sector), así que el mapa no tenía qué pintar y la página no lo decía. Lo
> que cambió:
>
> - **Un aviso en vez de un mapa mudo** (`sectorsNotice` de
>   `lib/sectors-pure.ts`, `SectorsNotice.tsx`): dice por qué no hay cifras y
>   cómo se llena el mapa, en este orden: hay domicilios con ubicación pero
>   ningún sector llega a la regla k (sin decir cuántos); el tipo de pedido
>   deja fuera los domicilios; con los filtros no queda ningún domicilio
>   («quita alguno»); no hubo domicilios; o los hubo, pero ninguno con
>   ubicación. Con el mapa de entregas (`module_mapa`) apagado lo dice en vez
>   de los dos últimos, con el enlace a Configuración → Módulos. Los filtros
>   solo cargan la culpa si con ellos no queda ningún domicilio: si quedan
>   domicilios sin pin, la causa es la ubicación (la revisión lo encontró
>   culpando a los filtros). Para distinguirlo, `mkt_sales_by_zone` devuelve
>   `delivery_orders` (los domicilios del rango con los filtros, con o sin
>   ubicación). Con el mapa de entregas apagado y sectores con cifras, es solo
>   una nota sobre el mapa.
> - **Los filtros a la vista** (`SectorFilterChips.tsx`): chips con el
>   rango, el plato, la categoría, el día, las horas, el tipo, el canal y la
>   métrica; cada uno se quita con su × y «Quitar filtros» deja el mismo rango
>   y la misma métrica. **El mapa no se filtra por persona ni por sector**
>   (`docs/31`): con la persona diría en qué sector vive alguien, algo que el
>   checkout no promete (la ubicación es «solo para entregarte»), y con el
>   sector los totales daban la cifra de un sector chico. La base los rechaza;
>   si llegan por la dirección, la página no los manda y lo dice, con un
>   enlace para quitarlos. Cada pestaña de Marketing muestra como campo lo que
>   filtra sus cifras: «Plato» en todas las que tienen barra, «Persona» en
>   Clientes y en el Explorador (con el programa encendido) y «Sector» en el
>   Explorador (`ChoiceFilter.tsx`, con «… elegido» si la lista no lo trae);
>   lo que una pestaña no usa no se arrastra oculto al aplicar. Todos los
>   filtros del mapa llegan a `fetchSalesByZone`, y `verify:schema` lo
>   comprueba uno por uno.
> - **El detalle de un sector** (`ZoneDetail.tsx`), al tocarlo en el mapa o
>   en la comparativa (los dos abren el mismo, `ZoneSelectionProvider`; el
>   mapa resalta su borde, la fila de la tabla se anuncia con
>   `aria-expanded` y alterna, y al cerrar el foco vuelve a quien lo abrió):
>   pedidos, ventas, ticket, plato más pedido y los que le siguen, hora pico,
>   minutos hasta la entrega y costo del motorizado frente a la tarifa,
>   siempre con los filtros de arriba; y **los clientes del programa**
>   frecuentes frente a ocasionales: solo quienes tienen el consentimiento
>   `cliente_frecuente` vigente y solo sus pedidos posteriores a darlo
>   (`mkt_person_orders`, H19), con el «frecuente» de Marketing → Clientes
>   (`mkt_frequent_min_orders` pedidos o más en el rango, 3 por defecto), solo
>   con el programa encendido y solo si cada grupo tiene 0 o al menos k
>   personas. Un invitado o una cuenta sin consentimiento no cuenta nunca: la
>   primera versión los reconocía por el teléfono, y eso era perfilar sin
>   permiso (R3 de `docs/31`). «Nuevos» no se puede saber: no se mira antes
>   del consentimiento ni se guarda el teléfono más de 90 días.
> - **Regla k sobre personas:** un sector muestra cifras con k pedidos **de
>   k clientes distintos** (por cuenta, ficha del local o teléfono en
>   dígitos, solo como umbral). Antes bastaban k pedidos, y 3 pedidos de un
>   solo cliente daban lo que esa persona gastó y pidió. La misma regla en la
>   comparativa (`mkt_zone_stats`) y en el Explorador (con la dimensión o el
>   filtro «sector»), y persona y sector no se cruzan en el Explorador. Los
>   totales cuentan solo los sectores con cifras.
> - **El mapa se acerca a donde hay cifras** (`zoneFocusBounds`): antes
>   encuadraba las 65 parroquias del DMQ y los sectores del norte quedaban
>   diminutos; ahora encuadra los sectores con cifras (sin pasar del zoom 13)
>   y, sin ninguno, todo el DMQ.
> - **Ubicaciones de demostración:** los domicilios web de la semilla llevan
>   el pin de su invitado en un barrio del norte, cerca del local en Carcelén
>   (`lib/demo/locations.ts`: Carcelén, Ponceano, Comité del Pueblo, El
>   Condado, Calderón, Cotocollao, Pomasqui y Kennedy, con pocos puntos base
>   y un desvío de hasta 0,0012°), y la dirección nombra ese barrio. Para los
>   que ya están sembrados, `npm run demo:ubicaciones` (`scripts/demo-ubicaciones.mjs`,
>   `supabase/README.md`) les pone el pin por `demo_set_delivery_locations`,
>   que usa `delivery_location_info` como `create_order`; `--deshacer` los
>   quita por id, con las mismas llaves. Solo pedidos de invitado con la marca
>   de la semilla: un pedido real no se toca. **28-oct (F-18):** el script y
>   las dos funciones `demo_*` se retiraron con el sembrador R37; el pin de la
>   demostración sigue en `lib/demo/locations.ts`.

## Zonas

Dos capas, ambas útiles:

1. **Administrativa**: parroquias de Quito (polígonos públicos del Municipio /
   OSM) → lenguaje del negocio ("Carcelén", "La Carolina").
2. **Malla hexagonal H3** (resolución 8 ≈ 0,7 km²) → comparaciones
   homogéneas y mapa de calor sin sesgo por tamaño de parroquia.

La zona se calcula **en el servidor** al crear el pedido (`ST_Contains` con
PostGIS o un lookup por celda H3) y queda en el pedido; la analítica nunca
necesita volver a las coordenadas exactas.

## Modelo de datos

```mermaid
erDiagram
  orders ||--o| order_delivery : "entrega"
  delivery_zones ||--o{ order_delivery : "zona"
  delivery_zones ||--o{ delivery_fees : "tarifa"
  order_delivery {
    uuid order_id
    numeric lat "redondeada a 4 decimales (~11 m)"
    numeric lng
    text h3_cell
    uuid zone_id
    text place_id "proveedor"
    numeric distance_km
    timestamptz delivered_at
  }
  delivery_zones {
    uuid id
    text name "Carcelén"
    geometry polygon
    bool active
  }
  delivery_fees {
    uuid zone_id
    numeric fee
    numeric min_order_free
  }
  zone_daily_stats {
    date day
    uuid zone_id
    int orders
    numeric revenue
    jsonb top_items
  }
```

- `zone_daily_stats` es una **vista materializada** (se refresca de noche):
  los mapas leen agregados, no pedidos individuales.
- PostGIS está disponible en Supabase (`create extension postgis`).

## Privacidad (LOPDP) — la ubicación es dato personal

| Regla | Cómo |
| --- | --- |
| Finalidad informada | El checkout dice: "Usamos tu dirección para entregar y, de forma agregada por zona, para mejorar el servicio" |
| Minimización | Coordenadas redondeadas a ~11 m; nunca se guarda el historial de ubicación del dispositivo, solo la dirección de entrega del pedido |
| Agregación | Marketing ve mapas por zona/celda, **nunca puntos individuales con nombre**; el mínimo por celda para mostrar es 3 pedidos de 3 clientes distintos (desde 2026-10-15; antes, 3 pedidos); el mapa no se filtra por persona y el Explorador no cruza persona con sector |
| Retención | A los 90 días, `order_delivery.lat/lng/place_id` se borran y queda solo `zone_id`/`h3_cell` (job programado) |
| Derechos | `export_my_data` incluye la entrega; `delete_my_account` anonimiza también `order_delivery` |

## Análisis que habilita

| Pregunta | Fuente |
| --- | --- |
| ¿Dónde se vende más y cuánto? | `zone_daily_stats` |
| ¿Qué plato gana en cada zona? | `order_items` × `order_delivery` |
| ¿Dónde hay demanda pero tardamos mucho? | `delivered_at − created_at` por zona |
| ¿A qué zonas conviene llevar publicidad? | Zonas vecinas con pocos pedidos y alto ticket (entrada para el doc 16) |
| ¿La tarifa de envío cubre el costo real? | `delivery_fees` vs distancia y tiempo |

## Pruebas y métricas

- Unitarias: asignación de zona (puntos dentro/fuera, borde), cálculo de tarifa.
- Integración: `create_order` con y sin ubicación; rechazo de coordenadas
  fuera del área de servicio; retención (job) borra coordenadas y conserva zona.
- Métrica de éxito para la tesis: % de pedidos a domicilio con zona asignada
  (objetivo ≥ 95 %), tiempo de respuesta del mapa (< 1 s con agregados).

## Esfuerzo

| Entregable | Esfuerzo |
| --- | --- |
| PostGIS, tablas, zonas de Quito, vista materializada, job de retención, cambios en `create_order` | 2 sesiones |
| Checkout con autocompletado, mapa de confirmación y tarifa informada | 2 sesiones |
| Panel: mapa de calor, tabla por zona, comparativas, CSV | 2 sesiones |
