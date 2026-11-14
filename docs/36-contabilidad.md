# 36 · Contabilidad: el libro diario de partida doble (G16, DR35)

> Estado: **G16a y G16b hechos** (2026-10-13). G16a es el núcleo: plan de
> cuentas, asientos manuales, cuatro ojos, cierre de meses, libro diario,
> mayor y balance de comprobación. G16b son los asientos automáticos de
> ventas, caja, compras, gastos, envíos, nómina, salidas y utilidades; la
> simulación; los estados financieros; las conciliaciones y el cierre del
> ejercicio. Decisión: D41 de `docs/09`. Pedido: R43 de `docs/21`.

## 1. Qué es y qué no es

- **Es** el libro diario del negocio, con asientos de partida doble, por RUC
  (cada entidad legal lleva sus libros) y con líneas por sucursal. De él
  salen el mayor de cada cuenta, el balance de comprobación y los estados
  financieros.
- **No es** Finanzas (`docs/05`): Finanzas es una vista de gestión (ingresos
  por fecha del pedido, con lo no cobrado). Los libros cuentan lo cobrado,
  sin IVA, con su fecha contable. La conciliación entre los dos está en
  Contabilidad → Conciliaciones.
- **No reemplaza al contador:** el plan de cuentas sembrado es provisional, y
  las políticas contables (método de inventario, cuándo se reconoce el
  ingreso, el redondeo) las decide él (preguntas 46 a 50 de `docs/25` §8).
  La fecha de inicio y el método de inventario no cambian después del primer
  asiento aprobado (D70, F-280): el costo de ventas de cada día lee el método
  de hoy, así que cambiarlo revertiría lo aprobado; si el contador lo
  necesita, se cambia al empezar un ejercicio con un asiento de ajuste.
- **Las cuentas del sistema:** un rol retirado (`ledger_roles.retired_at`,
  D70, F-290) no se exige para generar ni se ofrece; hoy, `tips_payable`
  (2.1.13 «Propinas y 10 % por distribuir»), que ningún asiento usa desde que
  el 10 % va a 2.1.17 (F-136). La cuenta 2.1.13 sigue activa: unirla a 2.1.17
  o desactivarla lo decide el contador.
- **El hogar nunca entra** (`scope = 'hogar'`, regla E5 de `docs/00`).
- Es un módulo vendible: `module_contabilidad`, apagado por defecto.

## 2. Las piezas

| Pieza | Qué guarda | Quién la cambia |
| --- | --- | --- |
| `ledger_roles` | El catálogo fijo de roles del sistema (caja, ventas con IVA, IESS por pagar…), el mismo para todos los negocios | Solo las migraciones |
| `ledger_accounts` | El plan de cuentas del negocio, en árbol; solo las hojas reciben movimientos | `accounting.manage` |
| `ledger_role_accounts` | La cuenta de cada rol en este negocio (del tipo que pide el rol) | `accounting.manage` |
| `accounting_settings` | Desde cuándo se llevan los libros, el método de inventario, si el plan está validado y lo que dejó la última generación | El dueño; la generación |
| `accounting_periods` | Los meses cerrados de cada RUC | `accounting.close` |
| `journal_entries` y `journal_lines` | Los asientos y sus líneas | Por RPC: borradores con `manage`, aprobar con `approve`; los automáticos, su generador |
| `journal_counters` | El último número del ejercicio | Al cerrar un mes |
| `journal_source_postings` | El puente entre lo que pasó y su asiento: cada revisión de un origen con sus líneas y una foto sin datos personales | Los generadores (G16b) |
| `journal_source_accounts` | La cuenta elegida para un gasto fijo, un movimiento de caja o una compra | `accounting.manage` (Plan de cuentas → Clasificar) |

Los asientos automáticos nunca usan códigos de cuenta: usan roles, y cada
negocio asigna el rol a su cuenta. Así el contador puede rehacer el plan sin
tocar el código. Las líneas guardan el rol y la cuenta.

## 3. Invariantes (lo que la base garantiza)

1. **Partida doble:** cada línea va al debe o al haber, nunca a los dos
   (`check`); un asiento aprobado tiene al menos dos líneas y el debe es
   igual al haber.
2. **Lo aprobado no cambia** (regla B14 de `docs/00`): ni el asiento, ni sus
   líneas, ni su puente con el origen; tampoco como `postgres`, y los libros
   no se vacían de golpe: `journal_entries`, `journal_lines`,
   `journal_source_postings`, `journal_source_accounts`, `journal_counters` y
   `accounting_periods` rechazan TRUNCATE (`acct_no_truncate`, D70, F-289),
   como la nómina y las declaraciones. Las únicas
   excepciones son el número (al cerrar o reabrir el mes) y quién lo
   revierte, cada una con su bandera de la transacción
   (`ojo.acct_numbering`, `ojo.acct_reversal`). Una corrección es otro
   asiento: la reversión de un manual o el asiento de diferencia de un
   automático.
3. **Cuatro ojos:** un asiento manual (o una reversión) lo aprueba otra
   persona que quien lo armó o lo cambió; el dueño puede aprobar lo suyo
   (como «nadie revisa su propio turno, salvo el dueño», G05). Un automático
   lo aprueba cualquiera con `accounting.approve`, de a uno o de a varios.
4. **Meses:** se aprueba solo dentro de un mes abierto y desde el inicio de
   los libros. Antes de cerrar un mes, lo que pasó en él se pasa a
   borradores (`acct_before_close`, por tandas de 150 hasta el final, con un
   tope de 20 tandas: F-79); si un origen no se pudo pasar o el mes tiene
   más de 3 000, no cierra y lo dice. Un mes se cierra cuando terminó, en orden, sin borradores y
   sin saldo en las cuentas «por clasificar», con su nómina cerrada y sus salidas aprobadas o
   canceladas (D102, F-282: si no, su asiento nacería en el mes siguiente). Diciembre, además, con
   las utilidades del ejercicio aprobadas (si el RUC lleva contabilidad ese ejercicio y tuvo
   nóminas en el año) y sin saldo en ninguna cuenta de resultados al 31 de diciembre: el cierre del
   ejercicio completo (D102, F-281). Al cerrar, sus asientos
   reciben números correlativos del ejercicio, sin huecos (en orden de
   fecha, la apertura primero y el cierre al final). Solo el último mes
   cerrado se reabre, con motivo; sus números se borran y se vuelven a dar
   al cerrar.
5. **El plan de cuentas:** una cuenta madre no recibe movimientos; el tipo de
   una cuenta con movimientos no cambia; una cuenta con saldo o asignada a
   un rol no se desactiva; un rol solo va a una cuenta de su tipo, activa y
   hoja.
6. **Quién lee:** con `accounting.view` para todo el negocio (D31), el
   acuerdo de confidencialidad (la nómina por sucursal deja ver un sueldo,
   LOPDP art. 47.10) y el módulo encendido; por REST no se escribe nada.
7. **Sin datos personales** en los asientos automáticos (el pedido se nombra
   por su código corto; la nómina, por sucursal y concepto); en los
   manuales, el editor lo recuerda.
8. **Reproducible:** cada asiento automático se puede rehacer desde su
   origen (lo que debería haber menos lo ya aprobado), y generar dos veces
   deja lo mismo.

## 4. El flujo

```mermaid
stateDiagram-v2
  [*] --> Borrador: se arma (manual) o lo genera su origen (automático)
  Borrador --> Borrador: se cambia (manual) o se regenera (automático)
  Borrador --> [*]: se borra (solo manual) o su origen ya no deja nada
  Borrador --> Aprobado: otra persona lo aprueba (el dueño, también lo suyo)
  Aprobado --> Numerado: se cierra el mes (diciembre, con el cierre del ejercicio completo)
  Numerado --> Aprobado: se reabre el último mes cerrado (con motivo)
  Aprobado --> Aprobado: se revierte con otro asiento (manual) o nace su asiento de diferencia (automático)
```

1. El dueño pone la fecha de inicio (Contabilidad → Periodos) y el asiento
   de apertura con los saldos con que empiezan los libros.
2. Cada madrugada (pg_cron `accounting-daily`, 04:15 de Quito) y cuando
   alguien pulsa «Generar borradores», el sistema pasa a borradores lo que
   pasó desde la última corrida. «Generar» va por tandas de 150 orígenes
   (en producción cada consulta del panel se corta a los 8 s) y el panel
   sigue llamando hasta terminar el rango. «Simular» muestra cómo quedarían
   sin escribir nada, hasta un mes y una tanda (sirve también antes de
   poner la fecha de inicio).
3. Contabilidad clasifica lo que lo necesita (gastos fijos, movimientos de
   caja, compras que no son de alimentos) y aprueba los borradores.
4. Cada mes se cierra cuando terminó y no tiene pendientes (también la
   nómina y las salidas del mes). Al final del año, el cierre del ejercicio
   lleva las cuentas de resultados al resultado del ejercicio (3.3); si
   después se aprueba algo más de diciembre, se vuelve a armar y nace un
   complemento solo con lo que faltaba (D102). Diciembre cierra al final:
   aprobar todo diciembre → utilidades (si tocan) → cierre del ejercicio →
   cerrar diciembre.

## 5. Los asientos automáticos (G16b)

Un solo motor para todos los orígenes (`acct_sync_source`): cada origen dice
lo que **debería** haber en los libros (sus líneas por rol, sucursal y caja);
el motor lo compara con lo ya **aprobado** de ese origen y deja la diferencia
en un borrador. Lo pendiente se recalcula siempre; lo aprobado nunca se toca.

- **Un cambio después de aprobar** (un reembolso, otra forma de pago, un
  pedido cancelado o borrado) nace como asiento nuevo el día del cambio (o
  el primer día abierto si ese mes ya cerró). Todo origen que no puede ir a
  su fecha, porque su mes ya cerró o es anterior al inicio de los libros,
  nace el primer día abierto y lo dice en los avisos del asiento (D102,
  F-282). Un pedido borrado se revierte
  con lo guardado en el puente (sin FK a los orígenes, D16).
- **Una reclasificación** (elegir otra cuenta para un gasto ya aprobado) nace
  con la fecha del hecho original: corrige cómo se registró, no cuándo pasó.
- Los borradores se agrupan por familia, sucursal y día (las ventas de un
  día y una sucursal son un asiento); la nómina, por nómina y RUC; una
  salida o las utilidades, cada una la suya.

| Origen | Cuándo | Al debe | Al haber |
| --- | --- | --- | --- |
| Venta cobrada (`orders`) | el día del cobro | la forma de pago: Caja (si el turno la espera, como `cash_expected`), Bancos, Tarjetas por cobrar o Cobros por identificar, por el total menos lo que ya pagó el anticipo de la reserva; y Anticipos de clientes (2.1.16) por ese anticipo | Ventas por tarifa (general, 0 %, no objeto o exentas), Ingresos por entrega, IVA en ventas y Servicio por distribuir al personal (2.1.17) por el 10 % (F-136); el centavo de redondeo a su cuenta |
| Reserva cobrada y sin entregar (R4, 21-oct) | el día del cobro | la forma de pago | Anticipos de clientes (`customer_advances`): no hay venta ni IVA hasta que se consume. Al entregarla, el día del cambio, pasa a Ventas e IVA |
| Cobrada y cancelada | el día del cambio | la forma de pago, por el total menos el anticipo aplicado | Valores por devolver a clientes, por lo mismo: el anticipo sigue en Anticipos de clientes (2.1.16) y lo mueven la devolución o lo retenido de la reserva (D69, F-292) |
| Reembolsada | el día del cambio | la reversión de la venta (o, si su turno ya se contó, Valores por devolver: el dinero sale por la caja) | |
| Plato quitado con devolución (P6a, 21-oct) | el día del cambio | baja la venta del pedido; si el efectivo salió de otro turno, entra lo cobrado y «Valores por devolver» lo salda | |
| F-24 · devuelto con factura autorizada en producción | el día del cambio | la venta y el IVA se quedan como se declararon (menos sus notas de crédito autorizadas); lo devuelto sin nota va a «Cortesías y pérdidas de servicio» (consumidor final) o a «Devoluciones en ventas» (con datos, mientras la nota no se autoriza) | |
| Movimiento de caja | el día del movimiento | entrada: Caja; salida: la cuenta elegida o «por clasificar»; retiro: Efectivo por depositar; devolución: Valores por devolver | Caja (o la cuenta elegida, en una entrada) |
| Cierre de turno | el día del cierre | faltante: Faltantes de caja | sobrante: Sobrantes de caja; contra Caja |
| Compra del restaurante | el día de la compra | Costo de alimentos (periódico) o Inventario (perpetuo, si sumó al stock); o la cuenta elegida — desde D117, en la sucursal de la compra y en su entidad. **Desde D120 (4-nov),** una compra ligada a un insumo que no sumó al stock («Sumar automáticamente al inventario» desmarcada, o anterior a H05) va al costo de alimentos, como en Finanzas («Compras no inventariadas»): antes iba a Inventario y se quedaba ahí, porque el costo de ventas del día solo saca lo que salió del stock | Compras por conciliar |
| Costo de ventas del día (`inventory_day`, H34) | el día de las salidas | Costo de alimentos: ventas y mermas de cocina menos devoluciones y ajustes hacia arriba, al costo promedio de cada movimiento. **Desde R5 (21-oct), la merma de un pedido** (anulado, o el plato rehecho de P5) **y las cortesías** (P5) van a «Cortesías y pérdidas de servicio» (`service_losses`, cuenta 5.3.05 o la que elija el dueño). **Desde D116 (4-nov),** lo de un pedido va a la línea de la sucursal del pedido. **Desde D117 (4-nov),** cada sucursal lleva su stock: hay un asiento por día y por entidad legal (el de la principal con el id de siempre, la fecha; el de otra, `fecha:entidad`); lo de un pedido va a la sucursal del pedido si es de la misma entidad que la del movimiento y, si no (o sin pedido), a la del movimiento; los traslados entre sucursales no son costo | Inventario de alimentos, de cada sucursal del movimiento (un traslado lo saca del origen y lo pone en el destino: suma 0) — solo con el método perpetuo; con el periódico no se genera |
| Gasto fijo del mes | el último día del mes | la cuenta elegida o Gastos por clasificar | Gastos por pagar |
| Gasto fijo anulado («fue un error», D70, F-284) | el día de la anulación (o el primer día abierto) | Gastos por pagar: se revierte lo que ya estaba aprobado, como la compra anulada | la cuenta del gasto (o Gastos por clasificar) |
| Motorizado despachado | el día del despacho | Envíos a domicilio | Motorizados por pagar (pagarle sale por la caja o el banco) |
| Nómina cerrada (G12) | el último día del mes (su mes no cierra sin ella: D102) | sueldos (sin los días de vacaciones gozadas), aporte patronal, IECE y SECAP, décimos, fondos de reserva y la provisión de vacaciones del mes (el costo del empleador, el gasto del mes; D68). Lo gozado sale de la Provisión de vacaciones (2.1.11). En el mes del pago de un décimo acumulado, Décimo tercero o Décimo cuarto por pagar (2.1.09, 2.1.10) por lo provisionado en el periodo; la diferencia con lo pagado (el décimo del mes, los centavos o el alza del SBU) es el gasto del mes (F-278) | sueldos por pagar, IESS por pagar, retenciones del IR, anticipos, descuentos, las multas a «Multas del reglamento interno» (4.2.03, otros ingresos), los faltantes de caja descontados a «Faltantes de caja» (5.3.03), la provisión de vacaciones y, los demás meses, las provisiones de los décimos |
| Salida aprobada (G13) | el día de la salida (su mes no cierra con ella en borrador o revisada: D102) | cada décimo de su provisión por lo provisionado en los meses que paga la liquidación, y las vacaciones por lo que la persona provisionó menos lo que gozó (nóminas cerradas de su RUC); la diferencia con lo pagado, al gasto (5.2.04, 5.2.05, 5.2.07; D68); indemnizaciones y desahucio (gasto) | descuentos por pagar y lo neto a la persona |
| Utilidades aprobadas (G13) | el 31 de diciembre (diciembre no cierra sin ellas si el RUC lleva contabilidad y tuvo nóminas: D102) | participación de trabajadores y compensación del salario digno | participación por pagar |
| Pago de una reserva (6.1 B, `reservation_payment`) | el día que se verifica (o el de su registro) | la forma de pago: Caja, Bancos, Tarjetas por cobrar o Cobros por identificar | Anticipos de clientes (2.1.16) |
| Devolución del anticipo (B11.5, `reservation_refund`) | el día que se decide | Anticipos de clientes | Bancos (por transferencia) o Valores por devolver a clientes (2.1.14) |
| Anticipo retenido: el cliente no llegó (B11.5, `reservation_retained`) | el día que se retiene | Anticipos de clientes | Anticipos retenidos de reservas (4.2.04, otros ingresos) |
| Depreciación de un mes cerrado (G15b, `depreciation_period`) | el último día del mes | Gasto de depreciación (5.4.01, en su grupo 5.4 desde D104; lo contable; lo que el SRI no deduce va a la conciliación tributaria, no al libro) | Depreciación acumulada |
| Baja de un bien (G15b, `asset_event`) | el día de la baja | lo cobrado por la venta (la cuenta elegida o Cobros por identificar), la depreciación acumulada y la pérdida, si la hay | el costo del bien y la ganancia, si la hay |
| Impuesto diferido del ejercicio (G15b, `asset_event`; provisional hasta que el contador lo confirme) | el 31 de diciembre | Activo por impuesto diferido (lo generado menos lo revertido) y el gasto por lo revertido | Ingreso por impuesto diferido (lo generado) |

Reglas que valen para todos:

- **El IVA de una venta** sale de la misma función que la factura
  (`order_tax_lines`, regla C2: precio sin IVA con 6 decimales, base e IVA
  por línea a 2); con una factura autorizada en producción, de la factura
  (los libros = lo declarado). Los casos de libro: 2 × 8,50 en efectivo →
  Caja 17,00 / Ventas 14,78 / IVA 2,22; el mismo pedido un día de turismo al
  8 % → 15,74 / 1,26; 3,10 por transferencia → Bancos 3,10 + Redondeo 0,01 /
  Ventas 2,70 + IVA 0,41; 11,50 + 1,00 de envío → Caja 12,50 / Ventas 10,00 +
  Entrega 0,87 + IVA 1,63.
- **La caja** sigue la regla de `cash_expected`: con todo aprobado, la cuenta
  Caja es lo contado (fondo 50, venta 11,50, salida 5,00 sin clasificar,
  contado 55,00 → faltante 1,50; Caja = 55,00).
- **Un gasto fijo** se devenga con el gemelo SQL de `amountOnDay`
  (`expense_amount_between`; la prueba gemela de Vitest los mantiene
  iguales); aprobado, su monto queda congelado aunque se edite la plantilla.
- **La nómina** cuadra al centavo con el costo del empleador de cada rol
  (mesero 777,27; SBU con décimos acumulados 681,13; con décimos mensuales
  556,94 por pagar; con 15 días de vacaciones gozadas 440,13); si no cuadra,
  G12 cambió y el asiento no se arma. El costo del empleador es el gasto del
  mes (NIC 19, D68): G12 lo escribe en el rol y
  `payroll_slip_month_costs` (D54), la misma función que usa el rol general
  de RRHH, lo suma. El mes del pago de un acumulado, el rol trae lo pagado y
  su liquidación (lo pagado − lo provisionado: 40,13 en el noviembre del SBU),
  que es el gasto; lo provisionado sale de 2.1.09 o 2.1.10, que vuelven a
  cero por persona y periodo.
- **Lo que no se pudo pasar** (un origen que falla) queda en la lista de
  errores del Resumen y no deja cerrar su mes.

## 6. Los reportes y las conciliaciones

- **Libro diario:** lo aprobado de un RUC en un rango, en orden; numerado en
  los meses cerrados y «provisional» en los abiertos. Imprimir y CSV.
- **Mayor:** una cuenta con su saldo inicial, cada movimiento con el saldo
  que va quedando y el final. Por sucursal si se pide.
- **Balance de comprobación:** por cuenta, el debe y el haber del rango y el
  saldo final deudor o acreedor; las sumas siempre son iguales.
- **Estados financieros (G16b):** el estado de resultados del rango y la
  situación financiera a su cierre, por sección del plan; Activo = Pasivo +
  Patrimonio + el resultado sin cerrar. En la situación financiera el activo
  y el pasivo van con sus categorías corriente y no corriente por separado y
  con nombre («Activo corriente», «Activo no corriente», «Pasivo corriente»,
  «Pasivo no corriente»), como pide la NIIF para las PYMES, Sección 4
  (párrafos 4.4 a 4.8); hasta el lote 4 el pasivo corriente salía como un
  segundo «Corriente» (`groupBySection` y `statementSectionKey`, en la
  pantalla y en la columna «Sección» del CSV). Imprimir y CSV; el CSV lleva las
  cuentas y los totales de los dos estados, con el resultado sin cerrar y la
  comprobación Pasivo + Patrimonio + resultado sin cerrar, que es igual al
  activo (F-287, `statementsCsvRows`).
- **Conciliaciones (G16b),** por mes; cada fila compara lo mismo de los dos
  lados y lo que no entra se dice debajo (D69, F-277): las ventas (el dinero
  —Caja, Bancos, Tarjetas por cobrar y Cobros por identificar— de los
  asientos de ventas y anticipos, sin la apertura, los retiros, los
  depósitos, los pagos ni los asientos manuales, frente a lo cobrado por
  pedidos y anticipos; aparte, lo devuelto por la caja en el mes a pedidos
  cobrados en otro turno y anticipos en efectivo, que lo cobrado ya resta y
  los libros sacan por los asientos de caja; y las ventas más IVA frente a
  los pedidos cobrados), la caja (Caja según los libros frente al último
  conteo de cada caja), el IVA (los libros frente a las facturas autorizadas
  menos las notas de crédito), la nómina (5.2.01 a 5.2.07 de los asientos de
  las nóminas frente al costo del empleador, que con D68 es el gasto del mes
  y cuadra al centavo con todo aprobado; aparte, los demás gastos de
  personal: salidas, utilidades, salario digno y lo clasificado a mano), los
  motorizados (lo por pagar frente a lo despachado sin pagar), Finanzas
  frente a Contabilidad (con lo no cobrado, el IVA y las tarifas de envío
  como explicación) y lo por clasificar. Nada se corrige ahí: se clasifica,
  se aprueba o se ajusta con un asiento. Lo cobrado se calcula con el estado
  de hoy de cada pedido: un pedido devuelto en un mes posterior al cobro deja
  la diferencia en el mes del cobro.
- El CSV usa «;» y la coma decimal (Excel en español); un texto que empieza
  como una fórmula (`=`, `+`, `-`, `@`) sale con «'» delante y se abre como
  texto, y los montos no cambian (S17, F-288). Desde D99 (F-300) es también
  el de los CSV de Finanzas y de Inventario, con los mismos ayudantes de
  `lib/csv-pure.ts` (`csvAmount` para los montos y `csvNumber` para las
  cantidades, los porcentajes y los costos unitarios, con los decimales de la
  base). Los de Marketing siguen con punto, y el archivo de Salarios en Línea
  del MDT lo lleva porque así lo pide su manual (`mdt-csv.ts`).
- **El rol general (D54)** no es de Contabilidad sino de RRHH → Nómina, y
  se baja con Contabilidad apagada: una fila por persona con sus rubros
  (55 columnas desde D68: la liquidación de cada décimo y las vacaciones
  gozadas), el gasto del mes de los décimos (el del asiento) y el costo del
  empleador, con el mismo formato de CSV; pide un motivo y queda en la
  bitácora (`payroll_run_export`, `docs/02`).

## 7. Lo que se le pregunta al contador

Ver las preguntas 46 a 50 de `docs/25` §8: el plan de cuentas y los roles, el
método de inventario, el reconocimiento del ingreso y el redondeo, los
casos especiales (faltantes de caja, multas, propinas, tarjetas) y las
formalidades del libro diario. Lo que hoy es DUDOSO: las formalidades
(Código de Comercio y el catálogo de la Superintendencia para sociedades) no
están investigadas en el repo. Desde D68 las provisiones se liquidan solas
contra su pasivo (el mes del pago de un acumulado y la salida); el contador
ajusta solo lo que el sistema no conoce: lo provisionado antes de los libros
(va en el asiento de apertura; si al gozar vacaciones viejas 2.1.11 queda
deudora, falta esa apertura), lo de otro RUC, y un periodo que RRHH declaró
pagado por fuera (el pago hecho afuera salda su provisión con un asiento
manual). Una salida se pasa a los libros con la nómina de su mes ya cerrada:
si esa nómina se cierra después, su provisión del mes queda en 2.1.09,
2.1.10 y 2.1.11. Las vacaciones se pagan hoy a sueldo × días / 30; pagarlas
a 1/24 de lo ganado (F-200) lo decide el contador.

**Varias sucursales (D116 y D117).** Los gastos fijos no tienen sucursal:
van a la principal y a su entidad. Desde D117 cada sucursal lleva su stock y
su costo promedio: la compra entra a su sucursal y se asienta en su entidad,
y el costo de ventas de cada día va por entidad y por sucursal (el inventario
sale de la sucursal donde salió). Una sucursal de **otro RUC** compra y vende
con su propio stock; entre dos RUC no hay traslado (es una venta entre
empresas y la registra el contador). Que el promedio ponderado por sucursal
sea el que quiere para los libros lo confirma el contador.

**El año (D102).** En enero: aprobar todo diciembre; si el RUC lleva
contabilidad y hubo nóminas, liquidar y aprobar las utilidades del
ejercicio (la utilidad líquida sale de Estados financieros, antes de las
utilidades; con pérdida, 0); armar y aprobar el cierre del ejercicio (y su
complemento, si después entra algo más de diciembre); cerrar diciembre.
Mientras diciembre no cierre, enero tampoco. El resultado queda en 3.3
«Resultado del ejercicio»: pasarlo a 3.2 «Resultados acumulados» lo hace el
contador con un asiento manual del 1 de enero (el sistema no lo traspasa
solo). Lo que el contador revisa de esta revisión está en
`docs/dueno/informes/revision-2026-10-30/contabilidad-segunda-revision.md`.

## 8. Pruebas

- `scripts/sql/verificar-contabilidad.sql` (en la CI): §1 el núcleo (la
  partida doble, los cuatro ojos, lo aprobado que no cambia ni como
  `postgres`, los meses en orden con números sin huecos, la reapertura, lo
  por clasificar, la reversión, el plan de cuentas, los reportes que cuadran
  y quién lee qué); §2 la nómina (777,27; 681,13; 556,94), una salida y las
  utilidades; §3 las ventas (los cinco casos de libro, sin forma de pago y
  con factura autorizada); §4 los cambios después de aprobar (reembolso,
  otra forma de pago, cancelado con su reembolso, borrado) con el asiento
  aprobado intacto byte por byte; §5 generar dos veces, simular y por tandas; §6 el
  hogar; §7 la caja (−1,50) y el cierre; §8 los gastos de octubre de 2026;
  §9 el motorizado; §10 el balance, los estados y las conciliaciones. El
  lote 1 «Contabilidad según la norma» (D68 a D70) agregó: §2f-§2g (las
  provisiones de la nómina contra su pasivo y la conciliación de nómina), en
  §3 la reserva cancelada con anticipo, en §8 el gasto anulado que se
  revierte con su fecha, en §10 la conciliación de ventas y lo devuelto por
  la caja, §11 el método de inventario fijo con asientos aprobados, §12
  TRUNCATE en los seis libros y §13 el rol retirado; y
  `contabilidad-norma.test.ts` cuida que cada función sea la anterior con
  su cambio. El lote 2b (D102) agregó §15: el mes no cierra sin su nómina
  ni con salidas en borrador (las de otro RUC no cuentan), diciembre no
  cierra sin las utilidades (si tocan) ni sin el cierre del ejercicio (con
  una venta de marzo, el cierre y la puerta miran el año entero), el
  cierre se rearma como complemento (también el que suma cero), los cierres
  van al final de la numeración y el asiento que nace en otro mes avisa; y
  `contabilidad-recontra.test.ts` cuida sus tres funciones. §16 (D104): la
  depreciación en su propio grupo, 5.4.01 bajo 5.4. §17: al clasificar, lo
  sin cuenta va primero. §18 (D120): con el método perpetuo, la compra que
  sumó al stock va a Inventario y la ligada a un insumo que no sumó (y la
  anterior a H05) al costo de alimentos; con todo aprobado, Inventario es la
  suma de los movimientos del insumo (16,00) y el costo de alimentos, el de
  Finanzas (8,20); `compra-sin-stock-sql.test.ts` cuida que la v4 sea la v3
  de D117 con su cambio (D121). §19 (D121): la compra de una sucursal de otra
  entidad se asienta en su sucursal y en su entidad, y con la regla de §18.
  Los bloques que cierran meses (§1, §2, §7, §8 y §15) empiezan sin los libros,
  los datos operativos ni los meses de depreciación, bajas y cierres de
  activos de la base, dentro de su transacción que se deshace: en una base
  local que dura, las e2e dejan los suyos (`docs/08`, «Una base que dura»).
- `scripts/sql/verificar-sembrador-contabilidad.sql` (B5, en la CI): con
  seis semanas de operación sembrada, los meses cerrados y numerados sin
  huecos, debe = haber, nada «por clasificar», la Caja = lo contado (más lo
  del turno que cruza la medianoche del fin de mes), ventas + IVA = lo
  cobrado mes a mes, generar dos veces no cambia nada, un mes de más de 150
  orígenes cierra (F-79) y los pagos de la semana dejan en cero lo que
  pagan.
- `scripts/sql/verificar-rol-general.sql` (D54 y D68, en la CI): el gasto
  del mes de los décimos, los fondos y las vacaciones gozadas
  (`payroll_slip_month_costs`) con los casos de libro y el mes del pago de un
  acumulado, el registro del MDT del D13 sin meses por pagar, y la gemela de
  la regla de D68 contra el asiento de las doce nóminas de un año;
  `rol-general.test.ts` y `provisiones-de-nomina.test.ts` cuidan que cada
  versión sea la anterior con su cambio, y nada más. `verificar-contabilidad.sql`
  §2f y §2g: las vacaciones gozadas y un año y medio de dos personas con los
  pagos, el alza del SBU y una salida (las provisiones vuelven a cero).
- `verify:schema` §4b: la matriz de cada función nueva por rol.
- `tests/unit/contabilidad.test.ts`: el editor (centavos, cuadrar), el árbol
  del plan, el CSV, los meses, las pestañas y el gemelo de
  `expense_amount_between` (los mismos seis casos con `amountOnDay`).
- `tests/e2e/contabilidad.spec.ts`: el dueño arma un asiento que no cuadra,
  lo corrige, lo aprueba y lo ve en el libro diario, el balance y los
  estados; las conciliaciones del mes; simular no escribe nada.
