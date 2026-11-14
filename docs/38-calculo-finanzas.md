# 38 · Documento de cálculo de las finanzas avanzadas (H34–H36)

**Para qué:** el anexo de cálculo de la tesis. Cada cifra que muestran las
pantallas de Finanzas → Resultados, Platos, Flujo de caja, Presupuesto,
Proyección y Hogar, desde D48 Inventario → Producción posible y desde D49
Finanzas → Cuándo vendo, sale de una fórmula que vive en SQL (`docs/02`, H34 y
H35) y se prueba con un caso de libro (`scripts/sql/verificar-finanzas.sql`,
`scripts/sql/verificar-inventario.sql`,
`scripts/sql/verificar-produccion-posible.sql` y
`scripts/sql/verificar-finanzas-calor.sql`, en la CI). Aquí están las fórmulas
y ese caso resuelto a mano, para que el jurado pueda repetirlo.

## 1. El libro de movimientos y el costo promedio (H34)

Cada cambio de stock es un movimiento con su costo. El saldo de un insumo es
la suma de sus movimientos y su costo promedio ponderado se recalcula con
cada entrada que trae precio:

```
promedio nuevo = (saldo × promedio + cantidad × precio) / (saldo + cantidad)
```

- Una compra **sin precio** entra al promedio vigente y no lo mueve.
- Una **venta** sale al promedio vigente: costo de la venta = cantidad × promedio.
- Una **devolución** (pedido cancelado o borrado) vuelve al costo con el que
  salió esa venta, aunque el promedio haya cambiado.
- Una **merma** o un **ajuste** salen al promedio vigente.

**Caso de libro.** Compra de 10 kg a 2,00 y de 10 kg a 3,00:

| Movimiento | Cantidad | Costo | Saldo | Promedio |
| --- | ---: | ---: | ---: | ---: |
| Compra | +10 | 2,00 | 10 | 2,0000 |
| Compra | +10 | 3,00 | 20 | (10 × 2 + 10 × 3) / 20 = 2,5000 |
| Compra sin precio | +5 | 2,50 | 25 | 2,5000 |
| Venta | −4 | 2,50 | 21 | 2,5000 |
| Compra | +21 | 4,00 | 42 | (21 × 2,5 + 21 × 4) / 42 = 3,2500 |
| Devolución de la venta | +4 | 2,50 | 46 | (42 × 3,25 + 4 × 2,5) / 46 = 3,1848 |

## 2. El estado de resultados de gestión (`finance_pnl`)

Por mes calendario de Ecuador y por la **fecha del pedido**, con lo no
cobrado (la definición de ingresos de `docs/05`). No reemplaza al estado de
resultados contable de `docs/36`, que mira lo cobrado, sin IVA y con fecha
contable.

```
Ventas (con IVA)            = Σ total de los pedidos no cancelados, por canal
  de las cuales envíos      = Σ delivery_fee
− IVA incluido              = Σ IVA de cada línea con la regla de la factura
= Ventas netas
− Costo de ventas           = Σ costo de los movimientos «venta» − Σ «devolución», por la fecha de la
                              venta de su pedido (D119), la devolución al costo de su venta; lo que
                              volvió de más o de menos, por la fecha de la devolución; sin pedido,
                              por la del movimiento
= Margen bruto              (y su % sobre las ventas netas)
− Gastos del restaurante    = Σ expense_amount_between(gasto, 1.º, último del mes)
− Compras no inventariadas  = Σ compras del restaurante con stock_applied ≠ true
− Mermas                    = Σ costo de los movimientos «merma»
− Ajustes de inventario     = Σ costo de los movimientos «ajuste» (negativo si subió el stock)
− Motorizados               = Σ driver_cost por fecha de despacho
− Nómina                    = Σ costo del empleador de las nóminas aprobadas o cerradas del mes (F-212)
− Salidas y utilidades      = Σ desahucio e indemnizaciones de las liquidaciones aprobadas o pagadas
                              con fecha de salida en el mes
                            + Σ participación de utilidades + salario digno aprobados o pagados,
                              el 31-dic de su ejercicio (D73)
− Depreciación              = Σ depreciación contable del periodo de Activos del mes (F-212), por el
                              periodo en que se reconoció, como Contabilidad (D69, F-291)
= Resultado operativo
+ Otros ingresos            = Σ anticipos retenidos de las reservas del mes (F-212)
= Resultado del mes
```

Los gastos del restaurante van por **rubro** (F-214: arriendo, servicios
básicos, honorarios, publicidad, mantenimiento, impuestos y permisos, otros),
con el subtotal de cada uno en el detalle.

**La depreciación sin cerrar (lote 4).** Como la depreciación va por el
periodo cerrado de Activos, un mes terminado que Activos no cerró sale en 0
(en la base del dueño, octubre de 2026 con siete bienes activos, cerca de 750
dólares). `finance_pnl` v9 marca `depreciation_pending` cuando el mes ya
terminó, Activos deprecia desde ese mes o antes, hay un bien que no es
terreno en uso ese mes y su periodo no está cerrado; Resultados pone una
marca en la depreciación de ese mes y una nota («La depreciación de 2026-10
no está cerrada en Activos fijos → Depreciación…»). La cifra no cambia: se
corrige cerrando el mes en Activos.

**Salidas y utilidades (D73, F-283)** son las mismas que Contabilidad lleva a
5.2.08–5.2.10, en la misma fecha: de una liquidación, los conceptos que
`acct_termination_target` manda al gasto de indemnizaciones (la bonificación
por desahucio, las indemnizaciones por despido intempestivo, por despido
ineficaz y la especial por discapacidad, y el recargo del art. 74 por
vacaciones no concedidas), y de las utilidades, lo que
`acct_profit_sharing_target` asienta al 31 de diciembre. Los décimos y las
vacaciones de una liquidación no se restan aquí: salen de sus provisiones,
que ya están en el costo del empleador de cada nómina (lo ganado − las
vacaciones gozadas, que salen de su provisión + el gasto del mes de los
décimos, en el rol o acumulados, con la diferencia del mes del pago + los
fondos de reserva + los aportes patronales al IESS, IECE y SECAP + la
provisión de vacaciones, `payroll_calculate_slip` v2, D68); restarlas
otra vez las contaría dos veces. Desde D68, lo que la provisión no cubre al
liquidar va al gasto en los libros (los roles `payroll_d13`, `payroll_d14` y
`payroll_vacation`) y aquí no se resta: lo decide el contador (F-366, D84). El sueldo pendiente de una liquidación va en
los libros a sueldos (5.2.01) y aquí tampoco se resta: es una estimación
que el contador puede pedir cambiar. Caso (`verificar-finanzas.sql` §18): una
liquidación aprobada el 20-jun con desahucio 100, décimo 30 y vacaciones 20 →
**salidas 100**; una en borrador no cuenta; las utilidades de 2024 aprobadas
(participación 200 + salario digno 50) → **250** el 31-dic-2024. El punto de
equilibrio (`finance_budget_report`) todavía no suma esta línea.

**El IVA** usa exactamente la regla de la factura electrónica (`docs/22`,
`order_tax_lines`): por cada línea, precio sin IVA a 6 decimales
`subtotal / cantidad / (1 + tarifa/100)`, base a 2 decimales
`cantidad × precio sin IVA`, IVA a 2 decimales `base × tarifa/100`. La tarifa
sale de `sri_tax_rate(categoría del plato, día, régimen, turismo)`. El envío
es un servicio con tarifa general, también con el registro de turismo (D119:
hasta el 4-nov Finanzas le cobraba la de turismo y la factura la general).
Como se calcula por línea y por día, los centavos coinciden con los de las
facturas.

**El costo de ventas sigue a su venta (D119).** Las ventas van por la fecha
del pedido y un pedido cancelado no cuenta. Hasta el 4-nov el costo iba por la
fecha del movimiento: devolver en noviembre un pedido vendido en octubre lo
sacaba de las ventas de octubre, pero su costo se quedaba en octubre y la
devolución del costo bajaba el de noviembre. Ahora la venta y la devolución
de un pedido van al mes de su venta (`order_sale_at`), la devolución al costo
con que salió la venta (la última «venta» de ese pedido e insumo, la regla de
`inventory_apply`). Caso (`verificar-finanzas.sql` §21b): un plato de 10,00
(costo 2,50) vendido el 30-jun y devuelto hoy deja junio en 51,50 de ventas y
12,50 de costo, como si no se hubiera vendido, y el costo del mes en curso no
baja. Lo que la devolución sí cambia hoy está en el flujo de caja (sale el
día que se autorizó, D73) y en los libros (la nota de crédito, `docs/36`).

Una devolución puede volver a otro costo: al anular con merma
(`order_void_waste`) o quitar un plato ya preparado (`order_remove_item`),
lo usado vuelve al inventario al promedio del día y sale a merma a ese
promedio, para que el valor del inventario no cambie. Lo que volvió de más o
de menos frente al costo de la venta queda en el mes de la devolución, junto
con su merma. Caso (§21f): el mismo plato vendido el 30-jun y anulado hoy
con merma, después de una compra que subió el promedio a 4,00. Junio queda
con 51,50 de ventas y 12,50 de costo, el de lo que sigue vendido. El mes en
curso suma 4,00 de merma y baja 1,50 de costo de ventas (4,00 − 2,50): el
pedido anulado cuesta en total los 2,50 que salieron del inventario al
venderlo. Con toda la devolución en junio, junio quedaba en 11,00 y las 4
unidades que siguen vendidas costaban 10,00.

**Caso de libro (junio de 2025, tarifa general del 15 %).** Un plato de
10,00 con receta de 1 kg del insumo anterior (promedio 2,50). Dos pedidos en
el local de 2 unidades (20,00 cada uno) y uno a domicilio de 1 unidad con
1,50 de envío (11,50). Arriendo de 300 al mes, gas de 25 sin inventariar,
motorizado de 2,00, merma de 0,5 kg.

| Línea | Cálculo | Monto |
| --- | --- | ---: |
| Ventas (con IVA) | 20 + 20 + 11,50 | 51,50 |
| IVA incluido | 2,61 + 2,61 + 1,31 + 0,20 | 6,73 |
| Ventas netas | 51,50 − 6,73 | 44,77 |
| Costo de ventas | 5 unidades × 1 kg × 2,50 | 12,50 |
| Margen bruto | 44,77 − 12,50 | 32,27 (72,1 %) |
| Gastos del restaurante | 300 / 30 días × 30 | 300,00 |
| Compras no inventariadas | el gas | 25,00 |
| Mermas | 0,5 × 2,50 | 1,25 |
| Motorizados | | 2,00 |
| Total operativo | | 328,25 |
| **Resultado operativo** | 32,27 − 328,25 | **−295,98** |

Detalle del IVA de una línea de 20,00 con 2 unidades: precio sin IVA
`20 / 2 / 1,15 = 8,695652`; base `2 × 8,695652 = 17,39`; IVA
`17,39 × 0,15 = 2,61`.

## 3. Margen por plato (`finance_dish_margin`)

```
costo de la receta = Σ cantidad de la receta × promedio del insumo (el de hoy)
precio sin IVA     = precio / (1 + tarifa de hoy / 100)   (precio: el del plato o el promedio de sus variantes;
                                                           la tarifa, sri_tax_rate del local principal)
margen             = precio sin IVA − costo de la receta
margen %           = margen / precio sin IVA × 100
unidades           = Σ de las líneas de pedido del rango (pedidos no cancelados)
ingreso sin IVA    = Σ (lo de cada línea − su IVA con la regla de la factura)   (finance_sale_tax_lines)
costo de lo vendido= unidades × costo de la receta
contribución       = ingreso sin IVA − costo de lo vendido
```

Desde D119 (lote 6, `20261104145000`) el margen y la contribución van sin
IVA, como toda utilidad (D72): hasta el 4-nov salían del precio y del ingreso
con IVA, y con IVA general un plato de 10,00 con 3,00 de costo decía 7,00 de
margen cuando sin IVA vale 8,70 y deja 5,70. El ingreso sin IVA de cada línea
es lo cobrado menos su IVA, las mismas ventas netas de Resultados (el plato y
el envío de junio dan 43,47 + 1,30 = 44,77). `price` y `revenue` siguen con
IVA en la respuesta. El costo es el de la receta al costo promedio de hoy:
los movimientos de inventario no dicen de qué plato salieron, así que el
costo de lo vendido de Platos no es el costo de ventas de Resultados (que va
por los movimientos, §1 y §2).

Caso sin IVA (régimen RIMPE, la base del dueño): precio 10,00; receta 1 kg ×
2,50 = 2,50; margen 7,50 (75 %); 5 unidades; ingreso 50,00; costo de lo
vendido 12,50; **contribución 37,50**. Con IVA general (§21e): precio sin IVA
8,70; margen 6,20 (71,3 %); ingreso sin IVA 17,39 + 17,39 + 8,69 = 43,47;
**contribución 30,97**. Un plato sin receta queda marcado: su costo no se
conoce.

## 4. Flujo de caja (`finance_cashflow`)

Por día del rango:

```
entradas  = Σ lo cobrado de cada pedido (order_cash_collected: total − el 10 %
              de servicio − lo que pagó el anticipo + lo devuelto después al
              quitar un plato, sin su 10 %) de los pedidos cobrados y no
              cancelados, y de los devueltos enteros («reembolsada»), por
              forma de pago y FECHA DE COBRO (paid_at; D73)
          + Σ anticipos de reservas verificados, por su forma de pago y la
              FECHA EN QUE SE VERIFICARON (verified_at; B6.7, «advances»)
salidas   = compras del restaurante (fecha de compra)
          + gastos del restaurante (el día de cobro si lo tiene; si no,
            prorrateado; D119: lo acumulado del gasto en su mes hasta ese
            día menos lo acumulado hasta el anterior, con
            expense_amount_between, así el mes da lo de Resultados)
          + motorizados pagados (driver_paid_at)
          + devoluciones: los anticipos devueltos (el día que se autorizó la
            devolución, F-198) y lo devuelto de un pedido (order_refunds, el
            día que se autorizó, sin el 10 %: el pedido entero, menos su
            service_charge; un plato, menos su service_share; D73)
          + nómina cerrada (Σ neto de los roles, el último día de su mes; D73)
neto      = entradas − salidas
saldo     = Σ neto desde el primer día del rango
```

**Lo devuelto no se borra hacia atrás (D73, F-258).** Hasta el 29-oct un
pedido devuelto pasaba a «reembolsada» o bajaba su total y dejaba de contar
en las entradas del día en que se cobró, y no salía el día de la devolución
(sonda `revision-2026-10-29/sondas/ordenes-dinero-stock-6.sql`): el gemelo de
F-198. Ahora la entrada queda en su día y la devolución sale en el suyo. El
10 % de servicio nunca entró como ingreso del restaurante (se le debe al
personal), así que tampoco sale con la devolución. Caso (`verificar-finanzas.sql`
§17): A (15 + 1,50 de servicio) y B (2 × 15 + 3) cobrados ayer → entradas de
ayer 45,00; hoy A se devuelve entero (16,50) y a B se le quita un plato
(16,50) → ayer sigue en 45,00 y hoy salen 15,00 + 15,00.

**La nómina en el flujo es una estimación (D73, F-283).** Sale el neto a
pagar de cada nómina cerrada en RRHH el último día de su mes (la fecha del
asiento de `acct_payroll_target`). El pago real, el aporte al IESS y las
retenciones no se registran todavía (F-216): cuando se registren, el flujo
los tomará en su fecha. Caso (§18): la nómina cerrada de junio con neto
724,40 → salidas del 30-jun +724,40; una aprobada sin cerrar no sale.

Y además:

```
por cobrar           = Σ (total − el 10 % de servicio − lo que pagó el anticipo) de los pedidos no cancelados sin cobrar
por pagar a 30 días  = Σ gastos que vencen en los próximos 30 días + motorizados sin pagar
ritmo diario         = promedio de (neto + gastos del restaurante) de los últimos 28 días del rango
                       (o de los que tenga: trend_days)
saldo proyectado     = ritmo diario × 30 + por cobrar − por pagar
```

**El saldo proyectado no cuenta dos veces los gastos (D119).** Hasta el 4-nov
el ritmo era el promedio del neto, que ya resta los gastos del restaurante
día por día, y después se restaba otra vez «por pagar a 30 días», que son esos
mismos gastos de los 30 días siguientes. Con un solo gasto de 100 al mes y sin
ventas, el saldo proyectado daba −196,90 (−3,24 × 30 − 99,57) cuando lo que
sale en 30 días es 99,57. Los gastos tienen fecha conocida y van enteros en el
por pagar; el ritmo lleva lo demás (lo cobrado, las compras, los motorizados,
las devoluciones y la nómina). Caso (§21d, junio de 2025): del 3 al 30-jun
entran 51,50 y salen 55,00 de compras y 2,00 del motorizado → ritmo −0,20 al
día (antes −10,20, con el arriendo). Con un rango más corto que 28 días, el
ritmo promedia los días que hay y la pantalla lo dice.

**Los gastos del mes suman lo de Resultados (D119).** Cada día de un gasto
prorrateado se redondeaba por su lado: 100 al mes daba 3,33 × 30 = 99,90 en
noviembre y 3,23 × 31 = 100,13 en octubre. Ahora el día lleva lo acumulado del
gasto en su mes hasta ese día menos lo acumulado hasta el anterior, y el mes
da 100,00 (§21c).

Caso (junio): el 10, cobro de 20,00 en efectivo y 10,00 de arriendo
prorrateado → neto 10,00; el 12, 11,50 por transferencia y el motorizado
pagado (2,00) más el arriendo del día → neto −0,50. Entradas del mes 51,50;
salidas 377,00 (compras 75,00 + arriendo 300,00 + motorizado 2,00).

Caso de una reserva (B6.7): la mitad de 22,50 (11,25) por transferencia se
verifica el día 3 → entradas del 3: 11,25 (`advances` 11,25). El día 5 se
cobra en efectivo la cuenta de Luis (2,00, con 1,00 pagado por el anticipo) →
entradas del 5: 1,00. La cuenta de Ana (20,50, con 10,25 del anticipo) queda
por cobrar en 10,25. Un anticipo devuelto (B11.5, F-198) no se borra: entra el día que se
verificó y sale el día que se autorizó la devolución (`refunds`, columna «Devoluciones»).

Desde F-136, lo cobrado de un pedido entra **sin** el 10 % de servicio (se le
debe al personal): `total − service_charge − lo que pagó el anticipo`.
**«Cobrado hoy» de la cabecera de Órdenes** (D50, F-260, `orders_kpis`) es
este mismo cálculo para el día de hoy **más** el 10 % de esos cobros, que la
caja sí recibe (desde D73, el 10 % que entró con el cobro:
`order_service_collected`, el de hoy más el de cada plato quitado después):

```
Cobrado hoy (Órdenes) = entradas de hoy + Σ servicio de lo cobrado hoy
```

`verificar-finanzas.sql` §13 y §17 lo comprueban con `service_collected_today`.

## 5. Presupuesto vs real y punto de equilibrio (`finance_budget_report`)

El presupuesto del mes se guarda por rubro (ventas netas, costo de ventas,
gastos, compras no inventariadas, motorizados, mermas). El real es el del
estado de resultados; el desvío es `real − presupuesto` y su % sobre el
presupuesto.

```
costos del mes        = gastos del restaurante + compras no inventariadas + motorizados
                        + pérdidas (mermas + cortesías + ajustes; F-213)
                        + nómina + depreciación (F-212)
margen bruto %        = (ventas netas − costo de ventas) / ventas netas
venta neta necesaria  = costos del mes / margen bruto %
precio unitario medio = ingreso de las líneas / unidades vendidas        (con IVA, como la carta)
parte sin IVA         = ventas netas / ventas (con IVA)                   (la del estado de resultados)
platos necesarios     = ⌈venta neta necesaria / (precio unitario medio × parte sin IVA)⌉   (F-209)
```

Caso (IVA general del 15 %): costos del mes 300 + 25 + 2 + la merma de 1,25 =
328,25; margen bruto 32,27 / 44,77 = 72,08 %; venta neta necesaria
328,25 / 0,7208 = **455,40**; el plato de 10,00 vale 8,69 sin IVA
(10 × 44,77 / 51,50), así que hacen falta **53 platos**. Hasta el 27-oct el
cálculo dejaba fuera la merma y dividía para el precio con IVA: 453,67 y 46
platos, que a ese precio no cubrían los costos.

## 6. Proyección con estacionalidad (`finance_projection`)

```
corte              = hoy (o el último día del mes si ya cerró)
real               = Σ ventas del mes hasta el corte (sin el 10 % de servicio, F-210)
patrón             = por cada día de la semana, promedio y desviación típica de las
                     ventas diarias de las 8 semanas anteriores al corte (56 días, con los días en 0)
proyección         = real + Σ (promedio del día de la semana de cada día que falta)
banda              = proyección ± Σ (desviación del día de la semana de cada día que falta)
```

Un mes cerrado se proyecta a sí mismo (faltan 0 días). Desde D111 (lote 4,
migración `20261103124000`) es la única proyección al cierre: trae también la
cifra sin IVA, con el IVA de cada día de `finance_vat_between` (la regla de
`daily_points` y de Resultados), y la meta del Resumen usa esa (`docs/05`):

```
real sin IVA       = real − IVA incluido en el mes hasta el corte
patrón sin IVA     = por cada día de la semana, el promedio de (ventas − IVA) de las 8 semanas
proyección sin IVA = real sin IVA + Σ (promedio sin IVA del día de la semana de cada día que falta)
```

Caso (IVA general, junio de 2025 cerrado, `verificar-finanzas.sql` §19): real
51,50 con IVA y 44,77 sin IVA (51,50 − 6,73), las ventas netas de Resultados.

## 7. El hogar (`finance_household`)

Por mes: gastos del hogar prorrateados + compras del hogar = hogar total;
`queda después del hogar = resultado operativo del restaurante − hogar
total`. El hogar nunca resta de la utilidad del negocio (ETI-07); esta
pantalla solo muestra cuánto queda después de cubrirlo. Caso: casa 200 +
compra 15 = 215; queda −295,98 − 215 = −510,98.

## 8. Producción posible (`inventory_production_possible`, D48)

Lo que se vendería con el stock de hoy siguiendo la mezcla de ventas de las
últimas N semanas (8 por defecto; de 1 a 12), sin IVA. Vive en Inventario →
Producción posible y la usa la tarjeta del Resumen. Cada **opción** es un
plato con su variante y si fue en combo; su peso, las porciones vendidas
hasta ayer (sin ventas, 1 por plato); lo que pide de cada insumo,
`recipe_lines_for`. Una opción que hoy no alcanza para una porción entera no
entra.

```
reparto(o)   = peso(o) / Σ peso                 (de las opciones que todavía se pueden preparar)
c(i)         = Σ reparto(o) × pide(o, i)          (lo que pide una porción de la mezcla)
t            = min queda(i) / c(i)                (porciones de la mezcla hasta que se acaba el primero)
x(o)        += t × reparto(o)
queda(i)    −= t × c(i)
```

Se repite sin las opciones que usan el insumo que se acabó, hasta que no
queda ninguna. Al final, cada opción a porciones enteras sin pasar del stock:
el entero de abajo de x(o) y, de la mayor fracción a la menor, una más si lo
que queda alcanza. Venta = Σ porciones × precio de la carta / (1 + tarifa de
`sri_tax_rate` / 100). «Si solo ese plato» = min ⌊stock(i) / pide(i)⌋ con la
receta del plato (lo de «Agotado»). Días hasta que se acaba el primero = t de
la primera vuelta × 7 × N / porciones vendidas de las opciones que entran.

**Caso de libro** (`verificar-produccion-posible.sql` §1): i1 = 10 e i2 = 3;
Rack pide 2 de i1 y 1 de i2 y vale 5,00; Hamburguesa pide 4 de i1, con
variantes de 4,00 y 6,00 (sin variante, el promedio: 5,00). Sin ventas, partes
iguales; tarifa 0 %:

| Paso | Cuenta | Resultado |
| --- | --- | --- |
| Lo que pide la mezcla | c(i1) = ½ × 2 + ½ × 4; c(i2) = ½ × 1 | 3 y 0,5 |
| Hasta que se acaba el primero | min(10 / 3; 3 / 0,5) | 3,33 porciones (se acaba i1) |
| Por opción | 3,33 × ½ | 1,67 Rack y 1,67 Hamburguesas |
| Entero de abajo | 1 y 1; queda i1 = 10 − 2 − 4 | i1 = 4 |
| Una más (empatan en 0,67: por nombre) | Hamburguesa pide 4 ≤ 4, entra; Rack pide 2 > 0, no | 1 Rack y 2 Hamburguesas |
| Venta | 1 × 5,00 + 2 × 5,00 | **15,00** |

«Si solo»: Rack min(10 / 2; 3 / 1) = 3 y Hamburguesa 10 / 4 = 2; su suma
(3 × 5 + 2 × 5 = 25) era la cifra de antes, y lo mejor posible es 20 (3 Rack y
1 Hamburguesa usan los 10 de i1). Con ventas 3 Rack : 1 Hamburguesa (§2):
c(i1) = 0,75 × 2 + 0,25 × 4 = 2,5 y c(i2) = 0,75; los dos alcanzan 4: 3 Rack y
1 Hamburguesa, **20,00**, y 4 × 7 × 8 / 4 = **56 días**. Cuando un insumo se
acaba, los platos que no lo usan siguen (§1b): A pide 1 de a1 (hay 1) y B 1
de b1 (hay 10); la primera vuelta vende 1 A y 1 B y acaba a1, la segunda los
otros 9 B: 1 A y 10 B.

## 9. Cuándo vendo (`finance_sales_heatmap`, D49)

Los ingresos del Resumen y del Diario (`daily_points.revenue`: lo que pagó el
cliente, con el IVA incluido y sin el 10 % de servicio) repartidos por día de
la semana y hora de Quito. Vive en Finanzas → Cuándo vendo. No son las
«Ventas sin IVA» con que el Resumen calcula la utilidad, el margen y la meta
desde D72 (`revenue − vat`); con ventas al 0 % de IVA las dos coinciden.

```
celda(d, h)  = Σ order_net_sale de los pedidos no cancelados cuya order_sale_at,
               en hora de Quito, cae en el día de la semana d y la hora h
               (order_net_sale = total − service_charge; order_sale_at = la hora
               reservada en una reserva, si no la del pedido)
pedidos      = cuántos pedidos son
ticket       = celda / pedidos
semanas(d)   = cuántos días del rango son día d
por semana   = celda / semanas(d)
Σ celdas     = Σ daily_points.revenue del rango   (la invariante)
```

El eje de horas va de la menor hora de apertura a la mayor de cierre de los
días abiertos del horario (un cierre pasada la medianoche llega a las 23; sin
horario, de 0 a 23) y se ensancha si hubo ventas fuera. Por omisión, los
últimos 56 días incluido hoy, para que cada día de la semana caiga 8 veces.

El **calendario del mes** no tiene fórmula propia: cada día es
`daily_points.revenue` y `orders_count` de ese día (la cifra del Diario); la
intensidad es el día frente al mejor del mes, y «Ingresos del mes» es la suma
de esos días, redondeada al centavo.

**Caso de libro** (`verificar-finanzas-calor.sql` §1), junio de 2025, que empieza
en domingo:

| Pedido | Cuenta | Celda |
| --- | --- | --- |
| Dos en el local de 22,00 con 2,00 de servicio, martes 10 a las 12:30 y 12:45 | (22,00 − 2,00) × 2 = 40,00 en 2 pedidos; ticket 20,00; junio tiene 4 martes | martes 12 h: **40,00**, **10,00 por semana** |
| A domicilio de 11,50 (1,50 de envío), viernes 13 a las 23:30 de Quito | 11,50 − 0; en UTC ya es el sábado 14 a las 04:30, pero cuenta la hora de Quito; 4 viernes | viernes 23 h: **11,50**, **2,88 por semana** (fuera del horario de 12 a 22, y sale igual) |
| Reserva de 30,00 creada el sábado 28 para el jueves 3 de julio a las 20:00 | cuenta a la hora reservada (F-211) | nada en junio; en julio, jueves 20 h: 30,00 (julio tiene 5 jueves: 6,00 por semana) |
| Cancelado de 100,00 | no es una venta | nada |

Junio: 51,50 en 3 pedidos, lo mismo que `daily_points` del mes; con julio,
81,50.

## 10. Dónde se prueba cada fórmula

| Fórmula | Prueba |
| --- | --- |
| Costo promedio, ventas, devoluciones, mermas, ajustes, saldo = Σ movimientos | `scripts/sql/verificar-inventario.sql` §1–§2 |
| Costo de ventas del día en los libros (método perpetuo) | `scripts/sql/verificar-inventario.sql` §3 |
| Estado de resultados línea por línea, IVA incluido | `scripts/sql/verificar-finanzas.sql` §1 |
| Margen por plato | `scripts/sql/verificar-finanzas.sql` §2 |
| Flujo de caja, por cobrar y por pagar | `scripts/sql/verificar-finanzas.sql` §3 |
| Presupuesto vs real y punto de equilibrio | `scripts/sql/verificar-finanzas.sql` §4 |
| Proyección (mes cerrado y mes futuro) | `scripts/sql/verificar-finanzas.sql` §5 |
| Hogar y permisos | `scripts/sql/verificar-finanzas.sql` §6–§7 |
| La cabecera de Órdenes (D50): «Ventas de hoy» = `daily_points`, «Cobrado hoy» − el 10 % = entradas del flujo | `scripts/sql/verificar-finanzas.sql` §13 y `tests/e2e/ordenes.spec.ts` |
| `daily_points` (D71, D72): lo cobrado con el anticipo de las cuentas sin cobrar, el IVA con la regla de la factura y la nómina del mes por día, solo para Finanzas | `scripts/sql/verificar-finanzas.sql` §14–§16 |
| Lo devuelto de un pedido sale el día que sale, sin el 10 %, y la entrada no se borra; «Cobrado hoy» − el 10 % sigue siendo el flujo (D73) | `scripts/sql/verificar-finanzas.sql` §17 y `scripts/sql/verificar-sembrador-finanzas.sql` §2a |
| La nómina cerrada en el flujo y «Salidas y utilidades» en Resultados (D73) | `scripts/sql/verificar-finanzas.sql` §18 |
| D119: el IVA del envío con turismo es el de la factura; el costo de una venta devuelta sale del mes de la venta (al costo de la venta; lo que volvió de más, en el mes de la devolución); los gastos del mes en el flujo son los de Resultados; el saldo proyectado no resta dos veces los gastos | `scripts/sql/verificar-finanzas.sql` §21a–§21d y §21f |
| D119: lo devuelto en Pérdidas va sin el 10 % de servicio, como el flujo | `scripts/sql/verificar-perdidas-reporte.sql` §4 |
| D119: Platos sin IVA (margen, su % y contribución), y lo vendido sin IVA cuadra con las ventas netas de Resultados | `scripts/sql/verificar-finanzas.sql` §2 y §21e |
| Producción posible (D48): la mezcla, el agotamiento, el redondeo sin pasar del stock y el precio sin IVA | `scripts/sql/verificar-produccion-posible.sql` §1–§7 y `tests/unit/produccion-posible.test.ts` |
| Cuándo vendo (D49): la celda por la hora de Quito, la reserva a la hora reservada, Σ celdas = `daily_points`, los filtros, el eje del horario y quién lo lee | `scripts/sql/verificar-finanzas-calor.sql` §1–§4 |
| Cuándo vendo en la pantalla: el eje que se ensancha, la intensidad, el mejor momento, los filtros de la dirección y el CSV | `tests/unit/finanzas-calor.test.ts` y `tests/e2e/finanzas-calor.spec.ts` |
| El calendario del mes: las semanas desde el lunes, la intensidad, el mejor día y una respuesta incompleta de `daily_points` como fallo | `tests/unit/finanzas-calendario.test.ts` y la segunda prueba de `tests/e2e/finanzas-calor.spec.ts` |
| Las mismas fórmulas con seis semanas de operación sembrada (resultados, flujo día por día, por cobrar, margen sin «sin receta», pérdidas, presupuesto) | `scripts/sql/verificar-sembrador-finanzas.sql` (B5) |
| Lo puro de las pantallas (rangos, CSV, equilibrio) | `tests/unit/finanzas-avanzadas.test.ts`, `tests/unit/inventario-movimientos.test.ts` |
| Los CSV de Finanzas e Inventario con la coma decimal: los montos con dos decimales y las cantidades y los costos unitarios con los de la base (D99, F-300) | `tests/unit/csv-coma-decimal.test.ts` |
| Las pantallas | `tests/e2e/finanzas-avanzadas.spec.ts`, `tests/e2e/rutas-panel.spec.ts` |
