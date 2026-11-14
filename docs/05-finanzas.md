# 05 · Finanzas y contabilidad

Rutas: `/admin/finanzas` (resumen), `/comparativo`, `/diario`
Código: `lib/finance.ts` (consultas, solo servidor) + `lib/finance-pure.ts`
(cálculos puros)

## Por qué están separados en dos archivos

`lib/finance.ts` importa `lib/supabase/server.ts`, que importa `next/headers`.
Si un Client Component importa algo de ahí, `next/headers` termina en el
bundle del navegador y **el build de Vercel falla**.

Por eso los cálculos que necesitan ambos lados (`amountOnDay`, `monthlyBurn`)
viven en `finance-pure.ts`, **sin una sola dependencia de servidor** (la regla
de vigencia de un gasto, `isExpenseActiveOn` y `runningExpenses`, vive en
`expenses-pure.ts`, que tampoco depende del servidor; D57).
`finance.ts` los re-exporta para no romper imports viejos.

> **Regla:** si escribes una función de finanzas que un componente de cliente
> pueda necesitar, va en `finance-pure.ts`. Sin excepción. (Commit `e1c6b07`
> existe justo por haberlo roto una vez.)

## Las definiciones del negocio

Estas son decisiones contables, no técnicas. Cambiarlas cambia lo que el
dueño ve como "sus ingresos":

| Concepto | Definición en este sistema |
| --- | --- |
| **Ingresos** | **Todas** las órdenes NO canceladas, por la fecha de la venta (`order_sale_at`: la reserva, el día de la reserva; las demás, por `created_at`; F-211, igual en todas las pantallas; desde D50 también en Órdenes, «Ventas de hoy»), sin el 10 % de servicio (F-136; `daily_points` y Órdenes la toman de `order_net_sale`). Aparecen apenas se crean, sin esperar el cobro |
| **Cobrado** | De las ventas del período, lo que ya entró: las cuentas con `payment_status = 'pagada'` enteras y, de las que siguen sin cobrar, lo que ya pagó el anticipo de su reserva (`order_advance_applied`; D71, la regla del por cobrar del flujo de caja). Se muestra aparte para saber qué falta cobrar («Pendiente» = ventas − cobrado). No es «Cobrado hoy» de Órdenes (D50): esa cifra es lo que entró hoy a la caja, por la fecha del cobro y con el 10 %, como el flujo de caja (`docs/38` §4) |
| **Utilidad del mes** | Ventas sin IVA − compras − gastos del restaurante que ya vencieron (prorrateados o en su día de cobro) − la nómina aprobada o cerrada del mes, prorrateada hasta hoy (D72). La misma cifra en el Inicio y en Finanzas → Resumen (D71). El IVA incluido sale con la regla de la factura (`finance_vat_between`) y la nómina, con la consulta de Resultados; los dos llegan por día en `daily_points`. «Ingresos» sigue con IVA: es lo que pagó el cliente |
| **Gastos** | Compras de stock del período + gastos recurrentes **del restaurante** prorrateados. Los del hogar (`scope = 'hogar'`) se muestran aparte como **meta personal** del dueño y nunca restan de la utilidad (Fase 4, ETI-07) |
| **Corte mensual** | Calendario: día 1 al último día del mes |
| **Fines de semana** | Cuentan igual que cualquier día — el restaurante abre todos los días |
| **Costo de envíos** (H17) | Lo pagado a los motorizados (`order_delivery.driver_cost`), por `dispatched_at` en hora de Ecuador. En el Resumen va **aparte** (`delivery_costs`, tarjeta «Envíos del mes») y no cambia su utilidad: el dueño decidió DR22 el 12-oct (el costo del motorizado se registra aparte para medir el margen). En Resultados (`finance_pnl`) sí resta, como gasto de operación, y Contabilidad lo asienta como gasto (`acct_driver_cost_target`) |

> **Ingresos ≠ cobrado, a propósito.** El dueño quiere ver la facturación del
> día apenas entran los pedidos, no cuando cada cliente termina de pagar.

## La zona horaria es el detalle más delicado

Todo se calcula en **`America/Guayaquil` (UTC−5, sin horario de verano)**.

Vercel corre en **UTC**. Sin cuidado, entre las 19:00 y medianoche de Ecuador
el servidor ya está en el "día siguiente" y los ingresos del día se parten en
dos. `lastDaysKeys` y `dateKeysBetween` de `lib/finance-periods-pure.ts`
generan las claves de fecha ancladas a Ecuador, independientes de la zona del
servidor.

Helpers en `lib/utils.ts` (al 4-nov):

| Función | Para qué |
| --- | --- |
| `toEcuadorDateKey(iso)` (`lib/utils.ts:47`) | `"2026-08-15"` del día en Ecuador — clave de agrupación |
| `ecuadorInputValue(d)` (`:59`) | Valor para `<input type="datetime-local">` |
| `ecuadorLocalToUTC(local)` (`:77`) | Lo que escribió el usuario → ISO UTC para guardar |
| `startOfDay`, `startOfWeek` y `startOfMonth` (`:84-102`) | Anclas de período en Ecuador |
| `formatTimeOrDate(iso, locale)` (`:39`) | La hora si es de hoy en Ecuador; la fecha con la hora si es de otro día (F-406) |

Los formateadores viven desde D109 en `lib/format.ts` (números y dinero) y
`lib/format-dates.ts` (fechas), y `lib/utils.ts` los reexporta (`:13-31`).
`formatMoney(value, locale, maxDigits)` (`lib/format.ts:155-161`) escribe USD
en el formato del idioma de la pantalla (la etiqueta de `i18n/config.ts`) y
pone el signo delante del símbolo («-$15,00», `:128-147`: CLDR de `es-EC` lo
pone detrás); un monto que al redondear da cero va sin signo.

> `startOfWeek()` parte de las 00:00 de Ecuador (`startOfDay`, que son las
> 05:00 UTC), así que `getUTCDay()` ya es el día de la semana en Ecuador. El
> `dayEC` sin usar que se anotaba aquí como código muerto ya no está.

## Cómo se reparte un gasto en el tiempo

`amountOnDay(expense, "YYYY-MM-DD")` en `finance-pure.ts` — el corazón del
prorrateo. Devuelve cuánto pesa ese gasto **ese día**.

| Caso | Regla |
| --- | --- |
| `unico` | 100% el día exacto de `start_date` |
| Con `bill_day` (mensual) | 100% ese día del mes. Si el mes es más corto, el último día real |
| Con `bill_day` (anual) | Igual, y además debe coincidir el mes de `start_date` (aniversario) |
| Sin `bill_day`, semanal | `monto / 7` cada día |
| Sin `bill_day`, mensual | `monto / días reales del mes` |
| Sin `bill_day`, anual | `monto / 365` (o 366 en bisiesto) |

Respeta `start_date` y `end_date`: fuera de vigencia devuelve 0
(`isExpenseActiveOn`, D57: la misma regla que el costo mensual).

**`bill_day` es la diferencia entre "la renta se siente todos los días" y "la
renta cae el 5".** Con `bill_day` la gráfica diaria muestra picos reales.

`monthlyBurn(expenses, hoy)` da el costo mensual estimado de los gastos que
corren ese día (D57, F-302: `runningExpenses`, sin anulados, terminados ni los
que empiezan después): semanal × (30/7), mensual × 1, anual ÷ 12, único = 0
(no es recurrente). La fecha es obligatoria: Gastos, la meta y los fijos de
Finanzas dan el mismo costo mensual. El Inicio ya no lo usa: desde D71 resta,
como el Resumen, lo que cada gasto pesa cada día hasta hoy (`amountOnDay`).

**Un gasto no se borra (R6b-2).** «Ya no se paga» fija su último día
(`end_expense`): lo anterior sigue en Finanzas. «Fue un error» lo anula
con su motivo (`void_expense`): `expense_amount_between` vale 0 y las
lecturas de `lib/finance.ts` y del inicio filtran `voided_at`. El costo
mensual estimado solo toma lo que corre hoy (`runningExpenses` de
`lib/expenses-pure.ts`, D57); la agenda del mes de Gastos («Lo que toca pagar
este mes») mira las fechas con `nextPayment` y sí muestra el gasto que empieza
más adelante en el mes. Una compra anulada (`void_purchase`) tampoco cuenta en
ninguna cifra.

## La meta del mes

```
totalMonthlyCost = gastos fijos recurrentes + nómina + stock proyectado del mes
```

La nómina (F-212, decisión del dueño del 27-oct: «los sueldos viven solo en
RRHH») es el costo del empleador de la última nómina aprobada o cerrada
(`finance_payroll_estimate`). Los sueldos no se cargan en Gastos: el
formulario avisa si el nombre parece un sueldo.

Donde el stock proyectado extrapola las compras del mes (las de `daily_points`,
F-208: antes se deducían restando lo fijo prorrateado, y un gasto con día de
pago se tomaba por compras) al ritmo actual hasta
fin de mes.

| Meta | Fórmula | Lo que te queda de lo vendido |
| --- | --- | --- |
| Cubrir los costos | `totalMonthlyCost` | 0 % |
| **Saludable** (recomendada): 30 % sobre los costos | `× 1.3` | 23 % |
| Ambiciosa: 50 % sobre los costos | `× 1.5` | 33 % |

F-207 (decisión del dueño del 27-oct): hasta entonces la pantalla decía
«30 % margen» y «50 % margen», pero la fórmula es un porcentaje **sobre el
costo**; el texto cambió y la fórmula no.

La barra de progreso compara las **ventas sin IVA** acumuladas (D72: el IVA
no cubre ningún costo, es del SRI) contra la **meta saludable**, con un
marcador vertical de proyección al cierre; el ritmo diario también va sin
IVA. **La proyección al cierre es una sola (D111):** la de Finanzas →
Proyección (`finance_projection`, por día de la semana de las últimas 8
semanas), en su cifra sin IVA (`projected_ex_vat`); la cifra grande de «Meta
del mes», su color y el marcador salen de ahí. Si esa lectura falla, el
Resumen usa la lineal (lo que va ÷ los días que van × los del mes), la
nombra «proyección lineal al cierre» y el aviso de lectura incompleta lo
dice. Si el mes trae IVA, una nota dice cuánto. Mientras la nómina del mes no
está aprobada en RRHH, otra nota avisa que la utilidad todavía no la resta y
que la meta usa la última.

**Meses de costos cubiertos** (antes «Salud financiera»; D72, F-306): el
resultado de los últimos 60 días (ventas sin IVA, cobradas o no, menos
compras, gastos del restaurante y la nómina aprobada de esos meses) ÷ (gastos
fijos vigentes + la última nómina). No es la caja: no mira el banco ni lo
cobrado de verdad; la versión con el saldo de la caja espera a que el flujo
tenga saldo inicial. El balance de 60 días muestra las mismas dos partes:
«Ventas sin IVA» y «Gastos y nómina».

**Lo que sigue con el neto por día de antes.** El Contraste, el Diario, las
agrupaciones por semana y mes y los modales de desglose usan `DayPoint.net`
= ventas − compras − fijos del día (con IVA y sin nómina). Con IVA 0 y sin
nóminas aprobadas (la base del dueño hoy) da lo mismo que la «Utilidad del
mes»; con IVA o con nómina, no. Unificarlo es el ciclo siguiente (D72).

## Funciones principales de `lib/finance.ts`

| Función | Devuelve |
| --- | --- |
| `fetchPointsBetween(desde, hasta)` | `{points, degraded}`: un punto por día del rango, `{date, revenue, expenses, household, net, purchases, collected, vat, payroll}` (`expenses` y `net` son solo del restaurante; `household` es el hogar; `collected`, D71; `vat` y `payroll`, D72) y si la base falló. La usan el Resumen y, desde D71, el Inicio |
| `fetchDailyPointsResult(days)` | Lo mismo para los últimos N días |
| `groupByWeek` / `groupByMonth` | Agrupan esos puntos |
| `fetchExpenseBreakdown(...)` | Desglose para el donut de "a dónde va el dinero", con `degraded` (F-309) |
| `fetchPeriodComparison(...)` | Compara 7d / 30d / 90d / 1 año con deltas |
| `fetchCustomRangeComparison(...)` | Rango personalizado |
| `fetchCalendarComparison(...)` | Mes o año calendario |
| `fetchMonthlyFixedCosts()` | `{restaurant, household, degraded}`: los gastos fijos del mes con `monthlyBurn` de los que corren hoy (D57; la meta, los meses de costos y la cobertura de la producción posible; el hogar, solo para el dueño). Desde D48; antes salían de `fetchStockProjection` |
| `fetchPayrollEstimate()` | `{employerCost, period, degraded}`: el costo del empleador de la última nómina aprobada o cerrada de RRHH y su mes, para la meta (F-212); sin nómina, 0 sin aviso; si la base falla, 0 con `degraded` (F-309) |

Las tres comparaciones devuelven, además de las cifras, los puntos del
período actual (`current`, los de los gráficos del Contraste: un rango
pasado ya no sale vacío, F-308) y `degraded` si alguna lectura falló
(F-309). El margen del Contraste sale de la misma comparación
(`currentNet / currentRevenue`).

**La producción posible (D48, F-307).** El bloque «Con el stock actual
podrías generar…» sumaba en TypeScript (`stockProjection`, ya borrada) lo que
saldría de cada plato como si todo el stock fuera suyo: no era el valor del
inventario parado sino una venta imposible, con IVA. Ahora la calcula la base
(`inventory_production_possible`, `docs/04` y `docs/38` §8) y vive en
Inventario → Producción posible; el Resumen conserva una tarjeta
(`ProductionSection`, con `loadProductionPossible` de `lib/inventory.ts`) con
la venta alcanzable sin IVA y su **cobertura** = venta alcanzable ÷ (gastos
fijos del restaurante + nómina); el hogar va en una línea aparte, solo para
el dueño, y no entra en la cobertura (ETI-07). Si la base no responde, la
tarjeta avisa (C11). El valor del inventario al costo es otra cifra:
`inventory_valuation`, en Inventario → Movimientos.

**Desde H31a (2026-10-11) las cuentas viven aparte, en módulos puros y
probados:** `lib/finance-periods-pure.ts` (claves de fecha, rango anterior,
períodos calendario, `comparePoints` —antes copiada tres veces— y
`groupByWeek` / `groupByMonth`) y `lib/finance-totals-pure.ts`
(`buildDayPoints` y `expenseBreakdown`). `lib/finance.ts`
solo trae los datos de la base y arma la respuesta. Antes de partirlo se
escribieron pruebas de caracterización (`tests/unit/finanzas-lib.test.ts`, con
una base simulada y el «hoy» fijo) y siguen pasando igual.

**Ninguna lanza excepción.** Todas capturan, anotan el error con
`logError` y devuelven ceros.

> **Esto es deliberado** (el panel no debe caerse por un fallo de red). Desde
> la Fase 2 del plan (2026-10-08) el costo de "un error se ve igual que un
> día sin ventas" está cubierto: `fetchDailyPointsResult` devuelve
> `degraded: true` cuando la base falló, y el panel general, el resumen de
> finanzas y el diario muestran un aviso en vez de ceros que parecen reales
> (decisión D10). Desde el 30-oct (F-309) también avisan el Contraste
> (`LoadErrorAlert`), el desglose de gastos y la nómina de la meta: el
> Resumen junta sus cuatro lecturas en un solo aviso (C11 de `docs/00`). El
> rastreo de errores en servidor llega en la fase 5.

**Las ventas y las compras las agrega Postgres.** `fetchPointsBetween` llama
a la RPC `daily_points(p_from, p_to)` (zona `America/Guayaquil`), así que ya
no existe el tope silencioso de 1 000 filas de PostgREST que subestimaba los
totales al sumar en el servidor Next. Los gastos recurrentes se siguen
prorrateando en TypeScript con `amountOnDay`. **El Inicio es el Resumen
(D71):** `loadDashboard` lee los mismos puntos con `fetchPointsBetween` y la
página los pasa por `financeSummary`, así «Ingresos», «Cobrado»,
«Pendiente» y la «Utilidad del mes» del Inicio son las cifras del Resumen.
Hasta el 29-oct el Inicio restaba el mes entero de gastos fijos
(`monthlyBurn`, sin los gastos únicos) y el Resumen solo lo que vence hasta
hoy (`amountOnDay`): daban 2 649,93 y 2 710,40 el 29-oct, con la base del dueño (sonda
`revision-2026-10-29/sondas/modulos-facturacion-finanzas-1.sql`; F-303).

**Los modales también (H31a, 2026-10-11).** El desglose de un rango
(`RangeBreakdownModal`) y el detalle de un día (`DayDetailModal`) leían filas
con `select("*")` desde el navegador y sumaban ahí; el de rango además cortaba
en 500 pedidos, así que en 90 días o un año mostraba ingresos de menos. Ahora
piden dos RPC solo para el admin, con la misma definición que `daily_points`:

| RPC | Devuelve |
|---|---|
| `finance_range_breakdown(p_from, p_to)` | Ingresos, cantidad de pedidos, reparto por tipo y por forma de pago, compras de stock y cuántas; máximo 400 días, como `MAX_RANGE_DAYS` |
| `finance_day_detail(p_day)` | Cada pedido no cancelado del día (hora, nombre, mesa, tipo, pago, estado y total, **sin** teléfono, dirección, factura ni alergias) y las compras del restaurante |

Los gastos recurrentes del restaurante se reparten en el navegador con
`recurringBetween` (`lib/finance-modal-pure.ts`, sobre `amountOnDay`); la
lectura vive en `lib/services/finance.ts` y `lib/finance-modal-data.ts`. Con
los datos de demostración, cada cifra del modal es igual a la de la tarjeta que
lo abre, también en 90 días (1 119 pedidos) y en un año (1 442).

## Finanzas avanzadas (H34–H36)

Desde el 2026-10-13 Finanzas tiene, además del resumen, el contraste y el
diario, cinco pantallas que salen de `docs/17` y cuyas fórmulas están en
`docs/38` (el documento de cálculo para el anexo de la tesis):

| Pantalla | RPC | Qué responde |
| --- | --- | --- |
| Resultados (`/admin/finanzas/resultados`) | `finance_pnl` | El estado de resultados de gestión por mes: ventas por canal, IVA incluido con la regla de la factura, costo de ventas real (H34), margen bruto, gastos prorrateados, mermas, motorizados y resultado operativo |
| Platos (`/platos`) | `finance_dish_margin` | Precio sin IVA, costo de la receta al costo promedio de hoy, margen, unidades, ingreso sin IVA y contribución de cada plato (sin IVA desde D119, como toda utilidad) |
| Flujo de caja (`/flujo`) | `finance_cashflow` | Entradas por fecha de cobro y forma de pago, salidas, saldo acumulado, por cobrar, por pagar a 30 días y el saldo proyectado |
| Presupuesto (`/presupuesto`) | `save_budget`, `finance_budget_report` | El presupuesto del mes por rubro, el desvío frente a lo real y el punto de equilibrio en dólares y en platos |
| Proyección (`/proyeccion`) | `finance_projection` | Lo que va del mes más el patrón por día de la semana de 8 semanas, con su banda |
| Cuándo vendo (`/cuando-vendo`, D49) | `finance_sales_heatmap` | Los ingresos (con el IVA incluido y sin el 10 %: `daily_points.revenue`, la cifra de «Ingresos» del Resumen y del Diario, por la hora de la venta) por día de la semana y hora de Quito, con pedidos, ticket e ingresos por semana; filtros por sucursal, tipo y canal; por omisión, las últimas 8 semanas. No son las «Ventas sin IVA» de la utilidad (D72) |
| Cuándo vendo → Calendario del mes (`/cuando-vendo/calendario?mes=`, D49) | `daily_points` | Los ingresos y los pedidos de cada día del mes (la cifra del Diario), en semanas desde el lunes; tocar un día abre `DayDetailModal` (`finance_day_detail`) |
| Hogar (`/hogar`) | `finance_household` | El hogar del dueño mes a mes frente al resultado del restaurante (ETI-07) |

Las definiciones del resumen no cambian: ingresos por fecha de pedido con lo
no cobrado; el hogar aparte. Lo nuevo es que el costo de ventas ya no es «las
compras del periodo» sino lo consumido al costo promedio (H34), y que el IVA
que incluye el precio se separa con la misma regla que la factura. El estado
de resultados contable (cobrado, sin IVA, por fecha contable) sigue en
Contabilidad (`docs/36`). Resultados, Platos, Pérdidas, Flujo de caja, Hogar
y Cuándo vendo descargan su CSV, con la coma decimal (D99; Cuándo vendo desde
D119); Presupuesto, Proyección, el Calendario del mes, el Resumen, el
Contraste y el Diario no tienen descarga (hasta el 4-nov este párrafo decía
que todas la tenían). Resultados y Hogar van por meses completos: un rango que
empieza o termina dentro de un mes se lleva al mes entero y la pantalla lo
avisa (D119). Las lecturas viven
en `lib/finance-advanced.ts` y lo puro en `lib/finance-advanced-pure.ts`. La
pestaña «Cuándo vendo» (D49) lee en `lib/finance-heatmap.ts` y lo puro (los
filtros de la dirección, la respuesta y el CSV) está en
`lib/finance-heatmap-pure.ts`; su cuadrícula es `HeatGrid`
(`components/admin/charts/HeatGrid.tsx`, con `lib/heat-grid-pure.ts`), la
misma de Marketing → Días y horas: una tabla con su leyenda, el valor a la
vista al enfocar una celda y el eje del horario del negocio, que se ensancha
si hubo ventas fuera de él. El calendario del mes lee con `fetchMonthSales`
(en el mismo `lib/finance-heatmap.ts`; una respuesta de `daily_points` sin
un día por fecha es un fallo) y lo acomoda `lib/sales-calendar-pure.ts`; lo
dibuja `components/admin/finance/heatmap/SalesCalendar.tsx`, con la leyenda
compartida (`components/admin/charts/HeatLegend.tsx`).

## Seguridad de la contabilidad

Las cuatro tablas de plata — `expenses`, `purchases`, `inventory_items`,
`recipes` — tienen la policy del dueño:

```sql
create policy "..._admin_all" on public.<tabla>
  for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
```

Y, desde DR34 (B9.1; migraciones `20261027120000` y `20261027130000`),
policies por permiso para el personal (`*_by_permission`):

- `expenses`: leer los del restaurante con `finance.view` o
  `expenses.manage`; crear los del restaurante con `expenses.manage`.
- `purchases`: leer las del restaurante con `finance.view`,
  `expenses.manage`, `inventory.view` o `inventory.manage` (se registran con
  `register_purchase`).
- `inventory_items`: leer con `inventory.view`, `inventory.manage`,
  `finance.view`, `menu.manage` o `expenses.manage`; crear y cambiar con
  `inventory.manage`.
- `recipes`: leer con `inventory.view`, `inventory.manage` o `finance.view`.

Sin sesión o sin permiso, un `GET /rest/v1/expenses` devuelve `[]` — no un
error, simplemente nada.

`orders` es distinto: un cliente ve **las suyas** (`customer_id = auth.uid()`),
el dueño ve todas y el personal con `orders.view`, las de su sucursal dentro
de la regla del día (2.3).

> Los gastos de **hogar** (`scope = 'hogar'`) son datos personales del dueño
> en la misma tabla que los del restaurante. Son solo del dueño: las policies
> por permiso solo dejan ver `scope = 'restaurante'`, y desde F-150
> (migración `20261027260000`) tampoco se leen desde Finanzas, sin otra tabla.
> Desde la Fase 4 ya no se mezclan en los indicadores: el resumen de
> finanzas los presenta en la sección "Meta personal · hogar"
> (`splitExpensesOnDay` en `finance-pure.ts`). Desde H05 el hogar también
> incluye las **compras del hogar** (`purchases.scope = 'hogar'`, RPC
> `household_purchase_totals` vía `lib/services/expenses.ts`); `daily_points`
> y los modales del diario solo cuentan las compras del restaurante.

## Invariantes

1. **Fechas siempre en `America/Guayaquil`.** Nunca `new Date()` sin helper
   para agrupar por día.
2. **Cálculos compartidos van en `finance-pure.ts`**, sin imports de servidor.
3. **Ingresos = órdenes no canceladas**, no solo las pagadas. Cambiar esto
   cambia el negocio, no solo el código.
4. **Las funciones de finanzas no lanzan.** Si agregas una, mantén el patrón
   o el panel entero se cae.
5. **Las tablas de plata se leen con permiso.** Las de gestión, el dueño
   todas y el personal lo del restaurante según sus permisos (DR34), nunca el
   hogar (F-150); las de los libros contables (G16, `docs/36`) piden
   `accounting.view` para todo el negocio, el acuerdo de confidencialidad y
   el módulo encendido. Toda tabla contable nueva nace con policy explícita.
6. **Gestión no es contabilidad.** Aquí «ingresos» son los pedidos no
   cancelados por la fecha de la venta (`order_sale_at`, con lo no cobrado); en los libros, las
   ventas son lo cobrado, sin IVA, en su fecha contable. Contabilidad →
   Conciliaciones (G16b) explica la diferencia mes a mes: lo no cobrado, el
   IVA, las devoluciones y las tarifas de envío. El costo de los
   motorizados sí es gasto en los libros (DR22): Finanzas lo sigue mostrando
   aparte.
