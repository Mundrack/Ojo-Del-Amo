# 17 · Módulo: finanzas avanzadas

**Estado:** hecho el 2026-10-13 en H34 (el libro de movimientos y el costo promedio), H35 (las RPC de resultados, platos, flujo, presupuesto, proyección y hogar) y H36 (las pantallas y el CSV); las fórmulas y el caso de libro en `docs/38` · **Prioridad:** primera de los módulos (los
demás consumen sus datos) · **Reemplaza y amplía:** doc 05

## Qué tiene hoy y qué le falta

| Hoy (doc 05) | Falta para ser "pensado y completo" |
| --- | --- |
| Ingresos = pedidos no cancelados; cobrado aparte | **Costo de ventas real** por plato (qué cuesta producir lo vendido) |
| Compras de stock como gasto del día | **Inventario valorado** (lo comprado no es gasto hasta que se consume) |
| Gastos recurrentes prorrateados | **Estado de resultados** por período con margen bruto y operativo |
| Meta mensual = costos × 1,3 | **Punto de equilibrio** real y **presupuesto vs real** |
| Proyección lineal al cierre | **Proyección** con estacionalidad por día de la semana |
| Gastos de hogar mezclados | **Separación** personal / negocio (ya exigida por la auditoría) |
| Sumas en el servidor Next con tope de 1 000 filas | **Agregación en SQL** (`daily_points` ya existe) y vistas materializadas |
| Sin impuestos ni facturación | Cálculo de IVA y base para facturación electrónica (SRI) como integración futura |

## El cambio de fondo: un libro de movimientos de inventario

> **Hecho en H34 (2026-10-13):** `inventory_movements` con los tipos compra,
> venta, ajuste, merma, devolución y apertura; `avg_cost` en cada insumo;
> `inventory_apply` como única puerta; `adjust_stock` para el ajuste y la
> merma con motivo; la pantalla de movimientos con CSV; y el origen
> `inventory_day` de los libros (método perpetuo). El consumo por componente
> (modificadores) entra con H28.

Casi todo lo que falta sale de una sola tabla nueva: **cada cambio de stock
es un movimiento con costo**.

```mermaid
erDiagram
  inventory_items ||--o{ inventory_movements : registra
  purchases ||--o{ inventory_movements : "entrada"
  orders ||--o{ inventory_movements : "salida"
  inventory_movements {
    bigint id
    uuid tenant_id
    uuid inventory_item_id
    text kind "compra | venta | ajuste | merma | devolucion"
    numeric quantity "+ entrada / - salida"
    numeric unit_cost "costo promedio en ese momento"
    uuid purchase_id
    uuid order_id
    uuid actor
    timestamptz at
  }
```

- **Costo promedio ponderado**: cada compra recalcula el costo unitario del
  ítem; cada venta descuenta al costo vigente. Así el **costo de ventas
  (COGS)** de un pedido = Σ (cantidad consumida × costo unitario), y el
  **inventario valorado** = Σ (stock × costo unitario).
- Las funciones actuales (`create_order`, `register_purchase`, el trigger de
  cancelación) pasan a **escribir movimientos** además de actualizar
  `inventory_items.quantity` (que se vuelve una caché del saldo).
- La **merma** (lo que se daña o se pierde) se registra como movimiento con
  motivo: hoy es invisible y distorsiona el margen.

## Qué verá el dueño

### 1. Estado de resultados (mensual, con comparación)

| Línea | Fuente |
| --- | --- |
| Ventas netas (por canal: restaurante, llevar, domicilio, reserva) | `orders` no canceladas |
| − Costo de ventas | `inventory_movements` kind = venta |
| = **Margen bruto** y % | |
| − Gastos operativos (renta, servicios, sueldos, envío…) por categoría | `expenses` + `expense_categories` |
| = **Utilidad operativa** | |
| − IVA a pagar (ventas gravadas × tarifa − crédito de compras) | parámetro por tenant (Ecuador: tarifa vigente del SRI, configurable) |
| = Resultado | |

### 2. Margen por plato (food cost)

Para cada plato: precio, costo por receta a costo promedio, margen en USD y %,
unidades vendidas, **contribución total**. Es la tabla que dice qué promocionar
y qué re-costear. Alimenta las propuestas de marketing (doc 16).

### 3. Flujo de caja

Entradas por método de pago y fecha de **cobro** (no de pedido), salidas por
compras y gastos pagados, saldo proyectado a 30 días con las cuentas por
cobrar (transferencias pendientes de verificar) y por pagar (gastos con
`bill_day`).

### 4. Presupuesto vs real y punto de equilibrio

- Presupuesto mensual por categoría (tabla `budgets`); desvío en USD y %.
- Punto de equilibrio = costos fijos ÷ margen bruto %, en USD de venta y en
  **platos equivalentes** ("necesitas vender 410 platos promedio este mes").

### 5. Proyección con estacionalidad

Promedio por **día de la semana** de las últimas 8 semanas × días restantes
del mes, con banda de confianza simple (±1 desviación). Sustituye la
proyección lineal.

### 6. Separación negocio / personal

`expenses.scope = 'hogar'` sale de todos los indicadores del negocio y pasa a
una vista propia del dueño ("Meta personal: cuánto debe dejarte el negocio
para cubrir tu hogar"), con la misma política de privacidad que el resto.

### Pérdidas (P5b, 21-oct)

Finanzas → Pérdidas (`finance_losses`): lo que costaron los platos rehechos y
las cortesías, lo devuelto al quitar platos (desde D119 sin el 10 % de
servicio, como el flujo de caja) y la merma de los pedidos anulados, por
plato, motivo y turno, con CSV por plato. Los errores por turno
son **información para RRHH, nunca un descuento del sueldo** (respuesta 6 del
dueño, `docs/39` §5).

### 7. Cuándo vendo (pedido 5b, 30-oct; D49)

Finanzas → Cuándo vendo (`finance_sales_heatmap`): un mapa de calor de los
ingresos por día de la semana y hora de Quito, con la cifra de «Ingresos» del
Resumen y del Diario (con el IVA incluido y sin el 10 % de servicio, a la hora
de la venta: una reserva, a la hora reservada; desde D72 la utilidad y el
margen del Resumen van sin IVA). El color puede pintar los ingresos, los
pedidos, el ticket promedio o los ingresos por semana (un rango con 5 lunes y
4 martes no engaña); hay filtros
por sucursal, tipo de pedido y canal, las cifras del rango con el mejor
momento y el CSV de las celdas. Por omisión, las últimas 8 semanas (cada día
de la semana 8 veces). Las horas siguen el horario del negocio y se ensanchan
si hubo ventas fuera. Queda como pregunta al dueño «cobrado por hora de
cobro» (hoy cuenta por la hora de la venta).

La segunda vista, **Calendario del mes** (`/cuando-vendo/calendario?mes=`,
3-nov): cada día del mes con sus ingresos y sus pedidos de `daily_points` (la
cifra del Diario), en semanas que empiezan el lunes y con el mismo dorado; al
tocar un día se abre su detalle (`DayDetailModal`, el del Diario). Sirve para
ver qué días del mes se vende más (las quincenas, un feriado) sin salir de la
pestaña.

## Relación con los libros contables (G16, `docs/36`)

El estado de resultados de gestión de H35 (`v_pnl_monthly`) y el estado de
resultados contable (`acct_statements`, G16b) no son lo mismo y no deben
reemplazarse: el de gestión mira los pedidos por su fecha, con lo no
cobrado y con IVA, para decidir; el contable mira lo cobrado, sin IVA, con
su fecha contable, para declarar. Contabilidad → Conciliaciones explica la
diferencia mes a mes. Cuando llegue H34, el costo de ventas de cada día
(desde `inventory_movements`) entra a los libros como un origen más del
motor de G16b (`inventory_day`, método perpetuo); mientras tanto, las
compras del restaurante van al costo (método periódico) y el ajuste del
conteo físico es un asiento manual.

## Arquitectura

- **Toda agregación en SQL**: vistas `v_pnl_monthly`, `v_dish_margin`,
  `v_cashflow_daily`, y vistas **materializadas** refrescadas de noche
  (`pg_cron`) para los cuadros pesados; `daily_points` como patrón.
- `lib/finance.ts` se reduce a llamar RPC/vistas y formatear; los cálculos
  puros (prorrateo, estacionalidad) siguen en `finance-pure.ts` con tests.
- Exportación CSV/XLSX desde el panel (para contador y para la tesis).
- Facturación electrónica del SRI: ~~no se reimplementa; se integra con un
  proveedor autorizado~~. **Reemplazado por D27 (`docs/09`):** sistema propio en
  H25 a H27, detallado en `docs/22`. Mientras no esté en producción, la UI no
  promete factura (hallazgo ETI).

## Pruebas

- Unitarias: costo promedio ponderado (series de compras y ventas), punto de
  equilibrio, proyección por día de semana, prorrateo (ya existe).
- Integración: un pedido genera movimientos de venta con el costo vigente;
  cancelar genera la devolución; una compra actualiza el costo promedio;
  `v_pnl_monthly` cuadra con la suma de movimientos y gastos del mes.
- Caso de aceptación: cerrar un mes y comparar con el cálculo manual del
  dueño/contador.

## Esfuerzo

| Entregable | Esfuerzo |
| --- | --- |
| `inventory_movements`, costo promedio, cambios en RPC y triggers, migración de saldos | 2 sesiones |
| Vistas de P&L, margen por plato, flujo de caja, presupuesto, equilibrio, proyección | 2 sesiones |
| Panel: 5 pantallas + exportación + separación hogar | 3 sesiones |
| Pruebas y documento de cálculo (anexo de la tesis) | 1 sesión |
