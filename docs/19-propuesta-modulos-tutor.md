# El Ojo del Amo: de un restaurante a una plataforma

> Documento para el tutor · Proyecto capstone · Caso de estudio: restaurante El Ojo del Amo, Quito · 8 de octubre de 2026 · Autor: Mateo.
> Consolida los documentos 13 a 18 del repositorio en un solo entregable. El PDF y el HTML se generan a partir de este archivo.

## Resumen ejecutivo

El Ojo del Amo es un restaurante de Quito con carta de hamburguesas, cortes,
parrilla, cocteles y combos, que atiende en el local, para llevar, a domicilio
y con reservas. Para este negocio ya existe un sistema real: una web pública
donde el cliente ve la carta y pide, y un panel administrativo donde el dueño
gestiona pedidos, inventario, recetas, compras, gastos y finanzas. Ese sistema
está construido, versionado y verificado con pruebas automáticas contra la
base de datos.

Este documento propone el siguiente paso del proyecto: **convertir ese
sistema en una plataforma replicable** que pueda venderse a otros comercios
de comida y que, además de operar el negocio, lo **entienda**. Para ello se
diseñan cinco piezas que se integran sobre el núcleo existente:

| Pieza | Qué aporta | Estado |
| --- | --- | --- |
| Plataforma multi-tenant | Varios negocios en la misma base, aislados por seguridad a nivel de fila, con su marca y sus módulos | Diseñada |
| Finanzas avanzadas | Costo real de ventas, margen por plato, estado de resultados, flujo de caja, punto de equilibrio y proyección | Diseñada |
| Geoanalítica de domicilios | Mapa de a dónde se envía y qué se vende por zona, tarifa de envío justa, privacidad de la ubicación | Diseñada |
| Inteligencia de marketing y compras | Resumen semanal de la competencia, propuestas de contenido con su porqué y lista de compras recomendada, asistido por un modelo de lenguaje | Diseñada |
| Visualización 3D y personalización | El plato en 3D por capas, personalizable por componente, con alérgenos visibles por ingrediente | Diseñada |

**Cómo se integran.** Todas las piezas comparten tres cimientos que ya
existen: la lógica que afecta dinero, inventario o permisos vive en Postgres;
cada operación crítica pasa por una función transaccional (`create_order`);
y cada tabla nace con políticas de seguridad. Los módulos nuevos añaden
tablas, funciones, trabajos programados y pantallas, pero no cambian ese
contrato. La sección 5 muestra qué consume y qué produce cada módulo y cómo
se encadenan en un ciclo semanal: pedido → stock y costo → zona → finanzas →
análisis de competencia y ventas → propuestas y compras → decisión humana.

**Cómo se construye.** En orden: endurecer el núcleo con el plan de
remediación ya escrito, luego multi-tenant, luego finanzas, geoanalítica,
marketing y, al final, 3D. El alcance mínimo defendible es núcleo endurecido
+ multi-tenant + finanzas + un módulo de inteligencia; el 3D es el
diferenciador, no la base.

**Cómo se evalúa.** Cada módulo trae métricas definidas de antemano
(sección 13): pruebas que pasan, exactitud del cierre financiero, porcentaje
de pedidos con zona asignada, tasa de aceptación de propuestas, error de la
recomendación de compras, tiempo de carga del 3D y costo semanal de la IA.

## 1. Contexto y problema

Los restaurantes pequeños operan con herramientas desconectadas: pedidos por
chat, inventario en papel, finanzas en hojas de cálculo. Deciden el marketing
y las compras por intuición. No saben con precisión **dónde** venden, **qué**
plato deja margen, **qué** publica su competencia que funciona, ni **qué**
comprar esta semana para no quedarse sin stock un viernes. Las soluciones
comerciales son caras, genéricas y no consideran la normativa local: la Ley
Orgánica de Protección de Datos Personales (LOPDP) y las obligaciones ante el
Servicio de Rentas Internas (SRI).

El Ojo del Amo es un caso real con esos problemas y con un sistema base ya
construido, lo que permite diseñar, implementar y **medir** cada módulo con
datos reales, y luego replicar la solución en otros negocios.

## 2. Objetivos

**Objetivo general.** Diseñar, construir y evaluar una plataforma web
replicable que opere un comercio de comida (pedidos, inventario, finanzas) y
lo analice (ubicación de ventas, margen, competencia, compras), validada con
un caso real.

**Objetivos específicos.**

| # | Objetivo | Estado |
| --- | --- | --- |
| 1 | Construir un núcleo de pedidos seguro y transaccional: precios y stock decididos en el servidor, sin sobreventa bajo concurrencia, con evidencia reproducible | ✅ Hecho y verificado |
| 2 | Establecer y aplicar un estándar de calidad verificable: pruebas, integración continua, documentación y auditoría | 🟡 En curso (estándar, auditoría y plan escritos) |
| 3 | Convertir el sistema en multi-tenant, con marca y módulos activables por negocio | ⬜ Diseñado |
| 4 | Implementar finanzas avanzadas con costo real de ventas y proyección | ⬜ Diseñado |
| 5 | Implementar geoanalítica de domicilios respetando la LOPDP | ⬜ Diseñado |
| 6 | Implementar inteligencia de marketing y compras asistida por un modelo de lenguaje, con fuentes lícitas y decisión humana | ⬜ Diseñado |
| 7 | Implementar la visualización 3D con personalización por componentes y alérgenos | ⬜ Diseñado |
| 8 | Evaluar cada módulo con métricas definidas de antemano | ⬜ Métricas definidas |

## 3. Punto de partida: lo que ya existe y está verificado

### 3.1 Arquitectura actual

El sistema no tiene un servidor propio: la web (Next.js 15 con TypeScript)
habla directamente con Supabase (Postgres, autenticación, almacenamiento y
tiempo real) usando una clave pública. Toda la seguridad y toda la lógica de
dinero están **dentro de la base de datos**, en políticas de seguridad a
nivel de fila (RLS) y en funciones transaccionales.

```mermaid
flowchart LR
  U["Clientes y personal"] -->|HTTPS| W["Next.js 15<br/>web pública y panel admin"]
  W -->|clave pública + RLS| S[("Supabase<br/>Postgres · Auth · Storage · Realtime")]
  S --> F["Funciones en Postgres<br/>create_order · stock · finanzas · derechos LOPDP"]
```

### 3.2 El flujo crítico: un pedido

Un pedido nunca se inserta directamente desde el navegador. Pasa por la
función `create_order`, que valida, recalcula los precios con los datos
reales, reserva el stock con bloqueos ordenados (para que cien pedidos
simultáneos no se pisen) y deja un rastro de auditoría. Si el stock se acabó
un segundo antes, el cliente recibe un mensaje claro en lugar de un pedido
imposible de cumplir.

```mermaid
sequenceDiagram
  participant C as Cliente
  participant W as Web (Next.js)
  participant F as create_order (Postgres)
  participant T as Tablas con RLS
  C->>W: confirma el carrito
  W->>F: rpc create_order(p_order, p_items)
  F->>F: valida tipos, límites y datos del cliente
  F->>T: lee precios y variantes reales
  F->>T: bloquea inventario en orden fijo y reserva stock
  F->>T: inserta pedido, líneas y evento de auditoría
  F-->>W: ok con total recalculado, o error con código y mensaje
  W-->>C: confirmación, o aviso de que el producto se acaba de agotar
```

### 3.3 Evidencia verificable

| Componente | Evidencia en el repositorio |
| --- | --- |
| Web pública y panel administrativo | 15 017 líneas de TypeScript/TSX en `app/`, `components/` y `lib/` |
| Esquema versionado: 12 tablas, todas con RLS, 27 políticas, 22 funciones, 10 triggers | `supabase/migrations/` (1 785 líneas de SQL con datos semilla) |
| Pedido transaccional con reserva de stock, cancelación que devuelve stock una sola vez y auditoría de eventos | Función `create_order` y triggers de estado |
| Derechos del titular de datos: exportar mis datos y eliminar mi cuenta | Funciones `export_my_data` y `delete_my_account` |
| Suite de verificación reproducible: 57 pruebas contra la base (lecturas públicas, escrituras bloqueadas por rol, precios manipulados, 20 pedidos simultáneos contra 10 unidades, cancelación y reactivación, escalada de privilegios) | `scripts/verificar-esquema.mjs`, resultado 57 de 57 |
| Auditoría independiente en 10 dimensiones con verificación adversarial | `docs/11`: 90 hallazgos confirmados, 9 refutados |
| Estándar de desarrollo con el estado real de cada regla y 18 decisiones de arquitectura registradas | `docs/00`, `docs/09` |

### 3.4 Calidad y honestidad sobre el estado

Antes de proponer módulos nuevos se auditó el sistema existente en diez
dimensiones (seguridad, base de datos, arquitectura, código limpio, pruebas,
accesibilidad, rendimiento, documentación, ética y herramientas). Los 90
hallazgos confirmados están priorizados en un plan de remediación de siete
fases (`docs/12`): seguridad explotable, compatibilidad con el esquema nuevo,
pruebas e integración continua, cumplimiento LOPDP y textos veraces, código
limpio, accesibilidad y rendimiento, y artefactos de tesis. Construir sobre
un núcleo con fallos conocidos multiplicaría el costo de arreglarlos después,
por eso ese plan va **antes** de los módulos.

## 4. La visión: de un restaurante a una plataforma

### 4.1 Qué cambia

Hasta hoy el sistema es *el software de El Ojo del Amo*. La nueva visión es
una **plataforma para comercios de comida** que, además de operar el negocio,
lo entiende: dónde vende, qué vende, qué hace su competencia y qué debería
comprar y publicar la semana que viene. El Ojo del Amo pasa a ser el primer
cliente y el caso de estudio.

Tres cosas nuevas:

1. **Multi-tenant.** Varios negocios en la misma plataforma, cada uno con sus
   datos aislados, su marca y sus módulos activados.
2. **Inteligencia.** Analítica geográfica, análisis de competencia asistido
   por un modelo de lenguaje y recomendación de compras.
3. **Experiencia diferenciada.** Visualización 3D del plato con
   personalización por componentes y alérgenos.

### 4.2 Principios de diseño comunes

1. **La lógica que afecta dinero, inventario o permisos vive en Postgres**,
   igual que hoy. Los módulos añaden tablas, funciones y vistas; la IA nunca
   escribe directamente en la base.
2. **La IA propone, una persona decide.** Toda salida del modelo queda en una
   tabla con estado (propuesta → aprobada o descartada) y con su porqué.
3. **Datos personales al mínimo y agregados.** Las ubicaciones se agregan por
   zona; las fuentes externas se consultan solo por vías oficiales.
4. **Todo módulo es opcional por negocio** y se puede desactivar sin romper
   el resto.
5. **Cada módulo trae su documento, sus migraciones, sus pruebas y sus
   métricas** antes de considerarse terminado.

## 5. Arquitectura objetivo y cómo se integran los módulos

### 5.1 Arquitectura general

```mermaid
flowchart LR
  U["Clientes y personal"] -->|HTTPS| W["Next.js 15<br/>web pública + panel"]
  W -->|clave pública + RLS| S[("Supabase<br/>Postgres · Auth · Storage · Realtime")]
  S --> F["Funciones en Postgres<br/>create_order · finanzas · stock"]
  J["Trabajos programados<br/>Edge Functions + cron"] --> S
  J -->|SDK oficial| IA["Modelo de lenguaje<br/>Claude"]
  J --> EXT["APIs oficiales<br/>Instagram · YouTube · geocodificación"]
  W --> R3F["Visor 3D<br/>React Three Fiber"]
```

Los tres cimientos del sistema actual se conservan: la seguridad y la lógica
de dinero viven en Postgres; el navegador solo lee lo que las políticas le
permiten y escribe a través de funciones; y cada negocio queda aislado por
esas mismas políticas. Lo nuevo son los **trabajos programados** (para
recolectar datos externos y generar análisis fuera de la petición del
usuario), la **integración con un modelo de lenguaje** por su SDK oficial, y
el **visor 3D** en la web pública.

### 5.2 Mapa de módulos y dependencias

```mermaid
flowchart LR
  subgraph Base["Núcleo (existe hoy)"]
    A["Carta y pedidos"]
    B["Inventario y recetas"]
    C["Gastos y finanzas"]
    D["Panel admin"]
  end
  subgraph Plat["Plataforma (nuevo)"]
    T["Multi-tenant<br/>marca · módulos · usuarios"]
  end
  subgraph Mod["Módulos nuevos"]
    M1["3D y personalización"]
    M2["Geoanalítica de domicilios"]
    M3["Inteligencia de marketing<br/>y compras"]
    M4["Finanzas avanzadas"]
  end
  T --> Base
  A --> M1
  A --> M2
  A --> M3
  B --> M3
  B --> M4
  C --> M4
  M2 --> M3
  M4 --> M3
```

Lectura del mapa: el multi-tenant envuelve todo (cada tabla, nueva o vieja,
lleva el identificador del negocio). Finanzas avanzadas se alimenta del
inventario y los gastos, y a su vez alimenta al módulo de marketing (qué
plato deja margen). La geoanalítica nace de los pedidos a domicilio y también
alimenta al marketing (qué zonas tienen potencial). El 3D depende solo de la
carta y las recetas.

### 5.3 Qué consume y qué produce cada módulo

| Módulo | Consume | Produce | Dónde se conecta con el núcleo |
| --- | --- | --- | --- |
| Multi-tenant | Usuarios autenticados | `tenants`, columna `tenant_id` en todas las tablas, claim en el token de sesión, tema de marca, módulos activados | Todas las políticas RLS y funciones; onboarding; web pública por slug o subdominio |
| Finanzas avanzadas | Pedidos, compras, recetas, gastos | `inventory_movements` (cada cambio de stock con su costo), costo promedio por ítem, vistas de estado de resultados, margen por plato, flujo de caja, presupuesto | `create_order`, `register_purchase` y el trigger de cancelación escriben movimientos; panel Finanzas |
| Geoanalítica | Pedidos a domicilio con dirección; ingreso por pedido | `order_delivery`, `delivery_zones`, `delivery_fees`, `zone_daily_stats` (agregados por zona) | Checkout (dirección y tarifa informada), `create_order` (asigna zona y calcula envío), panel Mapa |
| Marketing y compras | Ventas, recetas, stock, margen (finanzas), zonas (geoanalítica), publicaciones de la competencia por APIs oficiales, decisiones previas del equipo | `competitors`, `competitor_posts`, `weekly_briefs`, `marketing_proposals`, `purchase_recommendations` | Trabajo semanal programado (cron + Edge Function); panel Marketing con aprobación humana |
| 3D y personalización | Carta, recetas, inventario | `menu_item_components`, `component_allergens`, `menu_item_models`, `order_item_modifiers` | Detalle del plato (visor), `create_order` (valida y cobra modificadores, descuenta stock por componente), pantalla de cocina, editor en el panel |

### 5.4 El ciclo semanal completo

Así se encadenan los módulos en la operación real de un negocio:

```mermaid
flowchart TB
  P["1 · Pedido<br/>web o panel"] --> CO["2 · create_order<br/>precios, stock, zona, modificadores"]
  CO --> MOV["3 · Movimientos de<br/>inventario con costo"]
  CO --> GEO["4 · Zona de entrega"]
  MOV --> FIN["5 · Finanzas<br/>margen, resultados, caja"]
  GEO --> MAPA["6 · Mapa por zonas"]
  FIN --> JOB["7 · Trabajo semanal"]
  MAPA --> JOB
  EXT["Competencia<br/>APIs oficiales"] --> JOB
  JOB --> BRIEF["8 · Resumen, propuestas<br/>y lista de compras"]
  BRIEF --> EQ["9 · El equipo decide"]
  EQ --> PUB["10 · Publica y compra"]
  PUB -. "la semana siguiente se mide" .-> JOB
```

1. Un cliente pide desde la web (con personalización 3D si el plato la tiene)
   o el personal registra el pedido en el panel.
2. `create_order` valida, recalcula precios (incluidos los modificadores),
   reserva stock, asigna la zona de entrega y calcula la tarifa de envío.
3. Cada ingrediente consumido queda registrado como movimiento de inventario
   con el costo vigente: de ahí sale el costo real de lo vendido.
4. La zona (parroquia y celda hexagonal) queda en el pedido; las coordenadas
   exactas se borran después de 90 días.
5. Finanzas calcula margen por plato, estado de resultados y flujo de caja a
   partir de esos movimientos y de los gastos.
6. El mapa muestra ventas por zona, platos dominantes y tiempos de entrega.
7. El lunes, un trabajo programado reúne ventas, margen, zonas y las
   publicaciones de la competencia recolectadas por APIs oficiales.
8. El modelo de lenguaje redacta el resumen de tres líneas y las propuestas
   de contenido con evidencia; una fórmula determinista calcula qué comprar.
9. Una o dos personas aprueban, descartan o piden variantes.
10. Lo aprobado se publica y se compra; la semana siguiente el sistema mide
    cómo rindió y lo incorpora al siguiente análisis.

### 5.5 Cimientos compartidos por todos los módulos

| Cimiento | Cómo lo usan los módulos |
| --- | --- |
| `tenant_id` + RLS | Toda tabla nueva lo lleva; toda política filtra por el negocio del usuario |
| Contrato de las funciones: `{ok, error, message}` | Toda función nueva devuelve el mismo formato; el cliente muestra el mensaje del servidor sin reescribirlo |
| Migraciones versionadas e idempotentes | Cada módulo es una o más migraciones con nombre fechado, nunca cambios a mano |
| Trabajos programados | `pg_cron` dispara Edge Functions para recolección, análisis y refresco de vistas materializadas |
| Banderas por negocio | `tenants.modules` activa o desactiva cada módulo sin tocar código |
| Pruebas y documentación | Cada módulo trae pruebas unitarias, de integración contra un entorno de pruebas y su documento en `docs/` |

## 6. Módulo base: plataforma multi-tenant

### 6.1 Decisión

**Una sola base de datos con `tenant_id` en cada tabla y RLS por negocio**,
desplegable también como instancia individual. Es el estándar de la industria
para software como servicio pequeño y mediano y aprovecha lo ya construido.

| Opción | Aislamiento | Costo por cliente | Analítica cruzada | Esfuerzo |
| --- | --- | --- | --- | --- |
| Copiar el repositorio y un proyecto Supabase por cliente | Total | Alto (operar N proyectos) | No | Bajo hoy, insostenible con cinco o más clientes |
| **Multi-tenant por `tenant_id` + RLS** (propuesta) | Lógico, reforzado por la base | Bajo | Sí, anonimizada | Medio: tocar todas las tablas y políticas una sola vez |
| Un esquema de Postgres por cliente | Fuerte | Medio | Difícil | Alto y poco soportado por la capa de acceso |

### 6.2 Cómo se aísla cada negocio

- Tabla `tenants` (identificador, slug, nombre, marca, módulos activados, plan).
- Cada tabla de negocio lleva `tenant_id not null`.
- El token de sesión del usuario lleva el `tenant_id` en metadatos que el
  usuario **no** puede editar; toda política compara contra ese valor.
- Las funciones derivan el negocio del token o del slug de la web pública,
  nunca de un parámetro libre.
- Roles por negocio: `owner`, `admin`, `marketing`, `cocina` (hoy solo hay
  `admin` y `cliente`).
- Marca por negocio: los colores ya son variables CSS, así que el tema se
  carga desde la base; textos de portada, logo y datos de pago salen de la
  base y no del código.

### 6.3 Qué cambia en el código

| Área | Cambio |
| --- | --- |
| Esquema | `tenants`, `tenant_id` en las 12 tablas, políticas reescritas, índices compuestos |
| Autenticación | Claim `tenant_id` al crear usuarios; onboarding que crea el negocio y su primer `owner` |
| Web pública | Ruta por slug o subdominio que carga marca, carta y configuración |
| Panel | Selector de negocio solo para el administrador de la plataforma |
| Módulos | `tenants.modules` como banderas: un negocio puede no tener 3D ni marketing |

## 7. Módulo 1: finanzas avanzadas

### 7.1 Qué tiene hoy y qué le falta

| Hoy | Falta |
| --- | --- |
| Ingresos = pedidos no cancelados; cobrado aparte | **Costo de ventas real** por plato |
| Compras de stock como gasto del día | **Inventario valorado**: lo comprado no es gasto hasta que se consume |
| Gastos recurrentes prorrateados | **Estado de resultados** por período con margen bruto y operativo |
| Meta mensual = costos × 1,3 | **Punto de equilibrio** real y **presupuesto contra real** |
| Proyección lineal al cierre | **Proyección** con estacionalidad por día de la semana |
| Gastos de hogar mezclados | **Separación** negocio y personal |
| Sumas en el servidor web con tope de filas | **Agregación en SQL** y vistas materializadas |
| Sin impuestos ni facturación | Cálculo de IVA y base para facturación electrónica como integración futura |

### 7.2 El cambio de fondo: un libro de movimientos de inventario

Casi todo lo que falta sale de una sola tabla nueva: cada cambio de stock es
un movimiento con costo.

```mermaid
erDiagram
  inventory_items ||--o{ inventory_movements : registra
  purchases ||--o{ inventory_movements : "entrada"
  orders ||--o{ inventory_movements : "salida"
  inventory_movements {
    bigint id
    uuid tenant_id
    uuid inventory_item_id
    text kind "compra, venta, ajuste, merma, devolucion"
    numeric quantity "positiva entrada, negativa salida"
    numeric unit_cost "costo promedio en ese momento"
    uuid purchase_id
    uuid order_id
    uuid actor
    timestamptz at
  }
```

- **Costo promedio ponderado.** Cada compra recalcula el costo unitario del
  ítem; cada venta descuenta al costo vigente. El costo de ventas de un pedido
  es la suma de cantidad consumida por costo unitario; el inventario valorado
  es la suma de stock por costo unitario.
- Las funciones actuales (`create_order`, `register_purchase`, el trigger de
  cancelación) pasan a escribir movimientos además de actualizar el saldo.
- La **merma** (lo que se daña o se pierde) se registra con motivo: hoy es
  invisible y distorsiona el margen.

### 7.3 Qué verá el dueño

1. **Estado de resultados mensual** con comparación: ventas netas por canal,
   menos costo de ventas = margen bruto; menos gastos operativos por categoría
   = utilidad operativa; menos IVA a pagar (tarifa configurable por negocio)
   = resultado.
2. **Margen por plato.** Precio, costo por receta a costo promedio, margen en
   dólares y porcentaje, unidades vendidas y contribución total: la tabla que
   dice qué promocionar y qué re-costear. Alimenta al módulo de marketing.
3. **Flujo de caja.** Entradas por método de pago y fecha de cobro, salidas
   por compras y gastos pagados, saldo proyectado a 30 días con cuentas por
   cobrar y por pagar.
4. **Presupuesto contra real y punto de equilibrio**, en dólares de venta y
   en platos equivalentes.
5. **Proyección con estacionalidad**: promedio por día de la semana de las
   últimas ocho semanas por los días restantes del mes, con banda de confianza.
6. **Separación negocio y personal**: los gastos de hogar salen de los
   indicadores del negocio y pasan a una vista propia del dueño.

### 7.4 Cómo se integra

Toda agregación vive en SQL (vistas y vistas materializadas refrescadas de
noche). La geoanalítica usa el ingreso por pedido para el ingreso por zona; el
módulo de marketing usa el margen por plato para proponer qué promocionar y
la demanda por ingrediente para recomendar compras. La facturación electrónica
del SRI no se reimplementa: se integrará con un proveedor autorizado en una
fase posterior.

### 7.5 Pruebas, métricas y esfuerzo

- Unitarias: costo promedio ponderado, punto de equilibrio, proyección por día
  de semana. Integración: un pedido genera movimientos al costo vigente,
  cancelar genera la devolución, una compra actualiza el costo promedio, el
  estado de resultados cuadra con los movimientos y gastos del mes.
- Métrica: cierre mensual contra cálculo manual del dueño o contador,
  diferencia menor al 1 %.
- Esfuerzo: 8 sesiones de trabajo (una sesión ≈ 2 a 3 horas).

## 8. Módulo 2: geoanalítica de domicilios

### 8.1 Qué verá el dueño y marketing

- Mapa de calor de a dónde se envía, por semana, mes o rango.
- Por zona: pedidos, ingreso, ticket promedio, platos más vendidos, hora pico
  y tiempo hasta entregado.
- Comparativas: zonas que crecen o caen; qué plato gana en cada zona.
- Tarifa de envío por zona o distancia, informada al cliente antes de pagar
  (hoy el campo existe pero no se calcula).
- Exportación a CSV para marketing y para la tesis.

### 8.2 Cómo se captura la ubicación

```mermaid
sequenceDiagram
  participant C as Cliente
  participant UI as Checkout a domicilio
  participant G as Geocodificación
  participant DB as Supabase
  C->>UI: escribe la dirección o usa su ubicación
  UI->>G: dirección a coordenadas con autocompletado
  G-->>UI: coordenadas y referencia
  UI-->>C: mapa de confirmación y costo de envío por zona
  C->>UI: confirma
  UI->>DB: create_order con la entrega
  DB->>DB: asigna zona y calcula la tarifa en el servidor
```

| Proveedor | Costo | Nota |
| --- | --- | --- |
| OpenStreetMap + MapLibre | Gratis | Buena cobertura urbana en Quito; el geocodificador público tiene límite de uso, por eso se usa un proveedor hospedado con plan gratuito o caché |
| Google Maps Platform | Crédito mensual gratuito, luego de pago | Mejor autocompletado; requiere tarjeta y claves restringidas por dominio |
| Mapbox | Plan gratuito amplio | Buen equilibrio; estilos propios |

Propuesta: MapLibre para el mapa y un geocodificador con plan gratuito; la
clave nunca va al repositorio y se restringe por dominio.

### 8.3 Zonas

Dos capas: **administrativa** (parroquias de Quito, polígonos públicos) para
hablar el lenguaje del negocio, y **malla hexagonal H3** (resolución 8,
alrededor de 0,7 km² por celda) para comparaciones homogéneas y mapas de calor
sin sesgo por tamaño de parroquia. La zona se calcula en el servidor al crear
el pedido (PostGIS) y queda en el pedido: la analítica nunca vuelve a las
coordenadas exactas.

```mermaid
erDiagram
  orders ||--o| order_delivery : "entrega"
  delivery_zones ||--o{ order_delivery : "zona"
  delivery_zones ||--o{ delivery_fees : "tarifa"
  order_delivery {
    uuid order_id
    numeric lat "redondeada a 4 decimales, unos 11 m"
    numeric lng
    text h3_cell
    uuid zone_id
    numeric distance_km
    timestamptz delivered_at
  }
  delivery_zones {
    uuid id
    uuid tenant_id
    text name "Carcelen"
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

### 8.4 Privacidad: la ubicación es dato personal

| Regla | Cómo |
| --- | --- |
| Finalidad informada | El checkout indica que la dirección se usa para entregar y, de forma agregada por zona, para mejorar el servicio |
| Minimización | Coordenadas redondeadas a unos 11 m; nunca se guarda historial de ubicación del dispositivo |
| Agregación | Marketing ve mapas por zona o celda, nunca puntos individuales con nombre; mínimo tres pedidos por celda para mostrarla |
| Retención | A los 90 días se borran coordenadas y referencia; queda solo la zona |
| Derechos | Exportar datos incluye la entrega; eliminar la cuenta anonimiza también la entrega |

### 8.5 Cómo se integra, pruebas y esfuerzo

- `create_order` recibe la entrega, asigna zona y tarifa en la misma
  transacción; los agregados por zona se refrescan de noche; el módulo de
  marketing recibe las zonas con potencial (pocos pedidos, alto ticket).
- Pruebas: asignación de zona (dentro, fuera, borde), cálculo de tarifa,
  rechazo de coordenadas fuera del área de servicio, el trabajo de retención
  borra coordenadas y conserva la zona.
- Métricas: pedidos a domicilio con zona asignada ≥ 95 %; mapa en menos de
  un segundo con agregados.
- Esfuerzo: 6 sesiones.

## 9. Módulo 3: inteligencia de marketing y compras

### 9.1 El problema que resuelve

El marketing de un negocio pequeño depende de intuición y de mirar redes a
mano. La idea: que cada semana el sistema mire lo que publica la competencia
directa, detecte qué contenido funciona (vistas y, sobre todo, comentarios) y
entregue a un equipo de **máximo dos personas** un resumen de tres líneas con
el porqué, más propuestas concretas de contenido. Y que, mirando las ventas,
diga qué comprar para que el stock no falle.

**Principio rector: la IA propone, las personas deciden.** Nada se publica ni
se compra automáticamente.

### 9.2 Qué verá el equipo de marketing

1. **Resumen semanal** (lunes), tres líneas concretas con el porqué. Ejemplo:
   > Esta semana la competencia creció en comentarios con videos cortos de
   > preparación en parrilla (tres de los cinco más comentados). Nuestro
   > contenido más visto fue el de la hamburguesa insignia, pero generó pocos
   > comentarios. Propuesta: dos videos de preparación con pregunta al final.
2. **Tablero de competencia**: publicaciones de la semana por competidor con
   vistas, likes y comentarios, formato, tema y hora; ordenable por comentarios.
3. **Propuestas de contenido** (tres a cinco por semana): título, formato,
   gancho, guion en cinco líneas, mejor horario y el porqué con su evidencia.
   Botones: aprobar al calendario, descartar con motivo, pedir variante.
4. **Recomendación de compras**: ingredientes a comprar esta semana con
   cantidad sugerida y razón ("se vende 30 % más los viernes; el stock cubre
   dos días").
5. **Historial y aprendizaje**: qué se aprobó, qué se publicó y cómo rindió,
   para que la siguiente semana el modelo tenga ese contexto.

### 9.3 Fuentes de datos y la línea legal

Raspar (scraping) Instagram, TikTok o Facebook viola sus términos de servicio,
puede bloquear las cuentas del negocio y es un flanco ético en una tesis. Por
eso el diseño usa **solo vías oficiales** y, donde no las hay, **captura
asistida por la persona**.

| Fuente | Vía oficial | Qué da | Qué no da |
| --- | --- | --- | --- |
| Instagram (cuentas de negocio de la competencia) | Graph API, *Business Discovery* (requiere app de Meta y cuenta de negocio propia) | Publicaciones públicas recientes, likes, cantidad de comentarios, tipo, fecha | El texto de los comentarios ajenos |
| Instagram y Facebook propios | Graph API | Alcance, impresiones, comentarios con texto | — |
| YouTube | Data API v3 (pública) | Videos, vistas, likes, comentarios con texto | — |
| TikTok | Display API solo para la cuenta propia; Research API restringida a investigación académica, sujeta a aprobación y disponibilidad regional | Métricas propias; competencia solo si aprueban el acceso | Competencia sin aprobación |
| Cualquier red | Captura asistida: el analista pega el enlace y registra las métricas que ve y la fecha | Lo que la persona registra en un minuto por publicación | Automatización total |
| Web pública de la competencia | Búsqueda web sobre sitios públicos | Promociones y precios publicados | Contenido tras inicio de sesión |

Decisión: Instagram Business Discovery y YouTube como automáticos; TikTok y
Facebook por captura asistida, con la solicitud de acceso académico a TikTok
documentada en la tesis. Se guardan solo métricas y texto público de marcas,
nunca datos de las personas que comentan: los comentarios se analizan y se
descartan, se conserva el resumen.

### 9.4 Arquitectura

```mermaid
flowchart TB
  subgraph Fuentes
    IG["Instagram Graph API"]
    YT["YouTube Data API"]
    MAN["Captura asistida"]
  end
  subgraph Semanal["Trabajo semanal (cron + Edge Function)"]
    COL["Recolector"] --> N["competitor_posts"]
    N --> AN["Análisis con modelo de lenguaje<br/>clasificación y resumen"]
    V["Ventas · recetas · stock · margen · zonas"] --> FC["Pronóstico de demanda<br/>(determinista)"]
    AN --> P["marketing_proposals"]
    FC --> R["purchase_recommendations"]
    AN --> S["weekly_briefs"]
  end
  IG --> COL
  YT --> COL
  MAN --> N
  P --> UI["Panel Marketing"]
  R --> UI
  S --> UI
  UI -->|aprobar o descartar| P
```

**El modelo de lenguaje.**

- SDK oficial de Anthropic para TypeScript desde una Edge Function programada;
  la clave vive en los secretos del servidor, nunca en el navegador.
- Modelo `claude-opus-5-5` para el resumen semanal y las propuestas (calidad
  de razonamiento); `claude-haiku-5-5` para clasificar cada publicación
  (formato, tema, tono) en bloque, a una fracción del costo.
- **Salida estructurada** con esquema JSON: cada propuesta llega como objeto
  validado (título, formato, gancho, guion, horario, porqué, evidencia), no
  como texto libre. Sin evidencia que apunte a publicaciones guardadas, no hay
  propuesta.
- Procesamiento por lotes (50 % de descuento) porque no es sensible a latencia.
- Costo estimado por negocio: unas 100 publicaciones por semana por unos 400
  tokens dan 40 mil tokens de entrada y unos 6 mil de salida, **menos de un
  dólar por semana** a precios actuales (4 y 20 dólares por millón de tokens
  en Opus 5.5), y centavos con Haiku para la clasificación. Se mide y se
  muestra en el panel.
- El modelo recibe el perfil del negocio (rubro, ciudad, tono, público), las
  publicaciones de la semana, lo que el propio negocio publicó y su
  rendimiento, las decisiones previas del equipo y las zonas con potencial.
  Así las propuestas son del negocio que sea, no solo de El Ojo del Amo.

**La recomendación de compras es matemática, no IA.**

| Paso | Cómo |
| --- | --- |
| Demanda por plato | Promedio móvil de cuatro semanas por día de la semana, más tendencia |
| Demanda por ingrediente | Demanda por plato por receta, más modificadores del módulo 3D |
| Cobertura | Stock actual dividido por consumo diario esperado = días de cobertura |
| Recomendación | Si la cobertura es menor que el plazo de reposición más un margen de seguridad, comprar demanda por horizonte menos stock, redondeado a la unidad de compra |
| Explicación | El modelo de lenguaje solo redacta el porqué en tres líneas a partir de esos números |

Cada número es reproducible con una consulta SQL, lo que permite evaluar el
módulo comparando lo recomendado con lo realmente vendido.

### 9.5 Modelo de datos

```mermaid
erDiagram
  tenants ||--o{ competitors : vigila
  competitors ||--o{ competitor_posts : publica
  tenants ||--o{ weekly_briefs : recibe
  weekly_briefs ||--o{ marketing_proposals : contiene
  tenants ||--o{ purchase_recommendations : recibe
  competitors {
    uuid id
    uuid tenant_id
    text name
    text platform "instagram, youtube, tiktok, facebook"
    text handle
    text source "api o manual"
  }
  competitor_posts {
    uuid id
    uuid competitor_id
    text url
    text post_type "video corto, carrusel, foto, en vivo"
    timestamptz published_at
    int views
    int likes
    int comments
    text caption_public
    text topic "clasificado"
    text tone "clasificado"
  }
  weekly_briefs {
    uuid id
    uuid tenant_id
    date week_start
    text summary_3_lines
    jsonb evidence
    numeric cost_usd
    text model
  }
  marketing_proposals {
    uuid id
    uuid brief_id
    text title
    text format
    text hook
    text script
    text best_time
    text why
    text status "propuesta, aprobada, descartada, publicada"
    text result_notes
  }
  purchase_recommendations {
    uuid id
    uuid tenant_id
    date week_start
    uuid inventory_item_id
    numeric suggested_qty
    numeric coverage_days
    text reason
    text status
  }
```

### 9.6 Evaluación, riesgos y esfuerzo

| Métrica | Cómo se mide |
| --- | --- |
| Tasa de aceptación de propuestas | aprobadas sobre propuestas, por semana |
| Rendimiento del contenido aprobado | comentarios y vistas de lo publicado contra el promedio previo del negocio |
| Precisión de la recomendación de compras | error entre cantidad recomendada y consumo real (MAPE) |
| Tiempo del analista | minutos por semana antes y después |
| Costo | dólares por semana por negocio, registrado en cada resumen |

| Riesgo | Mitigación |
| --- | --- |
| Scraping y bloqueo de cuentas | Prohibido por diseño; solo APIs oficiales y captura asistida |
| Datos de personas que comentan | No se almacenan; solo agregados y texto público de marcas |
| Propuestas que copien a la competencia | El prompt exige originalidad y cita la evidencia como inspiración; la persona decide |
| Alucinaciones | Salida estructurada con evidencia obligatoria; sin evidencia no hay propuesta |
| Dependencia del proveedor de IA | El módulo funciona sin IA (tablero y compras siguen); la IA solo añade propuestas y resumen |
| Costo descontrolado | Presupuesto por negocio y por semana; el trabajo se detiene al superarlo |

Esfuerzo: 10 sesiones, más los trámites de acceso a las APIs en paralelo.

## 10. Módulo 4: visualización 3D y personalización

### 10.1 Qué verá el cliente

1. Al tocar un plato en la carta aparece el **modelo 3D**, que puede girar y
   acercar con el dedo.
2. Un botón **"Ver qué lleva"** hace la **vista explosionada**: las capas se
   separan con una animación (pan superior, salsa especial, lechuga, carne,
   queso, tocino, pan inferior).
3. Cada capa es un **componente**: al tocarla muestra su nombre, si es
   opcional, su precio extra y sus **alérgenos** (gluten, lácteos, huevo).
4. Desde ahí **personaliza**: quitar lechuga, agregar huevo, doble queso. El
   precio se actualiza y el resumen del pedido dice exactamente qué lleva.
5. Si el dispositivo no soporta 3D, ve una **ilustración explosionada en 2D**
   con la misma información y la misma personalización. La personalización
   nunca depende del 3D.

### 10.2 Tecnología

| Capa | Elección | Por qué |
| --- | --- | --- |
| Render 3D | React Three Fiber y drei sobre Three.js | Estándar en React; carga de glTF, controles de órbita y animación con poco código |
| Formato de modelo | glTF/GLB con compresión Draco; una malla por componente, nombrada | Formato web estándar; la vista explosionada solo mueve mallas por nombre |
| Presupuesto por modelo | ≤ 1,5 MB (ideal < 800 KB), ≤ 50 mil triángulos, texturas de 1024 px | Celulares de gama media en 4G |
| Carga | Solo al abrir el detalle del plato, nunca en la carta completa | No penaliza la página principal |
| Respaldo | Ilustración 2D por capas con la misma estructura de componentes | Accesibilidad y dispositivos sin WebGL |

**Producción de los modelos, el verdadero cuello de botella.**

| Vía | Costo | Calidad | Cuándo |
| --- | --- | --- | --- |
| Modelo paramétrico por capas: biblioteca de mallas reutilizables (panes, carnes, quesos, vegetales, salsas) armada en Blender | Bajo, se construye una vez | Buena y consistente | **Hamburguesas** (siete platos y sus variantes): el MVP |
| Fotogrametría con celular | Medio | Realista pero sin capas separables | Platos de una pieza: cortes, parrilla |
| Generación 3D con IA | Bajo | Variable, requiere limpieza | Prototipos y porciones |
| Artista 3D | Alto | Alta | Platos insignia para marketing |

Decisión: MVP con el modelo paramétrico de hamburguesas, donde la
personalización tiene sentido. Los demás platos conservan su foto y, si tienen
extras, usan la vista 2D.

### 10.3 Modelo de datos

```mermaid
erDiagram
  menu_items ||--o{ menu_item_components : tiene
  menu_item_components }o--|| inventory_items : consume
  menu_item_components ||--o{ component_allergens : declara
  menu_items ||--o| menu_item_models : "modelo 3D"
  orders ||--o{ order_items : contiene
  order_items ||--o{ order_item_modifiers : personaliza
  menu_item_components ||--o{ order_item_modifiers : referencia
  menu_item_components {
    uuid id
    uuid menu_item_id
    text name "Lechuga, Huevo, Queso cheddar"
    text layer_key "malla del GLB"
    bool default_included
    bool removable
    bool addable
    numeric extra_price
    uuid inventory_item_id "para descontar stock"
    numeric quantity_needed
    int sort_order "orden de la capa"
  }
  component_allergens {
    uuid component_id
    allergen allergen
  }
  menu_item_models {
    uuid menu_item_id
    text glb_url
    jsonb layer_offsets
    int size_kb
  }
  order_item_modifiers {
    uuid order_item_id
    uuid component_id
    text action "add, remove, extra"
    numeric price_delta
  }
```

- Los **alérgenos pasan del plato al componente**: un plato contiene un
  alérgeno si alguno de sus componentes incluidos lo contiene. Así "sin
  queso" deja de mostrar lácteos.
- El componente apunta a un ítem de inventario con su cantidad: agregar
  huevo descuenta huevos; quitar lechuga no la descuenta.

### 10.4 Cómo se integra con `create_order`

- Cada línea del pedido puede traer modificadores (componente y acción).
- El servidor **recalcula** el precio: base más los extras de lo agregado; lo
  que mande el cliente se ignora, como hoy.
- Valida que cada componente pertenezca al plato, que sea removible o
  agregable según la acción, y un máximo de modificadores por línea.
- El cálculo de stock suma y resta los componentes modificados a la receta
  base, dentro del mismo bloqueo ordenado.
- Los modificadores se insertan en la misma transacción; cocina ve, por
  ejemplo, "sin lechuga, más huevo".

### 10.5 Accesibilidad, pruebas y esfuerzo

- La información (componentes, alérgenos, precios) existe siempre en HTML; el
  3D es una capa visual encima. Lectores de pantalla y teclado funcionan sin
  WebGL. Con `prefers-reduced-motion` las capas se muestran ya separadas.
- Pruebas: cálculo de precio con modificadores y derivación de alérgenos
  (unitarias); `create_order` con modificadores válidos e inválidos y consumo
  de inventario (integración); personalizar y pedir, y respaldo 2D forzado
  (extremo a extremo); tres celulares de gama media (manual).
- Métricas: detalle del plato interactivo en menos de 2,5 s en 4G; la carta
  no cambia su tiempo de carga; al menos 30 % de los pedidos de hamburguesa
  usan la personalización.
- Esfuerzo: 9 a 10 sesiones, de las cuales 2 a 3 son modelado, no código.

## 11. Orden de construcción y cronograma

```mermaid
gantt
  title Hoja de ruta (semanas aproximadas)
  dateFormat  YYYY-MM-DD
  axisFormat  %d/%m
  tickInterval 2week
  section Núcleo
  Fases 1 a 3 seguridad, RPC, CI y pruebas    :a1, 2026-10-13, 3w
  Fase 4 LOPDP y textos veraces                :a2, after a1, 1w
  section Plataforma
  Multi-tenant (esquema, auth, marca)          :b1, after a2, 3w
  section Módulos
  Finanzas avanzadas                           :c1, after b1, 2w
  Geoanalítica                                 :c2, after c1, 2w
  Inteligencia de marketing y compras          :c3, after c2, 3w
  3D y personalización                         :c4, after c3, 4w
  section Tesis
  Artefactos, pruebas de aceptación, defensa   :d1, after c4, 2w
```

**Por qué este orden.** Construir módulos sobre un núcleo con fallos
conocidos multiplica el costo de arreglarlos después. El multi-tenant va antes
de los módulos porque cada tabla nueva nace ya con `tenant_id`. Finanzas va
primero porque la geoanalítica y la inteligencia de compras consumen sus
datos. El 3D va al final porque su cuello de botella es producir modelos, no
programar.

**Alcance mínimo defendible.** Núcleo endurecido + multi-tenant + finanzas
avanzadas + un módulo de inteligencia (geoanalítica o marketing) ya
constituyen una tesis completa con evaluación. Cada bloque termina con
pruebas, documentación y una revisión con el tutor.

## 12. Metodología y aseguramiento de calidad

- **Iterativa por fases** con criterio de "hecho" medible en cada una:
  endurecer el núcleo → plataforma → módulos → evaluación.
- **Estándar de desarrollo** escrito y con estado real por regla: la
  seguridad vive en Postgres; toda tabla nace con RLS; cambios de esquema solo
  por migraciones versionadas; sin secretos en el repositorio; código en
  inglés, interfaz y documentación en español; componentes acotados, sin
  tipos `any` ni números mágicos.
- **Calidad continua**: pruebas unitarias, de integración contra un entorno
  de pruebas separado de producción y de extremo a extremo; integración
  continua en cada push; auditoría con verificación adversarial al cierre de
  cada bloque.
- **Decisiones registradas** como ADR (18 hasta hoy) para que el jurado pueda
  seguir el porqué de cada elección.
- **Uso de IA declarado**: asistente de programación con revisión humana de
  cada cambio y registro en los commits; se documentará en un archivo
  específico del repositorio.

## 13. Evaluación

| Objetivo | Métrica | Meta |
| --- | --- | --- |
| Núcleo seguro | Suite de verificación y pruebas de concurrencia | 100 % pasan; cero sobreventas en N pedidos simultáneos |
| Calidad | Verificación automática en integración continua; accesibilidad medida con Lighthouse | Verde en cada push; puntaje ≥ 90 |
| Finanzas | Cierre mensual contra cálculo manual | Diferencia < 1 % |
| Geoanalítica | Pedidos a domicilio con zona asignada | ≥ 95 % |
| Marketing | Tasa de aceptación de propuestas; rendimiento del contenido aprobado; costo semanal | Medidas durante 8 semanas; < 1 USD por semana |
| Compras | Error de la recomendación contra consumo real (MAPE) | < 20 % tras 4 semanas |
| 3D | Tiempo a interactivo en 4G; uso de la personalización | < 2,5 s; ≥ 30 % de pedidos de hamburguesa personalizados |

## 14. Ética, privacidad y marco legal

| Tema | Cómo se aborda |
| --- | --- |
| Datos personales (LOPDP, Ecuador) | Aviso y consentimiento con finalidad informada; minimización; derechos del titular ya implementados en la base (acceso y portabilidad con `export_my_data`, eliminación con `delete_my_account`); retención definida; ubicación agregada por zona; ninguna decisión automatizada afecta a una persona individual |
| Redes sociales de terceros | Solo APIs oficiales y captura asistida; nunca scraping; no se guardan datos de las personas que comentan |
| Veracidad hacia el cliente | La interfaz no promete factura ni correos que no existen; precios y costo de envío informados antes de pagar |
| Alcohol y alérgenos | Aviso de mayoría de edad para bebidas alcohólicas; alérgenos declarados por componente |
| Inteligencia artificial | Propone, no decide; evidencia obligatoria; costo medido; uso de IA en el desarrollo declarado |
| Terceros | Datos bancarios y personales de terceros fuera del código y de la documentación pública |

## 15. Riesgos del proyecto

| Riesgo | Probabilidad | Mitigación |
| --- | --- | --- |
| Alcance mayor que el tiempo disponible | Alta | Entregables por módulo; el alcance mínimo defendible ya es una tesis completa |
| Acceso a APIs de redes (aprobaciones de Meta y TikTok) | Media | Captura asistida como vía garantizada; solicitudes iniciadas desde el principio |
| Producción de modelos 3D | Media | MVP con siete hamburguesas paramétricas; el resto con foto |
| Ubicación de clientes como dato personal | Media | Consentimiento, redondeo, agregación por zona, retención corta |
| Dependencia de un proveedor de IA | Baja | SDK oficial, costo medido por semana, el sistema funciona sin IA |
| Costos de servicios | Baja | Planes gratuitos (Supabase, mapas) e IA por menos de un dólar semanal por negocio, con presupuesto por negocio |

## 16. Entregables

1. Repositorio con código, migraciones, pruebas e integración continua.
2. Documentación técnica (`docs/00` a `docs/19`) con decisiones de
   arquitectura y auditoría.
3. Manual de instalación reproducible.
4. Documento de tesis: problema, objetivos, marco teórico, diseño,
   implementación, evaluación, ética y conclusiones.
5. Demostración: pedido con personalización 3D, mapa de entregas, resumen
   semanal de marketing y cierre financiero del caso de estudio.

## 17. Preguntas probables del jurado

- **¿Por qué no hay un servidor propio?** Porque Supabase con RLS y funciones
  en Postgres da transacciones, seguridad y auditoría sin una capa extra, y se
  demuestra con pruebas de concurrencia y de permisos reproducibles.
- **¿Cómo garantizan que la IA no inventa?** Salida estructurada con
  evidencia obligatoria que apunta a publicaciones guardadas; sin evidencia no
  hay propuesta; una persona aprueba.
- **¿Es legal mirar a la competencia?** Solo datos públicos por APIs
  oficiales o registrados por una persona; sin datos de particulares.
- **¿Qué pasa con la ubicación de los clientes?** Consentimiento, redondeo,
  agregación por zona y borrado a los 90 días.
- **¿Cómo se vende a otro negocio?** Se crea su tenant, se carga su marca y
  su carta, se activan sus módulos; el código y la base son los mismos.
- **¿Qué queda si no se termina el 3D?** Una plataforma multi-tenant con
  finanzas reales y analítica: el 3D es el diferenciador, no la base.

## Anexo A. Glosario

| Término | Significado en este proyecto |
| --- | --- |
| RLS (Row Level Security) | Políticas de Postgres que deciden, fila por fila, qué puede leer o escribir cada usuario |
| Multi-tenant | Varios negocios (tenants) en la misma plataforma, con datos aislados |
| RPC / función transaccional | Función de la base que ejecuta una operación completa o nada (por ejemplo, `create_order`) |
| Migración | Archivo SQL versionado que cambia el esquema de forma reproducible |
| Edge Function y cron | Código que corre en el servidor en un horario programado |
| PostGIS y H3 | Extensión geográfica de Postgres y malla hexagonal para dividir la ciudad en celdas comparables |
| glTF / GLB | Formato estándar de modelos 3D para la web |
| React Three Fiber | Biblioteca para mostrar 3D dentro de React |
| LOPDP | Ley Orgánica de Protección de Datos Personales del Ecuador |
| SRI | Servicio de Rentas Internas; facturación electrónica e IVA |
| Costo de ventas | Lo que costó producir lo que se vendió, calculado desde los movimientos de inventario |
| MAPE | Error porcentual absoluto medio: qué tan lejos quedó una recomendación de la realidad |
| Salida estructurada | Respuesta del modelo de lenguaje en un formato fijo y validado, no en texto libre |
| Scraping | Extraer datos de un sitio sin su API oficial; descartado en este proyecto |

## Anexo B. Documentos del repositorio

| Documento | Contenido |
| --- | --- |
| `docs/00` | Estándares de desarrollo con el estado real de cada regla |
| `docs/01` a `docs/08` | Arquitectura, base de datos, pedidos, inventario, finanzas, autenticación, frontend, entorno |
| `docs/09` | Decisiones de arquitectura (18 ADR) |
| `docs/10` | Estado del proyecto y pendientes |
| `docs/11` | Auditoría capstone de octubre de 2026 |
| `docs/12` | Plan de remediación por fases |
| `docs/13` | Visión de plataforma y multi-tenant |
| `docs/14` | Módulo 3D y personalización |
| `docs/15` | Módulo geoanalítica |
| `docs/16` | Módulo inteligencia de marketing y compras |
| `docs/17` | Módulo finanzas avanzadas |
| `docs/18` | Presentación resumida para el tutor |
| `docs/19` | Este documento |
