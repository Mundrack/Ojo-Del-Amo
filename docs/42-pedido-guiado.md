# 42 · El pedido guiado

**Estado:**
- Diseño aprobado por el dueño con el prototipo el 2026-10-21 («me fascinó… me entendiste
  perfectamente»).
- Se construye **en local** y va a producción solo cuando el dueño diga que está limpio
  (regla del 21-oct).
- **A, B y C hechas en local el 22-oct, sin publicar.** `/pedido` ya es el pedido guiado,
  con las migraciones `20261017010000` a `20261017050000` en el Supabase local.
  - `ci:local` completo a las 04:00: SQL 36/36, `verify:schema` 2372/2372 y 230 de 231 e2e;
    la que faltaba, el presupuesto de JavaScript de Órdenes, quedó arreglada.
  - De la revisión del dueño (22-oct): B-5, dividir la cuenta al llegar (`20261017040000`),
    las reservas que titilan a su hora y el domicilio desde el local más cercano
    (`20261017050000`). Probados con la suite SQL entera y sus e2e.
  - Antes de publicar falta un `ci:local` final con `verify:schema` (`docs/10`).
- Prototipo: `C:\Users\mateo\Desktop\El Ojo del Amo - Pedido guiado (prototipo).html`.

**Filas del plan que reúne:**
- 6.1 a 6.6: pedido guiado, pantalla del plato, pedido que no se pierde, comprobante
  después, alergias y términos una vez;
- 4.1 y 4.3: platos especiales para reservas y anticipo;
- 5.2 y 5.3: visor 3D v2 y capas en 2D;
- lo nuevo del 21-oct: cuentas en la reserva, pestaña Reservas, mesas por sucursal,
  «Agrégale» y el mismo flujo en el panel.

**Depende de:** `docs/03` (pedidos; leído completo), `docs/14` (3D),
`docs/dueno/3d/especificaciones-3d-para-gpt.txt` (los modelos).

## Por qué

Hoy el pedido es una sola página: el tipo, una tarjeta según el tipo, la carta, el carrito
(con la forma de pago) y una hoja de checkout con tres pasos. En el teléfono del dueño
«todo se ve chiquito». Además:
- el carrito es lo único que sobrevive a una recarga;
- las alergias son un texto por pedido;
- los extras y las porciones se piden como platos sueltos, sin unirse al plato;
- en el panel, «Nueva orden» agrega siempre la primera variante, sin personalizar.

## Lo que decidió el dueño (2026-10-21)

| Tema | Decisión |
| --- | --- |
| Forma | Paso a paso, una decisión por pantalla, letra y botones grandes, barra de avance, «Atrás» y botón de seguir fijo abajo con el total. En PC, los mismos pasos (la carta a la izquierda y el pedido a la derecha) |
| Caminos | En el restaurante · Para retirar · A domicilio · Reserva (tabla abajo) |
| Carta | Estilo quiosco de McDonald's: categorías con imagen y platos grandes. Al tocar un plato, se abre en grande (3D, capas o foto) y ahí se personaliza todo |
| Agrégale | Los productos de «Extras para hamburguesas» y de «Porciones», en **cualquier** plato, con su precio de la carta; la cocina los ve debajo del plato. Qué categorías salen se configura |
| Alergias | Por plato, al personalizarlo: «¿Este plato es para alguien con alergia?», las 12 alergias, el plato resalta lo que la contiene. Repaso en «Tu pedido». El permiso de salud, una vez. (Falta su visto bueno final, pregunta 4) |
| Comprobante | Consumidor final o datos; con más de 50 USD, directo a los datos: «Como el monto es de más de $50, necesitamos tus datos para facturar» |
| SRI | La factura sale cuando el dinero está confirmado (ya es así); en las reservas, al final, cuenta por cuenta |
| Mesas | Configurables por sucursal (la Matriz Carcelén tiene 9; habrá más sucursales y otras empresas) |
| Especiales para reservas | Desde 20 personas (configurable) aparecen y salen **primero**; en la carta normal no salen salvo que se encienda en el plato. Sin mínimo de cantidad. Primer especial: Parrillada de pollo, papas cocinadas o fritas y verduras, 4,50 USD. Se descartó el «20 % más barato» |
| Pago de la reserva | Paga solo el titular, en un solo pago: «todo ahora» o «la mitad» («pagar en el local»). Lo pagado queda en cada plato pedido; en el local cada cuenta paga lo que le falta. También se puede pagar en el local (efectivo, tarjeta o transferencia): entonces la reserva la hace el personal en el panel, marca cuánto pagó (todo, la mitad o nada) y cómo, y cada reserva lleva sus «Pagos de la reserva» |
| Cuentas | Una o separadas; en la carta, «Pidiendo para: Ana · Luis…». No se factura al instante: en el local siguen pidiendo, se cobra cuenta por cuenta y la reserva se cierra cuando todas pagaron |
| Panel | Pestaña «Reservas» aparte en Órdenes, que titila hasta que alguien abre la reserva nueva. «Nueva orden» con el mismo paso a paso y las mismas vistas |
| Pantallas | Ningún texto se sale de su recuadro ni de los márgenes en PC, tableta, teléfono grande y pequeño |
| Limpieza final | Se borra lo de prueba y se deja la carta, los datos del negocio y la configuración (con respaldo y prueba en seco) |

## Los cuatro caminos

| Tipo | Pasos |
| --- | --- |
| En el restaurante | Tipo → Local y mesa → Carta → Tu pedido → Pago → Comprobante → Confirmar |
| Para retirar | Tipo → Local → Carta → Tu pedido → Pago → Comprobante → Confirmar |
| A domicilio | Tipo → Dirección → Carta → Tu pedido → Pago → Comprobante → Confirmar |
| Reserva | Tipo → Fecha y personas → A nombre de → Cuentas → Carta → Tu pedido → Pago de la reserva → Comprobante → Confirmar |

Después de confirmar: el seguimiento en vivo de siempre (`/pedido/<id>`), con sonido,
voz y avisos (6.7 a 6.9).

**El envío en «Dirección» (F-337, 29-oct):** el aviso dice lo mismo que va a hacer
`create_order` (`deliveryFeeNote`, `lib/delivery-fee-pure.ts`): con tarifa, la tarifa; con el
mapa encendido y sin el pin todavía, que se calcula por la distancia y se suma; con el mapa
apagado, sin tramos o más allá del último en modo WhatsApp, el mismo texto de «Tu pedido»
(no está incluido y se acuerda por WhatsApp); fuera de la zona con «no se entrega», nada (lo
dice el mapa y el paso no deja seguir). Los términos del servicio (sección «Entregas a
domicilio») dicen lo mismo desde el 4-nov (lote 4): si la web muestra el envío, se suma al
total; si no, se acuerda por WhatsApp.

**El tipo por la dirección (D112, 4-nov):** `/pedido?tipo=<tipo>` con un tipo real
(`parseKnownOrderType`) arranca en el primer paso de ese tipo; uno que no existe
(`?tipo=delivery`) abre «¿Cómo quieres tu pedido?» sin ninguno elegido. Antes caía a «En el
restaurante» y empezaba por la mesa.

**Sin cuenta para transferir (D82, F-349, 29-oct):** la transferencia se ofrece solo con la
cuenta guardada en Configuración → Pagos (`get_payment_options().transfer`). Un tipo sin
ninguna forma de pago (sin cuenta: el domicilio sin contra entrega ni tarjeta en línea, y la
reserva) sale apagado en «¿Cómo quieres tu pedido?» con «Por ahora no se puede pedir así por
la web…»; si llega por la dirección (`?tipo=`) o por el borrador, el aviso sale arriba y ningún
paso deja seguir (`payment_unavailable`, `stepError`). La base lo rechaza igual
(`payment_not_allowed`).

**El pedido no se pierde (6.3):** el borrador (tipo, paso, local, mesa o dirección o
reserva, pago, comprobante y datos) se guarda en el teléfono y vuelve al regresar. Se borra
al crear el pedido. El carrito ya se guardaba.

## La pantalla del plato (6.2)

- **Lo visual:** el modelo 3D si el plato tiene uno; si no, las capas en 2D cuando el plato
  tiene ingredientes con capa (hamburguesas); si no, la foto. «Separar ingredientes / Juntar»
  en el 3D y en las capas. Con foto, «Ver la foto» y «Ver en 3D» se alternan (con modelo no
  se ofrecen las capas 2D). En un plato servido (5.2, 23-oct) el 3D muestra la opción elegida
  (papas cocinadas o fritas) y lo agregado con «Agrégale» en las ranuras del plato
  (`docs/14`, «Lo construido en el visor v2, parte 1»).
- **Opciones:** las variantes de siempre (Normal, Doble, Triple). El título del grupo es
  configurable por plato: «Tamaño» por defecto, «Papas» en la parrillada de pollo, con
  Cocinadas y Fritas al mismo precio.
- **Ingredientes (H28):** − quita y + pide extra, según lo que permite cada ingrediente.
  «Contiene…» con los alérgenos que quedan.
- **Agrégale:** los productos de las categorías marcadas, con su precio; por unidad del
  plato.
- **Alergias del plato:** las 12, con el permiso de salud. Desde F-338 (29-oct) la casilla
  dice el plazo de Configuración → Datos (`get_guided_config().contact_retention_days`), no
  una constante; en el panel también.
- **Cantidad** y «Agregar al pedido», con el precio que cambia al momento. El servidor
  vuelve a calcular todo (invariante 2 de `docs/03`).
- **Agotado (F-244 web, 29-oct):** fuera de una reserva, la carta lee `menu_sold_out()` (la
  regla de «Nueva orden», sin cantidades) al llegar a ella y después de un `out_of_stock`: el
  plato agotado sale «Agotado» y no se abre; si llega por un enlace, la hoja lo dice y no deja
  agregarlo. `create_order` sigue decidiendo al confirmar.

## Diseño técnico

### Parte A-1 · La interfaz nueva, sin cambiar la base

Mientras se construye, vive en una ruta temporal (`/pedido-guiado`) y `/pedido` sigue con
el flujo de hoy. En A-4 se cambia de lugar y se ajustan sus pruebas de punta a punta.

**Se reutiliza:**
- la lógica: `useOrderDetails`, `usePaymentOptions`, `allowedPayments`, `detailsError`
  (borrado el 4-nov, D107.1: las reglas las aplica `stepError`), `useCart` y
  `cartTotals`;
- el envío: `useCheckoutForm`, `useReceiptUpload`, `useOrderSubmit` y `useBillingRule`
  (`buyerRequired`);
- los componentes: `BankDetails`, `ReceiptUploader`, `DeliveryMapPicker`, la cotización del
  envío, el visor 3D (H29) y `MenuItemImage`;
- las reglas de la reserva: `reservationWindowError` y `MAX_PEOPLE`.

**Nuevo:**
- `lib/guided-order-pure.ts`: los pasos de cada tipo, cuándo se puede seguir en cada paso y
  la forma del borrador guardado (con su lectura defensiva, regla S11);
- `lib/guided-order/use-guided-order.ts`: el estado de los pasos y el borrador;
- `components/public/guided/*`: un componente por paso, más la pantalla del plato, las capas
  en 2D, la barra de avance y el pie fijo. Cada uno con menos de 300 líneas y sus textos en
  `messages` (espacio `guided`).

**El carrito aprende dos cosas:**
- las **porciones agregadas** de cada línea (`addons`: id, nombre, precio y cantidad por
  unidad);
- las **alergias de la línea** (claves de las 12).

**Mientras la base no las conocía (A-1)** las porciones viajaban como líneas sueltas y
las alergias se juntaban en `allergy_notes`. Desde A-2 viajan dentro de cada línea
(`cartToItems`: `addons` y `allergens`, sin precios) y ese puente se quitó.

### Parte A-2 · La base (una migración, idempotente y no destructiva)

| Cambio | Detalle |
| --- | --- |
| Mesas por sucursal | `branches.table_count` (1–200, por defecto 9). El tope de `orders_table_range` pasa de 1–9 a 1–200, y `create_order` exige `table_number ≤ table_count` de la sucursal del pedido |
| Elegir el local | `branches.web_orders` (la principal, encendida) y `get_guided_config()` (anon): las sucursales abiertas con `web_orders`, con nombre, dirección y mesas, sin nada privado, más `specials_min_people`. `create_order` acepta `p_order.branch_id` del público si es una de esas; si no viene, la principal, como hoy. Con un solo local, la web no pregunta. **A domicilio no se pregunta (22-oct):** lo entrega el local abierto con `web_orders` más cercano al punto del mapa (`delivery_origin`, migración `20261017050000`), y la tarifa se mide desde él; cada local tiene su punto en Gerencia → Sucursales |
| Agrégale | `menu_categories.is_addon` (Extras y Porciones encendidas por la migración; la web la lee con cada plato). `p_items[i].addons = [{menu_item_id, quantity}]`: cada una debe ser de una categoría marcada y estar activa. La línea hija se crea con `order_items.parent_item_id`, cantidad = la del plato × la de la porción y precio desde `menu_items` (lo del cliente se ignora). Su stock entra en el mismo bloqueo ordenado por id. Las hijas cuentan para el tope de 50 líneas |
| Alergias por línea | `order_items.allergens allergen[]`, validadas antes de castear. Exigen `health_consent`, como `allergy_notes`. Se borran solas cuando el pedido pierde el permiso de salud (`trg_orders_clear_line_allergens`; la conservación y las anulaciones lo quitan junto con `allergy_notes`). La cocina las ve resaltadas en la línea (A-3) |
| Especiales para reservas | `menu_categories.reservation_only` y `menu_items.also_regular`; ajuste `reservation_specials_min_people` (20, en `validate_app_setting`). `create_order` rechaza un plato de esa categoría fuera de una reserva con esas personas, salvo `also_regular`, con el código nuevo `item_not_available` y su mensaje |
| Título de las opciones | `menu_items.variant_title` (opcional; «Tamaño» si está vacío) |
| El primer especial | «Parrillada de pollo» con papas cocinadas o fritas y verduras, 4,50, título «Papas» (pedido del dueño), si no está |

Va con:
- pruebas SQL (`scripts/sql/verificar-pedido-guiado.sql`, en `suite.json`) y
  `verify:schema` (la matriz §4b con `get_guided_config`; lista blanca S12);
- `docs/02` y `docs/03` al día, más los espejos en TypeScript (`create-order-errors`,
  `database.types`).

### Parte A-3 · El panel

- **La tarjeta del pedido** (`OrderCardLines`, `groupOrderLines`): la cocina ve lo de
  «Agrégale» debajo de su plato («+ 2 × Aguacate») y las alergias de cada línea, resaltadas.
- **Carta:**
  - en cada categoría, «Sale en Agrégale» y «Solo para reservas grandes»
    (`MenuCategoryFlags`; se guardan al tocarlas);
  - en el plato, «Título de las opciones» (sobre las variantes) y «También en la carta
    normal».
- **Gerencia → Sucursales:** «Mesas» y «Recibe pedidos de la web» en cada local (la
  principal, siempre), con `save_branch` v3 (migración `20261017020000`).
- **Configuración → Operación:** la tarjeta «Reservas» con «Reserva grande desde».
- De paso: el editor del plato heredaba el texto alineado a la derecha de su fila; ya no.

### Parte A-4 · Pruebas y cambio de lugar

- El flujo nuevo pasa a `/pedido`.
- Se reescriben las pruebas de punta a punta que van por la web: `pedidos`, `pagos`,
  `personalizacion`, `tarjeta-en-linea`, `tarifa-envio`, `mapa`, `visor-3d`, `seguimiento`
  y `celular-tableta`.
- Prueba nueva de pantallas en 4 anchos (360, 390, 768 y 1440 px): ningún elemento con
  texto se sale de su caja ni hay desplazamiento horizontal.
- Unitarias de los pasos, del borrador y del envío.
- `npm run check`, `npm run build` y `ci:local`.

### Parte B · Las reservas por cuentas (lo más delicado)

**Modelo (decidido el 22-oct):** cada cuenta es un pedido propio (`orders`) agrupado en
una reserva nueva (`reservations`). Así cada cuenta reutiliza todo lo que ya funciona por
pedido: cobro (`confirm_payment`), factura y SRI (una por pedido), caja, contabilidad,
devoluciones y cocina. El anticipo vive aparte, en «Pagos de la reserva»
(`reservation_payments`), y lo verificado se reparte en los platos pedidos al reservar
(`order_items.prepaid`). La cuenta sigue «pendiente» hasta que paga en el local por su
total; la caja, los libros y la factura descuentan lo que ya pagó el anticipo.

**B-1 · La base (hecha el 22-oct, migración `20261017030000`).** Las tablas, las
funciones y las reglas de dinero están en `docs/02` y en `docs/03` («Las reservas por
cuentas»). En corto:
- `create_reservation` crea la reserva, sus cuentas y el pedido de cada cuenta con platos
  en una transacción, llamando a `create_order` con la cuenta en un ajuste local que
  nadie pone por la API (invariante 1). La web paga todo o la mitad por transferencia con
  comprobante (`por_verificar`); el personal también «sin pagar todavía» o lo pagado ahora.
- `verify_reservation_payment` y `register_reservation_payment` («Pagos de la reserva»):
  lo verificado se reparte en proporción, con el centavo en el plato más grande.
- `add_order_items`: agregar en el local a una cuenta (o abrir la de una cuenta vacía).
- Cobrar una cuenta: lo que falta = total − anticipo; nunca con una transferencia por
  verificar; la factura con dos formas de pago; el asiento baja «Anticipos de clientes».
- `cancel_reservation`, `mark_reservation_seen` (la pestaña deja de titilar) y el cierre
  solo cuando todas las cuentas pagaron.
- La reserva de la web sin ningún pago verificado ni por verificar se cancela sola 24 horas
  antes (provisional).

**B-2 · La web (hecha el 22-oct).** Los pasos de la reserva son: tipo, fecha y personas,
titular, **cuentas** (una sola o separadas, de 2 a 8, con nombre), carta (con «Pidiendo
para» si son separadas), tu pedido (por cuenta), **anticipo** (todo o la mitad, por
transferencia), comprobante (con cuentas separadas solo informa: cada factura sale en el
local) y confirmar (lo que se paga hoy y lo que queda para el local). El seguimiento de
cada cuenta muestra de quién es, cómo va el anticipo, lo pagado y lo que falta. La tarjeta
en línea para el anticipo queda para cuando 3b se encienda (hoy PayPhone cobra por pedido).
- Las cuentas, el anticipo y su redondeo: `lib/guided-reservation-pure.ts` (la mitad en
  centavos, con el medio centavo hacia arriba, como `round(total / 2, 2)` de la base).
- Cada línea del carrito lleva su cuenta (`CartLine.account`); con menos cuentas, lo de
  las que se van pasa a la primera (`keepAccounts`). El borrador del teléfono guarda las
  cuentas y el anticipo (`parsePlan`, entrada no confiable).
- Lo que viaja: `lib/reservation-payload-pure.ts` (sin precios ni monto: lo calcula la
  base; con cuentas separadas no viajan datos de factura) y `useReservationSubmit`, que
  sube la captura, llama a `create_reservation`, recuerda el pedido de cada cuenta en el
  teléfono y abre el seguimiento de la primera.
- Pruebas: `reservas-cuentas.test.ts` (unitarias) y `reservas-cuentas.spec.ts` (tres
  cuentas, una vacía, la mitad de anticipo y lo que guarda la base); `pagos.spec.ts` pasa
  por el anticipo.

**B-3 · El panel (hecho el 22-oct).** Pestaña «Reservas» en Órdenes
(`?estado=reservas`), que titila (y en el celular su selector) mientras haya una reserva
que nadie abrió, con cuántas son. La lista va por fecha, de la más próxima; la nueva lleva
«Nueva», y las abiertas de días anteriores van aparte, debajo (revisión de B). Al abrir una (`&reserva=<id>`) se marca vista y se ven:
- sus cuentas: los platos (los pedidos al reservar, marcados), el total, lo pagado con el
  anticipo y lo que falta; «Abrir la cuenta» lleva a su tarjeta de siempre (cobrar,
  cocina, factura) y «Agregar platos» suma a su pedido (`add_order_items`, con la opción
  del plato si tiene varias);
- «Pagos de la reserva»: cada pago con su forma, su estado y su comprobante; verificar o
  rechazar (con motivo) la transferencia de la web y registrar lo pagado en el local;
- «Cancelar la reserva», con motivo y la contraseña de quien autoriza (R35).
El cuadro «Cobrar» de una cuenta muestra lo que ya pagó el anticipo y lo que falta, y no
deja cobrar mientras haya una transferencia por verificar. Desde D75 (F-262) manda lo que
faltaba al abrirlo (`expected_due`): si con el cuadro abierto otra persona registró o
verificó un pago del anticipo, la base no cobra y dice lo que falta ahora. La tarjeta de la cuenta lleva a
su reserva. Crear una reserva por teléfono (con sus platos y lo pagado) llega con la parte
C, en «Nueva orden».
- Pruebas: `reservas-panel.test.ts` (unitarias) y `reservas-panel.spec.ts` (de punta a
  punta y en 4 anchos: nada se sale).

**B-4 · La revisión adversaria (22-oct).** Encontró 1 falla alta, 6 medias y 6 bajas, todas
corregidas con su prueba salvo dos mitigadas (F-58 a F-70 de `docs/41`): las alergias que se
perdían si la primera cuenta no tenía platos, el anticipo que quedaba sin dueño al cancelar
una cuenta antes de verificarlo, el cierre que no corría al cancelar, la lectura de reservas
viejas sin el historial, la cancelación que rechazaba transferencias sin mirar el banco, la
factura con la forma equivocada cuando el anticipo cubría todo y la conservación que no
llegaba a las reservas, entre otras. No encontró nada en los ajustes `ojo.*`, los permisos
de cada función ni el redondeo.

**B-5 · Dividir la cuenta al llegar (pedido del dueño, 22-oct; migración `20261017040000`).**
Si al llegar el grupo quiere más cuentas, cada una con su factura, la reserva del panel tiene:

- **«Agregar cuenta»** (`add_reservation_account`): otra persona, con un nombre que no se
  repite. Nace sin platos. En el panel se llega hasta **20 cuentas** (provisional); en la web
  siguen siendo 8.
- **«Cambiar nombre»** (`rename_reservation_account`), mientras la cuenta no se cobre. Su
  pedido toma el nombre nuevo.
- **«Pasar a otra cuenta»** en cada plato (`move_reservation_item`): a qué cuenta y cuántas
  porciones. Reglas:
  - **lo que el anticipo ya pagó va con el plato**, en proporción si se pasa una parte, así
    que el dinero de la reserva no cambia;
  - solo entre cuentas sin cobrar ni cancelar de la misma reserva;
  - **una cuenta no se queda sin platos**: si todo lo suyo es de otra persona, se le cambia
    el nombre;
  - **las dos cuentas tienen que estar en la misma etapa de cocina** (las dos sin empezar, o
    las dos ya empezadas): así ningún plato servido vuelve a la cocina, y el stock ya
    descontado pasa con el plato sin tocar el inventario. Si la cuenta que recibe estaba
    servida y el plato todavía no, vuelve a «Preparando», como al agregar. Desde B6.7
    (F-100): si sin empezar una descuenta al momento y la otra el día de la reserva, las dos
    pasan a descontar el día de la reserva antes de pasar el plato;
  - una cuenta nueva que recibe su primer plato nace en la etapa de la que se lo da, con las
    alergias del grupo;
  - un plato con una cortesía, un cambio o una devolución no se pasa, y un plato no se parte
    a la mitad entre dos facturas: se pasa por porciones enteras.
- Pruebas: §9 de `verificar-reservas.sql`, `reservas-panel.test.ts` y `reservas-panel.spec.ts`.

**Queda para después de B:** devolver el anticipo en dos pasos (B11.5; **hecho el 25-oct**,
migración `20261027580000`, con «No llegó» y el cierre diario, `docs/03`). La conservación de
los comprobantes de reservas ya la hacía `run_scheduled_retention` desde la revisión de 6.1 B
(#13): con el contacto vencido, los comprobantes de los pagos van a la cola de borrado del
bucket y la fila queda sin ellos (`verificar-reservas.sql` #13; revisado en B9.1). **Hechos en B6.7 (24-oct, migración `20261024040000`):**
cambiar la fecha, cancelar una cuenta sola con nuevo reparto del anticipo, juntar dos cuentas
y el flujo de caja de Finanzas con los anticipos (`docs/03`, «Los restos de las reservas por
cuentas»).

**Pendiente del dueño y del abogado:** qué pasa con lo pagado si cancelan o no llegan
(pregunta 9 del plan) y el plazo del «pago pendiente» (provisional: 24 horas antes).

### Parte C · «Nueva orden» del panel

Los mismos pasos y la misma pantalla del plato, dentro del diseño del panel. Lo propio del
personal:
- guardar sin cobrar o cobrar al momento (`ChargeDialog`); en los dos casos va a la
  cocina (F-246, 28-oct);
- reservas por teléfono, con el pago registrado;
- cualquier forma de pago (como hoy, `v_is_admin`).

**Hecha el 22-oct.** «Nueva orden» (`order/guided/PanelOrderPanel`, estado en
`usePanelOrder`, reglas en `lib/panel-order-pure.ts`) va por pasos: tipo → datos (el
nombre; el teléfono opcional; la mesa, la dirección con el mapa y la tarifa a mano, o el
día y las personas de la reserva, que puede ser para dentro de un rato) → cuentas (solo la
reserva) → la carta (la del pedido guiado con el buscador de siempre arriba y «Pidiendo
para») → el pedido → el cobro. La pantalla del plato es la de la web (opciones,
ingredientes, «Agrégale» y alergias), pero lo que se agrega va a las líneas de la orden y
nunca al carrito del cliente (`onAdd`); «Tu pedido» también (`actions`).
- Una orden: «Guardar sin cobrar (a la cocina)» con la forma con que pagará, o «Cobrar y
  guardar» (el cuadro «Cobrar»). Va por `create_order`, como siempre. Desde D74 (F-257,
  29-oct), «Cobrar y guardar» primero le pide a la base el servicio de las líneas
  (`quote_service_charge`) y abre el cuadro con platos + servicio + envío; `create_order`
  recibe ese total (`expected_total`) y no crea cobrado un pedido por otro monto. Sin la
  cotización (la red, un permiso) el cuadro no se abre y avisa: se guarda sin cobrar y se
  cobra desde la tarjeta. El pie de la orden sigue mostrando los platos (+ envío) con el
  aviso del servicio; el total con el servicio está en el cuadro.
- Una reserva por teléfono: el anticipo (todo, la mitad o todavía nada), si ya se pagó y
  cómo; puede ir sin platos (solo la mesa). Va por `create_reservation` (el personal) y
  abre su detalle en la pestaña Reservas.
- Antes de guardar se revisan todos los pasos; si falta algo, vuelve a ese paso con el
  aviso.
- Se quitaron el formulario anterior (`NewOrderPanel`, `AdminOrderFields`,
  `AdminOrderLines`, `useAdminOrder`) y las tarjetas viejas de la web que solo usaba él.
- Pruebas: `nueva-orden-guiada.test.ts` y `nueva-orden-guiada.spec.ts`; las e2e que usaban
  «Nueva orden» (pedidos, mapa, clientes, celular y tableta) van por los pasos nuevos.

## Riesgos

| Riesgo | Cómo se cuida |
| --- | --- |
| Romper el pedido que hoy funciona | A-1 vive en otra ruta hasta que sus pruebas pasen. `create_order` sigue siendo la única vía (invariante 1) |
| Precios manipulados en el navegador | Las porciones y las opciones se recalculan en la base (invariante 2) |
| Datos de salud | Las alergias por línea exigen el permiso y se borran con la conservación, como `allergy_notes` |
| Pantallas rotas en algún tamaño | La prueba automática de desborde en 4 anchos, más capturas revisadas a mano |
| El dinero de las reservas (B) | Modelo por pedido, revisión adversaria y pruebas SQL de cada regla antes de mostrarlo |

## Invariantes nuevas

1. **Lo que agrega «Agrégale» es una línea del mismo pedido** con su precio de la carta y
   `parent_item_id` al plato. Nunca un precio del navegador.
2. **Un especial para reservas solo se vende en una reserva con las personas del ajuste**,
   salvo que el plato diga «También en la carta normal». Lo decide `create_order`.
3. **Las alergias de una línea son dato de salud**: sin `health_consent` no se guardan, y
   se borran con las del pedido.
4. **La mesa no pasa del número de mesas de su sucursal**, también en el panel.
5. **El anticipo de una reserva se cuenta una sola vez** (B): entra en «Pagos de la
   reserva» y todo lo que lee el cobro de una cuenta le resta lo aplicado
   (`order_advance_applied`). Nunca se cobra una cuenta con una transferencia de su reserva
   por verificar.
6. **Cada cuenta de una reserva nace por `create_order`** (B), también la que se abre en el
   local: los ajustes locales de la transacción que lo permiten solo los ponen las
   funciones de la reserva.
