# 01 · Arquitectura

## Qué es esto

Sistema completo para el restaurante **El Ojo del Amo** (Quito, Ecuador),
especializado en cordero. Dos mitades en una sola app Next.js:

- **Web pública** — carta, pedidos (4 modalidades), seguimiento en vivo.
- **Panel administrativo** (`/admin`) — órdenes, menú, inventario, gastos
  y finanzas.

## Stack

| Capa | Tecnología | Nota |
| --- | --- | --- |
| Framework | Next.js 16 (App Router) | Server Components por defecto; `proxy.ts` en lugar de `middleware.ts` desde H06 |
| Lenguaje | TypeScript 5.7 | `strict` activo |
| Estilos | Tailwind CSS v4 | Tokens vía `@theme`, sin `tailwind.config.js` |
| Base de datos | Supabase (Postgres 17 + RLS; `major_version` de `supabase/config.toml`) | Proyecto `pbfzrteqrbbbzzordvgp` (`us-east-1`) desde el 4-nov-2026 (D122); antes `ewsjwcqnklixhgfstrix` |
| Auth | Supabase Auth (email/password) | Cookies vía `@supabase/ssr` |
| Animación | Framer Motion 11 | |
| Gráficos | Recharts 3 | Solo en `/admin/finanzas` |
| Avisos | Sonner | `toast.success` / `toast.error` |
| Íconos | Lucide React | |
| Despliegue | Vercel | Producción en `ojo-del-amo.vercel.app` (dominio propio pendiente, DR2 de `docs/21`) |

**Zona horaria:** todos los cálculos van en `America/Guayaquil` (UTC−5, sin
horario de verano). Ver [05 · Finanzas](05-finanzas.md) — es la fuente de
errores más común cuando el servidor corre en UTC.

## El punto más importante de toda la arquitectura

> **No hay backend propio que toque datos.** Hay dos rutas de API: el colector de informes de la CSP (`/api/csp-report`, H32), que solo anota en los registros, y la salud de la app (`/api/health`, B4.3), que responde si la base contesta, sin datos. Las acciones de servidor no leen ni escriben datos de negocio: `app/actions/locale.ts` escribe la cookie de idioma, y `app/actions/business.ts` y `app/actions/menu.ts` vencen cachés con sesión de admin.
> El navegador habla **directo** con Supabase.

Esto tiene una consecuencia que gobierna todo lo demás:

**La seguridad NO puede vivir en el frontend.** Cualquier validación en
React es cosmética — se salta con F12 y un `fetch`. La seguridad real vive
en dos lugares, y solo en esos dos:

1. **Row Level Security (RLS)** — quién puede leer o escribir cada fila.
2. **Funciones de Postgres (RPC)** — la lógica que no se puede confiar al
   cliente (precios, stock, estados).

Esto no es teórico: antes de la migración v7, el navegador mandaba el precio
del pedido, y se comprobó contra producción que se podían pedir 99 racks de
cordero por $0.01. Ver [03 · Pedidos](03-pedidos.md).

## Flujo de datos

### Lectura (la mayoría de las páginas)

```
Server Component
  └─ lib/supabase/server.ts  (createClient con cookies)
       └─ Supabase PostgREST
            └─ RLS filtra según auth.uid()
```

Las páginas del admin son Server Components que consultan directo. La sesión
viaja en cookies, así que RLS ve al usuario correcto.

### Lectura pública en caché (la carta y los datos del negocio, H33)

```
Server Component
  └─ fetch con la clave pública, SIN cookies, next: { tags, revalidate }
       └─ caché de datos de Next (compartida entre visitantes)
            └─ Supabase PostgREST (RLS de anon: solo lo activo)
```

La carta (`lib/menu-loader.ts`, etiqueta `menu`, 60 s) y los datos del negocio
(`lib/business.ts`, etiqueta `business`, 300 s) no dependen de quién mira. Se
guardan sin traducir y cada petición los pasa a su idioma, así la caché no mezcla
idiomas. Cuando el panel guarda, la acción de servidor vence la etiqueta
(`updateTag` en la carta: la próxima visita espera el dato nuevo). Next solo
guarda respuestas 200: si la base falla, no se cachea el error.

### Escritura desde el navegador

```
Client Component  ("use client")
  └─ lib/supabase/lazy-client.ts  (loadBrowserClient: descarga el cliente al usarlo, H33)
    └─ lib/supabase/client.ts  (createBrowserClient)
       └─ Supabase PostgREST
            └─ RLS decide si pasa
```

### Escritura crítica: pedidos

```
Pedido guiado de la web (useOrderSubmit) / «Nueva orden» del panel (usePanelOrder)
  └─ createOrder (lib/services/orders.ts) → supabase.rpc("create_order", { p_order, p_items })
       └─ función Postgres SECURITY DEFINER
            ├─ recalcula precios desde menu_items
            ├─ bloquea inventario (FOR UPDATE)
            ├─ descuenta stock
            └─ inserta orden + items   ← todo en UNA transacción
```

El público **no puede** insertar en `orders` ni `order_items`. Solo existe
esta puerta. Ver [03 · Pedidos](03-pedidos.md).

## Los cuatro clientes de Supabase

Están en `lib/supabase/` y **no son intercambiables**:

| Archivo | Usar en | Por qué |
| --- | --- | --- |
| `client.ts` | Client Components (`"use client"`) | `createBrowserClient`, lee cookies del navegador |
| `server.ts` | Server Components y páginas | `createServerClient` + `next/headers`. **Importarlo en un client component rompe el build** |
| `middleware.ts` | Solo `proxy.ts` de la raíz (Next 16; antes `middleware.ts`) | Refresca la sesión, protege `/admin` y envía `Content-Language`; no corre sobre el sitemap, el robots, los íconos ni los prefetch |
| `isolated-client.ts` | La reautenticación fuerte y la autorización de quien aprueba (`lib/services/isolated-auth.ts`) | Su sesión vive solo en memoria: entrar con otra contraseña no toca la sesión del navegador |

`lazy-client.ts` descarga a pedido los dos del navegador (`loadBrowserClient`,
`loadIsolatedClient`).

> ⚠️ Importar `lib/supabase/server.ts` desde un componente de cliente arrastra
> `next/headers` al bundle del navegador y **rompe el build en Vercel**. Esta
> es la razón exacta por la que existe `lib/finance-pure.ts` separado de
> `lib/finance.ts` (ver commit `e1c6b07`).

## Mapa de carpetas

```
app/
├── (public)/                  Web pública — Navbar + Footer envuelven todo
│   ├── page.tsx               Landing (Hero con foto de fondo)
│   ├── menu/                  Carta con filtros y buscador
│   ├── pedido/                Pedido guiado en pasos (components/public/guided/)
│   ├── pedido/[id]/           Seguimiento en vivo de un pedido
│   ├── mis-pedidos/           Historial (con cuenta o invitado)
│   ├── login/ registro/       Auth de clientes
│   └── recuperar-contrasena/  y actualizar-contrasena/
├── admin/                     Panel — protegido por proxy.ts y por su layout
│   ├── login/                 Redirección al login único
│   └── (panel)/               Layout con sesión, rol y permisos
│       ├── page.tsx           Dashboard del día
│       ├── ordenes/           Gestión de órdenes
│       ├── menu/              Platos de la carta
│       ├── inventario/        Stock + recetas + objetivos
│       ├── gastos/            stock / restaurante / hogar
│       ├── finanzas/          resumen y una carpeta por pestaña
│       └── marketing/, datos/, gerencia/, rrhh/, contabilidad/, activos/,
│           configuracion/, mi-ficha/ …
├── layout.tsx                 Root: fuentes, tema anti-FOUC, Toaster
├── globals.css                Tokens de tema (claro y oscuro)
└── icon.tsx                   Favicon dinámico

components/
├── public/                    UI de cara al cliente
├── admin/                     UI del panel
│   └── charts/                Gráficos Recharts
└── brand/                     Logo y SVG de cabeza de cordero

lib/
├── supabase/                  Los cuatro clientes (ver arriba)
├── types.ts                   Tipos del dominio — fuente de verdad
├── services/                  Escrituras del navegador por área (pedidos, inventario, Configuración…)
├── settings.ts                Lecturas de Configuración (SOLO servidor)
├── inventory.ts               Lectura de Inventario (SOLO servidor)
├── finance.ts                 Consultas de finanzas (SOLO servidor)
├── finance-pure.ts            Cálculos puros (servidor y navegador)
├── menu-loader.ts             Carga la carta (en caché, H33) con respaldo estático
├── menu-catalog.ts            Categorías de la carta: nombres, orden y agrupación
├── menu-fallback.ts           Carta de respaldo si Supabase falla (datos en menu-fallback.json)
├── cart-store.ts              Carrito en localStorage
├── order-tracking.ts          Seguimiento de pedidos en el dispositivo
├── purchase-catalog.ts        Unidades y compras frecuentes
└── utils.ts                   Fechas Ecuador, formatMoney, cn

docs/                          Esta carpeta
proxy.ts                       Sesión y auth del admin (defensa en profundidad) + Content-Language
supabase/
├── migrations/                Esquema versionado (timestamp_nombre.sql)
├── seed.sql                   Catálogo inicial (idempotente)
└── README.md                  Cómo aplicar y operar la base
```

## Invariantes

1. **Nunca confiar en datos de precio, estado o cantidad que manda el
   navegador.** Si algo afecta la plata o el inventario, lo decide Postgres.
2. **`lib/supabase/server.ts` jamás se importa desde un `"use client"`.**
   Rompe el build. Si un cálculo lo necesitan ambos lados, va en un archivo
   `-pure` sin dependencias de servidor.
3. **Toda tabla nueva nace con RLS activo** y sus policies explícitas. Una
   tabla sin RLS en este proyecto es pública para cualquiera con la anon key.
4. **Las fechas se calculan en `America/Guayaquil`**, nunca con la zona del
   servidor. Usar los helpers de `lib/utils.ts`.
