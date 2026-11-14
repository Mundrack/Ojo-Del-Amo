# Auditoría final · parte 2: dinero

**Fecha:** 25-oct-2026 (B9.3 del plan de cierre). **Rama:** `fase/b9-cierre`.
**Alcance:** cobros, devoluciones, caja, reservas y anticipos, y los totales
de `create_order` (`docs/03` completo). **Quién:** una revisión adversaria
independiente (Claude Sonnet, que leyó el código sin las conclusiones del
resto de la auditoría), cuyos hallazgos verifiqué yo (Claude Opus 5.5) en el
código y con una prueba que falla antes de cada arreglo.

## Método

El revisor leyó `docs/03` completo y la versión vigente de cada función
(`npm run sql:vigente`). Reprodujo cada sospecha en la base local dentro de
transacciones deshechas, como el rol de la API, sin tocar producción ni los
archivos. Después, cada hallazgo:

1. se confirmó leyendo la función vigente;
2. ganó un bloque en `scripts/sql/verificar-auditoria-dinero.sql`, que se
   corrió **antes** del arreglo (y falló) y después (y pasó);
3. quedó en `docs/41` (F-129 a F-140) con su estado.

Corrieron además todas las suites SQL, los privilegios contra la lista
blanca y `npm run check` en cada tanda.

## Hallazgos

| ID | Gravedad | Qué | Estado |
| --- | --- | --- | --- |
| F-129 | Alta | La caja registraba pedidos ya «reembolsada» (sin devolución en dos pasos ni caja) o «pagada» sin forma de pago (ningún turno esperaba ese efectivo) | Cerrada: `create_order` v22 (migración `20261027160000`), §1 |
| F-130 | Media | La forma de pago de un cobrado se cambiaba por la API y la devolución decidía «efectivo» por el método: el turno dejaba de esperar dinero que seguía en el cajón | Cerrada: `orders_action_guard` v8 (`20261027170000`), §4 |
| F-131 | Media | PayPhone (apagado): un intento reemplazado que se pagaba igual se ignoraba: tarjeta cobrada y pedido sin cobrar | Cerrada: `online_payment_confirm` v2 (`20261027190000`), §7 |
| F-132 | Media | El anticipo que pedía la captura contaba cuentas ya cobradas en el local: se verificaba de más y quedaba dinero sin plato | Cerrada: `reservation_advance_expected` v2 (`20261027180000`), §6 |
| F-133 | Media | Las variantes y el combo no cambian el stock descontado | Decisión: con las recetas (B10.2); hoy no hay recetas cargadas |
| F-134 | Media | Anular sin cobrar una transferencia con su captura sin verificar (F-40 solo estaba en cancelar) | Cerrada: `void_order` (`20261027160000`), §3 |
| F-135 | Baja | Un domicilio del público sin ubicación entraba sin tarifa ni zona con el mapa encendido | Cerrada: `create_order` v22, §2 |
| F-136 | Baja | Con recargo de servicio, la factura suma más que el pedido | Decisión: el recargo está en 0; antes de subirlo, sumarlo al pedido (B11) |
| F-137 | Baja | Retiros de caja bajo el umbral sin aprobación ni aviso | Decisión: con la caja en B11 |
| F-138 | Baja | Una reserva futura dejaba el turno de la caja sin poder cerrarse | Cerrada: `cash_open_tabs` v2 (`20261027170000`), §5 |
| F-139 | Baja | La factura difiere del pedido en centavos con IVA general | Riesgo aceptado: tolerancia documentada en `docs/22` §3.9 |
| F-140 | Baja | La anulación en PayPhone tras una devolución depende del navegador | Decisión: con el encendido de PayPhone (B11) |

El revisor tenía dos más que no se registraron por separado: el orden de los
bloqueos de PayPhone quedó dentro de F-131, y el tope en
`verify_reservation_payment` no hace falta con F-132 (cobrar una cuenta con
un pago por verificar ya responde `reservation_payment_pending` y registrar
un pago ya topa por lo que falta).

## Lo que se revisó y está bien

Del informe del revisor, comprobado en sus transacciones:

- `confirm_payment` no cobra dos veces, mira el permiso por sucursal, el
  pedido ajeno da `not_found` (F-37), el tope usa el importe de la factura y
  el efectivo del personal pide su turno.
- `reservation_apply_advance` es exacto en 300 reservas al azar: lo repartido
  suma lo pagado y ninguna línea pasa de su subtotal; la caja cuadra (fondo
  más lo cobrado, diferencia 0,00).
- Las devoluciones: nadie autoriza lo suyo salvo el dueño, no se autoriza dos
  veces, lo devuelto suma lo cobrado (parcial más completa) y por la API no
  se escribe en `order_refunds`, `cash_movements` ni `payment_status`.
- Quitar un plato y anular después deja todo lo vendido como merma, sin
  devolver dos veces.
- `create_order` recalcula precios, porciones, modificadores y tarifa en el
  servidor; NaN e Infinity no pasan; los 1 272 pedidos sembrados cuadran.
- F-37, F-69, F-16a y F-35 siguen bien (sin regresión).

## Cómo repetirla

`scripts/sql/verificar-auditoria-dinero.sql` corre con las demás suites
(`npm run ci:local -- --solo sql`). Cada bloque reproduce el escenario del
hallazgo con datos sembrados en una transacción que se deshace.
