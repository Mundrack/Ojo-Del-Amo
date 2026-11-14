# El Ojo del Amo — La Casa del Cordero

Sistema completo (web pública + panel administrativo) para el restaurante
**El Ojo del Amo** en Quito, Ecuador. Especializado en cortes de cordero,
parrilla, hamburguesas artesanales y tradición ecuatoriana.

**Stack**: Next.js 16 · TypeScript · Tailwind CSS v4 · Supabase (Postgres + Auth + RLS) ·
Framer Motion · Recharts · Sonner · Lucide.

**Deploy**: Vercel. **Zona horaria**: `America/Guayaquil` (UTC-5) en todos los cálculos.

---

## Web pública

| Ruta                     | Descripción                                                                                                       |
| ------------------------ | ----------------------------------------------------------------------------------------------------------------- |
| `/`                      | Landing animada tipo Apple con hero, especialidades, historia                                                     |
| `/menu`                  | Menú completo con imágenes, filtros por categoría, buscador                                                       |
| `/pedido`                | Flujo de pedido: 4 tipos (restaurante / para llevar / domicilio / reserva), método de pago, carrito, confirmación |
| `/mis-pedidos`           | Historial del cliente con estado (cocina + pago) visibles                                                         |
| `/registro`              | Alta con nombre completo, cédula, teléfono, correo, contraseña                                                    |
| `/login`                 | Ingreso cliente                                                                                                   |
| `/recuperar-contrasena`  | Envía enlace por email vía Supabase Auth                                                                          |
| `/actualizar-contrasena` | Recibe el enlace y actualiza la contraseña                                                                        |

Las órdenes creadas por clientes empiezan en estado `nueva` y **titilan en rojo**
en el admin (PEDIDO) hasta que el dueño las avanza a "preparando". Cada tipo de
orden tiene un tinte de fondo distinto para identificarla de un vistazo:
amarillo (restaurante), rojo claro (llevar), concho de vino (domicilio),
azul obscuro (reserva).

---

## Panel administrativo (`/admin`)

Entran el dueño (`profiles.role = 'admin'`) y, desde G03, el personal (`'personal'`): cada
persona ve las secciones que le abren sus permisos (`my_permissions`), y la base vuelve a validar
cada lectura y cada acción. `proxy.ts` y el layout del panel protegen toda la sección: sin sesión
llevan al login único (`/login?next=…`) y a quien no es del panel lo devuelven a la web.

| Módulo               | Ruta                   | Qué hace                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| -------------------- | ---------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **Panel**            | `/admin`               | Resumen del día: ingresos hoy / semana / mes con desglose cobrado/pendiente, ganancia neta del mes, últimas 6 órdenes con titileo si son nuevas y accesos rápidos                                                                                                                                                                                                                                                                                                                                                                                                                          |
| **Órdenes**          | `/admin/ordenes`       | Cards con doble badge (estado de cocina + estado de pago). Botones separados para avanzar cocina y para cobrar. Filtros: activas / por preparar / preparando / en camino / entregadas / sin pagar / pagadas / canceladas / todas, y la pestaña Reservas                                                                                                                                                                                                                                                                                                                                    |
| **Menú**             | `/admin/menu`          | Platos de la carta: crear, editar, ocultar/mostrar y archivar (no se borran). Soporta precio único o múltiples variantes, combo, peso, aviso de disponibilidad, imagen y orden                                                                                                                                                                                                                                                                                                                                                                                                             |
| **Inventario**       | `/admin/inventario`    | Tres pestañas (`InventoryNav`): **Stock**, con 5 niveles de alerta por rangos (verde / amarillo / naranja / rojo / rojo titilando "sin stock"), la cantidad y el mínimo editables inline (bajar la cantidad pide un motivo, D90) y categorías configurables; **Movimientos**, el libro de entradas y salidas, y **Producción posible** (D48). Botón "Objetivos y recetas" para definir la receta de cada plato + cuántas unidades quieres poder preparar → el sistema calcula el mínimo de stock necesario por ingrediente                                                                 |
| **Gastos**           | `/admin/gastos`        | Tres subtabs: **Stock** (compras de materia prima con autocomplete del inventario), **Restaurante** (arriendo, servicios, por rubro; los sueldos van en RRHH), **Hogar** (gastos personales del dueño, solo los ve él). Cada gasto puede ser único, semanal, mensual o anual con fecha de fin opcional                                                                                                                                                                                                                                                                                     |
| **Finanzas**         | `/admin/finanzas`      | Once pestañas (`lib/finance-advanced-pure.ts`): **Resumen** (meta del mes con break-even/saludable/ambicioso + barra de progreso + proyección al cierre, ingresos vs gastos, donut de a-dónde-va-el-dinero, salud financiera), **Contraste** (comparar 7d / 30d / 90d / 1 año / mes calendario / año calendario con deltas y mejor/peor día), **Diario** (tabla día por día), **Resultados**, **Platos**, **Pérdidas**, **Flujo de caja**, **Presupuesto**, **Proyección**, **Cuándo vendo** (qué días y a qué horas se vende, con el calendario del mes; D49) y **Hogar** (solo el dueño) |
| **Marketing**        | `/admin/marketing`     | Qué se vende y qué día y a qué hora, el explorador, los clientes del programa, la competencia, las compras sugeridas y los sectores del mapa, con los pedidos que ya existen; y, en Contenido, las propuestas para redes con IA                                                                                                                                                                                                                                                                                                                                                            |
| **Datos personales** | `/admin/datos`         | Lo que la LOPDP pide operar a mano: borrar comprobantes vencidos, aplicar la conservación y ver cuánta gente aceptó la política vigente                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| **Gerencia**         | `/admin/gerencia`      | La bitácora, las sucursales, los roles y el personal, la caja, los clientes, el historial de órdenes y la facturación electrónica                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| **RRHH**             | `/admin/rrhh`          | Las fichas del personal, sus documentos, horarios, la nómina (con el rol general en CSV para el contador), lo anual y las salidas, y las declaraciones (módulo que se enciende en Configuración → Módulos)                                                                                                                                                                                                                                                                                                                                                                                 |
| **Contabilidad**     | `/admin/contabilidad`  | Los libros de partida doble: los asientos que nacen solos como borradores, los manuales y el cierre de cada mes en orden (módulo que se enciende)                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| **Activos fijos**    | `/admin/activos`       | Los bienes del negocio con su depreciación de cada mes, las bajas y la toma física (módulo que se enciende)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| **Configuración**    | `/admin/configuracion` | En cuatro grupos: el negocio (datos, operación y envíos), cobros y facturas (pagos y facturación), clientes (marketing, datos y retención, y avisos) y sistema (módulos, seguridad, idiomas, integraciones, IA y automatizaciones). Cada valor lo valida la base y se guarda solo por sus RPC (D55)                                                                                                                                                                                                                                                                                        |

Cada persona del panel tiene además **Mi ficha** (`/admin/mi-ficha`): lo que RRHH tiene de ella y, con el
módulo encendido y la ficha activa, su entrada y salida, sus roles de pago, su saldo de vacaciones y sus
formularios 107 (la base solo le devuelve lo suyo). La consola de la plataforma (`/admin/plataforma`) es solo
del desarrollador: los valores legales con su evidencia y el vigilante normativo; para cualquier otra persona
es un 404.

### Estados de una orden

Independientes entre sí:

- **Cocina**: `nueva → preparando → motorizado/retirada → entregado` (o `cancelada`)
- **Pago**: `pendiente → pagada` (o `reembolsada`)

El label visible del estado "nueva" es **PEDIDO** (con animación de titileo
rojo). Cuando el dueño la avanza a `preparando`, deja de titilar y pasa a
naranja.

### Recetas y objetivo de producción

Cada plato del menú puede tener:

1. Una **receta**: lista de ingredientes del inventario con la cantidad que
   requiere una unidad del plato (ej: Piña Lamb usa 0.16 kg de carne molida
   de cordero + 1 pan de hamburguesa + …).
2. Un **objetivo** (`target_batch`): cuántas unidades quieres poder preparar.

El sistema suma automáticamente los requerimientos de todas las recetas
activas y define el **mínimo efectivo por ingrediente** = `max(mínimo
manual, computado desde objetivos)`. Las cards de inventario cambian de
color según la cobertura.

### Cálculo de la meta mensual

`totalMonthlyCost = gastos_fijos_del_restaurante + nómina + stock_proyectado_del_mes`

Donde `nómina` es el costo del empleador de la última nómina aprobada o
cerrada de RRHH (F-212; los sueldos no van en Gastos y, si no hay nómina, es 0) y `stock_proyectado` extrapola las compras del mes al ritmo actual hasta
el fin de mes. El hogar no entra. Las metas visibles son:

- **Break-even** = `totalMonthlyCost` (0% margen)
- **Meta saludable** = `totalMonthlyCost × 1.3` (30% margen — recomendada)
- **Meta ambiciosa** = `totalMonthlyCost × 1.5` (50% margen)

La barra de progreso compara las ventas del mes sin IVA (D72) contra la meta
saludable, con un marcador vertical de la proyección al cierre. Esa proyección es
una sola (D111): la de `finance_projection` (lo real más, por cada día que falta, el
promedio de su día de la semana en las 8 semanas anteriores, sin IVA); si esa lectura
falla, el Resumen usa la lineal y lo dice (`docs/05`, «La meta del mes»;
`financeSummary` en `lib/finance-summary-pure.ts`).

---

## Setup

### 1. Variables de entorno

Crea `.env.local` en la raíz con:

```
NEXT_PUBLIC_SUPABASE_URL=https://TU_PROYECTO.supabase.co
NEXT_PUBLIC_SUPABASE_ANON_KEY=sb_publishable_...
```

La web y el panel **no usan** la service role key: todo pasa por RLS con la anon
key. En el servidor la usan solo las Edge Functions de `supabase/functions/`,
que la reciben de Supabase; nunca va a Vercel ni al navegador (S14 de
`docs/00`). Las pruebas que corren contra el Supabase local (`ci:local`,
`verify:schema` y algunas e2e) usan la de ese Supabase local para preparar y
limpiar sus datos, nunca la de producción.

### 2. Supabase

Proyecto de producción: **`pbfzrteqrbbbzzordvgp`** (región `us-east-1`, Estados
Unidos) desde el 4-nov-2026 (D122 de `docs/09`). El anterior,
`ewsjwcqnklixhgfstrix` (`ca-central-1`), queda de respaldo unas semanas.

La base de datos vive versionada en la carpeta `supabase/`:

```
supabase/
├── migrations/   esquema completo, en archivos con timestamp (se aplican en orden)
├── seed.sql      datos iniciales de catálogo: categorías, carta e inventario
└── README.md     cómo aplicar, orden, entornos y creación del usuario admin
```

Todo es **idempotente y no destructivo**: las migraciones y el seed pueden
ejecutarse las veces que haga falta sin perder datos. El procedimiento paso a
paso está en [`supabase/README.md`](supabase/README.md).

> **Conexión directa a Postgres**: `db.<ref>.supabase.co:5432` solo resuelve
> por **IPv6**. Desde una red sin IPv6 usa el pooler (IPv4):
> `postgresql://postgres.<ref>:<password>@<host del Session pooler>:5432/postgres`
> (el host se copia de Dashboard → Connect → «Session pooler»; URL-encodea
> los caracteres especiales de la contraseña).

### 3. Correr en local

```bash
npm install
npm run dev
```

Abre http://localhost:3000

### 4. Build de producción

```bash
npm run build
npm start
```

`npm run build` toma las variables de `.env.local` y Next mete las
`NEXT_PUBLIC_*` en lo que descarga el navegador: si ese archivo apunta a
producción (como en la laptop del dueño, `docs/08`), la app armada habla con
la base de producción. Para probar contra el Supabase local, `npm run ci:local`
arma su propio build contra él (paso «Build contra el Supabase local») y deja
el marcador `.next/ci-local.json`. En la laptop del dueño el build se arma con
`npm run ci:local -- --solo build`; lo sirve una herramienta local suya, fuera
de este repositorio, que se niega si `.next` no trae ese marcador (D80,
F-352).

### 5. Deploy en Vercel

1. Sube el repo a GitHub (ya está en `github.com/ojodelamo/Ojo-Del-Amo`).
2. Importa el proyecto en https://vercel.com/new.
3. Pega `NEXT_PUBLIC_SUPABASE_URL` y `NEXT_PUBLIC_SUPABASE_ANON_KEY` en **Environment Variables**.
4. Deploy. Vercel detecta Next.js automáticamente.

---

## Estructura del proyecto

```
app/
├── (public)/                     Web pública (Navbar + Footer wrap)
│   ├── page.tsx                  Landing
│   ├── menu/                     Menú
│   ├── pedido/                   Pedido guiado en pasos y su seguimiento ([id])
│   ├── mis-pedidos/              Historial del cliente
│   ├── login/                    Login único (clientes y panel)
│   ├── registro/                 Alta cliente (cédula y teléfono opcionales)
│   ├── recuperar-contrasena/     Solicitar enlace por email
│   └── actualizar-contrasena/    Nueva contraseña
├── admin/                        Panel admin (protegido)
│   ├── login/                    Redirección al login único
│   └── (panel)/                  Layout con sesión, rol y permisos
│       ├── page.tsx              Dashboard
│       ├── ordenes/              Módulo Órdenes
│       ├── menu/                 Módulo Menú
│       ├── inventario/           Módulo Inventario
│       ├── gastos/               Módulo Gastos (stock/, restaurante/, hogar/)
│       ├── finanzas/             Resumen (page.tsx) y una carpeta por pestaña
│       └── marketing/, datos/, gerencia/, rrhh/, contabilidad/, activos/,
│           configuracion/, mi-ficha/ …
├── icon.tsx                      Favicon dinámico
├── layout.tsx                    Root layout + viewport
└── globals.css                   Tailwind + tema

components/
├── public/                       UI pública
│   ├── guided/                   Pedido guiado: GuidedOrder.tsx (los pasos) y DishSheet.tsx (la pantalla del plato)
│   ├── MenuBrowser.tsx           Grid del menú con filtros
│   ├── MenuItemImage.tsx         Imagen con placeholder de cordero
│   ├── Hero, Navbar, Footer, ...
├── admin/                        UI admin
│   ├── OrderCard.tsx             Card de orden con doble estado + tinte
│   ├── NewOrderModal.tsx         Crear orden desde admin
│   ├── OrdersFilter.tsx          Chips de filtro de estado
│   ├── MenuItemForm.tsx          CRUD de plato
│   ├── MenuItemRow.tsx           Fila del listado de menú
│   ├── inventory/                Inventario: alta, tarjetas con 5 niveles, objetivos y recetas
│   ├── ExpenseForm.tsx           Alta de gasto con frecuencia
│   ├── ExpenseRow.tsx
│   ├── PurchaseForm.tsx          Compra con autocomplete del inventario
│   ├── PurchaseRow.tsx
│   ├── Sidebar.tsx               Sidebar admin
│   ├── FinanzasNav.tsx           Tabs de finanzas (Client Component)
│   ├── GastosNav.tsx             Tabs de gastos
│   └── charts/
│       ├── AreaRevExp.tsx        Área ingresos vs gastos
│       ├── BarsPeriod.tsx        Barras (día/semana/mes)
│       └── ExpenseDonut.tsx      Donut de desglose de gastos
├── brand/
│   ├── LambHead.tsx              SVG puro de cabeza de cordero
│   └── Logo.tsx                  Logo unificado

lib/
├── supabase/                     Clientes browser / server / proxy
├── types.ts                      Tipos del dominio (Order, Expense, Recipe…)
├── menu-catalog.ts               Categorías de la carta (nombres y orden)
├── menu-fallback.ts              Carta de respaldo (datos en menu-fallback.json)
├── menu-loader.ts                Loader Supabase con fallback
├── cart-store.ts                 Carrito en localStorage
├── finance.ts                    Consultas, agregaciones y proyecciones
├── purchase-catalog.ts           Unidades y catálogo frecuente
├── format.ts                     Números, dinero y porcentajes en el idioma (D109)
├── format-dates.ts               Fechas y horas en hora de Ecuador (D109)
└── utils.ts                      Timezone Ecuador, cn… y reexporta los formateadores

proxy.ts                          Sesión de Supabase, protección del panel y Content-Language (Next 16)
```

---

## Convenciones de dominio

- **Ingresos** = todas las órdenes NO canceladas, sin el 10 % de servicio
  (`total − service_charge`, F-136) y por el día de la venta
  (`order_sale_at`: una reserva cuenta el día de la reserva, F-211; las demás,
  el día en que se crean). Lo suma `daily_points` en la base. Aparecen apenas
  se crean, sin esperar a que se marquen como cobradas.
- **Cobrado** = subconjunto con `payment_status = 'pagada'`. Se muestra
  aparte para saber qué está pendiente por cobrar.
- **Gastos totales** (en Finanzas → Resumen, «Gastos y nómina») = tres
  partes, por día:
  - las compras del restaurante sin anular, por el día de la compra
    (`daily_points` v9, `20261029290000_finanzas_una_sola_regla.sql:113`);
  - los gastos del restaurante sin anular (renta, servicios, licencias): uno
    único, el día de su fecha; uno mensual o anual con día de cobro, ese día;
    los demás, prorrateados (`amountOnDay` y `splitExpensesOnDay` de
    `lib/finance-pure.ts`, sumados en `buildDayPoints` de
    `lib/finance-totals-pure.ts`);
  - la nómina de RRHH aprobada o cerrada del mes, con el costo del empleador
    prorrateado por día (D72, F-305; la misma `daily_points`, solo para quien
    ve Finanzas).

  El Resumen suma las tres (`costsMonth`, `lib/finance-summary-pure.ts:144`);
  el Diario, el Contraste y los desgloses conservan por día solo las dos
  primeras, sin la nómina (D72; `expenses` y `net` de `buildDayPoints`). Los
  gastos y las compras del hogar van aparte y no restan del negocio (ETI-07).

- **Todas las fechas** se calculan en `America/Guayaquil`. Sábados y
  domingos cuentan como cualquier otro día (el restaurante trabaja
  todos los días).
- **Cortes mensuales** son calendario: día 1 hasta último día del mes.

---

## Credenciales de referencia

- **Admin**: la cuenta del dueño; su correo y su contraseña viven fuera del
  repositorio
- **Cliente**: cualquier registro nuevo desde `/registro`

---

## Comandos útiles

```bash
npm run dev            # local en http://localhost:3000
npm run build          # build producción
npm run start          # servir el build
npm run lint           # eslint
npm run check          # tipos + lint + formato + unitarias + secretos + i18n + código muerto + auditoría de dependencias
npm run ci:local       # la CI pesada en la laptop, contra el Supabase local (docs/08)
npm run i18n:add -- fr # traduce messages/es.json al idioma indicado (modelo abierto, local)
npm run i18n:sync      # completa las claves nuevas en todos los idiomas
npm run i18n:carta -- pt  # traduce los platos desde la terminal (pide contraseña y código)
```

## Documentación interna

La carpeta [`docs/`](docs/) explica cada módulo, cómo se conectan y qué
invariantes no se deben romper. Empieza por [`docs/README.md`](docs/README.md).

Si vas a tocar precios, estados de pedido o stock, lee primero
[`docs/03-pedidos.md`](docs/03-pedidos.md).
