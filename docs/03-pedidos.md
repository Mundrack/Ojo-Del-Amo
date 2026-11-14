# 03 · Pedidos — el módulo crítico

> **Lee esto completo antes de tocar cualquier cosa relacionada con precios,
> estados de pedido o stock.** Es donde se mueve la plata y donde ya hubo un
> agujero explotable.

## El problema que se resolvió (migración v7)

Antes, el navegador insertaba directo en `orders` / `order_items` mandando
**el precio y el estado de pago**. Se comprobó contra la base de producción:

```
POST /rest/v1/orders   { total: 0.01, payment_status: "pagada" }
POST /rest/v1/order_items { name: "Rack de Cordero", quantity: 99 }
→ HTTP 201 CREADO
```

99 racks de cordero ($16.50 c/u) por **un centavo**, marcados como pagados y
listos para que cocina los prepare. Además el stock nunca bajaba, así que con
pedidos simultáneos se vendía comida inexistente.

**Esto no se arregla con validaciones en React.** El dato llega ya manipulado.

## La solución: `create_order`

Una única función de Postgres, `SECURITY DEFINER`, que corre **dentro de una
sola transacción**. Nació en `supabase/migrations/20261007100200_funciones.sql`
y cada fase que la cambió la redefinió entera en su migración; la versión
vigente es la de la migración más reciente que la redefine (se lee con
`npm run sql:vigente -- create_order`): al 28-oct-2026,
`supabase/migrations/20261028021000_agregar_platos_al_ticket.sql` (F-247, el
ticket sin cobrar admite más platos; «La orden del panel va a la cocina y el
ticket admite más platos»). Las secciones de abajo
cuentan cada versión en orden; la de 3.3, por ejemplo, agregó el comprobante
por encima del tope de consumidor final («Cobrar y revertir»).

```
create_order(p_order jsonb, p_items jsonb) → jsonb
```

### Qué hace, en orden

1. **Valida la forma** — tipo de pedido válido, nombre presente, carrito no
   vacío, máximo 50 líneas, cantidad de cada línea forzada a 1–99. Desde la
   Fase 4 exige al público el **consentimiento informado**
   (`consent_version`), guarda alergias solo con **autorización expresa**
   (`health_consent`) y valida la cédula/RUC de la factura **por algoritmo**.
   Desde 1.7 exige al público una **forma de pago que la web ofrece para su
   tipo de pedido** y, si es transferencia, **el comprobante** (sección
   «Formas de pago del público», abajo). Desde F-85, la captura que llegue
   (de quien sea) tiene que existir en el bucket, ser de la última hora y no
   estar en otro pedido ni pago, como en `attach_order_receipt`.
2. **Recalcula todos los precios desde `menu_items`.** Lo que mande el
   cliente sobre precios se ignora por completo. Resuelve la variante
   (`Normal`/`Doble`/`Triple`) y suma `combo_extra_price` si aplica. Desde
   H28, con `module_personalizacion`, cada línea puede traer
   `modifiers = [{component_id, action}]` (quitar, agregar, extra): se
   validan contra los ingredientes del plato (`order_item_modifiers_error`),
   suman sus `extra_price` al precio unitario y quedan en
   `order_item_modifiers` y en `order_items.modifiers_label` («sin Lechuga ·
   + Huevo»), que cocina, el seguimiento y la factura muestran (`docs/14`).
3. **Fuerza el estado.** El público siempre obtiene `status='nueva'` y
   `payment_status='pendiente'`. Solo `is_admin()` puede fijar otros valores,
   y aun así se validan contra la lista permitida. Al agregar platos a una
   orden que ya existe (`ojo.append_order`, F-247) nadie los fija: el estado y
   el cobro siguen siendo los de la orden.
4. **Suma los ingredientes** que hacen falta según `recipes` y, desde H28, los que agregan o quitan los modificadores con insumo (quitar un ingrediente incluido descuenta de menos lo que dice su componente). Desde F-133 (`create_order` v22), cada línea toma la receta propia de su variante (si no tiene, la del plato) y, si es combo, lo que agrega el combo (`recipe_lines_for`); la línea guarda la clave de su variante (`order_items.variant_key`).
5. **Bloquea las filas de inventario** con `FOR UPDATE`, **ordenadas por id**.
6. **Verifica todo antes de escribir nada.** Si algo no alcanza, devuelve el
   error y no deja escritura parcial.
7. **Descuenta, inserta el pedido y sus items**, guarda `stock_consumed`.

**Platos agotados al elegir (28-oct, migración `20261028020000`).** En «Nueva
orden» del panel la carta ya no espera al paso 6 para avisar: al abrirla, al
abrir un plato y después de cada intento de guardar (también tras un
`out_of_stock`), el panel lee `menu_portions_available()`, las porciones
enteras que alcanzan de cada plato con receta, con la misma receta del paso 4
(`recipe_lines_for` con `menu_variant_key`). Con la personalización
encendida, lo que la caja puede quitar («sin …») se descuenta: si falta solo
un ingrediente que se puede quitar, el plato no sale agotado y la base decide
al guardar según lo que se quitó. Con la personalización apagada no se
descuenta, porque `create_order` rechaza todo «sin …» (F-252, migración
`20261029100000`).
Un plato que no da para una más (restando lo que ya va en la orden) sale
«Agotado» y no se abre; en el plato, la variante agotada sale «Agotada» y
desactivada, y al llegar al tope dice «Solo quedan N» y no deja agregar más.
En una reserva no hay tope (su stock se descuenta el día que la cocina la
empieza, 4.4). **La base sigue decidiendo:** `create_order` no cambió y
vuelve a revisar todo al guardar; la lectura solo informa (otro plato con el
mismo insumo o un pedido de la web entre medio todavía pueden dar
`out_of_stock`) y, si falla, el panel sigue como antes.

**La carta de la web también (F-244 web, 29-oct, migración `20261029340000`).**
La web lee `menu_sold_out()`, la misma regla (`menu_portions_compute`, que
desde la v3 también lee el panel) sin cantidades: qué platos no dan ni una
porción en ninguna opción sin combo. La carta pública viene de la caché, así
que se lee en el navegador al llegar a la carta y después de un
`out_of_stock`. Fuera de una reserva, la tarjeta sale «Agotado» y no se abre;
si el plato llega por un enlace (`/pedido?item=`), la hoja lo dice y no deja
agregarlo. No mira lo que ya va en el carrito (sin cantidades), así que pedir
más de lo que queda sigue dando `out_of_stock` al confirmar: `create_order`
decide. El público tiene un tope de 60 lecturas por minuto por IP; si la base
no responde, la carta sigue como antes (`docs/02`, «Platos agotados al
elegir»).

### Por qué el orden del bloqueo importa

```sql
select 1 from inventory_items where id = any(v_ids) order by id for update;
```

El `order by id` no es cosmético: si dos pedidos simultáneos tomaran los
candados en orden distinto (uno pide carne→pan, otro pan→carne), se
bloquearían mutuamente para siempre — un **deadlock**. Tomándolos siempre en
el mismo orden, el segundo simplemente espera al primero.

> **Si agregas otro bloqueo de inventario en cualquier parte, ordénalo
> igual (por `id` ascendente) o reintroduces el deadlock.**

Lo mismo con las cuentas de una reserva: **la reserva antes que el pedido**.
Cobrar, agregar platos, cancelar, anular, decidir una devolución, registrar y
verificar pagos, mover y juntar cuentas la bloquean primero; el cierre
automático (al cobrar o cancelar la última cuenta) la toma con el pedido ya
bloqueado, y una función que tomara primero el pedido se cruzaría con quien ya
tiene la reserva (F-69; `scripts/verificar-bloqueo-reservas.mjs` lo prueba con
dos sesiones).

Y cuando una sola transacción cancela varios pedidos (la tarea de vencidos o
los abandonados de la conservación mensual),
**los insumos de todos se bloquean juntos, en orden de id, antes de devolver
nada** (`cancel_unpaid_batch`): devolverlos pedido por pedido los tomaría en
otro orden que un pedido nuevo con los mismos insumos (F-16a;
`scripts/verificar-bloqueo-stock.mjs`).

### La cola que no hubo que construir

No existe ningún sistema de colas, ni Redis, ni workers. **Los locks de
Postgres son la cola.** Los pedidos concurrentes se serializan sobre las
filas de inventario: entran de a uno, en orden de llegada, cada uno sale con
su propio id, y ninguno queda colgado consumiendo recursos.

Verificado contra producción — 20 pedidos simultáneos contra 10 unidades:

| Métrica | Resultado |
| --- | --- |
| Aceptados | 10 |
| Rechazados por stock | 10 |
| Stock final | 0.000 (nunca negativo) |
| Ids únicos | 10 |
| Peticiones colgadas | 0 |
| Tiempo total | 1.15 s |

## El contrato de la respuesta

Tipado en `lib/types.ts` como `CreateOrderResult`.

**Éxito:**
```json
{ "ok": true, "order_id": "uuid", "total": 33.00, "items": 2 }
```

Si el navegador reintenta con la misma `client_ref` (H06b, DR42), la respuesta
es la del pedido que ya existe y trae además `"duplicate": true`; el stock se
descontó una sola vez.

**Rechazo:**
```json
{ "ok": false, "error": "out_of_stock", "message": "…", "item": "Rack de Cordero" }
```

| `error` | Cuándo |
| --- | --- |
| `invalid_input` | Formato inválido o texto demasiado largo (nombre 120, notas 500, dirección 300, nota por ítem 300, etc.). Desde H06b también: teléfono que no tiene de 7 a 15 dígitos, domicilio o reserva del público sin teléfono, domicilio sin dirección, correo de factura inválido |
| `invalid_order_type` / `invalid_payment_method` / `invalid_billing_type` | Valor fuera de la lista permitida (ya no se "normaliza" en silencio) |
| `missing_name` | Sin nombre de cliente |
| `invalid_billing_id` | Factura sin cédula válida (10 dígitos, módulo 10) ni RUC con formato válido (13 dígitos, establecimiento distinto de 000). El RUC no se rechaza por algoritmo: el SRI dice que no existe para sociedades ni extranjeros y que nadie puede desconocer su validez (`docs/22` §2.4, migración `20261009200000`). El checkout solo **avisa** si un RUC no pasa la verificación habitual (`rucPassesCheckDigit`) |
| `missing_consent` | El público no envió la versión de la política aceptada, o mandó alergias sin `health_consent`. No aplica al admin |
| `consent_outdated` | El público aceptó una versión de la política anterior a `app_settings.privacy_version` (H06b) o, desde D81, una que no es la vigente (por ejemplo, una fecha futura que nunca se publicó). La web vuelve a pedir la aceptación |
| `invalid_reservation` | Reserva sin fecha, con fecha pasada o a más de 90 días (H06b) |
| `empty_cart` | Sin productos (salvo reserva creada por el admin; desde 1.7 la web tampoco ofrece reservar sin platos) |
| `payment_not_allowed` | 1.7: el público eligió una forma de pago que la web no ofrece para ese tipo de pedido (o ninguna, `pendiente`). El `message` cambia según el caso: «Las reservas se pagan por transferencia.», «Elige cómo vas a pagar tu pedido.» o «Esa forma de pago no está disponible para este tipo de pedido. Elige otra.». No aplica al dueño ni al personal |
| `billing_required` | 3.3: con Facturación encendida, el importe que sumaría la factura (`sri_invoice_amount`: la base y el IVA por línea, como `prepare_invoice`, más el servicio en el local, F-136) pasa del tope de consumidor final de la configuración vigente (50 USD por defecto) y el comprobante es consumidor final. Al público siempre («Tu pedido pasa de 50 USD: el SRI pide la factura con tu cédula o RUC…»); al panel, solo si el pedido llega cobrado («Esta venta pasa de 50 USD: escribe la cédula o el RUC del cliente.»). No queda nadie fuera: la marca de la semilla de demostración no exime al público ni al personal (revisión de P2) y, desde F-18, tampoco al dueño |
| `receipt_required` | 1.7: transferencia del público sin `payment_receipt_url` («Sube el comprobante de tu transferencia para confirmar el pedido.»). Desde 6.4 (B6.1) ya no sale: la captura puede llegar después. No aplicaba al dueño ni al personal |
| `receipt_not_found` / `in_use` | F-85: llegó una captura (de quien sea) cuyo archivo no está en `payment-receipts` o es de hace más de una hora («No encontramos la captura que subiste: vuelve a subirla.»), o que ya está en otro pedido o pago («Esa captura ya está en otro pedido: sube la de este pedido.»). La misma regla y los mismos mensajes de `attach_order_receipt` |
| `too_many_items` | Más de 50 líneas |
| `invalid_quantity` | Alguna cantidad fuera de 1–99 (antes se recortaba a 99 sin avisar) |
| `invalid_items` | Un plato no existe, está inactivo, su id no es un uuid o su variante no resuelve precio |
| `invalid_modifier` | H28: un cambio de ingredientes no es válido (o el módulo de personalización está apagado); trae el motivo en `message` |
| `invalid_total` | El total dio ≤ 0 |
| `out_of_stock` | Se agotó un ingrediente (trae `item`, `ingredient`, `available`, `needed`) |
| `rate_limited` | Demasiados intentos: más de 10 por minuto o 40 por hora desde la misma IP, más de 10 por hora con el mismo teléfono o, desde H06b, más de 120 pedidos públicos en 10 minutos en total (red de seguridad contra cabeceras inventadas). Se evalúa antes de cualquier validación y no aplica al admin |
| `too_many_unpaid` | El teléfono ya tiene 5 pedidos activos sin pagar en las últimas 24 h. No aplica al admin |
| `invalid_location` | La ubicación del mapa (`p_order.location`, H15a) no se pudo leer: coordenadas que no son números, origen distinto de `gps`, `pin` o `search`, o precisión fuera de 0–10000 m |
| `out_of_coverage` | La ubicación del mapa cae fuera del DMQ o en una zona inactiva (H15a). La web ofrece retirar en el local |
| `out_of_delivery_range` | El pin está más allá del último tramo de la tarifa y el local eligió «no se entrega» (DR22). No aplica al admin |
| `closed_now` / `reservation_closed` | D123: el público pide fuera del horario de Configuración → Negocio (en hora de Quito, en la sucursal que lo atiende), o reserva para una hora en que el local no atiende. Trae `next_open_at` y el `message` dice cuándo abre («Estamos cerrados. Abrimos hoy a las 18:00.») o el horario de ese día. Sin horario cargado no sale. No aplica al dueño ni al personal con `orders.create`, ni a las cuentas de una reserva ni a los platos que se agregan a una orden |
| `item_not_on_day` | D126: el público pide un plato fuera de sus días (`menu_items.available_weekdays`); el día es el de la reserva (la cuenta de una reserva, el de su reserva) o hoy, en hora de Quito. El `message` dice los días («Yaguarlocro solo se vende los sábados y domingos.»). No aplica al dueño ni al personal con `orders.create` (el panel avisa) |
| `internal_error` | Error inesperado: todo lo anterior se revirtió y el detalle quedó en los logs de Postgres |

> **`message` ya viene redactado en español para mostrárselo al cliente.**
> No lo reescribas en el frontend — si hay que cambiar el texto, se cambia en
> la función SQL para que sea igual en todos lados.

El mensaje de agotado es literalmente:

> *"Hace un momento alguien pidió lo que tú querías. Se nos acabó
> {plato}. Lo sentimos mucho, por favor elige otra cosa."*

## Importante: los errores NO son excepciones

`create_order` devuelve `{ok: false}` con HTTP 200. **No lanza excepción.**
Por eso hay que revisar dos cosas en el cliente:

```ts
const { data, error } = await supabase.rpc("create_order", {...});

if (error) { /* fallo de red o de Postgres */ }

const result = data as CreateOrderResult;
if (!result?.ok) { /* rechazo de negocio: stock, validación… */ }
```

Si solo miras `error`, un pedido rechazado por falta de stock pasa como si
hubiera funcionado.

## Stock al cancelar, reactivar o borrar

`orders.stock_consumed` guarda el snapshot `{inventory_item_id: cantidad}` de lo
descontado al crear; `orders.stock_restored_at` dice si ese snapshot ya se
devolvió. Un solo trigger, `order_status_guard` (`BEFORE UPDATE OF status`),
gobierna las tres transiciones:

| Transición | Efecto |
| --- | --- |
| cualquiera → `cancelada` | Devuelve el snapshot **una sola vez** y marca `stock_restored_at`. Desde P4 solo pasa por `cancel_order` (en «nueva») o `void_order`; al anular, lo usado ya no vuelve: `void_order` lo registra como devolución más merma y fija `stock_restored_at` en el mismo cambio, así el trigger no devuelve nada |
| `cancelada` → `nueva` o `preparando` (reactivar) | Vuelve a bloquear el inventario (ordenado por id), **verifica que alcance** y re-descuenta; si no alcanza, rechaza la reactivación con un mensaje que nombra el ingrediente. Desde P4 un pedido anulado (`cancel_kind = 'void'`) o con el dinero devuelto no se reactiva |
| `cancelada` → cualquier otro estado | Rechazado |
| borrar el pedido | `restore_stock_on_delete` (`BEFORE DELETE`) devuelve el snapshot si seguía descontado. Desde P4c (R6) nadie borra pedidos por la API: solo pasa en una limpieza de mantenimiento con `service_role` o SQL |

Desde H34 cada descuento, devolución y re-descuento queda como un movimiento
de inventario con su costo (`inventory_movements`, con el pedido anotado;
`docs/04`): la devolución vuelve al costo con el que salió la venta.

Se guarda el snapshot (y no se recalcula desde `recipes`) porque **la receta
puede cambiar después del pedido**; recalcular devolvería cantidades
equivocadas. Entre los estados activos (`nueva`, `preparando`, `motorizado`,
`retirada`, `entregado`) el admin podía moverse libremente cuando se escribió
esta sección. **Ya no:** desde 3.4 y B6.6, `orders_action_guard` rechaza por
la API volver a `nueva` después de empezar, volver a `preparando` desde
`entregado`, `retirada` o `motorizado` (eso es `reopen_order`, con motivo) y
cancelar; y lo anulado o devuelto no se reactiva (también en
`orders_action_guard`, no en `order_status_guard`). Y desde D52 (30-oct,
migración `20261030110000`) por la API la cocina avanza solo al paso
siguiente de su tipo, la misma tabla de la tarjeta (`order_kitchen_next`;
«El orden de la cocina en la base y la revisión de los platos», abajo). La
tabla completa de transiciones, comprobada contra el SQL, está en `docs/46`
§5.2.

Cada cambio de `status` o `payment_status` queda registrado en `order_events`
(quién, cuándo, de qué a qué y, desde 3.4, con qué motivo de la lista:
`reason_code` y la nota) por el trigger `log_order_event` (también `metodo`,
el cambio de forma de pago); `create_order` escribe `creado`,
`log_order_delete` escribe `eliminado` y la retención escribe `anonimizado`.
Las RPC que cambian las líneas o el stock dejan `ajuste`, con su nota, y la
captura que llega después deja `comprobante` (ocho eventos en total; `docs/02`).

## Formas de pago del público (1.7)

Desde 1.7 la forma de pago del público **es una regla de negocio y vive en
`create_order`** (sección 1b-quater, antes de reservar stock o escribir nada).
Antes era solo una preferencia de la web y `create_order` aceptaba cualquier
forma en cualquier tipo. El local tiene datáfono: la tarjeta no se cobra en
línea, se cobra en el local.

| Tipo | Formas que acepta del público |
| --- | --- |
| `restaurante` | efectivo, transferencia y tarjeta (si `card_on_site`) |
| `para_llevar` | transferencia, tarjeta (si `card_on_site`) y efectivo (si `cash_on_pickup`) |
| `domicilio` | transferencia y efectivo (si `cash_on_delivery`) |
| `reserva` | solo transferencia |

- `pendiente` (o ninguna forma) nunca: `payment_not_allowed`.
- **Desde D82 (F-349, migración `20261029345000`), la transferencia solo con
  la cuenta guardada** en Configuración → Pagos: sin la fila de
  `payment_settings`, `get_payment_options` da `transfer = false` y
  `create_order` responde `payment_not_allowed` al público que la elige («Por
  ahora no recibimos transferencias por la web…»; en una reserva, «…falta la
  cuenta para el anticipo»), antes de escribir nada; `create_reservation`, lo
  mismo para el anticipo. Así, sin cuenta y con contra entrega y tarjeta en
  línea apagadas, la web no puede cobrar un domicilio ni una reserva: el tipo
  sale apagado en «¿Cómo quieres tu pedido?» y el pedido guiado no deja
  seguir (`payment_unavailable`). La mesa (efectivo) y para llevar (tarjeta en
  el local) siguen.
- Toda transferencia del público lleva su comprobante: `receipt_required`.
  **Desde 6.4 (B6.1) ya no:** la captura puede llegar después, con plazo
  (ver «El comprobante después»). Hasta F-85 la base solo exigía al crear
  una URL con la forma del bucket (`is_receipt_url`: el host de
  `app_storage_host()`, el bucket `payment-receipts` y la ruta
  `AAAA-MM-DD/<hex>.<ext>`), sin comprobar que el archivo existiera: una
  URL inventada o un archivo ya usado entraban y se saltaban el bloqueo de
  la cocina («sin captura no hay cocina» solo mira que haya una URL).
- **Desde F-85 (B9.1, migración `20261028010000`), la captura que llega al
  crear sigue la misma regla que al subirla después** con
  `attach_order_receipt`, en `create_order` (sección 3c, después de las
  demás validaciones y antes de reservar stock) y en `create_reservation`
  (antes de escribir nada), venga del público o del personal: el archivo
  existe en `payment-receipts`, es de la última hora (`receipt_not_found`) y
  no está en otro pedido ni pago (`in_use`). La regla vive en dos funciones
  internas, `receipt_claim` (el archivo y su candado por archivo,
  `pg_advisory_xact_lock`: dos llamadas a la vez con el mismo archivo se
  turnan) y `receipt_in_use`; las llaman `attach_order_receipt`,
  `create_order` y `create_reservation`, con los mismos códigos y mensajes.
  Un reintento con la misma `client_ref` (DR42) que llegó a la vez y esperó
  el candado recibe el pedido o la reserva que ya existe (el pedido, por el
  mismo manejador de la carrera que sin captura). La web ya subía el archivo
  justo antes de crear; `verify:schema` también lo sube desde F-85 (la semilla
  R37, que también lo hacía, se retiró con F-18), y las pruebas SQL crean su
  fila en `storage.objects`.
  La garantía de que hubo pago sigue siendo otra: el pedido queda
  «pendiente» hasta que el personal verifica la transferencia en el banco y
  lo cobra.
- Los interruptores viven en `payment_settings` y los cambia el dueño en
  Configuración → Pagos, «Formas de pago en la web» (`update_payment_options`):
  «Tarjeta en el local» nace encendido; «Efectivo al retirar» y «Efectivo
  contra entrega», apagados. El efectivo en la mesa no tiene interruptor.
  Cada cambio queda en la bitácora, una fila por interruptor
  (`config.payment_option_switched`, con la forma y si quedó encendida); un
  cambio de la cuenta bancaria sigue siendo `config.payment_updated`. Desde
  D56 (migración `20261029180000`), cambiar el banco, el tipo, el número, el
  titular o la cédula de la cuenta ya guardada pide además la reautenticación
  fuerte y el motivo, y deja `config.payment_account_changed` con la cuenta de
  antes y la de ahora sin el número entero ni la cédula: es a donde
  transfieren los clientes y los anticipos de las reservas.
- **El dueño y el personal con `orders.create` registran cualquier forma**
  (`v_is_admin`): un pedido por teléfono a domicilio que se cobra en efectivo
  al entregar, una reserva pendiente o una transferencia que ya vieron en el
  banco.
- La web ofrece solo lo permitido (`allowedPayments` en
  `lib/order-flow-pure.ts`, espejo de esta regla con `get_payment_options`);
  si un interruptor cambia mientras alguien pide, la base rechaza con su
  mensaje y la pantalla lo muestra sin reescribirlo.

## Quién llama a `create_order`

| Archivo | Quién | Diferencia |
| --- | --- | --- |
| `components/public/guided/GuidedOrder.tsx` (`useOrderSubmit`, 6.1) | Clientes e invitados | Estado forzado a `nueva`/`pendiente`; solo las formas de pago de su tipo y, con transferencia, el comprobante (1.7). Revisa la fecha de la reserva y el teléfono antes de mostrar los datos bancarios |
| `components/admin/NewOrderModal.tsx` (`usePanelOrder`, 6.1 C) | Admin y personal con `orders.create` | Puede fijar estado (cobra en caja, desde 3.3 con el cuadro «Cobrar»: el comprobante y la forma de pago) y registrar cualquier forma de pago; desde 6.1 C la reserva por teléfono va por `create_reservation` (con sus cuentas y lo ya pagado) y puede ir sin platos |
| `create_reservation` y `add_order_items` (SQL, 6.1 B) | La web y el personal | El pedido de cada cuenta de una reserva y lo que se le agrega en el local, con la cuenta en un ajuste local de la transacción (ver «Las reservas por cuentas») |

**Todos pasan por la misma función a propósito.** Los pedidos del local son
la mayoría; si el admin usara otro camino, esos pedidos no descontarían stock.

## El recorrido completo del cliente

```
/pedido  →  guided/GuidedOrder.tsx   el pedido guiado (6.1): un paso por pantalla, del
              │                       tipo de pedido al pago, el comprobante y confirmar
              ├─ guided/DishSheet.tsx   la pantalla del plato (tamaño, ingredientes,
              │                       «Agrégale», alergias, nota)
              └─ cart-store.ts        carrito en localStorage
              ↓
         useOrderSubmit               sube el comprobante a Storage (si es transferencia)
              │                       y llama a supabase.rpc("create_order", …); la
              │                       reserva, useReservationSubmit → create_reservation (6.1 B)
              ↓
         rememberOrder(id)            guarda el id en este dispositivo
              ↓
         /pedido/[id]?nuevo=1         confirmación y seguimiento en vivo
```

### Tarjeta en línea (3b, construida apagada)

Con el interruptor de Configuración → Pagos y las claves de PayPhone, el
público puede pagar con tarjeta en línea un domicilio o un para llevar
(nunca la mesa ni la reserva). El pedido nace con `online_payment` y
pendiente; la Edge Function `payphone` prepara el pago (solo el monto y un
número opaco) y, al volver el cliente, lo confirma con PayPhone: aprobado
y con el monto exacto, el pedido queda cobrado como cualquier cobro (la
factura y el SRI incluidos). La caja no lo «cobra» con tarjeta; si el
cliente paga de otra forma, se cobra con esa. Sin pago en 20 minutos, la
tarea de vencidos lo anula. Detalle: `docs/39` §10.

### Seguimiento sin cuenta

Un invitado no puede leer la tabla `orders` (RLS lo impide). El seguimiento
funciona así:

1. `lib/order-tracking.ts` guarda los ids en `localStorage`
   (`ojo_tracked_orders`, máx. 20, TTL 30 días).
2. `track_orders_v2(uuid[])`, a través de `trackOrders()` en
   `lib/services/orders.ts`, devuelve `{ok:true, orders}`; si la IP superó
   las 60 consultas por minuto devuelve `{ok:false, error:'rate_limited'}` y
   la pantalla conserva lo que ya mostraba en vez de decir «no encontrado»
   (regla C11, H06b). `track_orders` (v1) quedó para clientes viejos hasta
   la revisión de 2.3, que le quitó EXECUTE: ya nada la llamaba.
3. `ojo_order_notif_state` recuerda el último estado visto para avisar solo
   cuando **algo cambió**, sin repetir entre páginas.
4. **Sonido y voz (6.7 y 6.8).** Si en ese teléfono tocaron «Activar
   sonido» (`ojo-sound` en `localStorage`), cada aviso toca el tono de su
   estado, una voz lo dice en el idioma de la página y el teléfono vibra
   (Android). Los tonos se sintetizan en el navegador (sin archivos) y el
   dueño los elige en Configuración → Avisos (`get_order_sounds`). Sin
   sonido, el aviso en pantalla y la notificación siguen igual.

Solo se consultan los pedidos de los últimos **3 días** (`activeTrackedIds()`).
`track_orders_v2` responde a **quien tenga el uuid**, sin permiso ni límite
de antigüedad, y no pasa por la regla de 2.3 (nombre, platos, total, estado
y forma de pago; nunca teléfono, dirección, factura ni comprobante). Ponerle
un límite (por ejemplo, los 30 días que el navegador recuerda los pedidos)
es una decisión pendiente del dueño (`docs/10`, fila 2.3).

## Cambios de la Fase 2 del plan (2026-10-08)

- **Comprobante huérfano.** El checkout sube el comprobante antes de llamar a
  `create_order` (la RPC valida y guarda la URL en la misma transacción). Si
  el pedido se rechaza, el cliente llama a `discard_receipt(path)`, que encola
  la ruta en `receipt_cleanup_queue` para que el admin la borre; solo acepta
  rutas del bucket que ningún pedido referencia. Desde F-174 la ruta la da
  la base (`reserve_receipt_upload`, con tope por conexión) y la limpieza
  diaria se lleva lo que nadie usó en 24 horas, aunque el navegador no haya
  llamado a `discard_receipt`.
- **Precondición de estado en el panel.** `OrderCard` actualiza con
  `.eq("status", estado_actual)`: si otra pantalla ya movió el pedido, no se
  pisa el cambio y se avisa. (El pago iba con `.eq("payment_status", …)`;
  desde 3.3 va por `confirm_payment`, que responde `invalid_state` si ya
  estaba cobrado.) Desde D95 (30-oct) también con la revisión de los platos
  que vio la pantalla (`.eq("items_revision", …)`): ver «El orden de la
  cocina en la base y la revisión de los platos».
- **Notas por ítem visibles para cocina** en `OrderCard` ("Nota: sin cebolla").
- **Códigos nuevos** `rate_limited` y `too_many_unpaid` en `lib/types.ts`,
  que ahora lista los 16 códigos reales de la función.

## Cambios de la Fase 4 del plan (2026-10-09)

- **Consentimiento informado.** El checkout muestra una casilla sin marcar
  ("Declaro tener 18 años o más y acepto la política de privacidad y los
  términos") a invitados y a cuentas que no aceptaron la versión vigente;
  `create_order` guarda `consent_version` y `consent_at` (hora del servidor).
  **Desde 6.6 (B6.2, 2026-10-24), una vez:** sin cuenta, el teléfono recuerda
  `{version, at}` al confirmar (`lib/legal-consent.ts`, como el borrador del
  pedido) y la siguiente compra muestra «Ya aceptaste los términos… (versión
  X) el …» sin casilla; con cuenta manda `profiles.consent_version` (y su
  `consent_at`). Si la versión cambió, vuelve la casilla con el aviso y «Qué
  cambió» (`legal.changelog.<versión>`; hasta que llegue su contenido con
  9.1, enlaza los términos). Lo guardado se lee como entrada no confiable
  (`lib/legal-consent-pure.ts`) y cada pedido sigue guardando en la base la
  versión aceptada.
- **Alergias como dato de salud.** Campo propio en el carrito, habilitado por
  una casilla de autorización; se guardan en `orders.allergy_notes` y cocina
  las ve resaltadas en `OrderCard` ("Alergia: …").
- **Correo solo para factura** (consumidor final ya no lo pide: no enviamos
  correos) y aviso del costo de envío también en el paso de pago.
- **Cédula/RUC por algoritmo** en el navegador (aviso inmediato) y en la base.
- Código nuevo `missing_consent` en `lib/types.ts` y en `messages/*.json`.

## Cambios de H06b, auditoría 2 parte A (2026-10-10)

Salen de `docs/26` (bloque 2c de `docs/21`). Migración `20261010090000`.

- **Pedido idempotente (DR42).** El checkout y el modal del panel generan una
  `client_ref` por intento (`newClientRef()`); un reintento de red devuelve el
  mismo pedido (`duplicate: true`) sin descontar stock dos veces.
- **Espejo en SQL (regla B12).** Teléfono de 7 a 15 dígitos, guardado solo con
  dígitos y obligatorio para el público en domicilio y reserva; dirección
  obligatoria en domicilio (constraint `NOT VALID`); reserva a menos de 90
  días; correo de factura con formato; `billing_email` solo con factura.
- **Versión de la política en la base.** `app_settings.privacy_version`;
  `create_order` responde `consent_outdated` y `guard_profile` rechaza la
  aceptación de una versión vieja. Desde D81 (29-oct, migración
  `20261029345000`), también la de una versión que no es la vigente.
- **`paid_at` y `payment_verified_at` los fija el trigger**
  `trg_orders_payment_timestamps`; `OrderCard` puede seguir mandándolos, pero
  se ignoran.
- **Pedidos abandonados (DR39).** `anonymize_old_orders` cancela antes los que
  nadie cerró (3 días en `nueva` sin pagar, 7 en los demás; reservas por su
  fecha) y así devuelven stock y entran en la retención.
- **IP confiable.** `client_ip()` usa la cabecera que pone el proxy
  (`cf-connecting-ip`, `x-real-ip`, último valor de `x-forwarded-for`) y hay un
  tope global de 120 pedidos públicos por 10 minutos. `request_ip_headers()`
  (solo admin) confirma en producción qué cabecera llega (DR41).
- **Seguimiento.** `track_orders_v2` distingue `rate_limited` de «no existe».
- **Suite de verificación segura (regla B13).** Fuera del Supabase local no
  toca receta ni stock salvo `--allow-remote`, borra solo por id, restaura lo
  que tocó en un `finally` y prueba todo lo anterior (secciones 5, 5c y 7).

## Cambios de H11a, pedidos del admin (2026-10-10)

Primer PR de H11 (Marketing I). Migración `20261010230000`.

- **El pedido que registra el admin no es suyo.** `create_order` guarda
  `customer_id = NULL` y `created_by = auth.uid()` cuando quien llama es
  admin; antes quedaba a nombre de la cuenta del admin y salía en «Mis
  pedidos» y en su exportación de datos. Para el público no cambia nada
  (`customer_id` = su cuenta o NULL si es invitado; `created_by` NULL).
- **Historial corregido** de forma idempotente a partir del actor del evento
  `creado`: solo los pedidos cuyo actor es un admin y que estaban a su
  nombre. `verify:schema` §5 comprueba que ningún pedido queda a nombre del
  admin.
- **`log_order_delete` ya no guarda `customer_name`** en la nota del evento
  `eliminado` (solo total y tipo); las notas viejas se recortaron.
- **Datos personales → conteos:** «invitados» son los pedidos sin cuenta y
  sin admin (`customer_id` y `created_by` nulos).
- Marketing (H11) usará `created_by` para el canal: «local» si lo registró el
  admin, «web» si no.

## Cambios de H15a, ubicación de entrega (2026-10-11)

Migraciones `20261011060000` (esquema y funciones) y `20261011060100`
(las 65 parroquias del DMQ, OpenStreetMap).

- **Ubicación opcional.** `p_order.location = {lat, lng, source, accuracy_m}`
  solo se usa en domicilio y con `module_mapa` encendido (H14); con el módulo
  apagado o en otro tipo de pedido, se ignora (un navegador viejo funciona
  igual). La dirección en texto sigue siendo obligatoria.
- **Se valida antes de escribir nada** (sección 1b-bis): las coordenadas se
  redondean a 4 decimales (~11 m) y `delivery_location_info` asigna la zona
  (`ST_Contains`, o la más cercana a menos de 30 m por los bordes
  simplificados), la celda (~550 m, `ST_SnapToGrid`) y la distancia al local
  si el dueño cargó su pin. Fuera del DMQ o en una zona inactiva:
  `out_of_coverage`. El pedido y su `order_delivery` se escriben en la misma
  transacción.
- **Conservación:** las coordenadas se borran al anonimizar el pedido
  (trigger) y con el job diario `delivery-coords-daily`
  (`contact_retention_days`); la zona y la celda se conservan para la
  estadística.

## Cambios de H17, envíos asistidos (2026-10-11)

Migración `20261011100000`. **`create_order` no cambia:** la tarifa de envío
dentro del total espera la decisión DR22 del dueño, así que `delivery_fee`
sigue sin calcularse.

- **Despacho en un solo paso.** `dispatch_order(order_id, driver_id,
  driver_cost)` bloquea el pedido (`for update`), exige domicilio y estado
  `nueva` o `preparando` (si otra pantalla ya lo movió responde
  `invalid_state` y el panel recarga), un motorizado activo y un costo de 0 a
  1000; guarda motorizado, costo y hora en `order_delivery` (la crea si el
  pedido no tenía pin) y pasa el pedido a `motorizado` («En camino») en la
  misma transacción. **Desde D94** (F-268) no pisa un viaje registrado:
  si el pedido ya salió responde `invalid_state` con el motorizado, y cada
  despacho deja `orders.dispatched` en la bitácora (ver «Un domicilio que ya
  salió no vuelve a la cocina»). El trigger `trg_orders_delivery_delivered` fija
  `delivered_at` cuando ese pedido pasa a `entregado`; `mark_driver_paid`
  marca o desmarca el pago al motorizado. Desde D76 (F-270) también
  reescribe la orden sin cambiar nada (`orders_touch`, antes de escribir la
  entrega): el panel en vivo escucha solo `orders` y así ve el pago en las
  otras pantallas. Lo mismo hacen los pagos del anticipo de una reserva
  (registrar, verificar o rechazar, y la captura que llega después) con los
  pedidos de sus cuentas (`reservation_touch_orders`).
- **Sin integración con apps:** el panel arma enlaces a Google Maps, Waze y
  `wa.me` con el mensaje ya escrito (`lib/dispatch-pure.ts`,
  `lib/whatsapp.ts`). El mensaje solo lleva código corto, dirección,
  referencia, pin, monto y forma de pago: nunca cédula, alergias ni datos de
  factura.
- Con `module_envios` encendido, en un domicilio el botón de cocina «Enviar
  con motorizado» se reemplaza por el panel de envío; apagado, todo sigue
  como antes. **Desde D118** (lote 6, migración `20261104130000`) vale para
  todos: hasta entonces solo el dueño recibía el panel y la tarjeta del
  personal seguía ofreciendo el botón, así que el domicilio salía sin viaje
  (sin motorizado, costo ni pago, y fuera de `delivery_costs`). Ahora el
  personal ve «Con Envíos asistidos encendido, a este domicilio lo despacha
  el administrador desde su panel de envío (motorizado y costo).», y
  `orders_action_guard` v12 no deja pasar un domicilio de «Preparando» a «En
  camino» por la API con Envíos encendido (P0001, también el dueño). Desde
  la verificación de D118 (migración `20261104136000`), tampoco nace ahí:
  `orders_birth_guard` v2 no deja que quien registra un domicilio en el
  panel lo cree en «En camino», «Lista para retirar» ni «Entregada» con
  Envíos encendido (`create_order` responde `internal_error` y no crea
  nada; el panel siempre lo manda en «Preparando»). Si el panel de envío
  del dueño no se pudo leer, su tarjeta dice el error de carga
  (`admin.dispatch.load_failed`), no el aviso del personal. Quién más
  despacha (un permiso para el personal) lo decide el dueño (D118,
  «Pendiente»).

## Cambios de DR22, tarifa de envío (2026-10-12)

Migración `20261012100000`. La decidió el dueño: se cobra por **distancia en
línea recta** desde el pin del local, con tramos que él edita en
Configuración → Envíos.

**Desde el 22-oct (migración `20261017050000`), el local más cercano.** Con
dos o más locales, el domicilio del público lo entrega el local abierto con
pedidos de la web más cercano al punto que marcó la persona
(`delivery_origin`). La base lo elige e ignora el local que mande la web, y
la tarifa y la distancia se miden desde ese local. Cada local tiene su punto
en Gerencia → Sucursales; el principal sin punto propio usa el del negocio,
así que con un solo local nada cambia. El personal registra el domicilio en
su local (en el panel no hay mapa) y su tarifa se mide desde él. El mapa de
la web nombra el local que entrega («Te lo lleva nuestro local …»).

**Cuándo entra la tarifa.** En domicilio, con ubicación válida (sección
1b-bis) y con el pin del local cargado, `create_order` pide la tarifa a
`delivery_fee_quote` (sección 1b-bis-2). Con eso:
- **Total:** `total` = platos + tarifa. `subtotal` sigue siendo solo los
  platos.
- **Columnas:** `delivery_fee` guarda la tarifa y `delivery_fee_source =
  'tarifa'`.
- **Respuesta:** trae `total` (ya con la tarifa) y `delivery_fee`.

**Fuera del último tramo:**
- con `delivery_fee_beyond = whatsapp` no hay tarifa y se acuerda por WhatsApp,
  como antes;
- con `reject`, el público recibe **`out_of_delivery_range`**. El admin puede
  crear el pedido igual.

**Tarifa a mano.** Solo el admin puede mandar `p_order.delivery_fee` (de 0 a
100) en un domicilio, por ejemplo para un pedido por teléfono. Queda con
`delivery_fee_source = 'manual'`. Si la manda el público, se ignora.

**Invariante 2 intacta.** El cliente nunca fija el total ni la tarifa: el
checkout solo **muestra** la cotización que devuelve `delivery_zone_for`
(`lib/delivery-fee-pure.ts`), y la que vale es la de la base.

**Sin ubicación, sin pin del local o sin tramos,** no hay tarifa y todo sigue
como antes. **Desde B9.3 (F-135),** con el mapa encendido y tramos puestos, el
público manda su ubicación a domicilio (`invalid_location`: «Marca en el mapa
dónde entregamos tu pedido»); la web ya la pedía, la base no. El personal
sigue registrando domicilios sin pin (por teléfono, con la tarifa a mano).

## Cambios de G02, sucursal y canal (2026-10-12)

Migración `20261012140000`. `create_order` pone en el servidor la
**sucursal** (`branch_id`) y el **canal** (`channel`) de cada pedido
(sección 1b-0):

- **Sucursal:**
  - la web va siempre a la sucursal principal;
  - el personal puede mandar `p_order.branch_id` de una sucursal **abierta**
    de su negocio. Si no existe o está cerrada, responde `invalid_input`.
- **Canal:**
  - `web` si lo hace el cliente;
  - si lo registra el personal, `takeaway` (para llevar), `delivery`
    (domicilio) o `dine_in` (en el local y reservas).

Con varias sucursales, la web todavía no elige cuál atiende un pedido. Se
resuelve con el sector de entrega o cuando un negocio encienda su segunda
sucursal (`docs/21` G02).

**Desde D116 (4-nov), «Nueva orden» elige la sucursal.** Antes el panel no
mandaba `branch_id`: todo iba a la principal y quien tenía `orders.create`
solo en otra sucursal recibía `forbidden`. Ahora `my_order_branches()` da
las sucursales abiertas donde la sesión registra pedidos (el dueño, todas),
con sus mesas, su servicio y su tope; el panel arranca en la principal si
puede registrar allí y, si no, en la primera de su lista, y con dos o más
muestra «Sucursal de la orden». El pedido (`buildAdminOrderPayload`), la
reserva (`buildStaffReservationPayload`) y la cotización del servicio
(`quote_service_charge`, `p_branch`) mandan esa sucursal, y el cuadro
«Cobrar» usa su tope. La base la vuelve a validar como siempre. Falta la
tarifa de envío de la pantalla, que sigue saliendo del local más cercano
(F-384).

## Cambios de G03, el personal y los pedidos (2026-10-12)

Migración `20261012150100`. Desde G03 el panel no es solo del dueño: el
personal trabaja con los pedidos según sus permisos y **su sucursal**.

- **Ver:** `orders.view`. Las policies filtran por
  `permission_branches('orders.view')`; un empleado de la Matriz no ve los
  pedidos de otra sucursal. Desde 2.3, sin `orders.history` solo lo de hoy,
  lo abierto y las reservas que vienen («Cambios de 2.3», abajo).
- **Registrar (`create_order`):** `orders.create` en la sucursal del pedido.
  El personal registra como el panel, sin límites de intentos ni
  consentimiento. Si el pedido llega pagado, además `payments.confirm`.
  Responde `forbidden` si falta un permiso.
- **Cambiar el estado y cobrar** (PATCH de `orders` desde la tarjeta; desde
  3.3 y 3.4 el cobro y su reversión van solo por RPC, «Cobrar y revertir»):
  - desde D51 (migración `20261029110000`) por la API a un pedido **solo se
    le cambia `status`**, a todos, también al dueño: `authenticated` tiene
    UPDATE solo en esa columna y cualquier otra da 42501;
  - el estado lo cambia el personal con `orders.update_status` en la
    sucursal del pedido (la policy de UPDATE y `orders_staff_guard`);
  - lo demás (cobro, forma de pago, turno, captura, fechas, cliente,
    consentimientos, marcas de stock) solo lo escriben las RPC; si el dueño
    necesita corregir otro dato, será una acción con motivo y bitácora;
  - borrar un pedido: nadie por la API, tampoco el dueño (R6).
- **Quién lo hizo:** `orders.created_by` (quién lo registró) y, nuevo,
  `orders.paid_by` (quién confirmó el cobro).
- **Permiso temporal de caja:** si el encargado falta, el dueño o quien
  tenga `cash.grant_temporary` le da a otra persona `payments.confirm` (u
  otro permiso de caja) en esa sucursal, con inicio, fin y motivo. Vence
  solo.
- **En la pantalla:** «Nueva orden» aparece con `orders.create`; cocina,
  reactivar y cancelar con `orders.update_status`; cobrar con
  `payments.confirm`; eliminar y el despacho de H17, solo para el dueño.

## Cambios de G05, turnos de caja (2026-10-12)

Migración `20261012180000`. Solo con `module_caja` encendido (nace apagado):

- **Cobro en efectivo del personal:**
  - entra en su turno abierto de esa sucursal (`orders.cash_session_id`, lo
    pone el trigger `orders_cash_session`);
  - sin turno, `create_order` responde `cash_session_required`, y el «Cobrar»
    de la tarjeta lo rechaza la base con el mensaje «Abre tu turno de caja…».
- **El dueño** cobra sin turno. Si tiene uno abierto, el cobro se enlaza.
- **Revertir un cobro** lo saca del turno.
- **Para cerrar un turno**, los pedidos que la persona registró durante él
  tenían que estar cobrados o cancelados. **Desde D93** (F-259, 3-nov) ya no:
  pasan al turno siguiente y los cobra quien los cobre, en su turno (ver «La
  mesa sin cobrar al cambio de turno»).
- La web pública no cambia.

## Factura automática e inmediata al cobrar (H26, 2026-10-12; fila 3.1, 2026-10-15)

Con `module_facturacion` encendido, **toda venta que queda cobrada**
(`payment_status = 'pagada'`) se factura sola al final de la transacción del
cobro, con datos del comprador o a consumidor final. En H26 solo se
facturaban solos los pedidos con `billing_type = 'factura'`; desde la fila 3.1
(migración `20261016010000`, D44), todos:

- lo hace el trigger diferido `orders_auto_invoice`, que llama a
  `prepare_invoice` con el pedido como quedó al final de la transacción. No
  factura un pedido cancelado. Desde la
  revisión de 3.1 mira también el estado: **reactivar un pedido cobrado**
  (de «cancelada» a «nueva» o «en preparación») lo factura, o reabre su venta
  sin comprobante (antes quedaba cobrado, activo y sin nada a la vista).
  Hasta F-18 tampoco facturaba la semilla de demostración R37 cuando el dueño
  creaba su pedido ya cobrado o lo cobraba en el mismo cambio que le fijaba
  la fecha; desde F-18 (migración `20261028017000`) un pedido con su marca
  `client_ref` se factura como cualquiera;
- si sale bien, despierta al firmador **en el acto** con `pg_net`
  (`sri_dispatch_now`, con el id de la factura, que va primero en la cola):
  la petición sale después del commit, así que si el
  cobro se deshace no sale nada, y ninguna llamada al SRI frena la caja. El
  reloj (`sri-dispatch`) queda de respaldo **cada minuto** y reintenta como
  máximo cada 15 minutos;
- si no se puede facturar (una venta de más de USD 50 a consumidor final,
  falta el RUC o el punto de emisión…), **el cobro no falla**: la venta queda
  como **«venta cobrada sin comprobante»** (`uninvoiced_sales`) con el mensaje
  de la base. No se reintenta sola (la fecha de emisión sería otra); se emite
  a mano con los datos del comprador y la fila se resuelve sola, igual que si
  el pedido se cancela o se revierte su cobro;
- el envío lo hace el sistema: **quien cobra en caja nunca envía al SRI**
  (separación de funciones en la base, `invoice_send_allowed`). Envía a mano
  el dueño o quien tiene «Enviar facturas» sin cobrar ni caja;
- en Órdenes, un pedido que ya tiene factura muestra su número y su estado
  en lugar de «Facturar» (antes el botón respondía «ya tiene factura»); la
  fila 3.2 lo pasa a la cabecera de la tarjeta.

Desde la fila 3.3 el tope de consumidor final se pide **antes** de cobrar
(`confirm_payment` y `create_order` responden `billing_required`; «Cobrar y
revertir», abajo). Desde su revisión el tope se mide con el importe de la
factura (con el 10 % de servicio y los centavos del IVA por línea), así que
la venta sin comprobante queda para lo que no depende de quien cobra: falta
el RUC, el emisor o el punto de emisión, o no hay tarifa de IVA vigente. Una reserva se
facturaba cuando se confirmaba su pago (al verificar la transferencia); desde
R4 (21-oct, abajo) se factura cuando llega a `entregado` (`orders_auto_invoice`),
y el anticipo es un pasivo hasta entonces. A consumidor final no se anula
después, y el cuadro de cobro lo advierte.

## Cambios de 1.7, formas de pago por tipo y reservas (2026-10-15)

Fila 1.7 del plan de la fase 2 del dueño (`docs/10`, «Fase 2 del dueño»),
decidida por él: el local tiene datáfono, así que la tarjeta se cobra en el
local y la web deja de ofrecer «Tarjeta (próximamente)», que no cobraba
nada. Decisión D42 (`docs/09`). Migración `20261015050000`.

- **En la base.** `payment_settings` suma `card_on_site` (encendido),
  `cash_on_pickup` y `cash_on_delivery` (apagados). `get_payment_options()`
  los da a la web (anon; sin fila, los valores por defecto) y
  `update_payment_options(p)` los cambia (solo el dueño; solo las tres claves,
  cada una `true` o `false`, validadas antes de castear; sin la cuenta
  bancaria guardada responde `not_configured`; cada interruptor que cambia
  queda en la bitácora como `config.payment_option_switched`, con la clave y
  `{enabled}`). `create_order` aplica la tabla de «Formas de pago del
  público» (arriba) con dos códigos nuevos: `payment_not_allowed` y
  `receipt_required`.
- **La reserva sí pasa.** El checkout saltaba el paso de pago en las
  reservas y llamaba a confirmar, que exigía comprobante con transferencia
  (la forma por defecto): una reserva web solo entraba eligiendo «Tarjeta».
  Ahora la reserva pasa por el paso de pago (datos de la cuenta y subir el
  comprobante) y solo admite transferencia.
- **Anticipo.** Mientras no exista el anticipo del 50 % (fila 4.3 del plan
  de la fase 2, «Anticipo del 50 % de la reserva», pendiente en `docs/10`),
  la reserva paga el **total** por transferencia con comprobante, lo que
  cumple el «al menos 50 %» del dueño. Desde 4.3 (en producción con el PR
  #129) el anticipo es todo o la mitad, en «Pagos de la reserva» (ver «Las
  reservas por cuentas»).
- **La fecha se revisa antes de pagar** (revisión de 1.7, flujo-1). La
  reserva se paga antes de que `create_order` valide la fecha, así que un
  rechazo `invalid_reservation` llegaba después de la transferencia. La web
  arranca la reserva sin fecha y solo continúa si cae entre
  `RESERVATION_MIN_LEAD_MINUTES` (60 minutos, provisional: lo decide el
  dueño) y `RESERVATION_MAX_DAYS` (90, el tope de la base) desde ahora
  (`reservationWindowError` en `lib/reservation-window-pure.ts`). La
  anticipación es más estricta que la base (5 minutos de gracia) a
  propósito: cubre el tiempo de transferir y subir el comprobante. El campo
  lleva `min` y `max`. Con el pedido guiado (6.1), el paso «Reserva» no deja
  seguir con una fecha fuera de la ventana y «Confirmar» la vuelve a revisar
  justo antes de crear el pedido, porque el reloj avanzó (`confirmError` de
  `lib/guided-order-pure.ts`); hasta 6.1 lo hacía el checkout de antes,
  CheckoutSheet, que ya no existe. El teléfono también se
  revisa antes (`isValidPhone`: de 7 a 15 dígitos y hasta 30 caracteres,
  como la base; `phone_invalid`). El panel no tiene esa ventana: el personal
  registra reservas para dentro de un rato y la fecha arranca en la hora
  actual.
- **El stock de una reserva queda apartado hasta su fecha** (revisión de
  1.7, doc-4). `create_order` descuenta el stock al crear cualquier pedido
  (D2), y desde 1.7 la reserva web siempre lleva platos: una reserva para
  dentro de semanas retiene el stock de sus platos desde hoy y el movimiento
  «venta» del inventario queda fechado al reservar. Con recetas reales, los
  pedidos de los días siguientes pueden recibir `out_of_stock` aunque el
  local reponga antes. No se cambió la lógica de stock: descontar el día de
  la reserva es la fila 4.4 del plan, que el dueño ya aprobó.
- **Reserva con platos.** La reserva del público siempre lleva los platos de
  su grupo (`create_order` ya respondía `empty_cart` sin ellos): el botón de
  continuar se deshabilita con el carrito vacío, la barra del teléfono ya no
  ofrece «Confirmar reserva» sin platos y se corrigieron los avisos de la
  pantalla que decían «puedes reservar sin ordenar» (`order.reservation_hint`
  y `order.empty_reservation_hint`). Solo el panel reserva sin platos. **Los
  términos del servicio (`legal.terms`) no se tocaron y contradicen 1.7**:
  dicen que los platos de la reserva son opcionales, no nombran el pago
  previo ni la tarjeta en el local, y la devolución solo prevé que cancele
  el local. Quedan para la política y los términos nuevos (fila 9.1 del
  plan, con el abogado y `PRIVACY_VERSION`); anotado en `docs/10`.
- **Tope de personas.** El «+» de la reserva se detiene en `MAX_PEOPLE`
  (50, el mismo tope de `orders_people_range` y de `create_order`).
- **En la web.** `PaymentOptions` (`components/public/order/PaymentOptions.tsx`, que pinta el paso del pago del pedido guiado, `components/public/guided/StepPayment.tsx`; antes salía de CartPanel) muestra solo lo que
  `allowedPayments` permite para el tipo y las opciones (`usePaymentOptions`
  las lee una vez; mientras tanto, las de fábrica) con el aviso de cuándo se
  paga: «Pagas con tarjeta en el local, con nuestro datáfono, al recibir tu
  pedido» (o «al retirar»), y el efectivo en la mesa, al retirar o al
  recibir. En la reserva, el aviso de la transferencia es el suyo
  (`order.transfer_note_reservation`: los platos, a su hora; no «empezamos
  a preparar»). `useOrderDetails` deriva la forma vigente al pintar: si el
  tipo cambia o llegan las opciones y la elegida ya no se ofrece, queda
  transferencia.
- **Seguimiento y Mis pedidos** (revisión flujo-2). La reserva pagada por
  transferencia muestra su etiqueta de pago («Pago en verificación», «Pago
  confirmado») y la nota de la transferencia; la confirmación dice que se
  está verificando (`tracking.reservation_transfer_message`). Las reservas
  de antes de 1.7 y las del panel, «pendiente», siguen sin etiqueta
  (`showsPaymentBadge` en `lib/order-tracking.ts`). La tarjeta pendiente
  dice «Pagas en el local» (`pay_on_site`), no «Pago pendiente».
- **En el panel.** Configuración → Pagos suma «Formas de pago en la web»
  con los tres interruptores, que se guardan al instante y muestran el
  `message` del servidor si la base rechaza. Cada interruptor tiene nombre
  accesible (el de la forma de pago, con su ayuda como descripción; antes el
  lector solo decía «Encendido»), igual que Configuración → Módulos. La
  bitácora (Gerencia) nombra la forma de pago con su texto traducido.
- **Semilla de demostración (R37).** Su generador (`lib/demo/plan.ts` y
  seis módulos más), que daba a los pedidos web solo formas de pago que la
  web ofrece para su tipo, se borró el 4-nov (D107.1). Su sembrador (`demo:sembrar`, que los creaba por `create_order`, subía la
  captura de cada transferencia, revisaba «Tarjeta en el local» antes de
  escribir y, sobre el tope, reintentaba con la factura de prueba) se retiró
  el 28-oct con F-18, junto con la exención de su marca en la base. Los
  datos de prueba los siembra B5 (`npm run demo:operacion`, solo local,
  `docs/08`).
- **Pruebas:** `verify:schema` §5d (cada tipo con las formas prohibidas,
  `receipt_required`, lo que vale siempre, la reserva sin platos, 0, 51 y
  «muchos» personas → `invalid_input`, los interruptores invertidos y
  restaurados con una fila de bitácora por interruptor y ninguna al guardar
  lo mismo, el dueño con cualquier forma) y §8l (el encargado de caja
  registra un domicilio en efectivo y una reserva pendiente, que el público
  no tiene con ningún interruptor), la matriz §4b, unitarias
  (`formas-de-pago`, `order-flow-pure` con la ventana de la reserva,
  `validaciones-vivas-del-pedido` con el teléfono, `order-tracking`, `bitacora`) y la e2e
  `pagos.spec` (mesa con «Tarjeta en el local», encendida para la prueba si
  estaba apagada; domicilio y reserva sin tarjeta; reserva sin fecha al
  entrar, con `min` y `max`, transferencia y comprobante hasta la
  confirmación y «Pago en verificación»). Como `app_storage_host()` es el
  host de producción también en la pila local (`docs/26` seguridad-bd-3),
  la e2e sube el comprobante de verdad al Storage local y cambia solo el
  host de la URL en la llamada a `create_order`. Lo que crean se borra al
  terminar: los pedidos de la e2e y el archivo subido, y las filas que la
  anonimización y la supresión de la suite encolan en
  `receipt_cleanup_queue` (por su ruta exacta, nunca por patrón).

## Cambios de 2.3, Órdenes de hoy e historial (2026-10-15)

Fila 2.3 del plan de la fase 2 del dueño (`docs/10`, «Fase 2 del dueño»),
decidida por él. Migración `20261015080000`. **`create_order` no cambia.**

Hasta aquí Panel → Órdenes no filtraba por fecha y «Ver órdenes más
antiguas» servía de historial de 50 en 50 a todo el que tenía `orders.view`.

- **Órdenes es la pantalla del día.** Muestra lo de **hoy** (el día de
  Órdenes: de Quito, y **cambia a las 06:00**, no a medianoche), lo de días
  anteriores que **sigue abierto** (en cocina —nueva, preparando, en camino,
  lista para retirar— o sin pagar) con su fecha a la vista («Del 14 oct») y
  las **reservas que vienen** (de hoy en adelante, en cualquier estado:
  también una cancelada, para contestar «¿sigue en pie mi reserva?»). Las
  pestañas y los indicadores siguen como en H33; «Ver más órdenes» pagina
  dentro de eso.
- **El historial completo** está en **Gerencia → Órdenes**, con filtros por
  fechas, estado, tipo y nombre del cliente en la dirección (un valor raro se
  ignora, regla S11), de 50 en 50 como Órdenes. La lista no muestra datos de
  contacto, pero **eso es de la pantalla**: `orders.history` deja leer la
  fila entera de los pedidos de la sucursal (por la API y al abrir el
  pedido), como antes `orders.view` se la daba a todo el personal. Lo abre el
  permiso nuevo **`orders.history`** («Ver el historial de órdenes»); Órdenes
  muestra el enlace solo a quien lo tiene. **Desde B6.6** ya no es solo de la
  pantalla: el historial sale de la vista `order_history`, sin contacto, y
  `orders.history` ya no da la fila entera (ver «Las decisiones chicas del
  flujo»).
- **Cada fila del historial abre su pedido en Órdenes**
  (`/admin/ordenes?pedido=<uuid>`, `SingleOrderView`): la misma tarjeta,
  abierta y con sus acciones, para un pedido de cualquier día. Así el dueño
  paga al motorizado los envíos de la semana, revierte un cobro de ayer,
  factura, reactiva o elimina, como antes desde «Ver órdenes más antiguas».
  El pedido se carga por su id **sin** la regla del día: la base decide si
  quien pide lo ve (el dueño, todos; `orders.history`, los de su sucursal;
  `orders.view` sin historial, solo los de la regla; si no, «No encontramos
  ese pedido») y vuelve a validar cada cambio; cada botón aparece con su
  permiso, como en la lista. «Abrir» sale a quien puede abrir Órdenes
  (`orders.view` o el dueño); **desde B6.6, solo al dueño**. Las filas de «Últimas órdenes» del inicio
  también abren su pedido, y su «Ver todas» lleva al historial. Esos
  enlaces van sin prefetch (`prefetch={false}`): cada fila es otro pedido y
  la lista no tiene por qué pedírselos todos al servidor al cargar.
- **La base lo hace cumplir.** Con `orders.view` y sin `orders.history`, el
  personal solo **lee** de su sucursal los pedidos de la regla de arriba y
  sus tablas hijas (`order_items`, `order_events`, `order_delivery` y, por
  `order_items`, `order_item_modifiers`). Con `orders.history`, todos los de
  su sucursal, aunque no tenga `orders.view` (**desde B6.6**, solo por la
  vista `order_history`). El dueño ve todo y el cliente sus pedidos, como
  antes. Lo tienen el dueño y Contabilidad; Encargado de
  caja y Empleado no.
- **Una sola regla:** `order_visible_without_history(o)`. La usan las
  policies y Órdenes la pide como columna calculada de PostgREST
  (`order_visible_without_history=eq.true`), así la pantalla del dueño y lo
  que la base deja ver al personal no se separan. «Abierto» es la misma
  «activa» de las pestañas (`KITCHEN_OPEN`, `ACTIVE_OR`); una unitaria lee la
  migración y lo compara.
- **El día cambia a las 06:00** (`orders_day_start`, revisión de 2.3). Con
  el corte a medianoche, a las 00:10 la base ya le escondía al encargado de
  caja un pedido cerrado a las 23:50: revertir el cobro o reactivarlo no
  llegaba a la base (0 filas, sin error) y la tarjeta decía «Este pedido
  cambió en otra pantalla». Ahora, hasta las 05:59 sigue a la vista todo lo
  de ayer. La marca «Del 14 oct» sigue siendo por día de calendario, y las
  cifras de la cabecera también (desde D50, «Ventas de hoy», «Cobrado hoy» y
  «Pagadas hoy» van de 00:00 a 00:00, como Finanzas: ver «La cabecera de
  Órdenes»); `ORDERS_DAY_CHANGE_HOUR` (6) es la misma hora en la pantalla y
  una unitaria la compara con la migración.
- **«Lo de hoy» incluye lo que cambió hoy** (`orders.state_changed_at`, que
  pone el disparador `trg_orders_state_changed_at` cuando cambia el estado,
  el cobro o la forma de pago). No es un adorno: **Postgres exige que la fila
  nueva de un UPDATE siga cumpliendo la policy de lectura de quien la
  cambia** (comprobado en la base local: «new row violates row-level
  security policy»). Sin esta columna, cobrar o cerrar un pedido abierto de
  ayer lo dejaría fuera de la regla y la base rechazaría el cambio; con ella,
  sigue a la vista de quien lo cobró hasta que cambia el día de Órdenes. El
  personal no puede escribir la columna (el guardián `orders_staff_guard` lo
  rechaza); desde D51 (`20261029110000`) tampoco el dueño por la API, porque
  solo se cambia `status` (F-241; antes la podía corregir o sembrar con su
  fecha real). Nace vacía: cuenta desde la migración.
- **Las páginas siguen por hora e id** (revisión de 2.3). Órdenes y el
  historial ordenan por `created_at` y `id` y el cursor `?antes=` lleva los
  dos (`<hora>_<id>`; una dirección vieja, solo con la hora, sigue
  valiendo): dos pedidos con la misma hora en el borde de una página (la
  semilla de demostración los guarda al minuto) ya no se saltan. Cada
  consulta pide una fila de más para saber si hay otra página, así la última
  nunca sale vacía; si una página siguiente queda vacía (se borró algo entre
  medias), dice «No hay más órdenes» con un enlace al principio.
- **Lo que no cambia:** cobrar, cambiar el estado, reactivar y cancelar desde
  la tarjeta (policy de UPDATE, `orders_staff_guard` y los demás disparadores
  de G03/G05), `create_order` y todo lo que suma pedidos (Finanzas,
  Marketing, Contabilidad, Caja): son funciones `SECURITY DEFINER` con sus
  propios permisos y no pasan por estas policies. `verify:schema` §8z lo
  comprueba con el estado de resultados de alguien con finanzas y sin
  historial. Para un pedido cerrado de días anteriores, la tarjeta se abre
  desde el historial (arriba).
- **El seguimiento por enlace no pasa por la regla:** `track_orders_v2`
  responde a quien tenga el uuid (ver «Seguimiento sin cuenta»). Quien vio el
  id de un pedido en Órdenes puede seguir leyendo por ahí su nombre, platos,
  total y estado aunque ya no tenga el historial; no abre pedidos que nunca
  vio (los uuid no se adivinan) ni da contacto. Limitar su antigüedad queda
  para el dueño (**B6.6**: 30 días). La v1 (`track_orders`), que ya nada llamaba, salió de la API.
- **De paso:** quien ve a los clientes (`customers.view`, G06) ya entra a
  Gerencia (faltaba en `PANEL_SECTIONS`); una unitaria exige que todo permiso
  de una pestaña de Gerencia abra Gerencia. `customers.export` solo ya no
  abre Clientes ni Gerencia: la base no le lista los requerimientos
  (`authority_requests_list` pide ver) y la pestaña quedaba en error; suma
  acciones sobre `customers.view`.
- **Pruebas:** `verify:schema` §8z (el día de Órdenes a las 00:10; el
  empleado ve lo de hoy, lo abierto de ayer y la reserva que viene, no lo
  cerrado de ayer ni sus platos ni sus eventos; Contabilidad sí; el dueño
  todo; el inicio del día como borde; el encargado de caja cobra, entrega y
  cancela pedidos abiertos de ayer y siguen a la vista; no escribe
  `state_changed_at`; Finanzas igual) y la matriz §4b;
  `scripts/sql/verificar-ordenes-historial.sql` (los bordes de
  `orders_day_start`; con dos sucursales, lo que cada uno lee de cinco
  tablas —pedido, platos, cambios del plato, eventos y entrega—: el empleado,
  un rol con `orders.history` sin `orders.view` en cada sucursal,
  Contabilidad y el dueño; se detectan los mutantes que dejan a una hija sin
  mirar el pedido, piden `orders.view` al historial, lo sacan de su sucursal
  o mueven la hora del cambio de día); unitarias `ordenes-historial` (día de
  Quito y hora del cambio, cursor de hora e id, filtros de la dirección,
  pestañas, quién entra) y `admin-orders-pure`; e2e `ordenes.spec` (la
  paginación de H33 con un empate en el borde, Órdenes con hoy y lo abierto,
  el historial con sus filtros, abrir desde el historial un pedido cobrado
  de 2024 y revertir el cobro, el historial de 52 con un empate en el borde,
  el encargado de caja sin la pestaña y sin abrir por id un pedido viejo),
  `envios.spec` (pagar al motorizado un envío de 2024 desde el historial),
  `rutas-panel` y `accesibilidad` con Gerencia → Órdenes.

## Cobrar y revertir (3.3 y 3.4, 2026-10-15)

Filas 3.3 («Cobrar con comprobante») y 3.4 («Revertir con motivo, permiso y
contraseña», R35) del plan de la fase 2, decididas por el dueño. Son la pieza
P2 del bloque 3. Migración `20261016020000`, decisión D45 (`docs/09`).

**Registrarlo ya cobrado (B9.3, F-129).** Al crear un pedido desde el panel,
el personal con `payments.confirm` (y el dueño) puede dejarlo «pendiente» o
«pagado», nunca «reembolsado»: eso sale solo de la devolución en dos pasos
(R3). El pagado pide su forma de pago (efectivo, tarjeta o transferencia,
`invalid_input` si falta); así lo espera el turno de caja y lo ve la factura.
**Y la forma de pago de un pedido cobrado ya no cambia** (F-130): de ella
dependen lo que espera el turno y si una devolución sale del cajón. Si se
registró mal, se revierte el cobro (motivo «Me equivoqué de forma de pago»)
y se cobra de nuevo; desde D100, con o sin factura, se corrige con «Corregir
el cobro», en dos pasos (su sección, más abajo). Al cerrar el turno, las
cuentas de una reserva y las reservas para otro día no cuentan como pedidos
sin cobrar (F-138); desde D93 ningún pedido sin cobrar impide cerrar: pasa al
turno siguiente.

Antes de 3.3 «Cobrar», «Verificar pago» y «Revertir pago» eran un PATCH
directo de `payment_status`. El dueño no pasaba por ningún guardián, se
revertía sin motivo aunque el pedido tuviera factura y se cobraba sin elegir
el comprobante. **Desde aquí el cobro y su reversión van solo por RPC.**

**Cobrar: `confirm_payment(p)`.** Recibe
`p = {order_id, from: 'pendiente', expected_total?, expected_due?,
payment_method?, billing?: {type, id, name, email, address}}`. Sin `billing`
vale lo que el pedido ya tiene. `expected_total` (F-249, 28-oct) es el total
que vio quien cobra; la tarjeta lo manda siempre, en texto con centavos, y
sin él (la API, las pruebas) no se mira. Desde D75 (F-266) es el total que
el cuadro mostró **al abrirse**, no el de la tarjeta al confirmar.
`expected_due` (F-262, D75, 29-oct, `confirm_payment` v6) es lo que faltaba
cobrar al abrir el cuadro: el total menos lo que pagó el anticipo de su
reserva (`order_advance_applied`); la tarjeta lo manda cuando ya leyó
`get_charge_rule` (en un pedido sin reserva es igual al total), y sin él no
se mira. Revisa, en orden:

| `error` | Cuándo |
| --- | --- |
| `forbidden` | Sin `payments.confirm` en la sucursal del pedido (el dueño pasa) |
| `not_found` | El pedido no existe |
| `invalid_state` | Está cancelado, ya cobrado (otra pantalla lo cobró) o devuelto; o, con `expected_total`, el pedido ya suma otra cosa (desde F-247 un ticket sin cobrar admite platos con «Cobrar» abierto): el mensaje dice el total nuevo y la tarjeta se pone al día; o, con `expected_due`, lo que falta cobrar ya es otro (un pago del anticipo de la reserva registrado o verificado con el cuadro abierto): «Lo que falta cobrar cambió mientras cobrabas: ahora falta X USD. Revísalo y vuelve a cobrar.» |
| `invalid_input` | Un `expected_total` o un `expected_due` que no es un número; sin forma de pago (efectivo, tarjeta o transferencia) o con otro comprobante |
| `invalid_billing_id` | Con factura: cédula por algoritmo o RUC por formato, nombre de hasta 120 y correo con forma de correo (como `add_billing_to_order`); nunca 13 ni 10 nueves, las identificaciones de consumidor final (revisión de P2) |
| `billing_required` | Consumidor final y, con Facturación encendida, el importe de la factura (`sri_order_invoice_amount`, con el recargo de servicio) pasa del tope de la sucursal del pedido (`sri_buyer_required`; 50,00 exactos pasan) |
| `cash_session_required` | Efectivo del personal sin su turno abierto, con Caja encendida |

- Escribe los datos del comprobante solo si el pedido no tiene factura.
- La marca de cobrado es `order_mark_paid`, interna: la usará también
  PayPhone (3b).
- La factura sale **en la misma transacción**: el disparador diferido de 3.1
  pasa a inmediato con `set constraints`. Así la respuesta trae su `number` o,
  si no se pudo, `invoice_message` (la venta queda «sin comprobante»).
- El panel lo muestra en el aviso.

**El cuadro «Cobrar»** (`ChargeDialog`). Lo usan la tarjeta del pedido y
«Nueva orden» cuando cobra en caja.
- **Lo que se ve es lo que se cobra (D75, F-266):** el cuadro guarda el
  total con que se abrió, lo muestra y lo manda como `expected_total`. Si
  el de la tarjeta cambia con el cuadro abierto (el refresco en vivo trae
  platos que otra pantalla agregó), avisa «El total cambió mientras tenías
  el cuadro abierto: ahora suma X. Revísalo antes de cobrar.» y no cobra
  hasta tocar «Usar el total nuevo», que vuelve a leer la regla. En la
  cuenta de una reserva, «Por cobrar ahora» es ese total menos lo que pagó
  el anticipo y viaja como `expected_due` (F-262). Si la base no cobra, el
  cuadro muestra su `message` y vuelve a leer la regla.
- **En «Nueva orden» (D74, F-257):** «Cobrar y guardar» primero le pide a la
  base el servicio de las líneas (`quote_service_charge`, la misma regla de
  `create_order`) y abre el cuadro con platos + servicio + envío; el cuadro
  dice cuánto es de servicio. `create_order` recibe ese total
  (`expected_total`) y no crea cobrado un pedido por otro monto
  (`invalid_state` con el total que suma la base, el mismo mensaje de
  F-249; `invalid_input` si no es un número). Si la base no da la
  cotización, el cuadro no se abre y avisa «No se pudo calcular el total
  con el servicio…»: se guarda sin cobrar y se cobra desde la tarjeta, que
  usa el total de la base. Sin `expected_total` (la web, la API), como
  antes.
- La forma de pago y el comprobante: consumidor final o factura con los
  datos, precargados con los del pedido.
- Con «Factura con datos» (pedido del dueño del 28-oct), al completar una
  cédula (10 dígitos) o un RUC (13) válidos, el cuadro pide una sola vez
  `billing_buyer_lookup` y trae el nombre, el correo y la dirección de la
  última venta cobrada con factura de ese comprador en el negocio, de
  cualquier sucursal y mientras la facturación se conserva (7 años), aunque
  el pedido ya no tenga su contacto; si nunca facturó aquí, el nombre y el
  correo de su cuenta de cliente (D64, respuesta del dueño del 30-oct). Solo
  llena lo que la caja no escribió en el cuadro (un campo vacío o el nombre
  que trae el pedido; nunca cambia lo que se tecleó ahí) y avisa «Datos
  guardados de esta cédula o RUC (su última factura o su cuenta):
  revísalos.». Sin datos, no cambia nada; un error de la base se muestra
  con su `message`, tal cual. Las reglas (quién, tope, de dónde, hasta
  cuándo, bitácora) están en `docs/02`, «Los datos de la factura por la
  cédula, al cobrar».
- Por encima del tope, consumidor final no se puede elegir y dice por qué.
  En la tarjeta lo lee de `get_charge_rule` (revisión de P2): el tope de la
  sucursal **del pedido** y si su factura, con el recargo de servicio, ya no
  va a consumidor final; si pasa solo por la factura, el cuadro dice cuánto
  suma. En «Nueva orden» todavía no hay pedido: lo lee de
  `get_payment_options` v2 (la sucursal principal, la de los pedidos
  nuevos) con el total, y `create_order` decide con el importe de la factura.
- A consumidor final avisa que la factura ya no se anula.
- En una reserva, que se factura al cobrarla (pregunta 2 del dueño; desde R4, al entregarse).
- La web hace lo mismo en el primer paso del checkout
  (`checkout.billing_required_over_cap`), y `create_order` lo exige
  (`billing_required`, sección 3b).

**Revertir: `revert_payment(p)`.** Recibe
`p = {order_id, reason_code, note?, requested_by?}`. Lo llama el panel con el
JWT de **quien autoriza**, no con el de la caja (`lib/services/authorize.ts`,
un cliente aislado en memoria). Revisa, en orden:

| `error` | Cuándo |
| --- | --- |
| `forbidden` | Quien autoriza no tiene `payments.refund` («Revertir cobros y devolver dinero»; el dueño pasa). El permiso se mira antes que la contraseña |
| `password_required` | Sin la contraseña de quien autoriza de los últimos 5 minutos (`recent_password_auth`: en `amr` una contraseña reciente y la sesión viva en `auth.sessions`; un JWT de una sesión cerrada no sirve) |
| `invalid_input` | El motivo no es de la lista de `revert`, o es «Otro motivo» sin una nota de 3 a 300 caracteres |
| `not_found` | El pedido no existe |
| `has_invoice` | El pedido ya tiene su factura (trae el `number`): el cobro ya no se revierte. Para devolver el dinero, se cancela el pedido (P4) |
| `invalid_state` | No está cobrado o está cancelado |

- Deja el pedido pendiente (sale del turno de caja) y el evento «pago» con
  `reason_code` y la nota.
- Deja la bitácora `orders.payment_reverted`, con el motivo y `requested_by`
  (la cuenta en sesión en el panel, solo si es del personal o el dueño;
  solo como dato).
- **Vale para todos, también el dueño. Al cliente no se le avisa.**

**El cuadro «Revertir pago»** (desde P4c, 21-oct, `components/admin/order-card/RefundDialog.tsx` con `AuthorizeFields`, `:94` y `:252`). Revertir va en dos pasos: la caja lo pide con `request_revert` (`lib/services/order-adjust.ts:75-77`) y un gerente lo autoriza con `decide_refund`; `revert_payment` queda solo como aviso y RevertPaymentDialog se retiró en `36780359` (lo que sigue describe el cuadro de 3.4).
- Pide el motivo de la lista, la nota, el correo de quien autoriza (arranca
  con el de la sesión), su contraseña y, si esa cuenta tiene app
  autenticadora, su código.
- La sesión de la caja no se toca.
- La caja es compartida (revisión de P2): el correo va sin autocompletar y la
  contraseña como `new-password`, con un `name` propio y sin gestores de
  contraseñas, y una línea pide no guardarla en la caja. Si el navegador la
  guardara, cualquiera la rellenaría después.
- Si el pedido ya tiene factura y quien mira puede leerla, la tarjeta no
  ofrece «Revertir» y dice el número.

**El guardián del PATCH: `orders_action_guard`.**
- Corre `BEFORE UPDATE OF status, payment_status, payment_method,
  client_ref` y es `SECURITY INVOKER`: solo mira
  `current_user = 'authenticated'`, el dueño incluido.
- Rechaza con 42501 (403) **todo cambio de `client_ref`** (revisión de P2):
  la clave de idempotencia (DR42) solo la pone `create_order` al crear el
  pedido. Mientras existió la exención de la semilla, eso además impedía que
  el dueño (o quien usara su sesión en la caja) le pusiera la marca a un
  pedido real, revirtiera con la fecha y lo dejara todo como estaba.
- Rechaza con 42501 (403) **todo cambio de `payment_status`** y el de
  `payment_method` de un pedido facturado.
- **Sin excepciones desde F-18** (migración `20261028017000`): hasta ahí, la
  semilla de demostración R37 quedaba exenta cuando el dueño fijaba en el
  mismo PATCH el cobro y la fecha real (`created_at`) de un pedido sin
  factura con su marca (`is_demo_order`). Ya no: con la fecha nueva o sin
  ella, todas las reglas de esta sección valen también para el dueño, e
  `is_demo_order` se borró (`verificar-semilla-r37-fuera.sql` prueba cada
  una).
- La cocina por PATCH sigue igual y, hasta la pieza P4, también cancelar.
- **Desde D51** (migración `20261029110000`) antes que el guardián está el
  privilegio por columna: por la API solo se cambia `status`, así que un
  PATCH de `payment_status`, `payment_method`, `client_ref` o cualquier otra
  columna da 42501 «permission denied for table orders», también el de la
  forma de pago de un pedido sin cobrar (se elige al cobrar). El guardián
  sigue decidiendo los cambios de estado y queda como defensa en
  profundidad para lo demás.

**Nadie inserta pedidos por la API** (revisión de P2): sin la policy de
INSERT del dueño y sin el privilegio para `anon` y `authenticated` en
`orders` y `order_items`. Un pedido ya cobrado por REST se saltaba
`create_order`, `confirm_payment` y el tope. `prepare_invoice` bloquea el
pedido antes de mirarlo, así una reversión a la vez espera o ve la factura.

**Los motivos** viven en `order_action_reasons`, por acción (`cancel`,
`revert`, `void`, `remake`, `courtesy` y `removal`) y código. El panel los
espeja en `lib/order-reasons-pure.ts` con sus textos
`admin.orders.reasons.*`, y `tests/unit/motivos.test.ts` compara las tres
listas.

**Pruebas:**
- `scripts/sql/verificar-reautenticacion-pedidos.sql`: `BYPASSRLS`, las
  formas del JWT, el tope (la marca de la semilla en el público, el personal
  y el dueño, que desde F-18 tampoco exime; 13 y 10 nueves), la reversión,
  el guardián (`client_ref`, la semilla con factura y, desde F-18, también
  sin factura con la fecha nueva, el INSERT por la API) y el importe de la
  factura (el borde, el 10 % de servicio, el envío y el tope de otra
  sucursal). Cada transacción siembra el emisor que necesita (pasa sobre una
  base recién creada).
- `scripts/sql/verificar-semilla-r37-fuera.sql` (F-18): con la marca y la
  fecha nueva, cada regla del guardián rechaza al dueño con su mensaje; el
  pedido con la marca se factura (el web, en la caja «Web») o, en el
  ambiente 2 con Facturación apagada, queda sin comprobante; sobre el tope
  pide los datos; y ningún objeto de la base nombra la marca ni las
  funciones borradas.
- `verify:schema`: §5 (`paid_at` con `confirm_payment` y el PATCH en 403),
  §8l, §8n, §8o (el tope en el borde con el importe de `get_charge_rule`,
  13 nueves, `has_invoice` y el 10 % de servicio pidiendo los datos en el
  acto), §8u2 (la contraseña, la sesión cerrada, la semilla —desde F-18,
  también con la fecha nueva, 403—, `client_ref` y el INSERT en 403) y §8z;
  la matriz §4b.
- Unitarias `motivos`, `authorize`, `cobro`, `roles-y-permisos`,
  `errores-sql` y `validation-y-errores` (`demo-run` se retiró con el
  sembrador R37, F-18).
- e2e `cobro.spec.ts` (siembra y restaura la facturación que necesita),
  más `ordenes.spec.ts` y `envios.spec.ts` ajustadas. En la CI las e2e corren
  con un solo worker.

## Cancelar y anular (3.5, P4, 2026-10-20)

Lo decidió el dueño (R35 y respuestas del 15-oct, `docs/39` §5): **todos,
también el dueño**, cancelan o anulan con un motivo de la lista y la
contraseña de quien autoriza, de hace menos de 5 minutos. Sin aviso al
cliente. Por la API nadie pasa un pedido a «cancelada» (`orders_action_guard`
v2, 403).

| Estado del pedido | Qué se ofrece | Quién autoriza | Qué pasa con el dinero y el stock |
| --- | --- | --- | --- |
| `nueva` sin cobrar | «Cancelar» (`cancel_order`) | quien cambia el estado (`orders.update_status`) o el dueño | El stock vuelve |
| `nueva` cobrada | «Cancelar» abre la **devolución en dos pasos** (P4b) | La caja la pide (`payments.confirm`); la autoriza otra persona con `payments.refund`, o el dueño | Devolución completa (`order_refunds`); el cobro pasa a «reembolsada». El stock vuelve |
| `preparando`, `motorizado`, `retirada` sin cobrar | «Anular con autorización» (`void_order`) | «Anular, corregir y dar cortesías» (`orders.adjust`) o el dueño; con «Error al registrar el pedido», **solo el dueño** (D61) | Todo lo descontado (`stock_consumed`) va a **merma** por insumo (`order_void_waste`); con «Error al registrar el pedido» (una orden del panel que nadie preparó, F-253) **vuelve** al inventario sin merma |
| `preparando`, `motorizado`, `retirada` cobrado | Si el cliente se va: **nada** (R1, no se devuelve). Si la falla es nuestra, está duplicado o se registró por error (D61): la devolución en dos pasos | La caja pide; autoriza `payments.refund` y `orders.adjust`, o el dueño; la registrada por error, **solo el dueño** | Merma por insumo y devolución completa; registrada por error, el stock vuelve sin merma |
| `entregado` sin cobrar | «Anular» (por ejemplo, «Se fue sin pagar») | `orders.adjust` | Merma |
| `entregado` cobrado | «Quitar un plato» con devolución en dos pasos (P6a: `request_item_removal` → `decide_refund`; queda al menos un plato en el pedido; después de la cocina, solo si la falla es del restaurante, R1, como «Salió otro plato», o si se registró por error, D61; con factura, solo cuando ya está autorizada, `order_removal_blocker`). El pedido entero no se devuelve (F-93, Q-B6.10) | La caja pide; autoriza `payments.refund` y `orders.adjust`, o el dueño; por error de registro con la cocina empezada, **solo el dueño** | La devolución del plato y su parte del servicio; lo preparado, a merma (por error de registro, sin merma); con factura con datos, su nota de crédito parcial (P6b) |
| Sin cobrar y que admite platos (`order_items_blocker`: en mesa, nueva, en preparación o servida; para llevar, nueva o en preparación), un plato | «Quitar un plato sin cobrar» (`remove_unpaid_item`, D62), con «Error al registrar el pedido» o «Salió otro plato»; queda al menos un plato | Error de registro con la cocina empezada: **solo el dueño**; «Salió otro plato» (o el error de registro en una orden «nueva»): `orders.adjust` o el dueño | Bajan la línea, el subtotal, el servicio y el total; sin dinero. Error de registro: el insumo vuelve sin merma; «Salió otro plato»: lo usado queda como merma |

**La caja.** Si el turno del cobro en efectivo sigue abierto, el pedido sale
de lo esperado del turno al pasar a «reembolsada» y el dinero sale del mismo
cajón: no hay movimiento. Si el turno ya cerró, la devolución sale del turno
abierto de quien la pide (desde P4b, la caja, con su sesión), en la misma
sucursal, como movimiento «refund» a su nombre y aprobado por quien autoriza;
sin un turno abierto, la base no deja pedirla y lo dice.

**La contabilidad.** El asiento del pedido ya sabía de «reembolsada»
(`acct_order_target`): con el turno abierto, el cobro y la devolución se
anulan; con el turno cerrado, queda el anticipo por devolver
(`customer_refunds_payable`) y el movimiento «refund» lo salda. **Con factura
autorizada en producción (F-24, PR #113 y #117):** la venta y el IVA se
quedan declarados aunque se devuelva el dinero, y lo que la nota de crédito no
cubre va a «Cortesías y pérdidas de servicio» (`service_losses`, consumidor
final) o a «Devoluciones en ventas» (`sales_returns`, con datos del comprador,
mientras la nota no se autoriza); lo hace `acct_order_target`.

**Con factura:** la solicitud de nota de crédito la deja el trigger de H27
(`orders_credit_note_request`) al cancelar o reembolsar; a consumidor final,
bloqueada con su explicación. Se revisa en Gerencia → Facturación.

**Revisión adversaria (20-oct, noche; migración `20261016046000`).** Un
revisor probó con personal de permisos acotados lo que las pruebas (solo con
el dueño) no veían. Desde entonces:

- **La cocina no «des-empieza»:** por la API ningún pedido vuelve a «nueva»
  (salvo reactivar uno cancelado), y «Cancelar» mira el historial: si la
  cocina lo empezó alguna vez, responde que se anule. «Anular» no devuelve un
  pedido cobrado que se entregó alguna vez, aunque lo hayan movido.
- **El stock del pedido no se toca por la API** (`stock_consumed`,
  `stock_restored_at`; `trg_orders_stock_guard`): se podía devolver el mismo
  stock dos veces. `stock_deferred`, que decide si una reserva descuenta al
  empezar, sí se cambiaba por la API hasta D51 (F-265); desde entonces por la
  API solo se cambia `status`.
- **La merma de un anulado sale al costo promedio vigente** (la devolución
  entra a ese costo): el valor del inventario no cambia.
- **Un cobrado en 0** se cancela sin devolución (antes fallaba).
- **El movimiento «refund» queda a nombre de quien autoriza**, y una
  devolución cuenta una sola vez en las alertas de caja (`cash_voids` v2).
- **Pendiente de decidir con el dueño:** con el turno del cobro cerrado, el
  efectivo sale del turno abierto de quien «pidió» (un dato del navegador) o,
  si no, de quien autoriza. Que siempre sea la caja correcta pide dos pasos
  (la caja pide, el gerente autoriza). Y quien tiene «Revertir cobros y
  devolver dinero» autoriza su propia devolución aunque pase el umbral de
  aprobación de caja. **Lo resolvió P4b (abajo).**

### Devolución en dos pasos (P4b, 20-oct, noche; migración `20261016047000`)

Reglas del dueño del 20-oct (`docs/39` §6), con la investigación legal de
`docs/investigacion/sri/devoluciones-y-anticipos.md`:

- **R2 · Antes de la cocina se devuelve.** **R1 · Después, no** si el cliente
  se arrepiente («ya se usó»): el pedido sigue su camino. Solo se devuelve si
  la falla es del restaurante o el pedido está duplicado: la Ley Orgánica de
  Defensa del Consumidor (art. 75) obliga a devolver cuando el servicio sale
  mal. Para que R1 valga, la política se avisa **antes de cobrar** (LODC
  arts. 4.4 y 17, información veraz y completa; el art. 45 no lo pide, según
  la revisión legal del 5-nov; pendiente, con el abogado).
- **R3 · Toda devolución va en dos pasos, con un responsable directo:**
  1. **La caja la pide** (`request_refund`) con su sesión: la base toma esa
     sesión como quien pide (ya no un dato del navegador, F-09) y, en
     efectivo, el turno del que sale el dinero: el del cobro si sigue abierto
     o, si cerró, el turno abierto de quien pide. Necesita `payments.confirm`
     o `payments.refund`.
  2. **Un gerente la autoriza o la rechaza** (`decide_refund`) con su
     contraseña de ahora y `payments.refund` (si la cocina empezó, también
     `orders.adjust`). **Nadie decide lo que pidió**, salvo el dueño. Rechazar
     pide una nota.
- **Mientras se decide, el pedido queda en pausa** (`orders_refund_hold`):
  no cambia de estado, salvo a «cancelada» por la decisión. Si no, la cocina
  podría empezar mientras el gerente llega y la devolución pedida a tiempo se
  perdería por una demora del local. La tarjeta lo muestra («DEVOLUCIÓN
  PEDIDA») a todo el personal, sin montos (`order_refund_request`).
- **Si al autorizar ya no vale** (cerró el turno del que salía el efectivo,
  el pedido cambió), la solicitud queda «vencida» con el porqué y se pide de
  nuevo.
- **El efectivo:** con el turno del cobro abierto no hay movimiento (lo
  esperado baja solo); si cerró, un «refund» en el turno de quien pidió, **a
  su nombre** (lo entrega) y **aprobado por quien autoriza**. El cierre de
  caja bloquea el turno antes de calcular lo esperado (`cash_close` v2,
  F-16c): un cierre y una devolución a la vez no se cruzan.
- **Un pedido cobrado ya no se cancela ni se anula de un paso:**
  `cancel_order` y `void_order` responden `refund_request_required` (o la
  regla R1).

**Revisión adversaria de P4b (20-oct, noche; migración `20261016048000`).**
Nada grave en lo nuevo; se cerraron rutas laterales (F-29 a F-41 de
`docs/41`):

- **Una devolución solo nace de un pedido:** la caja ya no registra un
  «refund» a mano en su turno (`register_cash_movement` v2).
- **La alerta de anulaciones es de quien pidió** (`cash_voids` v3), y
  `decide_refund` la revisa: antes caía en quien autoriza, o en nadie si era
  el dueño.
- **«Revertir pago» no corre con una devolución pedida.** Que revertir un
  cobro en efectivo también vaya en dos pasos es **decisión del dueño**
  (F-30): hoy un gerente puede revertir y anular sin R1.
- **Vence si cambian el total o la forma de pago** mientras se decide.
- **Quien pidió puede retirar su solicitud** (rechazarla con nota), nunca
  autorizarla.
- **Vence sola a las 72 horas si nadie la decide** (B9.1, F-35; respuesta
  del dueño a Q-B9.4): la tarea `refund-expiry` (cada 15 minutos, se pausa en
  Configuración → Automatizaciones) la pasa a «vencida» con una nota, libera
  el pedido y lo deja en la bitácora (`orders.refund_expired`). Si todavía
  hace falta, se pide de nuevo.
- **La pausa llega a las otras pantallas:** pedir, rechazar y vencer tocan el
  pedido para Realtime, y el cuadro recarga la tarjeta si la devolución
  venció.
- **La marca de la tarjeta solo la ve quien ve el pedido**, y la nota de quien
  pidió llega a quien decide.
- **Un negocio no pide ni decide devoluciones de otro** (`order_in_my_tenant`).

## Los botones de la tarjeta y revertir en dos pasos (P4c, 2026-10-20)

El dueño integró la propuesta de
`docs/dueno/negocio/flujo-del-pedido-y-botones.md` (C + D) y la decisión
F-30 («integra todo», 20-oct, noche). Migración `20261016049000`.

| A la vista | En «Más» |
| --- | --- |
| El siguiente paso de cocina, grande | «Cancelar pedido»: une cancelar y anular. En «nueva», cancela; desde la preparación, anula con merma; si está cobrado, abre la devolución en dos pasos |
| «Cobrar» (o «Verificar pago») cuando falta | «Revertir pago»: también en dos pasos (`request_revert` y `decide_refund`, tipo `revert`). No pausa el pedido. Desde D100, «Corregir el cobro» (con o sin factura: `request_payment_fix` y `decide_refund`, tipo `payment_fix`) |
| «Revisar devolución», «Revisar reversión» o, desde D100, «Revisar corrección» si hay algo pedido | «Deshacer cancelación»: solo los primeros 30 minutos (`orders_action_guard` v4 y `order_can_undo`) |

- **Sin «Eliminar» (R6).** Por la API nadie borra pedidos, tampoco el dueño
  (sin la policy `orders_delete_admin` y sin DELETE para `authenticated`).
  Un duplicado o un pedido de prueba se cancela con su motivo. La limpieza de
  datos de prueba va con service_role o SQL y deja el evento «eliminado».
- **`revert_payment` ya no revierte**: responde `revert_request_required`.
  La caja pide con su sesión; otra persona autoriza con su contraseña; el
  dueño puede hacer los dos pasos.
- **Las alertas de caja** cuentan un cobro revertido en efectivo
  («cobro_revertido», `cash_voids` v4) a nombre de quien lo pidió.

## Corregir un plato y dar una cortesía (P5, 2026-10-21)

Fila 3.5 (d) y (e). Migración `20261016050000`. Las dos están en «Más» de la
tarjeta; las pide la cocina y las autoriza quien tiene «Anular, corregir y
dar cortesías» (`orders.adjust`), con un motivo de la lista y su contraseña
de ahora (R35), también el dueño.

| | Corregir un plato (`correct_order_item`) | Dar cortesía (`add_courtesy_item`) |
| --- | --- | --- |
| Cuándo | Desde la preparación hasta la entrega | Desde la preparación; ya servido, solo en el local (restaurante o reserva) |
| Qué hace | Rehace unidades del **mismo** plato (respuesta 6 del dueño) y anota cuál salió mal y por qué | Agrega un plato de la carta a 0 (`line_kind = 'cortesia'`) |
| El inventario | Lo que la cocina vuelve a usar sale como **merma** del pedido | Sus insumos salen como **cortesia** |
| La cuenta | No cambia: la factura y el total quedan iguales | No cambia: la línea va a 0 y **no se factura** (`order_tax_lines` v3) |
| Contabilidad | «Cortesías y pérdidas de servicio» (R5) | La misma cuenta |
| El pedido | Vuelve a «preparando» con «Rehacer: N» en la línea | Vuelve a «preparando» (la cocina la prepara) |

- **`order_adjustments`** guarda cada plato rehecho y cada cortesía: la foto
  del plato, cuántos, lo que costó, el motivo y quién autorizó. Queda
  «pendiente» hasta que el pedido sale, se entrega o se cancela
  (`trg_orders_close_adjustments`). Nadie lo cambia por la API.
- **Sin stock no se rehace:** `order_take_stock` revisa todo antes de mover
  nada (invariante 4) y bloquea en orden de id (invariante 3).
- **La cortesía no entra en `stock_consumed`:** si después se anula el
  pedido, la cortesía ya se hizo y sigue siendo pérdida. Por eso no se da en
  «nueva» (una cancelación no tendría que devolverla).
- **Finanzas:** «Cortesías» va aparte en el estado de resultados
  (`finance_pnl` v2) y, en el presupuesto, con las pérdidas; la cortesía no
  cuenta como plato vendido (`finance_dish_margin` y
  `finance_budget_report` v2).
- **P5b (hecho el 21-oct, PR #119):** Finanzas → Pérdidas muestra lo
  rehecho, las cortesías, lo quitado con devolución y la merma de los
  anulados por plato, motivo y turno (los errores por turno son información
  para RRHH, nunca un descuento); Marketing → Platos muestra los platos con
  más correcciones, solo agregados. Marketing cuenta solo lo vendido
  (`order_items_sold`): una cortesía o un plato quitado no son venta.
- **Si la cortesía es «autoconsumo» con IVA** lo confirma el contador
  (pregunta de la investigación de devoluciones). Hoy no se factura.

## Quitar un plato con devolución (P6a, 2026-10-21)

Fila 3.5 (f), con las reglas R1 a R3 y R6 del dueño. Migración
`20261016060000`. Va en **dos pasos**, como toda devolución (R3):

1. **La caja lo pide** con su sesión: «Más» → «Quitar un plato», elige el
   plato, cuántos y el motivo (`request_item_removal`). La base calcula el
   monto (lo que baja la línea) y de qué turno sale el efectivo.
2. **Otra persona lo autoriza** con su contraseña desde «Revisar
   devolución» (`decide_refund` v4, tipo `removal`): necesita «Revertir
   cobros y devolver dinero» y «Anular, corregir y dar cortesías», o ser el
   dueño. Quien pidió no lo autoriza (salvo el dueño).

| | Antes de la cocina (R2) | Con la cocina empezada (R1) |
| --- | --- | --- |
| Motivos | Todos los de la lista, también «El cliente lo pidió» | Los de falla del restaurante (no por arrepentimiento) |
| El stock | Vuelve al inventario | Vuelve y sale como **merma** (lo hecho se pierde, R5) |

- **El pedido sigue:** no se pausa la cocina ni se cancela. La línea baja
  (`quantity` y `subtotal`); si se quita entera, queda **«quitada»** a 0
  (R6: no se borra) y la tarjeta la marca. Bajan `orders.subtotal` y
  `orders.total`, y `stock_consumed`, para que una cancelación posterior no
  devuelva lo mismo dos veces.
- **Quitar el último plato es cancelar:** la base lo rechaza y pide
  «Cancelar pedido».
- **El dinero:** `order_refunds` de tipo `partial`. En efectivo, con el turno
  del cobro abierto, sale del cajón (lo esperado baja con el total); si ya
  cerró, un movimiento «refund» en el turno abierto de quien pidió. Cuenta en
  las alertas de caja de quien lo pidió (`cash_voids` v5, «plato_quitado»).
- **La factura (`order_removal_blocker`):** con la factura sin autorizar, se
  espera. Con factura **con datos** del cliente (P6b), al autorizarse la
  devolución queda una solicitud de **nota de crédito parcial** por lo
  quitado («item_removed», con sus líneas y su monto), que Gerencia →
  Facturación emite; solo una factura de antes de P6b (sin saber qué línea
  es cada plato) lo sigue bloqueando. A **consumidor final** se puede: la
  factura no cambia y lo devuelto es pérdida (F-24).
- **Los libros (`acct_order_target` v4):** baja la venta del pedido; con
  factura autorizada en producción, la venta y el IVA se quedan como se
  declararon y lo devuelto va a «Cortesías y pérdidas de servicio»
  (consumidor final). Lo mismo con una devolución completa.

## La reserva descuenta su stock el día de la reserva (4.4, 2026-10-21)

Fila 4.4 del plan del dueño. Migración `20261016070000`.

- **Reservar no aparta ingredientes** (`create_order`): una reserva con
  platos con receta queda con `stock_deferred` y sin `stock_consumed`. Antes
  los apartaba al reservar, aunque fuera para dentro de semanas.
- **La cocina la empieza y se descuenta** (`order_status_guard` v3): al salir
  de «nueva», con los platos de ese momento (si se quitó uno antes, ya no
  cuenta). Vale también si el personal la avanza por la API:
  `orders_staff_guard` deja pasar `stock_consumed` y `stock_deferred`, que
  fija `order_status_guard` en el mismo UPDATE. El guardián no mira quién los
  cambió; desde D51 eso ya no importa, porque ningún PATCH los alcanza (abajo).
- **Nadie se la salta** (D51, F-265, migración `20261029110000`): por la API
  nadie apaga `stock_deferred` (solo se cambia `status`) y una reserva con
  insumos por descontar no nace en un estado de cocina (`orders_birth_guard`:
  `create_order` responde `internal_error` y no la crea). El panel no lo
  hacía: sus reservas van por `create_reservation`, que nace «nueva».
- **Si la receta se carga después de reservar, igual se descuenta al
  empezar** (D53, F-255, migración `20261029130000`): `create_order` decide
  al reservar con las recetas de ese momento, así que una reserva de un
  plato que todavía no tenía receta nacía sin aplazar y nunca descontaba.
  Desde `order_status_guard` v6, la reserva (o la cuenta de una reserva) que
  la cocina empieza —desde «nueva», o al reactivarla— sin haber descontado
  nada descuenta con las recetas de ese día. Si el plato sigue sin receta no
  hay nada que descontar. Solo al empezar: servirla o volverla a la cocina
  no descuenta después, así lo que faltó al empezar no se descuenta dos
  veces y las 5 cuentas de prueba ya servidas de la base del dueño quedan
  como están hasta su respuesta (pregunta 13 del PDF).
- **Si algo no alcanza**, se descuenta lo que hay y queda anotado en el
  pedido («La reserva empezó sin stock suficiente…»): la cocina no se
  detiene y el inventario se corrige con un ajuste.
- **Cancelada antes de empezar**, no hay nada que devolver; después, vuelve
  lo descontado, como siempre.
- **Finanzas cuenta la venta de una reserva el día del evento**
  (`order_sale_at`, en el estado de resultados, el margen por plato, el
  presupuesto, la proyección y el IVA de Finanzas).

Con R4 (la reserva se factura al entregarse y el anticipo es un pasivo),
una reserva queda en el día del evento en stock, factura, libros y Finanzas.

## El aviso de la política de devolución (R1, 2026-10-21)

La ley del consumidor pide informar de forma veraz y completa antes de
contratar (LODC arts. 4.4 y 17), así que la política de no devolución se avisa
**antes de cobrar**. El art. 45, que se citaba aquí, no lo dice: lo corrigió
la revisión legal del 5-nov (`dueno/informes/revision-2026-11-05/`). Por eso:
- **en la web**, el paso del pago la muestra en los 7 idiomas
  (`checkout.refund_policy_note`);
- **en la caja**, el cuadro de «Cobrar» le recuerda a la cajera que la diga
  (`admin.orders.charge.refund_policy`).

El texto es provisional: lo revisa el abogado con los términos nuevos (fila
9.1).

## Anular a tiempo lo que no se paga (4.2, 2026-10-20)

Un pedido en «nueva» que nadie pagó se cancela solo cuando pasa el plazo de
Configuración → Datos («pedidos abandonados», en días; las reservas cuentan
desde su fecha y un pedido reactivado, desde su último cambio). Una
transferencia con comprobante no se cancela aunque nadie la haya verificado
(verificarla a tiempo es de 6.4), y la conservación mensual ya no cancela un
pedido cobrado que se quedó en la cocina: lo resuelve una persona. Lo hace `cancel_expired_unpaid`, que corre cada 15 minutos
(tarea `unpaid-expiry`, que el dueño puede pausar en Configuración →
Automatizaciones) y también en la conservación mensual: una sola regla. Deja
el motivo «No llegó el pago» en el pedido y en su evento, y el stock vuelve.
El anticipo (4.3) y el comprobante después (6.4) sumarán aquí sus plazos.

## El pedido guiado (6.1, parte A-2, 2026-10-21)

Migración `20261017010000`, `create_order` v18. La web pide paso a paso
(`docs/42`) y la función aprende cuatro cosas, todas validadas antes de
escribir:

- **El local.** El público puede mandar `branch_id`: vale solo una sucursal
  abierta de su negocio con `web_orders`; sin él, la principal, como antes.
  El personal, cualquiera abierta de su alcance (G03).
- **La mesa** va de 1 al `table_count` de esa sucursal (antes, 1 a 9 fijo).
- **«Agrégale».** Cada línea puede traer `addons = [{menu_item_id,
  quantity}]`: productos simples (sin variantes ni alcohol) de una categoría
  `is_addon` (Extras y Porciones). Se guardan como **líneas hijas**
  (`parent_item_id`), con la cantidad por la del plato y el precio de la
  carta, y descuentan su stock como cualquier línea; cuentan para el tope de
  50 líneas y 99 unidades. Lo que el cliente diga del precio se ignora.
- **Las alergias de cada plato.** `allergens` = claves del enum `allergen`
  (14 desde D129, con la piña y el ajo; el tope es el del tipo). Piden `health_consent`, igual que `allergy_notes`, y se borran
  solas si el pedido pierde ese permiso y, al plazo de contacto, con el
  contacto del pedido, esté cerrado o no (D63).
- **Los especiales para reservas.** Un plato de una categoría
  `reservation_only` solo se vende en una reserva desde
  `reservation_specials_min_people` personas (20, de Configuración), salvo
  que diga `also_regular`; si no, `item_not_available`, antes de tocar el
  stock.

La web manda lo de «Agrégale» y las alergias dentro de cada línea
(`cartToItems`, sin precios) y el local en `branch_id` (`buildOrderPayload`).
Quitar un plato (P6a) no quita sus líneas hijas: se quitan aparte, cada una
con su devolución (A-3 las muestra juntas en la cocina).

## Las reservas por cuentas (6.1, parte B-1, 2026-10-22)

Migración `20261017030000`, `create_order` v19 (tablas y funciones en
`docs/02`; el diseño en `docs/42`). Una reserva tiene de 1 a 8 cuentas y
**cada cuenta es un pedido**: la cocina, el cobro, la factura, la caja y los
libros de siempre. El anticipo vive aparte, en «Pagos de la reserva».

**Crear.** `create_reservation` valida todo antes de escribir y llama a
`create_order` una vez por cuenta con platos, en la misma transacción: si una
falla (un plato agotado, un especial que no corresponde) no queda nada y la
respuesta dice qué cuenta. La web reserva con platos y paga **todo o la
mitad** por transferencia con su comprobante; lo calcula la base (la mitad,
redondeada al centavo, hasta 100 000 por pago) y queda `por_verificar`. El
personal además puede dejarla «sin pagar todavía» o registrar lo pagado y
cómo (el efectivo, en su turno); si reserva desde la web con su comprobante,
el pago queda por verificar como el del público. Las alergias del grupo van
en el pedido de cada cuenta con platos (y en la cuenta que pide después en
el local); las notas, en el primero (revisión de B, F-58).

**Lo pagado queda en cada plato.** Al verificar un pago,
`reservation_apply_advance` reparte lo verificado entre las líneas pedidas
al reservar (`preordered`) de las cuentas sin cobrar, en proporción y hasta
su subtotal (`order_items.prepaid`); el centavo del redondeo va a la línea
más grande. Lo de las cuentas ya cobradas no se mueve. Lo que se pide en el
local no tiene anticipo.

**Cobrar una cuenta.** El pedido sigue `pendiente` (y sin forma de pago:
`payment_method = 'pendiente'`) hasta que la cuenta paga en el local con la
forma que elija; `confirm_payment` lo cobra por su total y la parte del
anticipo ya entró antes:
- el cuadro «Cobrar» lee `advance_applied` y `amount_due` (lo que falta) de
  `get_charge_rule`;
- **no se cobra mientras la reserva tenga una transferencia por verificar**
  (`reservation_payment_pending`): verificada después, ese dinero ya no
  tendría platos donde quedarse;
- **la caja** (`cash_expected`) espera solo lo que faltaba, y el anticipo en
  efectivo en el turno de quien lo registró;
- **los libros**: el pago verificado entra al banco o a la caja contra
  «Anticipos de clientes» (pasivo, fuente `reservation_payment`); al cobrar
  la cuenta, la venta va por su total, el dinero de ahora por lo que faltaba
  y el anticipo sale de «Anticipos de clientes». Si la reserva todavía no se
  consumió (R4), lo de ahora también queda como anticipo;
- **la factura** va por el total con **dos formas de pago** (la del anticipo,
  en proporción a sus pagos, y la de ahora; el centavo del redondeo en la de
  ahora): `electronic_invoices.payments`, varios `<pago>` en el XML y una
  fila por forma en el RIDE.

La reserva se cierra sola cuando ninguna cuenta con pedido sigue pendiente
y al menos una pagó (al cobrar o al cancelar una cuenta); si una cuenta sin
cobrar pide algo más en el local, se vuelve a abrir (F-61). Si el anticipo
cubrió toda la cuenta, la factura va por la forma del anticipo (F-64).

**Agregar en el local.** `add_order_items` (personal) suma platos al pedido
de la cuenta con las mismas reglas de precio y stock (`create_order` con
`ojo.append_order`): sube su total, anota el ajuste y, si ya estaba servido,
vuelve a la cocina. Una cuenta vacía recibe su primer pedido. La ventana de
la fecha no se mira: la reserva puede ser de hace dos horas.

**Dividir la cuenta al llegar (22-oct, `20261017040000`).** El personal
agrega cuentas (hasta 20), les cambia el nombre y pasa platos, o algunas
porciones, de una cuenta sin cobrar a otra (`move_reservation_item`). Lo
pagado por el anticipo va con el plato, en proporción si se pasa una parte:
la suma de la reserva no cambia y cada cuenta se cobra y se factura por lo
suyo. Las dos cuentas tienen que estar en la misma etapa de cocina: si ya
empezó, lo descontado pasa de un `stock_consumed` al otro sin mover el
inventario, y una cuenta servida que recibe un plato sin servir vuelve a
«Preparando». Ninguna cuenta se queda sin platos: si todo lo suyo es de
otra persona, se le cambia el nombre. El costo de venta ya registrado queda
en el movimiento de la cuenta que lo pidió; si la que recibe se cancela,
devuelve lo que trae. Las alergias del plato van con el permiso de salud
(F-272): si la cuenta que lo recibe no lo tenía, toma el de la cuenta que lo
pasa (invariante 15).

**Lo que no se hace suelto.** Una cuenta con parte pagada por el anticipo, o
con platos pedidos al reservar mientras la reserva tiene un anticipo
verificado o por verificar (`order_reservation_locked`, F-60), no se
cancela, anula, devuelve, revierte ni se le quita un plato desde su tarjeta
(`reservation_advance`): se resuelve desde la reserva. Una reserva con
anticipo verificado no se cancela (`refund_request_required`): primero se
devuelve (en dos pasos, parte B-2); con una transferencia por verificar
tampoco: primero se verifica o se rechaza con su motivo (F-63). Si no,
`cancel_reservation` la cancela con motivo y la contraseña de quien
autoriza (R35).

**Las tareas.** `cancel_expired_unpaid` no toca las cuentas una por una: una
reserva de la web sin ningún pago verificado ni por verificar se cancela
sola **24 horas antes** de su hora (provisional, pregunta del dueño); con un
comprobante por verificar no se toca (R7). La conservación no cancela una
cuenta con anticipo, y `discard_receipt` no descarta el comprobante de una
reserva.

**El seguimiento** (`track_orders_v2`) trae de cada cuenta su `reservation`:
el nombre de la cuenta, cuántas son, el estado de la reserva y del
anticipo, lo pagado y lo que falta.

Queda para B-2: devolver el anticipo en dos pasos, cambiar la fecha,
cancelar una cuenta sola con nuevo reparto, el flujo de caja de Finanzas
con los anticipos y la tarjeta en línea para el anticipo.

## El comprobante después (6.4, B6.1, 2026-10-24)

Migración `20261024010000`, `create_order` v21 y `create_reservation` v2. El
dueño lo pidió el 14-oct («comprobante fácil») y lo aprobó con Q-B6.1 y Q-B6.9
del plan de cierre.

**Crear sin captura.** La transferencia del público ya no exige la captura para
crear el pedido o la reserva. Sin ella:
- el pedido nace `pendiente` con `receipt_deadline_at`: **2 horas** si es un
  pedido, **24** si es una reserva (Configuración → Datos:
  `receipt_deadline_hours_order`, de 1 a 12, y
  `receipt_deadline_hours_reservation`, de 2 a 72); la respuesta trae
  `receipt_deadline_at`;
- la reserva de la web nace sin pago del anticipo y con su
  `receipt_deadline_at` (24 horas); un teléfono no deja más de 3 reservas
  esperando su captura (`too_many_unpaid`, como el tope de 5 pedidos sin
  pagar);
- lo que registra el personal no tiene plazo ni pide captura.

**Subirla después.** `attach_order_receipt({order_id, receipt_url})`, desde el
seguimiento (el recuadro «Sube la captura», con la galería, «Tomar foto» o un
PDF) o desde «Mis pedidos» (lleva al seguimiento). La llave es el id del
pedido, como en `track_orders_v2`. La base exige:
- que el archivo exista en `payment-receipts`, sea de la última hora y no
  esté en otro pedido ni pago (`receipt_not_found`, `in_use`): una URL
  inventada o un archivo viejo del bucket no sirven;
- un pedido por transferencia, sin cobrar ni cancelar (`not_transfer`,
  `already_paid`, `invalid_state`) y **sin captura**: una captura subida no
  se cambia desde la web (`receipt_exists`), así quien tenga el enlace no
  reemplaza la buena; si el cliente se equivocó de archivo, escribe al local;
- 5 intentos por hora por pedido y 10 por minuto por conexión
  (`rate_limited`).

Deja el evento `comprobante` en el pedido. En la cuenta de una reserva de la
web la captura es la del anticipo: crea el pago `por_verificar` por todo o la
mitad de lo que tienen sus cuentas en ese momento (como `create_reservation`);
con un pago por verificar responde `receipt_exists`, verificado
`already_paid` y, si se lo rechazaron, acepta otra: el rechazo le da otro
plazo completo desde ese momento (`reservation_receipt_deadline`, F-82). El
seguimiento dice cuánto transferir (`advance_expected`, con
`reservation_advance_expected`, la misma cuenta; F-84) y la cuenta dice
«Anticipo por transferir» en vez de lo que falta en el local.

**Sin captura no hay cocina.** `order_status_guard` v4 no deja pasar de
«nueva» (o de «cancelada») a la cocina una transferencia de la web sin cobrar
y sin captura, ni la cuenta de una reserva de la web sin anticipo por
verificar ni verificado: `P0001` con `detail = 'receipt_missing'` y un
mensaje para el personal. La regla vive en una sola función,
`order_receipt_missing`, que también es la columna calculada
`receipt_missing` de la tarjeta de Órdenes: «Esperando la captura · vence el
…» en lugar del paso de cocina. Si el dinero llegó por otra vía (la captura
por WhatsApp), el personal lo cobra («Verificar pago») y entonces pasa.
Lo del personal y lo cobrado no la piden. Un pedido anulado por el plazo no
vuelve a la cocina: «Deshacer» lo reactiva como «Nueva» y le da otro plazo
desde ese cambio (`order_receipt_deadline`, F-83). Tampoco se despacha sin
captura (`canDispatch`).

**Al vencer.** `cancel_expired_unpaid` v6 anula el pedido sin captura cuando
pasa su `receipt_deadline_at`, con «No llegó el pago» y la nota «el
comprobante de la transferencia no llegó a tiempo (plazo: …)»; el stock vuelve
con el trigger de siempre. La reserva de la web sin captura vence a su plazo
(24 horas desde que se hizo), **no 24 horas antes de la fecha**: una reserva
hecha 20 horas antes tiene su día para subirla; tras un rechazo, otro plazo
desde el rechazo (F-82), y la nota lo dice. La que nunca tuvo plazo ni
rechazo sigue la regla de antes. Solo vence una transferencia: si el personal
cambió la forma de pago, ya no (F-86). Lo que tiene captura nunca se anula
solo (R7).

**F-40 cerrada.** Una transferencia con su captura sin verificar puede ser
dinero que ya llegó: `cancel_order` v5 solo la cancela sin cobrar con el
motivo «No llegó el pago» (`payment_not_received`, revisado el banco); con
otro motivo responde `receipt_unverified` (si el dinero llegó, se cobra y se
devuelve en dos pasos, R3). Efecto buscado: esas cancelaciones quedan todas
con «No llegó el pago»; el motivo real (duplicado, a pedido del cliente…) se
registra en la devolución cuando el dinero sí llegó. **Desde B9.3 (F-134)**,
anular (`void_order`, con la cocina empezada) aplica lo mismo: sin cobrar,
por transferencia y con su captura, solo con el motivo «Se fue sin pagar»
(`unpaid_left`); si no, `receipt_unverified`.

**La policy del bucket no cambió.** Subir sigue siendo anónimo, con nombre al
azar y la ruta `AAAA-MM-DD/<hex>.<ext>`; un archivo solo vale cuando una RPC
lo liga (`create_order`, `create_reservation` o `attach_order_receipt`) y el
bucket es privado. El plan proponía una carpeta por pedido con una URL firmada
de subida; no hizo falta: la llave del pedido, el archivo reciente y de nadie
más dan la misma garantía sin cambiar `is_receipt_url`, `receipt_path`, la
conservación ni la cola de borrado. Dos llamadas con el mismo archivo se
turnan (`pg_advisory_xact_lock`, F-85). **Límite que hubo (F-85):**
`create_order` y `create_reservation` validaban solo la forma de la URL al
crear con la captura (desde 1.7): una URL inventada al crear saltaba el
bloqueo de la cocina. **Desde la migración `20261028010000`** crear con la
captura sigue la misma regla y el mismo candado (`receipt_claim` y
`receipt_in_use`; «Formas de pago del público»).

Pruebas: `scripts/sql/verificar-comprobante-despues.sql` (§1–§7; §9, F-85:
crear con una URL sin archivo, un archivo viejo o uno ya usado, en pedido y
reserva, también del personal, y el reintento con la misma clave),
`verificar-reservas.sql` §2e, `verify:schema` §5d (los cuatro tipos entran
con su plazo) y §5e (el ciclo por la API: crear, subir, ligar, cocina e
intentos; desde F-85 también crear con una URL sin archivo o con una
captura ya ligada), `tests/unit/comprobante-despues.test.ts`,
`pedido-guiado.test.ts`, `reservas-cuentas.test.ts` y la e2e `pagos.spec.ts`
(la reserva y un pedido para llevar sin captura).

## Las decisiones chicas del flujo (B6.6, 2026-10-24)

Migración `20261024035000`. El dueño respondió «sí» a Q-B6.4, Q-B6.5, Q-B6.6
y Q-B6.7 del plan de cierre.

**Volver a la cocina con motivo (F-46).** Hasta aquí, quien cambia estados
podía regresar por la API un pedido entregado a «preparando» sin dejar por
qué. Ahora:
- «Más» → **«Volver a la cocina»** (`reopen_order`): un pedido **entregado,
  listo para retirar o en camino** vuelve a «Preparando» con un motivo de la
  lista `reopen` («Se cambió el estado por error», «Faltó entregar algo del
  pedido» u «Otro motivo», con su nota de 3 a 300 caracteres). **Desde D94**
  (F-268, 3-nov) no un domicilio que ya salió («En camino» o entregado): se
  entrega lo que se pidió y lo que falte va en una orden nueva. Lo hace quien
  tiene `orders.update_status` en la sucursal, o el dueño; el motivo queda en
  el evento del pedido y en la bitácora (`orders.reopened`, con el estado del
  que volvió). No toca montos, stock ni factura (la del pedido no se repite).
- Por un PATCH nadie, tampoco el dueño, vuelve a «preparando» un pedido
  entregado, listo o en camino (`orders_action_guard` v6). Avanzar la cocina
  sigue igual (desde D52, solo al paso siguiente de su tipo: «El orden de la
  cocina en la base y la revisión de los platos»).
- Rehacer un plato sigue en «Corregir un plato» (P5), que deja la merma;
  «Volver a la cocina» es para un toque equivocado o algo que faltó entregar.
- Quien no cambia estados recibe `forbidden` antes de que se busque el pedido
  (un pedido que existe y uno que no le responden lo mismo), y el personal
  solo vuelve a la cocina lo que ve en Órdenes; lo cerrado de días
  anteriores, el dueño (F-94).
- **Límite (F-93):** un pedido cobrado y entregado sigue contando como
  entregado después de volver a la cocina (`order_was_delivered` mira el
  historial a propósito, desde P4b): ya no se anula ni se devuelve desde el
  panel. El cuadro lo avisa antes. **El dueño lo confirmó (Q-B6.10, 25-oct):
  no se devuelve; se prepara y se entrega.** Desde entonces la tarjeta no
  ofrece «Cancelar pedido» en ese caso (`order_delivered_paid`, migración
  `20261027220000`; `cancelar.spec.ts`).

**«No retirado» (R1).** Un pedido **para llevar ya cobrado** que nadie retira:
- «Más» → **«No lo retiraron»** (`close_not_picked_up`) lo cierra
  **entregado** con `orders.not_picked_up_at` y el motivo `not_picked_up` en
  su evento: **la venta cuenta** (R1: lo pagado no se devuelve), y no se
  mueven el stock ni el dinero. Pide `orders.update_status` en la sucursal o
  ser el dueño, el pedido en preparación o listo y que no tenga una
  devolución pedida (primero se resuelve). Sin cobrar no se cierra así: se
  cancela con su motivo («El cliente no llegó»).
- La marca solo la pone esa función: por la API nadie la cambia (el
  disparador `trg_orders_action_guard`, que solo corre con sus columnas,
  ahora también mira `not_picked_up_at`) y un «No retirado» no vuelve a
  la cocina.
- La tarjeta y el historial lo dicen («No retirado»), y el seguimiento del
  cliente muestra «No retirado» con una nota, en los siete idiomas. Ese
  cambio no manda el aviso «Entregado» al teléfono (`orders_push_notify` v2,
  F-95).

**La foto de los borradores (F-52, Q-B6.5).** Los borradores siguen
borrables (nóminas y sus ajustes, líneas manuales de una salida, reparto de
utilidades, asientos manuales, ausencias, turnos, la cuenta de un origen
contable y las claves de integración), pero cada borrado deja la fila
completa en `deleted_rows`: un asiento con sus líneas, una nómina con sus
roles y sus rubros, un reparto con sus líneas. La bitácora solo trae la
referencia (`{deleted_row: id}`), porque también la ve quien tiene
`audit.view` y estas filas traen sueldos, salud o cuentas; la foto la lee
solo el dueño. Lo que se rehace solo no deja foto: un asiento automático (lo
borra `acct_rebuild_entry_lines` cuando su origen ya no lo pide), el
borrador del cierre del ejercicio (lo rehace `acct_close_year`), las líneas
calculadas de una salida (las rehace cada recálculo) ni lo que una función
crea y borra en la misma transacción (F-97). La foto de lo de RRHH caduca con
su dato: `run_scheduled_retention` v9 borra la de las ausencias con el plazo
de salud y la del resto con el de la nómina, salvo la de una persona con un
documento retenido por un juicio (F-98).

**El historial sin contacto y el seguimiento a 30 días (2.3, Q-B6.7).**
- Gerencia → Órdenes lee la vista **`order_history`**: solo las columnas de
  la lista (sin teléfono, dirección, factura ni comprobante) y los platos.
  Las policies de `orders` y sus hijas perdieron el brazo de
  `orders.history`: con ese permiso ya no se lee la fila entera de un pedido
  viejo, y «Abrir» la tarjeta desde el historial queda para el dueño. Lo de
  hoy sigue igual con `orders.view`.
- La vista corre con los permisos de su dueño (por eso se salta las
  policies) y su propio filtro exige ser el dueño o tener `orders.history` en
  la sucursal; es `security_barrier` y **solo se lee**. En Supabase una vista
  nace con permiso de escritura para `anon` y `authenticated` y esta es
  actualizable: sin el `revoke`, quien tiene el historial habría cambiado
  pedidos a través de ella sin las policies (F-92, encontrado antes del
  commit). `scripts/verificar-privilegios.mjs` ahora falla si una vista de
  `public` se puede escribir.
- El enlace de seguimiento (`track_orders_v2` v6) vale **30 días** desde el
  pedido (una reserva, desde su fecha), lo mismo que el teléfono recuerda el
  pedido, y dice si se cerró como «No retirado».

La revisión adversaria (Sonnet) no encontró huecos de permisos: una media de
diseño (F-93, mitigada y para el dueño) y bajas corregidas (F-94 a F-98).

Pruebas: `scripts/sql/verificar-decisiones-del-flujo.sql` (§1–§6, con dos
mutantes comprobados), `verificar-avisos-push.sql` §3e, `verificar-ordenes-historial.sql` §2–§3 (lo que cada
uno lee de las tablas y de la vista; la vista no cambia pedidos ni tiene
contacto), `verify:schema` §8z y §4b, `verificar-privilegios.mjs` (las
vistas solo se leen), las unitarias `motivos`, `bitacora`, `order-tracking`
y `funciones-publicas`, y la e2e `cancelar.spec.ts` («Volver a la cocina» y
«No lo retiraron»).

## Los restos de las reservas por cuentas (B6.7, 2026-10-24)

Migración `20261024040000`. Lo que `docs/42` dejó «para después de B», salvo
devolver el anticipo (B11.5) y la conservación de sus comprobantes (B9).

- **Cambiar la fecha** (`reschedule_reservation`, «Cambiar fecha» en la
  reserva): la reserva y los pedidos de sus cuentas pasan a la fecha y hora
  nuevas, en la misma ventana que al reservar (hasta 90 días). Solo mientras
  la cocina no empezó ninguna cuenta (4.4: el stock se descuenta el día que
  empieza); deja un evento en cada pedido vivo y la bitácora. La fecha nueva
  llega también a las cuentas canceladas, por si se deshace la cancelación. Lo hace quien
  registra pedidos (`orders.create`) en la sucursal, o el dueño.
- **Cancelar una cuenta sola** (`cancel_reservation_account`, «Cancelar esta
  cuenta»): con un motivo de la lista y la contraseña de quien autoriza
  (R35), como cancelar la reserva. Su pedido se cancela y lo que el anticipo
  había pagado de sus platos se reparte en lo pedido al reservar de las otras
  cuentas sin cobrar (`reservation_apply_advance`). No se cancela: una cuenta
  cobrada o que la cocina empezó (se resuelve en su tarjeta), la última con
  pedido (se cancela la reserva), con una transferencia por verificar, ni si
  el anticipo verificado pasa lo que queda pedido en las otras cuentas
  (`refund_request_required`: primero se devuelve la diferencia, B11.5, o se
  pasan los platos).
- **Juntar dos cuentas** (`merge_reservation_accounts`, «Juntar con…»):
  todos los platos de una cuenta pasan a otra de la misma reserva, con lo que
  pagó el anticipo, sus cambios y lo que ya se descontó del stock; el dinero
  de la reserva no cambia. La que se junta queda cancelada con el motivo
  `account_merged` («Juntada»; su tarjeta dice «Se juntó con otra cuenta de
  la reserva» y no avisa «Cancelado» al teléfono). Las mismas reglas que pasar
  un plato: las dos sin cobrar, en la misma etapa de cocina y sin cortesías,
  cambios ni devoluciones; si la que recibe estaba servida, vuelve a
  «Preparando». A una cuenta sin platos no se junta nada: se le cambia el
  nombre a la otra. Pide `orders.create`, como pasar un plato o agregar
  platos (no la contraseña de quien autoriza: no mueve dinero ni stock), y la
  cuenta juntada no se reactiva (F-101).
- **El stock de cuentas que se mezclan (F-100, de la revisión).** Una cuenta
  de reserva aplaza su stock al día de la reserva solo si nació con platos
  con receta; si nació sin ellos, lo que se le agrega se descuenta al momento.
  Antes de pasar o juntar platos entre dos cuentas sin empezar con distinto
  estado, las dos pasan a aplazar (lo ya descontado vuelve al inventario y la
  cocina lo descuenta al empezar), y entre dos que descuentan al momento lo
  descontado viaja con el plato (`reservation_defer_stock`,
  `move_reservation_item` v2). Antes el descuento se perdía o se duplicaba.
- **El flujo de caja con los anticipos** (`finance_cashflow` v3, `docs/38`
  §4): el anticipo entra el día que se verifica (`advances`) y la cuenta
  cobrada suma solo lo que faltaba (su total menos lo que pagó el anticipo);
  lo por cobrar ya no cuenta lo pagado con el anticipo. Antes, el anticipo no
  aparecía el día que entraba y la cuenta lo sumaba entero al cobrarse.

La revisión adversaria (Sonnet, dos pasadas) no encontró fallas de dinero:
el anticipo se cuenta una vez al juntar o cancelar y luego cobrar (caja,
factura con dos formas de pago, libros y seguimiento). Encontró F-100 (el
stock, alta) y F-101 y F-102 (bajas), cerradas.

Pruebas: `verificar-reservas.sql` §10–§14 (con tres mutantes),
`verificar-sembrador-finanzas.sql` §2 (la fórmula nueva con meses sembrados),
la matriz §4b, `reservas-panel.test.ts` y la e2e `reservas-panel.spec.ts`
(cambiar la fecha, juntar y cancelar una cuenta; el cuadro en cuatro anchos).

## El anticipo de una reserva: devolverlo, «No llegó» y el cierre diario (B11.5, 2026-10-25)

> **Desde la revisión del 27-oct (F-187 a F-198, `docs/02`):** la devolución y «No llegó» trabajan
> con **lo que queda** del anticipo: si alguien de la reserva ya pagó su cuenta, esa cuenta se queda,
> se cancelan solo las que no se cobraron y la reserva queda cerrada. En una reserva cerrada con
> anticipo sin usar aparecen «Devolver el anticipo» y «Retener el saldo». Cambiar la fecha cuando
> ya no se devolvía no la vuelve a devolver. Por transferencia, lo devuelto sale del banco en los libros.

Migración `20261027580000`; el detalle de las funciones está en `docs/02`.
La política es la provisional de Q-B11.3 (falta el abogado).

- **Devolver el anticipo** (Órdenes → Reservas → la reserva): quien cobra
  lo pide (en efectivo, de su turno abierto, o por transferencia) con un
  motivo de la lista. Hasta 48 horas antes se devuelve todo; después, solo
  si la causa es del restaurante (sin stock, un error al registrar o una
  reserva duplicada). Lo autoriza otra persona con permiso, o el dueño, con
  su contraseña (en el mismo equipo o después); autorizada, la reserva y sus
  cuentas se cancelan. Solo con todas las cuentas sin cobrar ni empezar.
- **«No llegó»:** pasada la hora y sin cuentas cobradas ni empezadas, quien
  autoriza devoluciones cierra la reserva; sus cuentas se cancelan con el
  motivo «No llegó» y el anticipo se retiene (en los libros, «Anticipos
  retenidos», otros ingresos; si se factura, lo dice el contador).
- **El cierre diario** (05:00): la cuenta de una reserva cobrada que nadie
  marcó «Entregado» va a «Ventas sin comprobante» (se marca «Entregado» y se
  factura sola, o se cancela); las reservas pasadas sin cerrar dejan un
  aviso; las devoluciones sin decidir en 72 horas vencen.

Prueba: `verificar-anticipo-devolucion.sql` y la e2e de `reservas-panel.spec.ts`.

## El 10 % de servicio en el local (F-136, 2026-10-25)

Migraciones `20261027450000` a `480000`; el detalle de las funciones está en
`docs/02`. El dueño decidió que el servicio va en el pedido y **solo en el
local**: lo pagan `restaurante` y `reserva`; `para_llevar` y `domicilio`, no.

- **Cuánto:** el porcentaje del emisor (Configuración → Facturación, hoy 0)
  sobre la suma de las bases sin IVA de los platos, redondeado a centavos.
  Con RIMPE negocio popular (sin IVA) la base es el precio. Lo calcula
  `create_order` y queda en `orders.service_charge`, sumado en `total`; la
  respuesta lo trae aparte (`service_charge`). Al agregar platos a una mesa
  abierta (o a la cuenta de una reserva), desde F-261 (D74, `create_order`
  v28, migración `20261029300000`) el servicio se calcula otra vez sobre
  **todas** las líneas de la orden, con un solo redondeo: es el mismo que si
  se hubiera pedido todo de una vez. Antes se redondeaba por tanda y podía
  diferir en un centavo por tanda (dos tandas de 6,25 daban 0,63 + 0,63 =
  1,26 sin IVA, o 0,54 + 0,54 = 1,08 con el 15 %; en una sola, 1,25 y 1,09;
  sonda `revision-2026-10-29/sondas/ordenes-dinero-stock-2.sql`). Una orden
  que ya tenía el servicio por tandas se corrige en su siguiente tanda.
- **«Nueva orden» lo cobra con el total que vio la caja** (F-257, D74): la
  pantalla le pide el servicio a la base (`quote_service_charge`) en vez de
  calcularlo (no es «subtotal × %»: es sobre la base sin IVA de cada línea,
  con la tarifa de su categoría y el régimen del emisor), y `create_order`
  compara el total que mostró «Cobrar» (`expected_total`).
- **Quitar un plato** devuelve el plato más su parte del servicio (en
  proporción a su base); la nota de crédito, si hace falta, es solo por el
  plato. Juntar cuentas o pasar un plato lleva su parte.
- **El anticipo** de una reserva cubre solo los platos: el servicio se paga
  en la mesa, con el resto.
- **La factura** lo lleva como propina, el mismo monto del pedido.
- **No es venta:** en los libros va a «Servicio por distribuir al personal»
  (2.1.17, pasivo) y Finanzas no lo cuenta en ingresos, cobrado ni flujo. La
  caja sí lo espera en el cajón (lo cobró). El reparto al personal queda
  con el contador (`docs/25`).
- **La web y «Nueva orden» lo avisan** en «Tu pedido» (`get_payment_options`
  trae el porcentaje de la principal; desde D116, `get_guided_config` y
  `my_order_branches` traen el de cada sucursal y se avisa el de la elegida;
  a domicilio, el de la principal); el monto lo da la base.
- **Nadie lo cambia a mano** (42501), como los demás montos (invariante 13).

Prueba: `verificar-servicio-en-mesa.sql` (7 bloques) y
`tests/unit/cobro.test.ts`.

## La orden del panel va a la cocina y el ticket admite más platos (F-246 y F-247, 2026-10-28)

**F-246.** Desde el 28-oct, por decisión del dueño, una orden de «Nueva
orden» empieza en «preparando» tanto si se cobra al crearla como si se
guarda sin cobrar (antes, la cobrada al crearla nacía «Entregado» y no
pasaba por la cocina). «Entregado» lo marca quien la sirve. La factura no
cambia: sale al cobrar (`orders_auto_invoice`), no al entregar. Fue solo
TypeScript (`buildAdminOrderPayload`, `lib/order-payload-pure.ts`); prueba:
`tests/unit/cobro.test.ts`. Por eso una orden del panel nunca pasa por la
fila «`nueva` sin cobrar» de «Cancelar y anular»: `cancel_order` responde
«La cocina ya empezó: usa «Anular con autorización».»
(`order_kitchen_started`), aun con el motivo «Error al registrar el
pedido»; anularla pide `orders.adjust` y la contraseña, y `order_void_waste`
da de baja como merma todo su `stock_consumed`, salvo con «Error al
registrar el pedido»: esa la anula solo el dueño y lo descontado vuelve sin
merma (F-253, D61; abajo, «La orden y el plato registrados por error»). Si se cobró y nadie
la marca «Entregado», queda abierta hasta que alguien la cierre: la corrida
mensual de la conservación cancela solo lo que no se cobró y lleva más de 7
días en la cocina (`run_scheduled_retention`, paso 0; `docs/02`, «Pedidos
abandonados»). Desde D63 (F-273, migración `20261029240000`) su contacto y
sus alergias se retiran igual a los `contact_retention_days` del pedido,
aunque siga abierta (quedan montos, estado y cobro), y cada madrugada la
tarea `contact-retention-daily` avisa en Configuración → Automatizaciones
cuántas cobradas de días pasados siguen sin «Entregado». Una sin cobrar que
esa anulación todavía alcanza (en la cocina sin anticipo, o nueva sin
comprobante) no pierde antes su contacto: la anulación automática no toca lo
anonimizado, así que primero se anula, con su stock de vuelta.

**F-247 (migración `20261028021000`).** Una orden guardada sin cobrar, el
ticket de una mesa que sigue pidiendo, admite más platos desde su tarjeta
(«Más» → «Agregar platos», con la misma carta de «Nueva orden», «Agotado» y
«Solo quedan N») y se cobra una sola vez al final.

- **Quién:** el dueño o quien tiene `orders.create` en la sucursal de la
  orden (`append_order_items`; un cliente recibe `forbidden` y `anon` no
  tiene EXECUTE). La tarjeta lo ofrece solo si la columna calculada
  `order_accepts_items` dice true: la misma regla y el mismo permiso. Va en
  «Más», el primero de la lista, y no a la vista: en la tarjeta quedan solo
  el paso de cocina y «Cobrar» (C + D, que el dueño aprobó el 20-oct en
  `docs/dueno/negocio/flujo-del-pedido-y-botones.md`).
- **La carta:** la misma que la página de Órdenes ya carga para «Nueva
  orden» (`loadMenuResult`), que la tarjeta recibe por props; sin otra
  lectura ni acción de servidor (las acciones de servidor no leen datos del
  negocio, `docs/00` §2). Si la base falló y la carta es la de respaldo, el
  cuadro no deja pedir (C11) y «Reintentar» vuelve a cargar la página.
- **Qué órdenes:** lo decide solo `order_items_blocker`. Una orden admite
  platos si no está cancelada ni cobrada, no es la cuenta de una reserva,
  es en mesa o para llevar y sigue en la cocina (en mesa: nueva, en
  preparación o servida, porque la mesa sigue pidiendo; para llevar: nueva
  o en preparación), no se paga con tarjeta en línea, no espera ni tiene un
  comprobante de transferencia y no está anonimizada. Si no, responde
  `invalid_state` con el mensaje del primer motivo, en este orden:

  | Motivo | Mensaje |
  | --- | --- |
  | Cancelada | «Esta orden está cancelada: ya no se le agregan platos.» |
  | Cobrada (`payment_status` distinto de `pendiente`) | «Esta orden ya está cobrada: lo nuevo va en otra orden.» |
  | La cuenta de una reserva | «Es la cuenta de una reserva: agrega los platos desde la reserva.» |
  | Ni en mesa ni para llevar | «Solo se agregan platos a una orden en mesa o para llevar.» |
  | Fuera de la cocina (en mesa: lista para retirar o en camino; para llevar: además, entregada) | «Esta orden ya salió de la cocina: lo nuevo va en otra orden.» |
  | Tarjeta en línea | «Esta orden se paga con tarjeta en línea: lo nuevo va en otra orden.» |
  | Con su comprobante o su plazo de transferencia | «Esta orden espera o ya tiene su comprobante de transferencia: lo nuevo va en otra orden.» |
  | Anonimizada | «Esta orden ya no se puede cambiar.» |

- **Qué hace `create_order` en modo agregar:** `append_order_items` la
  llama como `add_order_items` (`ojo.append_order`), con un `p_order` armado
  desde la misma orden. Las líneas nuevas pasan por las reglas de siempre:
  el precio de la carta (variante y combo), los cambios de ingredientes,
  «Agrégale», las alergias de cada plato con el permiso de salud, los
  especiales solo para reservas (`item_not_available`) y el stock, que se
  verifica entero antes de escribir (`out_of_stock` no deja nada a medias).
  Suben `subtotal`, `service_charge` (solo en mesa: para llevar no paga
  servicio) y `total`; el stock se descuenta con el id de la orden y suma a
  su `stock_consumed`; queda un evento `ajuste`; una orden servida vuelve a
  «preparando». De `p_order` no toma el estado ni el cobro, y por defensa en
  profundidad vuelve a mirar `order_items_blocker` y que quien llama sea del
  personal.
- **Las alergias de lo agregado (F-248):** una línea con alergias pide el
  permiso de salud, como al crear. Si la orden no lo tenía, el modo agregar
  guarda su fecha (`health_consent_at = coalesce(health_consent_at, now())`
  solo con alergias en las líneas): así, cuando la conservación o «Borrar mi
  cuenta» lo retiran, `trg_orders_clear_line_allergens` borra también esas
  alergias (solo corre cuando la fecha pasa a null). Antes de F-248 quedaban
  para siempre, también en la cuenta de una reserva (`add_order_items`).
  Desde D63 la conservación las vacía además directamente al plazo, así que
  las líneas que quedaron sin la fecha del permiso también se limpian.
- **Cobrar con el total que se vio (F-249):** con el ticket abierto, su total
  puede cambiar mientras alguien tiene «Cobrar» abierto en otra pantalla.
  La tarjeta manda `expected_total`, el total que muestra el cuadro, y
  `confirm_payment` no cobra si la orden ya suma otra cosa: responde
  `invalid_state` («El total cambió mientras cobrabas: ahora suma X USD.
  Revísalo y vuelve a cobrar.»), la lista se pone al día y se cobra otra vez
  con el total nuevo («Cobrar y revertir»). Desde D75 (F-266) el total que
  manda es el que el cuadro mostró al abrirse, no el que la tarjeta tiene al
  confirmar: si el refresco en vivo lo cambia con el cuadro abierto, el
  cuadro avisa y pide «Usar el total nuevo» antes de cobrar (antes el monto
  mostrado y el mandado cambiaban juntos y F-249 no saltaba). En la cuenta
  de una reserva manda también lo que faltaba cobrar (`expected_due`,
  F-262).
- **El orden de los bloqueos:** la orden primero (`for update`; la regla se
  mira otra vez con la fila bloqueada, porque otra caja pudo cobrarla un
  momento antes) y después los insumos por id, como en todo lo demás («Por
  qué el orden del bloqueo importa»).
- **Lo que no cambia:** la cuenta de una reserva sigue con `add_order_items`
  y su mensaje. Una orden cobrada nunca recibe más platos: lo que la mesa
  pide después de cobrar va en una orden nueva. La factura sale al cobrar,
  por el total con lo agregado.
- **Límites conocidos:** agregar no tiene clave de idempotencia (como
  `add_order_items`): si la misma petición llegara dos veces, los platos se
  agregarían dos veces. El panel desactiva el botón mientras guarda, ignora
  el segundo clic de un doble clic (el botón «Ver lo que se agrega» estaba
  en el mismo lugar) y, si la red falla o no llega respuesta, no invita a
  reintentar: avisa «No sabemos si se agregaron los platos: revisa la orden
  antes de volver a intentarlo.» y pone la lista al día, con el total nuevo
  si sí entraron. Una clave por intento, como `client_ref` de `create_order`
  (DR42), queda para después.
  `create_order` vuelve a validar la mesa de la orden contra las mesas de
  hoy de la sucursal: si el dueño baja ese número por debajo de la mesa de
  un ticket abierto, agregarle platos responde «La mesa debe ser un número
  del 1 al N.» y lo nuevo va en otra orden.
- **La bitácora:** `orders.items_added`, con cuántas líneas, cuánto se
  agregó y el total antes y después; sin nombres ni teléfono. Es una acción
  `orders.*`, como las demás de los pedidos, así que `audit_action_area` la
  pone en el área de Órdenes y la ve quien tiene esa bitácora (el contrato
  de F-247 decía `order.items_added`, y el prefijo `order` caía en el área
  del dueño).

Pruebas: `verificar-agregar-platos-ticket.sql` (9 bloques: permisos, forma,
negocio y sucursal; agregar en mesa y para llevar, con la bitácora en el
área de Órdenes; lo servido vuelve a la cocina; cada motivo de la regla;
`out_of_stock` e `item_not_available` sin nada a medias; la columna
calculada; la regresión de `add_order_items` y de `create_order` en modo
agregar; F-249, cobrar con el total viejo, con uno que no es número, con el
nuevo y sin él; y F-248, las alergias de lo agregado se borran con el
permiso), `tests/unit/agregar-platos-ticket-sql.test.ts` (el cuerpo de
`create_order` es el de F-18 con los cambios de F-247 y F-248, y el de
`confirm_payment` el de antes con `expected_total`, y nada más),
`tests/unit/agregar-platos-ticket.test.ts` (la marca «Agregado» y los
avisos, también cuando no se sabe si se agregaron) y la e2e de
`cobro.spec.ts` (agregar desde «Más» y cobrar una vez).

Desde D74 y D75 (29-oct, migración `20261029300000`) la misma suite suma
§10 (F-261: dos tandas de 6,25 dejan el servicio de las dos líneas, 1,09
con el 15 %, igual que una sola; una tercera sigue la regla), §11 (F-257:
«Nueva orden» cobrada con el total que mostró el cuadro se crea; con el
total sin servicio, `invalid_state` con el total de la base y nada creado
ni descontado; un texto, `invalid_input`; sin `expected_total`, sin cobrar
o para llevar, como antes) y §12 (`quote_service_charge`: quién, la forma,
otra sucursal y que da el servicio de `create_order`);
`verificar-reservas.sql` §17 (F-262: un pago del anticipo con «Cobrar»
abierto; con lo que faltaba no cobra, con lo de ahora sí);
`tests/unit/cobro-total-que-vio-la-caja-sql.test.ts` (`create_order` v28 y
`confirm_payment` v6 son las anteriores con sus cambios, y nada más) y
`tests/unit/cobro.test.ts` (lo que viaja: `expected_total`,
`expected_due`, la cotización y sus líneas). La congelación del total en el
cuadro (F-266) no tiene prueba de componente (el repositorio no trae
librería para eso): se revisa en la app local y su e2e de dos pestañas
queda para la corrida completa (E11).

## La orden y el plato registrados por error (D61 y D62; F-253, F-254, F-256; 2026-10-29/30)

Respuestas del dueño: 29-oct, 22:15 («cuando sea así una orden por error,
solo el admin puede cancelar esa orden creada por error para que los
ingredientes vuelvan al stock porque nunca se cocinó») y 30-oct, 08:50 (lo
mismo, «desde su cuenta y con sus credenciales»; y para un plato de una mesa
sin cobrar: se corrige si no entró a la cocina; si entró, y el cliente quiere
el que pidió, se agrega ese y el que se dio por error queda como merma, con
todo en el historial). Migración `20261029230000`; decisiones en `docs/09`.

**La orden entera registrada por error (D61).** El motivo «Error al
registrar el pedido» (`entry_error`), que ya tenía «Cancelar», existe
también al anular y al quitar un plato. Con él:

- **Quién:** con la cocina empezada (toda orden de «Nueva orden», F-246),
  solo el dueño, con su correo y su contraseña de hace menos de 5 minutos en
  el cuadro (puede escribirlos en el equipo de la caja). Al personal, aunque
  tenga «Anular, corregir y dar cortesías», `void_order` le responde
  `forbidden`: «Una orden registrada por error la anula solo el dueño: sus
  ingredientes vuelven al inventario sin merma.» En «nueva» nada cambia:
  `cancel_order` con ese motivo ya devolvía el stock.
- **El stock:** lo descontado vuelve como devolución, al costo con que salió
  la venta, y no hay merma (`order_void_waste` v2). Que nadie la cocinó no lo
  verifica la base: lo afirma el dueño, y queda en la bitácora
  (`orders.voided` con `waste` en falso).
- **El dinero:** sin cobrar, nada. Cobrada (al crearla, F-246), R1 lo acepta
  como falla del local: «Cancelar pedido» abre la devolución en dos pasos;
  la caja la pide (`request_refund`, que ya no responde «no se devuelve el
  dinero» con este motivo) y la aprueba solo el dueño (`decide_refund`: a un
  gerente con «Revertir cobros…», «Una devolución por «Error al registrar el
  pedido» con la cocina empezada la autoriza solo el dueño.»; rechazarla con
  su nota sí puede). La orden queda en pausa hasta que el dueño decide o la
  solicitud vence (72 h).
- **La factura:** la nota de crédito por el camino de siempre
  (`orders_credit_note_request`): pendiente con los datos del cliente;
  bloqueada a consumidor final con la nota del SRI (F-24).
- **Sin «Deshacer»:** queda `cancel_kind = 'void'`; si el dueño la anuló por
  error, se registra otra vez.

**Un plato de una orden sin cobrar (D62).** «Más» → «Quitar un plato sin
cobrar», en una orden que admite platos (la regla de «Agregar platos»,
`order_items_blocker`) y con más de una unidad; lo abre quien agrega platos
y lo autoriza, en el cuadro, quien corresponde al motivo:

| Qué pasó | Motivo | Quién autoriza | El inventario |
| --- | --- | --- | --- |
| Se registró por error y nadie lo preparó | «Error al registrar el pedido» | Con la cocina empezada, solo el dueño (afirma que nadie lo preparó); en una orden «nueva», también quien anula | Vuelve sin merma |
| Ya salió y el cliente no se lo queda: quiere el que pidió | «Salió otro plato» | El dueño o quien tiene «Anular, corregir y dar cortesías» | Lo usado queda como merma |
| Ya salió y el cliente se lo queda | — (no se quita) | — | Se cobra como está |

- **El orden con el plato equivocado:** primero «Agregar platos» con el que
  el cliente pidió (va a la cocina; una mesa servida vuelve a «Preparando»)
  y después se quita el que salió. La orden no se queda sin platos: quitar
  lo último responde «La orden se quedaría sin platos: si el cliente quiere
  otro, agrégalo primero con «Agregar platos»; si ya no va nada, usa
  «Cancelar pedido».»
- **Qué hace la base** (`remove_unpaid_item`, que llama a `order_remove_item`
  con lo pedido sin guardarlo): la línea baja o queda «quitada» a 0; bajan
  el subtotal, la parte del servicio (`order_service_share`) y el total; el
  ajuste `removal` queda con 0 devuelto (sin cobro no se devolvió nada, y así
  Pérdidas no lo cuenta como dinero devuelto); el evento «ajuste» dice
  «Quitado N× plato (sin cobrar)» con su motivo; la bitácora
  `orders.item_removed_unpaid` (área Órdenes), el motivo, si hubo merma y el
  total antes y después. Sin solicitud, devolución, caja ni factura.
- **Lo que no deja:** otro motivo («Sin cobrar, un plato se quita por «Error
  al registrar el pedido» (nadie lo preparó) o por «Salió otro plato» (ya se
  preparó)…»); «Salió otro plato» en una orden que la cocina no empezó («…no
  salió ningún plato…»); una orden cobrada («Esta orden ya está cobrada: usa
  «Quitar un plato» con devolución.»), cancelada o que ya no admite platos
  (el mensaje de `order_items_blocker`); más unidades de las que hay; la
  contraseña de hace más de 5 minutos.
- **Cobrada:** «Salió otro plato» y «Error al registrar el pedido» también
  están en «Quitar un plato» con devolución (P6a): el primero lo aprueba quien
  tiene «Revertir cobros…» y «Anular…» (merma); el segundo, solo el dueño
  (sin merma).
- **Dónde lo ve el dueño:** Gerencia → Bitácora (área Órdenes), la tarjeta de
  la orden (el plato «quitado» y el ajuste), los movimientos de Inventario
  (devolución o merma) y Finanzas → Pérdidas («Platos quitados», con 0
  devuelto). El costo de la merma de un plato quitado no suma en el costo de
  Pérdidas (`order_remove_item` guarda `cost` 0 desde P6a, también en lo
  cobrado): está en los movimientos de Inventario.

**F-256: «Revertir pago» con factura.** El aviso de la tarjeta
(`revert.has_invoice`) mandaba a «Cancelar pedido» diciendo que con la cocina
empezada solo procede por «Pedido duplicado» o «Error del local», un camino
que una orden registrada por error no tenía. Ahora dice el que sí existe:
«Cancelar pedido» en dos pasos y, si se registró por error, ese motivo (lo
autoriza el dueño). Corregir una forma de pago mal anotada en una orden con
factura quedó para su propio bloque (pregunta 3 del PDF): desde D100 es
«Corregir el cobro» (la sección siguiente), y el aviso lo nombra.

Pruebas: `verificar-registrada-por-error.sql` (§0 a §7; sin la migración
fallan todos menos la guardia §2, y detecta 16 mutantes),
`registrada-por-error-sql.test.ts` y `registrada-por-error.test.ts`.

## Corregir el cobro, con o sin factura, como dice la ley (D100; F-256; 2026-11-03)

Respuesta del dueño a la pregunta 3 (30-oct, 08:50): corregir un cobro con
factura «como diga la ley», fácil de usar para el personal, explicado con sus
casos en el manual, y «la seguridad, sobre todo la seguridad». Migración
`20261030150000`; la norma, en `docs/22` §2.7; la decisión, D100 en `docs/09`.

**Qué se corrige:** la **forma de pago** de un pedido cobrado (efectivo,
tarjeta o transferencia), con o sin factura. No un pedido pagado en línea (lo
confirmó PayPhone), ni el comprador de la factura, ni el monto (para eso están
«Quitar un plato» y «Agregar platos», P6a y F-247).

**Cómo:** en dos pasos, como revertir un cobro. En «Más» → «Corregir el
cobro», la caja (`payments.confirm` o `payments.refund`, o el dueño) elige la
forma correcta y escribe qué pasó (3 a 300); lo pide con su sesión
(`request_payment_fix`, tipo `payment_fix` en `refund_requests`, motivo
`wrong_method`). Lo autoriza otra persona con «Revertir cobros y devolver
dinero», o el dueño, con su contraseña de hace menos de 5 minutos
(`decide_refund`), en el mismo cuadro o desde su equipo. Nadie decide lo suyo
salvo el dueño; vence a las 72 horas; no pausa la cocina. La tarjeta muestra
«COBRO POR CORREGIR» y «Revisar corrección».

**Qué hace la base al autorizar** (con la factura bloqueada; el caso que
anticipa el cuadro es solo un aviso):

| La factura de venta | Qué pasa |
| --- | --- |
| No hay (Facturación apagada o venta sin comprobante) | Cambian la forma de pago y la caja |
| Por enviar (`pendiente`) | La misma factura cambia su forma de pago y sale con el mismo número y la misma clave |
| Devuelta o no autorizada | Se rectifica igual y vuelve a la cola con su número y su clave (Res. NAC-DGERCGC18-00000233, art. 9); conserva cuándo se rechazó |
| Saliendo al SRI (firmada, recibida o reservada por el firmador) | No se toca nada: «inténtalo en unos minutos»; la solicitud sigue pendiente |
| Autorizada con los datos del cliente | Sale una factura nueva al mismo comprador con la forma correcta; la anterior queda autorizada y sin pedido (`replaced_order_id`) y su nota de crédito por el total queda por revisar en Gerencia → Facturación (causa «Forma de pago corregida») |
| Autorizada a consumidor final | Solo la caja: el SRI no deja anularla ni emitirle nota de crédito (Res. NAC-DGERCGC25-00000014, art. 3); queda una solicitud bloqueada para el contador |
| Ya decía la forma correcta (el anticipo de una reserva pagó todo) | Solo la caja |

Si la factura nueva no saldría al mismo comprador (el pedido ya no tiene sus
datos), si ya hay una nota de crédito por revisar de esa factura o si el
emisor cambió de ambiente, no cambia nada y el mensaje lo dice.

**La caja:** si el cobro está en un turno (se cobró en efectivo), ese turno
tiene que seguir abierto: uno cerrado ya se contó y la corrección va con el
contador, como un ajuste en Contabilidad. Si la forma correcta es efectivo y
el cobro no está en un turno, entra al turno abierto de quien pide (sin turno,
`cash_session_required`; el dueño sin turno, sin turno). El pedido sale del
turno (o entra) en el acto: lo que espera el cierre cambia con él. Si el turno
cierra entre pedir y autorizar, la solicitud vence.

**El rastro:** el evento `metodo` del pedido («efectivo → tarjeta · qué
pasó», con el motivo), la bitácora `orders.payment_fix_requested` y
`orders.payment_fixed` (con el caso, la factura nueva y la solicitud de la
nota), el intento «corrección» de la factura y las alertas de caja, que
cuentan el cambio desde efectivo a nombre de quien lo pidió.

Pruebas: `verificar-corregir-cobro.sql` (§0 a §7; atrapa 14 mutantes),
`corregir-cobro-sql.test.ts`, `corregir-cobro.test.ts` y
`tests/e2e/corregir-cobro.spec.ts`.

## La cabecera de Órdenes: «Ventas de hoy» y «Cobrado hoy» (D50, F-260, 2026-10-29)

«Ingresos hoy» de Órdenes no era la cifra de Inicio ni la de Finanzas: sumaba
`total`, con el 10 % de servicio, de lo pagado desde las 00:00 por la hora de
pago (el 28-oct, 933,50 frente a los 134,35 de Finanzas). Desde D50
(migración `20261029120000`) la cabecera la cuenta la base en una sola
llamada, `orders_kpis()`, y son cuatro cifras, todas del día calendario de
Quito (00:00 a 00:00; la lista sigue cortando a las 06:00):

- **«Activas»** y **«Sin pagar»**: las pestañas del mismo nombre (`ACTIVE_OR`,
  «sin pagar y no cancelada»), contadas sobre lo que la lista le deja ver a
  quien mira (el dueño, todo; el personal, su sucursal).
- **«Ventas de hoy»** (solo quien ve Finanzas: `finance_guard`): lo no
  cancelado por el día de la venta (`order_sale_at`: la reserva, el día de la
  reserva), sin el 10 %. Es `daily_points(hoy, hoy).revenue`, la de Inicio y
  Finanzas; `total − service_charge` está en `order_net_sale`, que usan las
  dos.
- **«Cobrado hoy»** (solo quien ve Finanzas): lo cobrado hoy
  (`coalesce(paid_at, created_at)`, no cancelado) menos lo que ya pagó el
  anticipo de la reserva, más los anticipos verificados hoy, **con** el 10 %,
  que la caja sí recibe. Menos el 10 % es el `inflow` de Finanzas → Flujo
  (`finance_cashflow`). Su pista dice cuántos cobros fueron.
- **«Pagadas hoy»** (quien no ve Finanzas): cuántos pedidos de los que ve se
  cobraron hoy, como antes.

El dinero se cuenta sobre todos los pedidos, como Finanzas (quien pasa
`finance_guard` ya ve esas sumas de todo el negocio), y no con la regla de la
lista, que corta a las 06:00. La guardia es la de la pantalla
(`has_permission('orders.view')`): el dueño o quien tiene `orders.view` en
alguna sucursal; el resto recibe `forbidden` y la cabecera muestra el aviso de
fallo. La página revisa `error` y `ok` y deja `degraded` si la respuesta no
se puede leer (`lib/orders-kpis-pure.ts`).

Pruebas: `verificar-finanzas.sql` §13 (lo sembrado hoy y la invariante con
`daily_points` y `finance_cashflow` para el dueño y Contabilidad; la caja de
una sucursal sin el dinero ni la otra sucursal; RRHH y un cliente,
`forbidden`), `tests/unit/admin-orders-pure.test.ts` (cómo se lee la
respuesta, el `degraded` y que los estados de «Activas» de la función sean
`KITCHEN_OPEN`) y la e2e `ordenes.spec.ts` («Ventas de hoy» igual a
`daily_points` del día).

## La mesa sin cobrar al cambio de turno (D93, F-259; 2026-11-03)

Respuesta 4 del dueño (30-oct, «lo recomendado»): **la mesa pasa al turno
siguiente y la cobra quien la cobre.** Migración `20261030100000`; el detalle
de las funciones está en `docs/02`.

- Con Caja encendida, una mesa (o un pedido para llevar o a domicilio) que la
  cajera registró y dejó sin cobrar ya no le impide contar ni cerrar
  (`submit_cash_count` v3). Antes, el conteo respondía «Tienes pedidos sin
  cobrar ni cancelar…» y la salida del manual (cancelar) no existe para una
  orden del panel, que nace en la cocina (F-246, F-253).
- **El dinero cae en el turno de quien cobra.** No es una regla nueva: el
  disparador `orders_cash_session` ya anota el cobro en efectivo en el turno
  abierto de quien lo cobra en esa sucursal, y `cash_expected` suma por ese
  turno. La mesa que dejó la cajera A y cobra la cajera B entra en lo
  esperado de B; el turno cerrado de A queda como se cerró.
- **El control pasa del bloqueo a la trazabilidad:** Mi turno avisa cuántos
  pedidos sin cobrar hay antes de contar, y el cierre (propio o forzado) dice
  cuántos pasan y los anota en la bitácora del cierre (`open_tabs` y, hasta
  20, `open_tab_ids`), donde el dueño ve qué pasó y, por el pedido, en qué
  turno se cobró.
- Las reservas siguen como en F-138: las cuentas de una reserva y una reserva
  para otro momento no cuentan.
- Lo que no cambia: el movimiento esperando autorización sigue sin dejar
  contar, el conteo sigue ciego y el dueño sigue cobrando sin turno.

Pruebas: `verificar-mesa-al-turno-siguiente.sql` (§1–§6; sin la migración
fallan §1, §3, §5 y §6, y once mutantes) y
`tests/unit/mesa-al-turno-siguiente-sql.test.ts`.

## Un domicilio que ya salió no vuelve a la cocina (D94, F-268; 2026-11-03)

Respuesta 6 del dueño (30-oct): **un domicilio despachado no vuelve a la
cocina; «se entrega lo que piden».** Migración `20261030105000`; el detalle de
las funciones está en `docs/02`.

- **El problema (F-268):** «Volver a la cocina» aceptaba un domicilio en
  camino o entregado, y despacharlo otra vez pisaba el primer viaje (el
  motorizado, el costo, la entrega y el pago, también en los libros), sin
  dejar rastro.
- **Ahora:** `reopen_order` responde `invalid_state` a un domicilio en
  `motorizado` o `entregado`, también al dueño, y la tarjeta ya no ofrece el
  botón (`canReopenToKitchen`). La regla va por el tipo y el estado: con
  Envíos apagado «En camino» lo da el botón de cocina y no hay despacho
  registrado, y el domicilio salió igual.
- **El viaje no se pisa:** `dispatch_order` no despacha un pedido que ya tiene
  su viaje (responde `invalid_state` con el motorizado, y el panel de envío
  recarga); solo completa la fila de entrega que tenía el pin sin viaje.
- **La bitácora (área Órdenes):** cada despacho deja `orders.dispatched` (el
  motorizado por su id y el costo, sin su alias: la bitácora se guarda 5 años
  y el motorizado desactivado se borra a los 30 días), y el pago al motorizado
  `orders.driver_paid` u `orders.driver_unpaid`.
- **Lo que falta o salió mal** va en una orden nueva; si salió mal, el dueño
  decide (cancelar con devolución o una cortesía en la siguiente). Un toque
  equivocado a «En camino» en un domicilio es final.
- **Lo que queda abierto:** «Corregir un plato» (`correct_order_item`, P5)
  todavía pasa a «Preparando» un domicilio en camino o entregado (rehace
  unidades del mismo plato con su merma). Con Envíos encendido esa orden ya
  no tiene botón de cocina ni de envío, como pasaba antes de D94 al volverla
  a la cocina. Queda como hallazgo para su propio frente (cambia la regla de
  rehacer).

Pruebas: `verificar-domicilio-no-vuelve.sql` (§1–§8; sin la migración fallan
§1 a §5, y diez mutantes), `verificar-decisiones-del-flujo.sql` §1 (desde D94
con otros tipos; §1f, el domicilio) y `tests/unit/domicilio-no-vuelve.test.ts`.

## El orden de la cocina en la base y la revisión de los platos (D52 y D95; F-263, F-267; 30-oct)

Hasta aquí el orden por tipo vivía solo en la tarjeta (`nextKitchen`): con
`orders.update_status`, o con la sesión del dueño, un PATCH saltaba pasos
(de «Nueva» a «Entregada»), ponía un estado de otro tipo (una mesa «En
camino») o retrocedía (de «Entregada» a «Lista para retirar», y así
`close_not_picked_up` podía correr dos veces). Desde la migración
`20261030110000` la base exige la misma tabla:

| Desde | En mesa | Para llevar | A domicilio | Reserva |
| --- | --- | --- | --- | --- |
| `nueva` | `preparando` | `preparando` | `preparando` | `preparando` |
| `preparando` | `entregado` | `retirada` | `motorizado` | `entregado` |
| `retirada` o `motorizado` | `entregado` | `entregado` | `entregado` | `entregado` |
| `entregado` | — | — | — | — |

- **`order_kitchen_next(estado, tipo)`** es esa tabla (un literal; `null` sin
  paso siguiente). La ejecuta `authenticated` porque la llama
  `orders_action_guard`, que es `SECURITY INVOKER` y corre como quien manda el
  PATCH; `anon` no.
- **`orders_action_guard` v11**, por la API (también el dueño): un cambio de
  estado que no sea el paso siguiente da **P0001** con un texto para el
  personal: «La cocina va en orden: un pedido para llevar pasa de
  «Preparando» a «Lista para retirar», no a «Entregada». Para lo demás
  (cancelar, volver a la cocina, despachar o «No lo retiraron») usa «Más».»;
  y desde «Entregada», «Un pedido entregado ya no cambia de estado desde
  aquí. Si falta entregar algo, usa «Más» → «Volver a la cocina».». Es P0001
  y no 42501 porque no falta un permiso: el panel muestra tal cual solo los
  P0001 (`friendlyError`). Las reglas de antes siguen con su 42501 y van
  primero (cancelar, volver a «Nueva», volver a la cocina, reactivar lo
  cerrado). Deshacer una cancelación no pasa por la tabla: la decide
  `order_status_guard`, como siempre.
- **Lo demás, por su RPC**, con su motivo y su bitácora: volver a la cocina
  (`reopen_order`), despachar (`dispatch_order`, que puede salir de «Nueva»),
  «No lo retiraron» (`close_not_picked_up`, de «Preparando» a «Entregada»),
  cancelar y anular, y las que devuelven a la cocina lo servido porque suman
  o rehacen un plato (invariante 17). Son `SECURITY DEFINER`: el guardián no
  las mira.
- **Lo que ve el personal:** nada cambia en la tarjeta, que ya ofrecía solo
  ese paso. El aviso aparece si alguien usa la API a mano o una pantalla
  vieja.
- **Lo que falta:** `create_order` del panel todavía acepta registrar una
  orden en «En camino», «Lista para retirar» o «Entregada»; «Nueva orden» manda
  «Preparando» desde F-246, pero la base no lo exige (D52 deja el diseño;
  F-263 sigue abierta por eso).

**La revisión de los platos (D95, F-267).** La precondición de la tarjeta
solo miraba el estado: a una mesa en «Preparando» a la que otra pantalla le
agregaba un plato (F-247), una cortesía o un rehacer, la seguía viendo igual,
y una pantalla vieja la marcaba «Entregada» con el plato nuevo sin preparar.
Desde la misma migración:

- **`orders.items_revision`** (0 al nacer) sube cada vez que cambia lo que
  la cocina prepara del pedido: una línea nueva o cambiada en `order_items` y
  un plato rehecho, una cortesía o un plato quitado en `order_adjustments`.
  Lo hace un solo disparador (`orders_items_revision_bump`), así que vale para
  todas las RPC que cambian platos (`create_order` al crear y al agregar,
  `add_courtesy_item`, `correct_order_item`, `order_remove_item`, las de las
  reservas) sin tocar ninguna; una línea que pasa a otra cuenta sube las dos.
  No la sube lo que es solo dinero de la línea (lo que pagó el anticipo, el
  precio y el subtotal: verificar un anticipo no obliga a la cocina a
  recargar), ni cobrar, ni el paso de la cocina.
- **La tarjeta la manda en la precondición** (`.eq("items_revision", la que
  vio)`, `updateOrderStatus`): si ya es otra, la base no cambia nada (0
  filas), y la tarjeta dice «Este pedido cambió en otra pantalla. Se
  actualizó la lista.» (la misma clave `admin.orders.card.stale`) y recarga:
  aparecen los platos nuevos con su marca «Agregado» y la revisión nueva. La
  precondición la evalúa Postgres sobre la fila bloqueada, así que gana quien
  llega primero.
- **Nadie la escribe por la API**: desde D51 `authenticated` solo cambia
  `status`. El disparador es interno y no corre al borrar (ninguna función
  borra líneas de un pedido).
- **De paso:** cada cambio de platos reescribe la orden, así que el panel en
  vivo (que escucha solo `orders`) se entera también de una cortesía o un
  rehacer.

Pruebas: `verificar-columnas-protegidas.sql` §8 (las 24 celdas de la tabla;
la caja y el dueño en los 4 tipos × 5 estados × 4 destinos; un PATCH sin
cambio, las dos RPC, deshacer una cancelación y el «No retirado» que ya no
vuelve) y §9 (la revisión: crear y agregar la suben, con la vieja la cocina
no marca «Entregada» y con la nueva sí; cobrar, el paso de la cocina, lo que
es solo dinero y una escritura sin cambios no la suben; un rehacer, una
cantidad y pasar una línea, sí; nadie la escribe por la API y borrar un pedido
sigue), `tests/unit/orden-de-la-cocina.test.ts` (la tabla de la base y la de
la tarjeta, celda por celda; la v11 es la v10 con su bloque y nada más; la
columna, el disparador y lo que manda el panel), `cocina-con-la-revision.test.ts`
(lo que manda `updateOrderStatus`) y la e2e `orden-de-la-cocina.spec.ts` (el
salto por la API y las dos pantallas; corre en E11).

## Los pedidos de la web, solo dentro del horario (D123; 4-nov)

`create_order` v31 y `create_reservation` v5 (migración `20261104170000`)
llaman a `order_hours_check` para el público, después de las demás
validaciones y antes de la captura y del stock: un pedido fuera del horario
responde `closed_now` (o `reservation_closed`) sin tomar la captura ni tocar
el inventario. Un pedido para ahora se juzga a la hora de ahora en la
sucursal que lo atiende (a domicilio, la que elige `delivery_origin`); una
reserva, por la hora reservada. El dueño y el personal con `orders.create`
no se frenan; las cuentas de una reserva y los platos que se agregan a una
orden tampoco (agregar es solo del personal). El horario es el de
`business_hours` en hora de Quito, con el cierre igual o anterior a la
apertura del día siguiente y, con «Cerrar en los feriados», sin las franjas
que abren en un feriado. Sin ninguna fila de horario no se frena nada.

La web lo avisa antes con `order_hours_status` (`lib/order-hours-pure.ts`,
`useOrderHours`): la carta y el pedido guiado dicen «Cerrado ahora · abrimos
…», se arma el pedido pero no se sigue al pago (`stepError` da
`closed_now`), y la reserva avisa bajo la hora. «Nueva orden» del panel
avisa y registra. Detalle en `docs/02` y `docs/09` (D123); pruebas:
`verificar-horario-de-pedidos.sql`, `horario-de-pedidos.test.ts` y la e2e
`horario-de-pedidos.spec.ts`.

## Platos de ciertos días, cambios sin costo y el stock por línea (D126, D127, F-488; 5-nov)

`create_order` v32 (migración `20261105110000`) es la v31 con tres bloques:

- **El día del plato (D126).** Después del especial para reservas, si quien
  llama es el público, un plato con `available_weekdays` (0 = domingo) que no
  incluye el día del pedido responde `item_not_on_day` sin escribir nada. El
  día es el de la reserva (`reservations.reserved_at` de la cuenta, o la hora
  reservada de una reserva directa) o hoy, en hora de Quito. El dueño y el
  personal pasan; «Nueva orden» del panel muestra «Hoy no se vende por la
  web» en la tarjeta. La web lo anticipa (`lib/menu-days-pure.ts`,
  `useQuitoWeekday`, solo en el navegador porque la carta viene en caché):
  «No disponible hoy» en la tarjeta y la pantalla del plato, distinto de
  «Agotado», y los días en `/menu`.
- **Los cambios sin costo (D127).** Dentro de un grupo
  (`menu_item_components.swap_group`), cada «quitar» deja en 0 un «agregar» o
  «extra» del mismo grupo, el más caro primero: sin tocino y con un queso
  extra, el plato cuesta lo mismo; con dos extras por un quitar, se cobra uno;
  lo de otro grupo o sin grupo se cobra. El cambio gratis queda guardado con
  `price_delta` 0. La gemela del navegador es `modifiersPrice`
  (`lib/customization-pure.ts`), que solo orienta.
- **El stock por línea (F-488).** Lo que sale se suma primero por línea e
  insumo, sin dejar una línea en negativo, como `order_line_stock_needs`, y
  después por insumo. Antes se sumaba todo el pedido junto: «X sin queso»
  (un ingrediente que pesa más que la receta) le restaba a otra línea, que no
  descontaba, y quitar después la otra línea devolvía un queso que nunca
  salió.

Pruebas: `verificar-carta-por-dias.sql`, `verificar-personalizacion.sql`
§5–§6 (sin el arreglo, §6a falla), §8u-quater de `verify:schema`,
`platos-por-dia-sql.test.ts` (la v32 es la v31 con sus bloques) y
`platos-por-dia-y-cambios.test.ts`.

**Los feriados, uno por uno (D125, migración `20261105100000`).** Cada
feriado puede tener su decisión en Configuración → Negocio: como los demás,
abrimos con su horario o cerramos (`business_hours_exceptions`). Ese día
`branch_hours_state` v2 toma el horario de la decisión; un feriado sin
decisión sigue «Cerrar en los feriados»; los demás días, `business_hours`.
`create_order` y `create_reservation` no cambian (leen el estado por
`order_hours_check`) y sus mensajes tampoco. Pruebas:
`verificar-horario-de-pedidos.sql` §8 y `feriados-uno-por-uno.test.ts`.

## Gotchas

- **Los carritos viven en `localStorage`.** Alguien puede tener un carrito de
  hace semanas con ids que ya no existen. `create_order` responde
  `invalid_items` con un mensaje que pide actualizar la carta.
- **`variant_label` vs `variant_key`:** la función acepta **cualquiera de
  los dos** (prefiere la clave) para no romper carritos ya guardados en
  navegadores de clientes. Desde B7.4 el carrito guarda y manda también
  `variant_key`: la etiqueta que ve el cliente puede estar traducida
  («Large») y no coincidiría con la de la base («Grande»). La etiqueta que
  queda en el pedido (`order_items.variant_label`) sigue saliendo de la base,
  en español, para la cocina y la factura.
- **Plato con variantes sin variante válida** → precio 0 → se descarta y sale
  `invalid_items`. Es a propósito: mejor rechazar que cobrar $0.
- **Ids `local-…`** vienen de la carta de respaldo (`menu-fallback.ts`) y no
  existen en la base. `create_order` valida la forma del uuid **antes** de
  castear, así que responde `invalid_items` en vez de lanzar una excepción.
- **`delivery_fee` solo se calcula con ubicación (DR22).** Sin pin del
  cliente o del local queda en 0 y `delivery_fee_source` en NULL: el envío
  se acuerda por WhatsApp. Lo que se le paga al motorizado va aparte, en
  `order_delivery.driver_cost` (H17).

## Invariantes

1. **`create_order` es la única vía pública para crear pedidos.** Si agregas
   otra, recreas el agujero. Desde la revisión de P2 de 3.3 también para el
   dueño: nadie inserta en `orders` ni en `order_items` por la API.
2. **Nunca confiar en `unit_price`, `subtotal`, `total`, `status` o
   `payment_status` que manda el cliente.**
3. **Todo bloqueo de inventario se ordena por `id` ascendente.**
4. **Verificar disponibilidad completa antes de escribir.** Si se descuenta a
   medida que se recorre, un fallo a mitad deja stock consumido sin pedido.
5. **Revisar `error` Y `result.ok` en el cliente.** Son dos fallos distintos.
6. **`stock_restored_at` marca si el snapshot ya se devolvió.** `stock_consumed` no se vacía: hace falta para volver a reservar al reactivar. Y desde F-488 lo que descuenta `create_order` es la suma, por insumo, de lo que pide cada línea (`order_line_stock_needs`): una línea no le resta a otra.
7. **Un pedido del admin nunca lleva `customer_id`** (H11a): el admin es quien lo registra (`created_by`), no el cliente. Y desde D51 por la API nadie lo cambia después (ni el cliente ni quién lo registró).
8. **La forma de pago del público la decide `create_order`** (1.7): la web solo ofrece lo que `allowedPayments` espeja; si se agrega una forma o un tipo, se cambia primero la función y después el espejo y sus pruebas.
9. **Lo que ve el personal sin historial lo decide una sola función** (2.3): `order_visible_without_history` (con el día de `orders_day_start`), en las policies de `orders` y sus hijas y en el filtro de Órdenes. Y **todo cambio que el personal pueda hacer debe dejar el pedido a su vista**: Postgres revisa la fila nueva contra la policy de lectura; por eso cambiar el estado o el cobro marca `state_changed_at`. Si se agrega una acción del personal sobre pedidos, se prueba con un pedido de días anteriores (§8z).
10. **El cobro y su reversión van solo por RPC** (3.3, 3.4 y P4c): `confirm_payment` cobra; revertir va en dos pasos (P4c, F-30): la caja lo pide con `request_revert` (un motivo de la lista; `payments.confirm` o `payments.refund`) y otra persona con `payments.refund` lo autoriza con `decide_refund` (tipo `revert`) y su contraseña de hace menos de 5 minutos (el dueño puede hacer los dos pasos); `revert_payment` solo responde `revert_request_required`. Por la API nadie, tampoco el dueño, cambia `payment_status` ni `client_ref` (`orders_action_guard`; desde F-18 sin la excepción que tenía la semilla de demostración del dueño, ni con su marca ni con la fecha nueva). El tope de consumidor final se mide con el importe de la factura (`sri_invoice_amount`), en `create_order`, `confirm_payment` y el cuadro «Cobrar». Con factura, `request_revert` responde `has_invoice`: el cobro ya no se revierte. Desde D100 la forma de pago de un pedido cobrado se corrige solo con `request_payment_fix` y `decide_refund` (tipo `payment_fix`): por enviar o rechazada, la misma factura con su clave; autorizada con datos, factura nueva y nota de crédito por el total de la anterior; a consumidor final, solo la caja; y el turno del cobro tiene que seguir abierto. Si se agrega otra forma de cobrar (PayPhone, 3b), pasa por `order_mark_paid`.
11. **Cancelar y anular van solo por RPC** (3.5, P4): `cancel_order` (solo en «nueva») y `void_order` (desde la preparación), con motivo y la contraseña de quien autoriza, también el dueño. Desde que la cocina empieza no se cancela: se anula, y todo lo descontado (`stock_consumed`) va a merma, se haya cocinado o no (`order_void_waste`). Un pedido anulado o con el dinero devuelto no se reactiva.
12. **Las líneas de un pedido solo las cambian las RPC** (P5, F-45): `create_order` (desde 6.1 B también al agregar a la cuenta de una reserva, por `add_order_items`, y desde F-247 a un ticket sin cobrar, por `append_order_items`), `correct_order_item`, `add_courtesy_item`, al quitar un plato con devolución `decide_refund` (P6a) y, al dividir la cuenta de una reserva, `move_reservation_item` (22-oct). Lo pagado por el anticipo de cada línea (`prepaid`) solo lo fija `reservation_apply_advance`; `move_reservation_item` solo lo lleva con su plato, sin cambiar lo que suma la reserva. Por la API nadie cambia ni borra una línea, tampoco el dueño. Una línea `cortesia` va a 0, no se factura y no es venta.
13. **Los montos de un pedido los calcula la base** (F-47): por la API nadie cambia `subtotal`, `total`, `delivery_fee`, `delivery_fee_source` ni, desde F-136, `service_charge`, tampoco el dueño (`trg_orders_amounts_guard`, 42501). Solo las RPC los fijan, los suben o los bajan (`create_order`, también al agregar a una cuenta o a un ticket sin cobrar, y, al quitar un plato, `decide_refund`).
14. **El anticipo de una reserva se cuenta una sola vez** (6.1 B): entra en «Pagos de la reserva» (caja o banco contra «Anticipos de clientes») y todo lo que lee el cobro de una cuenta le resta `order_advance_applied`: la caja, los libros, la conciliación, la factura (dos formas de pago) y el seguimiento. Una cuenta no se cobra con una transferencia de su reserva por verificar, y una cuenta con anticipo no se cancela, anula ni devuelve suelta. Si se agrega otro lector del dinero de un pedido, resta el anticipo. Desde B6.7 también el flujo de caja: el anticipo entra el día que se verifica y la cuenta, solo lo que faltaba. Cancelar una cuenta sola o juntar dos nunca deja dinero verificado sin platos donde repartirse.
15. **Lo de «Agrégale» siempre es una línea con su precio de la carta** (6.1): `create_order` la crea hija de su plato y de una categoría `is_addon`; nunca se suma escondida en el precio del plato. Y **las alergias de una línea solo existen con el permiso de salud del pedido**: si el permiso se retira, se borran con él. Desde F-248 también las de lo agregado después: el modo agregar de `create_order` guarda la fecha del permiso si la orden no la tenía. Y desde F-272, también al pasar un plato entre cuentas (`move_reservation_item` v4, migración `20261029140000`): si la cuenta que lo recibe no tiene el permiso, toma el de la cuenta que lo pasa, como al juntar cuentas; si ninguna lo tiene, el plato pasa sin sus alergias y queda un evento. Y desde D63 (migración `20261029240000`) la conservación las vacía al plazo del contacto aunque la línea no tenga la fecha del permiso y aunque el pedido siga abierto.
16. **Sin captura no hay cocina** (6.4): una transferencia de la web sin cobrar no pasa a la cocina sin su captura, ni la cuenta de una reserva de la web sin su anticipo por verificar o verificado (`order_status_guard`, `receipt_missing`). La regla vive solo en `order_receipt_missing`, que también lee la tarjeta del panel: si cambia, cambia ahí. Una captura subida no se reemplaza desde la web y la tarea de vencidos nunca anula lo que la tiene. Desde F-85, una captura solo vale, al crear o al subirla después, si su archivo existe, es de la última hora y no está en otro pedido ni pago: esa regla vive solo en `receipt_claim` y `receipt_in_use`. Desde D51 la captura y su plazo tampoco entran por un PATCH: solo `create_order` y `attach_order_receipt` las escriben.
17. **Volver a la cocina y «No retirado» van solo por RPC** (B6.6): `reopen_order` (con motivo) y `close_not_picked_up`; desde D94 un domicilio en camino o entregado no vuelve, tampoco con el dueño (`reopen_order` v3), y un viaje registrado no se pisa (`dispatch_order` v3). Por la API nadie, tampoco el dueño, regresa a «preparando» un pedido entregado, listo o en camino ni toca `not_picked_up_at`. Las otras RPC que devuelven a la cocina lo servido lo hacen porque suman o rehacen un plato, y dejan su rastro en lugar de un motivo de «Volver a la cocina»: `correct_order_item` y `add_courtesy_item` (su ajuste, con su propio motivo) y `create_order` en modo agregar, desde `append_order_items` (F-247, el ticket en mesa sin cobrar) o `add_order_items` (la cuenta de una reserva), con su evento `ajuste` y, en el ticket, `orders.items_added` en la bitácora. `trg_orders_action_guard` solo corre con sus columnas: si una RPC pasa a controlar otra, se suma a esa lista.
18. **El historial se lee por `order_history`** (B6.6): `orders.history` no da la fila entera de un pedido viejo. Si la lista necesita otra columna, se agrega a la vista pensando si es contacto. Toda vista de `public` solo se lee: `revoke all … from public, anon, authenticated` y `grant select` a quien la usa.
19. **Una orden cobrada nunca recibe más platos con precio** (F-247): lo que se pide después de cobrar va en una orden nueva. Las líneas con precio se agregan a una orden que ya existe solo por `create_order` en modo agregar, desde `append_order_items` (el ticket sin cobrar) o `add_order_items` (la cuenta de una reserva); aparte, `add_courtesy_item` suma una cortesía a $0 (también en una orden cobrada) y `move_reservation_item` mueve un plato entre cuentas sin cobrar (invariante 12). Qué ticket admite platos lo decide solo `order_items_blocker`, que leen `append_order_items`, la tarjeta (`order_accepts_items`) y `create_order`: si la regla cambia, cambia ahí. Y como el total de un ticket abierto puede cambiar, «Cobrar» manda el total que vio (el de cuando se abrió, D75) y `confirm_payment` no cobra otro (F-249), ni lo que falta de una cuenta de reserva si un pago del anticipo lo cambió (F-262); «Nueva orden» cobrada manda también el total que vio y `create_order` no la crea por otro (F-257, D74). Al agregar, el servicio es el de todas las líneas (F-261).
20. **Por la API a un pedido solo se le cambia el estado** (D51, F-264, migración `20261029110000`): `authenticated` tiene UPDATE solo en `orders.status` y `anon` ningún privilegio sobre `orders`; nadie escribe `order_events` por la API. El turno de caja, la sucursal, el tipo, el canal, el cliente, los consentimientos y el permiso de salud, la captura y su plazo, las fechas (`created_at`, `state_changed_at`, `reservation_at`) y las marcas de stock las escriben solo las RPC `SECURITY DEFINER`. Si una pantalla necesita cambiar otra columna, va por una RPC con motivo y bitácora: no se agrega la columna al GRANT. Y una reserva con insumos por descontar no nace en un estado de cocina desde la API (`orders_birth_guard`, F-265).
21. **Por la API la cocina avanza solo al paso siguiente de su tipo** (D52, F-263, migración `20261030110000`): `orders_action_guard` exige la tabla de `order_kitchen_next`, la misma de `nextKitchen` en la tarjeta. Si un paso cambia, cambia en las dos (la unitaria `orden-de-la-cocina.test.ts` las compara celda por celda); si una RPC pasa a controlar otro paso, lo hace con su motivo y su bitácora, no ampliando la tabla. Y **con la revisión de los platos que vio la pantalla** (D95, F-267): `orders.items_revision` la sube solo el disparador de `order_items` y `order_adjustments`; si una función nueva cambia lo que la cocina prepara en otra tabla, la sube también, y lo que es solo dinero de una línea no la toca.
