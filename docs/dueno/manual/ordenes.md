# Órdenes · Manual del dueño

El día a día: ver llegar los pedidos, avanzarlos, cobrarlos y corregirlos.

![Una orden abierta, con su estado, sus platos y los botones Cobrar y Más](capturas/ordenes.jpg)

## Lo que ves

- **Arriba, cuatro cifras:** las órdenes activas, las que siguen sin pagar,
  **«Ventas de hoy»** (la misma cifra de Finanzas: por el día de la venta y
  sin el 10 % de servicio) y **«Cobrado hoy»** (lo que entró hoy a la caja,
  con el 10 % y los anticipos de reservas verificados hoy; debajo dice
  cuántos cobros fueron). Van de medianoche a medianoche; la lista de abajo
  guarda lo de ayer hasta las 06:00. Quien de tu personal no ve Finanzas ve,
  en lugar del dinero, cuántas se pagaron hoy.
- **«Ver órdenes de hoy»** y un día para **«Ver ese día»**.
- **Las pestañas:** Activas, Por preparar, Preparando, En camino / Retirar,
  Entregadas, Sin pagar, Pagadas, Canceladas, Todas y Reservas. Aquí están
  las órdenes de hoy, las de días anteriores que siguen abiertas o sin pagar
  y las reservas que vienen; lo de ayer sigue hasta las 06:00.
- **Cada orden** es una tarjeta: el nombre o la mesa, el tipo (en el local,
  para llevar, a domicilio, reserva), etiquetas con su estado, su pago y su
  día, los platos con sus cambios y alergias, y el total. **Las nuevas
  titilan en rojo.**

En el celular se ve igual, una debajo de otra:

![La misma orden en el celular](capturas/ordenes-celular.jpg)

## Lo que haces

1. **Registrar un pedido del local:** **«Nueva orden»** abre los mismos
   pasos que usa la web: el tipo de pedido, el nombre o la mesa, la carta y
   confirmar. El botón de seguir queda siempre a la vista. Fuera del horario
   de Configuración → Negocio, la web no recibe pedidos (D123), pero tú y tu
   personal sí registran: «Nueva orden» avisa «Fuera del horario: el local
   está cerrado ahora (abre …). La orden se registra igual.» (en una
   reserva, si la hora cae fuera del horario). En la carta, un
   plato sin ingredientes suficientes en el inventario sale **«Agotado»** y
   no se puede elegir, y al pedir varios te avisa «Solo quedan N» (en una
   reserva no, porque se descuenta el día de la reserva). Al final,
   **«Cobrar y guardar»** la registra cobrada y **«Guardar sin cobrar»** la
   deja por cobrar. Antes de abrir «Cobrar», el sistema calcula el 10 % de
   servicio de lo que se come en el local: el cuadro muestra el total que se
   cobra (platos + servicio + envío) y cuánto es de servicio, y la orden se
   guarda cobrada por ese total y no por otro. En los dos casos va a la
   cocina («Preparando») y la marcas
   «Entregado» cuando la sirves. Si la cobraste y nadie la marca, queda
   abierta: no se cierra sola. Cada madrugada Configuración →
   Automatizaciones te avisa cuántas cobradas de días pasados siguen sin
   «Entregado»; márcalas o cancélalas, porque a los 90 días del pedido (el
   plazo de Configuración → Datos) pierden igual su teléfono, su dirección y
   sus alergias aunque sigan abiertas. Una sin cobrar que se queda en la
   cocina la cancela la limpieza del día 1 de cada mes cuando lleva más de 7
   días.
2. **Agregar platos a una orden sin cobrar** (una mesa que sigue pidiendo):
   en una orden en la mesa, o para llevar mientras está en la cocina, que
   todavía no se cobró, **«Más» → «Agregar platos»** (el primero de la
   lista) abre la misma carta de «Nueva orden» (con «Agotado» y «Solo
   quedan N»). Eliges los platos, revisas lo que se agrega y tocas
   **«Agregar a la orden»**: se suman a esa misma orden con los precios de
   la carta y van a la cocina. Si la orden ya estaba entregada, vuelve a
   «Preparando». Al final se cobra todo junto con «Cobrar». Una orden **ya
   cobrada** no admite más platos: lo que pidan después va en una **orden
   nueva**. Mientras la orden está en la cocina, lo que llegó después lleva
   la marca **«Agregado»** en la tarjeta, para que la cocina vea lo nuevo.
   Si un plato se agregó por error o salió otro plato, en la misma orden sin
   cobrar está **«Más» → «Quitar un plato sin cobrar»** (abajo, «Corregir un
   pedido»). Las cuentas de una reserva agregan platos desde la reserva.
3. **Avanzar el estado con un toque:** el botón dorado dice el paso que
   sigue («Confirmar → Preparando», y después listo para retirar, en camino
   o entregado). Los estados solo avanzan en orden, y el sistema lo exige
   aunque alguien use otra pantalla: no deja saltar pasos ni retroceder. Lo
   que no es el paso siguiente va por **«Más»** (volver a la cocina, «No lo
   retiraron», cancelar) o, en un domicilio, por el panel de envío. Y si,
   mientras mirabas, otra pantalla le agregó un plato a esa orden, tu toque
   no la marca: te avisa y la tarjeta se pone al día con el plato nuevo.
   **Con «Envíos asistidos» encendido, un domicilio sale a «En camino» solo
   con tu panel de envío** (eliges al motorizado y el costo, y así el viaje,
   su pago y el reporte de envíos quedan registrados). El personal no tiene
   ese botón: en su tarjeta ve «…a este domicilio lo despacha el
   administrador desde su panel de envío…», y el sistema tampoco lo deja
   por otra pantalla, ni que un domicilio nuevo se registre ya «En camino»
   o «Entregado» (nace «Nueva» o «Preparando»). Si a ti la tarjeta te dice
   «No pudimos leer el panel de envío…», recarga la página: el panel no se
   cargó. Si no vas a estar, apaga Envíos asistidos en
   Configuración → Módulos y el personal vuelve a tener el botón (sin
   registrar el motorizado ni su costo).
4. **Cobrar:** el botón verde. Eliges cómo pagó el cliente (efectivo,
   tarjeta o transferencia) y el comprobante. Con la facturación encendida,
   la factura sale sola al cobrar. Con «Factura con datos», cuando escribes
   la cédula o el RUC completos de un cliente que ya tuvo factura aquí (en
   cualquier sucursal, mientras su factura se guarda: 7 años), el nombre, el
   correo y la dirección se llenan solos con los de su última factura; si
   nunca facturó aquí pero tiene cuenta en la web con esa cédula, se llenan
   su nombre y su correo (la dirección la escribes tú). Revísalos antes de
   cobrar. Lo que ya escribiste en el cuadro no cambia. Cada consulta queda
   en la bitácora, con la cédula oculta salvo sus 3 últimos dígitos. El
   cuadro cobra **el total que te mostró al abrirse**: si mientras lo tienes
   abierto alguien agrega platos a esa orden desde otra pantalla, te avisa
   «El total cambió…» con el total nuevo y no cobra hasta que tocas
   **«Usar el total nuevo»** y lo revisas.
5. **«Más»**, según el momento del pedido:
   - **Agregar platos**, en una orden sin cobrar (el punto 2);
   - **Quitar un plato sin cobrar**, en esa misma orden: con «Error al
     registrar el pedido» (nadie lo preparó: los ingredientes vuelven al
     inventario; lo autorizas tú) o con «Salió otro plato» (ya se preparó y
     el cliente no lo quiere: queda como merma; lo autoriza quien tiene
     «Anular, corregir y dar cortesías», o tú). El total baja solo y queda
     al menos un plato;
   - **Corregir un plato** o **Quitar un plato** (en una orden cobrada, con
     devolución), con su motivo;
   - **Dar cortesía**;
   - **Volver a la cocina** (un pedido entregado o listo que vuelve, con un
     motivo de la lista). **Un domicilio que ya salió («En camino» o
     entregado) no vuelve** (tu regla del 30-oct: se entrega lo que se
     pidió): lo que falte va en una orden nueva, y la tarjeta ya no ofrece el
     botón;
   - **No lo retiraron** (un pedido para llevar ya pagado que nadie vino a
     buscar);
   - **Cancelar pedido**, con su motivo. Si ya estaba cobrado, es una
     devolución en dos pasos: la caja la pide («Pedir devolución») y un
     gerente la autoriza con su contraseña; mientras tanto, el pedido queda
     en pausa. Si la cocina ya empezó (toda orden de «Nueva orden» empieza
     en «Preparando»), no se cancela: se anula con autorización («Anular,
     corregir y dar cortesías» y la contraseña) y todo lo que descontó del
     inventario va a merma; cobrada, solo se devuelve por «Pedido duplicado»
     o «Error del local». **Si la orden se registró por error y nadie la
     cocinó**, elige «Error al registrar el pedido»: solo tú lo autorizas,
     con tu correo y tu contraseña, y los ingredientes vuelven al inventario
     sin merma; si ya estaba cobrada, la caja pide la devolución y tú la
     autorizas. No se deshace: si la anulaste por error, regístrala de
     nuevo. Un pedido ya entregado y cobrado no se devuelve entero: solo
     «Quitar un plato»;
   - **Revertir pago**, si se cobró por error: el pedido vuelve a «sin
     pagar» y sale del turno de caja, también en dos pasos. No aparece si el
     pedido ya tiene factura, y con la facturación encendida la factura sale
     al cobrar: entonces el dinero se devuelve con «Cancelar pedido» (arriba)
     y la factura pide su nota de crédito (Gerencia → Facturación);
   - **Corregir el cobro**, si la forma de pago quedó mal (con factura o
     sin ella): también en dos pasos. Mira abajo «Corregir el cobro: los
     casos»;
   - **Deshacer cancelación**, solo en los primeros 30 minutos.
6. **Las transferencias de la web** llegan con su captura o la suben
   después: hasta que la captura llegue, la orden dice «Esperando la
   captura» y la cocina no la empieza.
7. **El anticipo de una reserva** (pestaña Reservas, la reserva):
   **«Devolver el anticipo»** lo pide la caja (en efectivo, de su turno, o
   por transferencia) y lo autoriza otra persona o tú, con la contraseña;
   hasta 48 horas antes se devuelve todo, después solo si la culpa es del
   restaurante. Si el cliente **no llegó**, pasada la hora, **«No llegó»**
   cierra la reserva y el anticipo se queda. Si **una parte del grupo sí
   llegó y pagó**, sus cuentas se quedan y solo se devuelve o se retiene lo
   que no usaron los que faltaron. Si una reserva ya cerrada se quedó con
   anticipo sin usar, verás **«Devolver el anticipo»** y **«Retener el
   saldo»**; esas reservas aparecen al final de la pestaña Reservas, en
   «Cerradas con anticipo sin resolver». Quien pidió una devolución puede
   retirarla con «Rechazar», y
   los dos diálogos dicen cómo se pagó el anticipo. Cada mañana, una reserva
   cobrada que nadie marcó «Entregado» aparece en «Ventas sin comprobante»
   (si Facturación está encendida).

El historial completo, de cualquier día y sin datos de contacto, está en
Gerencia → Órdenes.

## Corregir un pedido: qué hacer en cada caso

Cada corrección pide el correo y la contraseña de quien la autoriza, escritos
en el cuadro en ese momento (puedes escribirlos tú en el equipo de la caja
sin que nadie cierre su sesión), y queda en la bitácora (Gerencia →
Bitácora, área Órdenes) con quién, cuándo y por qué. Nadie corrige un pedido
sin dejar rastro, ni siquiera tú.

| Qué pasó | Qué haces | Quién lo autoriza | Qué pasa con el dinero y el inventario |
| --- | --- | --- | --- |
| Se registró una orden que no iba (repetida, de prueba, equivocada) y nadie la cocinó | «Más» → «Cancelar pedido» → «Error al registrar el pedido» | Solo tú (si la cocina todavía no la tomó, como una de la web en «Por preparar», también quien cancela pedidos) | Sin cobrar: se anula. Cobrada: la caja pide la devolución y tú la autorizas (con factura, se pide su nota de crédito). Los ingredientes vuelven al inventario sin merma |
| Se agregó a una mesa sin cobrar un plato que no pidieron y nadie lo preparó | «Más» → «Quitar un plato sin cobrar» → «Error al registrar el pedido» | Solo tú | El total baja (con su 10 %). Los ingredientes vuelven al inventario |
| Salió otro plato y el cliente se lo queda | Nada | — | Se cobra como está |
| Salió otro plato y el cliente quiere el que pidió (mesa sin cobrar) | 1) «Más» → «Agregar platos» con el que pidió (va a la cocina). 2) «Más» → «Quitar un plato sin cobrar» → elige el que salió → «Salió otro plato» | Quien tiene «Anular, corregir y dar cortesías», o tú | El total baja. Lo que se usó queda como merma en Inventario |
| Un plato salió mal y se rehace (el mismo plato) | «Más» → «Corregir un plato» | Quien tiene «Anular, corregir y dar cortesías», o tú | El total no cambia; lo que la cocina vuelve a usar, a merma |
| La mesa ya pagó y hay que quitar un plato | «Más» → «Quitar un plato», con su motivo | La caja lo pide; lo autoriza otra persona con permiso, o tú (por error de registro, solo tú) | Se devuelve lo del plato en dos pasos; lo preparado, a merma (por error de registro, sin merma) |
| Se cobró con la forma de pago equivocada (con o sin factura) | «Más» → «Corregir el cobro»: la forma correcta y qué pasó | La caja lo pide; lo autoriza otra persona con «Revertir cobros y devolver dinero», o tú | La caja se corrige y la factura, como dice la ley (abajo) |
| Un domicilio ya en camino o entregado salió incompleto o con algo mal | Nada en esa orden: lo que falte va en una orden nueva | — | El viaje y el cobro de la primera no cambian |

La regla de fondo: **que un plato o una orden no se cocinó solo lo afirmas
tú**, porque es lo que devuelve los ingredientes al inventario. Lo que ya se
preparó y no se cobra siempre queda como merma, para que el inventario
cuadre con lo que de verdad salió de la cocina.

## Corregir el cobro: los casos

Si alguien marcó «Efectivo» y el cliente pagó con tarjeta (o al revés),
abre la orden, «Más» → **«Corregir el cobro»**, elige la forma correcta y
escribe qué pasó. Lo autoriza otra persona con «Revertir cobros y devolver
dinero», o tú, con su correo y su contraseña, en ese mismo cuadro o después
desde su equipo (la orden muestra «COBRO POR CORREGIR»). La cocina sigue.
El sistema mira la factura en ese momento y hace lo que pide el SRI:

| Qué pasó | Qué pasa |
| --- | --- |
| La orden no tiene factura | Cambian la forma de pago y la caja |
| La factura **todavía no está autorizada** (en la cola, o el SRI la devolvió) | La caja se corrige y la factura sale (o se reenvía) corregida **con el mismo número** (Res. NAC-DGERCGC18-00000233, art. 9) |
| La factura **ya está autorizada con los datos del cliente** | La caja se corrige; sale una **factura nueva** con la forma correcta y queda una **nota de crédito por el total** de la anterior en Gerencia → Facturación → «Notas de crédito por revisar». Emítela ese mismo día (Reglamento de Comprobantes, art. 15; Res. NAC-DGERCGC25-00000014) |
| La factura autorizada fue **a consumidor final** | Solo se corrige la caja: el SRI no deja anularla ni hacerle nota de crédito (Res. NAC-DGERCGC25-00000014, art. 3); queda una nota bloqueada para el contador |
| La factura salió al SRI hace un momento y espera su respuesta | Espera unos minutos y vuelve a intentar: el sistema no toca una factura en camino |
| El turno de caja del cobro en efectivo ya se cerró y se contó | No se corrige desde la orden: avísale al contador, va como un ajuste en Contabilidad |
| Pasa a efectivo y quien lo pide no tiene su turno abierto | Que abra su turno en Gerencia → Caja: el efectivo entra a ese turno |
| **Cobraste la orden que no era** (otra mesa) | Sin factura, «Revertir pago». Con factura, revertir todavía no existe: avísale al contador |
| **El monto estaba mal** (faltó o sobró un plato) | Antes de cobrar: «Agregar platos» o «Quitar un plato sin cobrar». Ya cobrada: «Quitar un plato» con devolución; si faltó cobrar algo, va en una orden nueva |
| **El cliente quiere factura con datos y salió a consumidor final** | Si ya está autorizada, no se puede: el SRI no deja anularla ni cambiarla. Pide los datos **antes** de cobrar (sobre 50 USD el sistema ya los exige) |

## Qué hacer si…

| Aviso | Qué hacer |
| --- | --- |
| «Abre tu turno de caja en esta sucursal antes de cobrar en efectivo.» | Abre tu turno en Gerencia → Caja y vuelve a cobrar. |
| «Fuera del horario: el local está cerrado ahora…» o «Esa hora está fuera del horario del local…» (en «Nueva orden») | Es solo un aviso: la orden o la reserva se registran igual. La web, en cambio, no las recibe a esa hora. Si tu horario está mal, corrígelo en Configuración → Negocio. |
| No entran pedidos de la web a una hora en que sí atiendes | Revisa el horario en Configuración → Negocio (y «Cerrar en los feriados» si es feriado): la web sigue ese horario. |
| «Abre tu turno de caja en esta sucursal antes de pasar un cobro a efectivo.» | Al corregir un cobro a efectivo: abre tu turno y vuelve a pedirlo. |
| «La factura ya salió al SRI y espera su respuesta: inténtalo en unos minutos.» | Espera la respuesta del SRI (la factura cambia de estado sola) y vuelve a intentarlo. |
| «El turno de caja del cobro ya cerró y su efectivo ya se contó…» | Ese turno ya se contó: la corrección va con el contador, no desde la orden. |
| «La factura … ya tiene una nota de crédito por revisar…» | Emite o descarta primero esa nota en Gerencia → Facturación. |
| «El pedido ya no tiene los datos del comprador de la factura…» | El cliente borró su cuenta y la orden perdió sus datos: va con el contador. |
| «Elige cómo pagó el cliente.» | Falta la forma de pago en el cuadro de cobro. |
| «Este pedido ya está cobrado: cambió en otra pantalla.» | Otra persona lo cobró. Recarga la pantalla. |
| «Este pedido está cobrado: la caja pide la devolución y la autoriza un gerente.» | Lo cobraron mientras lo cancelabas. Recarga: ahora «Más» → «Cancelar pedido» pide la devolución. |
| «El cliente ya pagó y la cocina empezó: no se devuelve el dinero (regla del negocio)…» | Es tu regla: solo se devuelve si la falla es del restaurante, el pedido está duplicado o se registró por error. |
| «Una orden registrada por error la anula solo el dueño…» o «Una devolución por «Error al registrar el pedido» con la cocina empezada la autoriza solo el dueño.» | Escribe tú tu correo y tu contraseña en ese mismo cuadro. Si de verdad se cocinó, usa otro motivo (queda como merma). |
| «Con la cocina empezada, un plato registrado por error lo quita solo el dueño…» | Lo mismo: lo autorizas tú. Si el plato ya se preparó, elige «Salió otro plato». |
| «Quitar un plato sin cobrar lo autoriza el dueño o quien tiene «Anular, corregir y dar cortesías».» | Que lo autorice alguien con ese permiso, o tú. |
| «La orden se quedaría sin platos…» | Agrega primero el plato que el cliente sí quiere; si ya no va nada, cancela la orden. |
| «La cocina todavía no empezó esta orden: no salió ningún plato…» | Usa «Error al registrar el pedido». |
| «Esta orden ya está cobrada: usa «Quitar un plato» con devolución.» | Ya se cobró: el plato se quita con devolución en dos pasos. |
| «Este pedido tiene la captura de una transferencia sin verificar: revisa el banco. Si el dinero llegó, cóbralo y pide la devolución; si no llegó, cancela con el motivo «No llegó el pago».» | Haz lo que dice: primero el banco. |
| «Solo vuelve a la cocina un pedido entregado, listo para retirar o en camino.» | Un pedido que sigue en la cocina no necesita volver. |
| «La cocina va en orden: un pedido … pasa de «…» a «…», no a «…». Para lo demás … usa «Más».» | Alguien intentó cambiar el estado fuera de orden (desde una pantalla vieja o a mano). Recarga la pantalla y toca el botón dorado, que da el paso que sigue; para volver atrás, despachar o cerrar un pedido no retirado, usa «Más». |
| «Un pedido entregado ya no cambia de estado desde aquí. Si falta entregar algo, usa «Más» → «Volver a la cocina».» | Un pedido entregado se cierra así. Si de verdad falta algo, «Más» → «Volver a la cocina» con su motivo. |
| «Este pedido cambió en otra pantalla. Se actualizó la lista.» (al tocar el botón dorado) | Antes de tu toque, otra pantalla le cambió el estado o le agregó, quitó o rehízo un plato (o le dio una cortesía). No se cambió nada: mira la tarjeta ya al día (lo nuevo lleva «Agregado») y, si está bien, vuelve a tocar el paso. |
| «Este pedido se cerró como «No retirado»: no vuelve a la cocina.» | Ese cierre es final. |
| «Con Envíos asistidos encendido, un domicilio sale a «En camino» con el panel de envío del administrador, que registra el motorizado y el costo.» | Alguien del personal (o una pantalla vieja) quiso marcar «En camino» un domicilio. Lo despachas tú desde el panel de envío del pedido (motorizado y costo). |
| «Este domicilio ya salió con el motorizado: no vuelve a la cocina. Lo que falte o salió mal va en una orden nueva.» | Es tu regla (30-oct): se entrega lo que se pidió. Si faltó algo, regístralo en una orden nueva («Nueva orden»); si salió mal, decides tú (cancelar con devolución o una cortesía en la siguiente). |
| «Este domicilio ya salió con «…»: el viaje registrado (motorizado, costo, entrega y pago) no se cambia.» | El primer viaje queda como está, también en los libros. Si de verdad hubo un segundo viaje, regístralo como un gasto en Gastos. |
| «Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.» | Falta el motivo. |
| «Faltan menos de 48 horas para la reserva: según la política, el anticipo ya no se devuelve…» | Es la regla: solo se devuelve si la causa es del restaurante. Si no llegó, usa «No llegó». |
| «Quien pidió la devolución no la autoriza…» | La autoriza otra persona con permiso, o tú. |
| «Esta orden ya está cobrada: lo nuevo va en otra orden.» | La cobraron mientras agregabas platos. Registra lo nuevo con «Nueva orden». |
| «Esta orden está cancelada: ya no se le agregan platos.» | La cancelaron mientras agregabas platos. Si la mesa sigue pidiendo, abre una orden nueva. |
| «Esta orden ya salió de la cocina: lo nuevo va en otra orden.» | Un pedido para llevar que ya está listo para retirar no suma platos: lo nuevo va en «Nueva orden». |
| «Hace un momento alguien pidió lo que tú querías. Se nos acabó…» (al agregar platos) | Se acabó un ingrediente: quita ese plato o elige otro y vuelve a tocar «Agregar a la orden». |
| «No tienes permiso para registrar pedidos en esa sucursal.» | Agregar platos pide el mismo permiso que registrar pedidos en esa sucursal: cámbialo en Gerencia → Roles o dale otro rol. |
| «No sabemos si se agregaron los platos: revisa la orden antes de volver a intentarlo.» | Se cortó la conexión mientras agregabas. La lista se actualiza sola: si el total de la orden ya subió, los platos entraron y no hay que agregarlos otra vez. |
| «El total cambió mientras cobrabas: ahora suma … USD. Revísalo y vuelve a cobrar.» | En una orden guardada: alguien agregó platos mientras tenías «Cobrar» abierto. El cuadro avisa el total nuevo: toca «Usar el total nuevo», revísalo con el cliente y vuelve a cobrar. En «Nueva orden»: el sistema suma otra cosa que lo que mostraba el cuadro (cambió un precio de la carta o la tarifa de envío). Toca «Guardar sin cobrar» y cobra desde la tarjeta de la orden, que ya trae el total correcto. |
| «El total cambió mientras tenías el cuadro abierto: ahora suma …. Revísalo antes de cobrar.» | Lo dice el cuadro antes de cobrar: otra pantalla agregó platos a esa orden. Toca «Usar el total nuevo», revísalo y cobra. |
| «No se pudo calcular el total con el servicio. Revisa la conexión e intenta otra vez, o guarda sin cobrar y cobra desde la tarjeta.» | Al tocar «Cobrar y guardar» en «Nueva orden» no hubo respuesta del sistema. Intenta otra vez; si sigue, «Guardar sin cobrar» y cobra desde la tarjeta. |

## Más detalle

- [La captura de la transferencia después](../guias/comprobante-despues.md)
- [Volver a la cocina y «No lo retiraron»](../guias/volver-a-la-cocina-y-no-retirado.md)
- [Reservas](reservas.md) · [Caja](caja.md) · [Facturación](facturacion.md)
