# 48 · Borrador de los Términos del servicio y de la Política de privacidad (versión nueva)

> **BORRADOR — NO PUBLICADO.** Redactado el 29-oct-2026 (etapa E10 de
> `docs/dueno/planes/plan-maestro-2026-10-29.md` §12). Nada de este archivo
> está en la web: siguen vigentes los textos de la versión `2026-10-09`
> (`PRIVACY_VERSION`, `lib/legal.ts:24`; `messages/es.json`, bloque `legal`,
> líneas 945–1110). Lo revisa el **abogado del dueño** (Q-B11.1,
> `docs/dueno/planes/plan-cierre-2026-10-23.md` §10, pregunta 46) y, antes,
> el dueño contesta los marcadores `[DECIDE MATEO: …]` (lista en §6). Aquí no
> hay ningún dato del responsable (razón social, RUC, correos): salen de
> Configuración → Negocio y los decide el dueño.
>
> **Al aprobarse se publica en un solo commit**, con:
> 1. los textos de §2 y §3 en `legal.terms.*` y `legal.privacy.*` de
>    `messages/es.json` y `messages/en.json` (revisado por una persona) y los
>    otros cinco idiomas con `npm run i18n:sync` y
>    `scripts/revisar-traducciones.mjs` (la página ya avisa que prevalece el
>    español: `legal.auto_translated`);
> 2. `PRIVACY_VERSION` con la fecha de publicación en `lib/legal.ts`;
> 3. una migración nueva que siembra `app_settings.privacy_version` con la
>    misma fecha (es la que compara `create_order`:
>    `supabase/migrations/20261028021000_agregar_platos_al_ticket.sql:338`);
> 4. `legal.changelog.v<AAAA_MM_DD>` en los 7 idiomas, la lista de §4 que
>    muestra «Qué cambió» (`components/public/guided/ConsentBlock.tsx:52-54`,
>    `lib/legal-consent-pure.ts:79-81`);
> 5. los textos relacionados de §5, que viven fuera de `legal.*`;
> 6. `tests/unit/legal-textos.test.ts` en verde con la versión nueva (§7) y el
>    resto de `npm run check`.
>
> **Orden al publicar (verificado en el SQL):** hoy `create_order` solo
> rechaza una versión *más vieja* que `app_settings.privacy_version`
> (`v_consent < v_policy`, línea 338). Si la web nueva sale antes que la
> migración, nadie queda bloqueado; si la migración sale antes, durante esos
> minutos la web vieja recibe «La política de privacidad cambió». Si antes se
> arregla F-339 (aceptar solo la versión igual), hay que coordinar los dos
> pasos.


> **Marcadores.** Las decisiones pendientes se llaman TC-1 a TC-31 (antes D1–D31; se renombraron el 29-oct para no confundirlas con las decisiones técnicas D44–D60 de `docs/09`). La verificación adversaria del 29-oct (Fable) corrigió seis afirmaciones y agregó tres matices y cuatro decisiones (TC-28 a TC-31).

## Cómo leer este borrador

- **Forma.** §2 y §3 siguen la forma de `legal.terms` y `legal.privacy`: los
  campos (`meta_title`, `kicker`, `title`, `version`, `see_also`,
  `meta_description`, `intro`) y las secciones (`### T1.` / `### P1.` =
  `sections[n].title`; cada párrafo = un elemento de `paragraphs`). Cada
  párrafo va en **una sola línea** para copiarlo tal cual a un string del
  JSON. Los comentarios `<!-- texto-…:inicio -->` y `<!-- …:fin -->` marcan
  lo que se extrae para la prueba (§7); no se tocan.
- **Variables.** `{business}`, `{days}`, `{years}` y `{version}` son las que
  ya llena `LegalDocument` (`components/public/LegalDocument.tsx:36-41`): el
  nombre comercial de Configuración → Negocio, `contact_retention_days` (90
  por defecto), `billing_retention_years` (7 por defecto) y `PRIVACY_VERSION`.
- **Plazos escritos con número** (2 horas, 24 horas, 48 horas, 50 USD, 20
  personas, 60 minutos, 3 días, 24 meses, 12 horas, 30 días, 20 minutos): son
  los valores que el sistema usa hoy, cada uno con su evidencia en §8. Varios
  se cambian en Configuración; si el dueño cambia uno, el texto queda falso,
  como ya pasó con F-338. Ver TC-20.
- **Lo que hoy está apagado** (tarjeta en línea, avisos con el teléfono
  bloqueado, alergias guardadas en la cuenta) se escribe «cuando esté
  disponible»: así el texto es cierto antes y después de encenderlo (B11.2
  enciende un día después de publicar). Ver TC-13.
- **Marcadores** `[DECIDE MATEO: (Dn) …]`: `n` es el número de la lista de
  §6. Al publicar no queda ninguno.
- **Lo no verificado** contra el código o la base se marca «(sin
  verificar)», como pide la regla 1 de `docs/README.md`.

## 1. El responsable (recuadro «Responsable del tratamiento» de las dos páginas)

**Cómo funciona hoy.** El recuadro lo arma `LegalDocument`
(`components/public/LegalDocument.tsx:86-150`) con lo que devuelve
`get_public_business_profile()` (Configuración → Negocio): razón social (o,
si falta, el nombre comercial), RUC, dirección, teléfonos, WhatsApp y correo
de privacidad. Lo que falta se omite en vez de inventarlo (DR43); si la base
no responde quedan el nombre comercial y el WhatsApp (`lib/legal.ts:13-16`).
El texto de este recuadro no cambia: lo que cambia es **qué datos carga el
dueño** antes de publicar.

- [DECIDE MATEO: (TC-1) razón social y RUC del responsable. Deben estar en Configuración → Negocio de producción antes de publicar. En producción hay dos entidades legales: confirmar que la responsable es la del restaurante y no la de pruebas del SRI («Pruebas SRI (no usar)», con el RUC del autor; `docs/10-estado-y-pendientes.md:552-558`). No se copian aquí ni se leen de la base.]
- [DECIDE MATEO: (TC-2) correo de privacidad (`business_profile.privacy_email`; también es el contacto de los avisos con el teléfono bloqueado, sin él no se encienden: `docs/02-base-de-datos.md:1877-1879`) y correo de reclamos de consumidores: ¿el mismo o uno aparte?]
- `legal.contact.hint` (hoy, `messages/es.json:954`): se mantiene; solo se
  agrega el plazo de respuesta si el abogado lo fija. [DECIDE MATEO: (TC-17) plazo de respuesta a una solicitud de derechos.]

## 2. Términos del servicio · texto propuesto

<!-- texto-terminos:inicio -->

- `meta_title`: Términos del servicio | El Ojo del Amo
- `kicker`: Condiciones
- `title`: Términos del servicio
- `version`: Versión {version}
- `see_also`: Ver la política de privacidad
- `meta_description`: Condiciones para pedir y reservar en línea con El Ojo del Amo: precios, formas de pago, envíos, reservas con anticipo, cancelaciones, devoluciones y factura electrónica.
- `intro`: Estas son las condiciones para pedir y reservar con {business} en esta web: para comer en el local, para llevar, a domicilio y reservas de mesa. Al confirmar un pedido o una reserva aceptas estos términos [DECIDE MATEO: (TC-6) casilla única: «Tengo 18 años o más y acepto los términos del servicio», con la política de privacidad como información]. Cómo tratamos tus datos lo explica la política de privacidad.

### T1. El servicio

{business} recibe por esta web pedidos para comer en el local, para llevar y a domicilio, y reservas de mesa. Tu pedido entra como «Recibido»; la cocina lo pasa a «En preparación» y después sale «En camino» o queda «Lista para retirar», hasta «Entregado». Cada paso lo ves en el enlace de seguimiento, que vale 30 días, y en «Mis pedidos».

Guarda el enlace de seguimiento para ti: durante esos 30 días, quien lo tenga puede ver el estado, los platos, el total, la forma de pago, la mesa y el nombre del pedido; en una reserva, también la fecha, las personas y el nombre de la cuenta. Nunca muestra tu teléfono, tu dirección, tu factura ni tu comprobante.

Si un plato se agota mientras pides, la web te avisa al confirmar y no registra el pedido hasta que lo cambies.

### T2. Precios

Los precios están en dólares de los Estados Unidos y ya incluyen el IVA cuando corresponde. El total lo calcula el sistema del restaurante al registrar tu pedido, con los precios vigentes en ese momento; lo que ves en tu teléfono antes de confirmar es una referencia.

Cuando comes en el local, en tu mesa o en una reserva, se puede sumar un recargo por servicio de hasta el 10 % sobre el precio sin IVA de los platos. Si se aplica, la web te muestra el porcentaje en «Tu pedido» antes de confirmar y se paga en la mesa; los pedidos para llevar y a domicilio no lo llevan. [DECIDE MATEO: (TC-9) si se cobrará el recargo (hoy está en 0 %) y con qué base legal; el abogado confirma si basta avisarlo antes de pedir o si el precio de la carta debe incluirlo]

El costo del envío a domicilio se explica en la sección de entregas.

### T3. Formas de pago

La web te ofrece solo las formas de pago que valen para tu tipo de pedido. En el local: efectivo, transferencia o tarjeta con nuestro datáfono, si está habilitada. Para llevar: transferencia, tarjeta en el local si está habilitada y, si el restaurante lo permite, efectivo al retirar. A domicilio: transferencia y, si el restaurante lo permite, efectivo contra entrega. El anticipo de una reserva se paga por transferencia.

Transferencia: al confirmar ves la cuenta del restaurante y subes la captura o el PDF del comprobante, ahora o después desde el seguimiento de tu pedido. Tienes 2 horas desde que haces el pedido (24 horas para el anticipo de una reserva), y la pantalla te muestra la hora límite. Sin el comprobante la cocina no empieza y, si no llega a tiempo, el pedido o la reserva se anulan solos. Con el comprobante, el personal verifica el depósito en el banco y confirma tu pago. Una captura enviada no se cambia desde la web: si te equivocaste de archivo, escríbenos.

Efectivo: pagas al recibir tu pedido en la mesa, al retirarlo en el local o al recibirlo en tu casa, según el caso.

Tarjeta en el local: pagas con nuestro datáfono al recibir tu pedido en la mesa o al retirarlo. La web no te pide ni guarda los datos de tu tarjeta.

Tarjeta en línea, cuando el restaurante la active, para pedidos a domicilio y para llevar: al confirmar te llevamos a la página segura de PayPhone, donde escribes tu tarjeta; nunca la escribes en esta web. El pedido queda pagado cuando PayPhone lo aprueba y, si no se paga en 20 minutos, se anula solo. Si hay que devolverte el total el mismo día, el cobro se anula en PayPhone y el dinero vuelve a tu tarjeta; desde el día siguiente, o si se devuelve solo una parte, te lo devolvemos por transferencia.

Si el total de tu compra pasa de 50 USD, el SRI exige la factura con tus datos: la web te los pide antes de confirmar.

Un pedido que no se paga en estos plazos se anula solo y lo que habías pedido vuelve a estar disponible. Un pedido nuevo que nadie paga también se anula solo a los 3 días.

### T4. Entregas a domicilio

Para pedir a domicilio necesitamos tu teléfono y la dirección y, si ayuda a encontrarte, una referencia. Escríbelas bien: si no podemos ubicarte, te llamamos o te escribimos al teléfono del pedido.

Cuando la web te muestra el mapa de entregas, marcas en él dónde entregamos. La web comprueba que el punto esté dentro del Distrito Metropolitano de Quito y en una zona donde entregamos, y tu pedido lo lleva el local abierto más cercano a ese punto. [DECIDE MATEO: (TC-13) si el mapa de entregas y las tarifas por distancia estarán encendidos al publicar]

Costo del envío: si el restaurante tiene tarifas por distancia y marcas tu punto en el mapa, el envío se calcula por la distancia en línea recta desde el local, se muestra antes de confirmar y se suma al total. Si tu punto queda más allá de la última tarifa, el envío se acuerda contigo por WhatsApp o, si el restaurante así lo decidió, no se entrega a esa distancia. Sin mapa o sin tarifas, el envío no se suma al total de la web: se acuerda contigo por WhatsApp antes de despachar.

Tu pedido lo lleva [DECIDE MATEO: (TC-5) personal del restaurante o un motorizado de un servicio externo]. El mensaje que le enviamos lleva solo el código del pedido, la dirección, la referencia, el enlace al punto en el mapa, el monto por cobrar y la forma de pago; nunca tu cédula, tus alergias ni los datos de tu factura.

### T5. Reservas y anticipo

Puedes reservar desde 60 minutos hasta 90 días antes, para 1 a 50 personas [DECIDE MATEO: (TC-27) anticipación mínima: el sistema usa 60 minutos provisionales y el plan de la fase 2 decía 24 horas, 48 para grupos grandes]. En la web la reserva lleva los platos del grupo, que la cocina tiene listos a la hora; desde 20 personas verás primero los especiales para reservas. Puedes dividirla en hasta 8 cuentas con nombre: cada cuenta paga lo suyo en el local y tiene su propia factura.

Para asegurar tu reserva pagas un anticipo por transferencia: todo lo pedido o la mitad, en un solo pago del titular. Subes la captura al reservar o después, desde el seguimiento, dentro de las 24 horas siguientes; si no llega a tiempo, la reserva se anula sola. Cuando el personal verifica tu anticipo, el seguimiento lo muestra como «Anticipo verificado». Si prefieres pagar en efectivo o con tarjeta, haz la reserva en el local.

Lo que pagas queda repartido en los platos pedidos al reservar. En el local se paga lo que falta, más lo que pidan allá y, si se aplica, el recargo por servicio, que el anticipo no cubre. La factura de cada cuenta sale al cerrarla en el local.

Si cancelas con al menos 48 horas de anticipación, te devolvemos todo el anticipo. Con menos de 48 horas, o si no llegas, el anticipo no se devuelve, salvo que la causa sea del restaurante: que se haya acabado un ingrediente de lo pedido, un error al registrar la reserva o una reserva duplicada. [DECIDE MATEO: (TC-3) confirmar las 48 horas (hoy provisionales) y la lista de causas del restaurante]

Para cancelar, escríbenos o díselo al personal del local. La devolución la registra quien cobra y la autoriza otra persona del restaurante, y te la entregamos en efectivo o por transferencia. Las 48 horas se cuentan hasta el momento en que el restaurante registra tu cancelación [DECIDE MATEO: (TC-3) hoy el sistema mide el plazo al registrar la devolución, no al recibir tu mensaje; y el plazo máximo para devolver].

Cambiar la fecha: se puede mientras la cocina no haya empezado ninguna cuenta, a otra fecha dentro de los próximos 90 días. Si la cambias cuando faltan menos de 48 horas, el anticipo ya no se devuelve aunque la nueva fecha quede más lejos.

Si no llegas: pasada la hora de la reserva, el restaurante puede cerrarla como «No llegó»; se cancelan las cuentas que no se pagaron y el anticipo que quede se retiene según estas condiciones. Si alguien del grupo ya pagó su cuenta, esa cuenta queda pagada y lo anterior se aplica solo a lo que queda del anticipo. [DECIDE MATEO: (TC-3) tolerancia: hoy el sistema deja marcar «No llegó» apenas pasa la hora]

### T6. Cancelaciones, cambios y devoluciones

Para cancelar o cambiar un pedido, escríbenos cuanto antes por WhatsApp o díselo al personal: la web no tiene un botón para hacerlo.

Antes de que la cocina empiece, mientras tu pedido está «Recibido», se cancela y, si ya lo pagaste, te devolvemos todo. [DECIDE MATEO: (TC-8) el texto del 28-oct «solo antes de que la orden llegue a la parrilla» o este, que repite el aviso del paso de pago]

Cuando la cocina ya empezó, el pedido no se cancela por cambio de opinión y el dinero no se devuelve, porque los ingredientes ya se usaron. Sí te lo devolvemos si el error es nuestro o si el pedido quedó registrado dos veces.

Si un plato sale mal o no es el que pediste, avísanos al momento: lo rehacemos sin costo. Si no se puede rehacer, si no quieres el cambio o si el plato se acabó después de cobrarte, te devolvemos lo que pagaste por ese plato.

Un pedido para llevar ya pagado que nadie retira se cierra como «No retirado» y cuenta como vendido: no se devuelve. Un pedido entregado y cobrado no se cancela ni se devuelve desde el sistema; si algo salió mal, escríbenos. [DECIDE MATEO: (TC-4) qué se hace en ese caso]

Las devoluciones las pide quien cobra y las autoriza otra persona del restaurante. Te devolvemos en efectivo en el local, por transferencia o, si pagaste con tarjeta en línea, como se explica en las formas de pago. [DECIDE MATEO: (TC-4) plazo máximo para devolver el dinero y texto único de la política de devoluciones]

Si somos nosotros quienes cancelamos tu pedido, por ejemplo porque se acabó un ingrediente, te devolvemos todo lo que hayas pagado.

### T7. Comprobante de venta y factura electrónica

Toda venta que se cobra lleva su comprobante electrónico, que enviamos al SRI: a consumidor final, sin tus datos, o con tus datos si eliges «Factura con mis datos» (cédula o RUC, nombre o razón social, correo y dirección). Si el total pasa de 50 USD, la factura con tus datos es obligatoria. [DECIDE MATEO: (TC-14) mientras el SRI no esté en producción para el restaurante, este párrafo no es cierto todavía]

La factura sale cuando se confirma tu pago; en una reserva, cuando se cierra cada cuenta en el local. Te llega al correo que escribiste, con el archivo XML y su versión en PDF (RIDE), y, si tienes cuenta, también la descargas en «Mis pedidos». Al darnos tu correo para la factura aceptas recibirla en forma electrónica. [DECIDE MATEO: (TC-14) el abogado confirma la forma del consentimiento para entregar el comprobante en electrónico]

Revisa tus datos antes de pagar: desde el 1 de enero de 2026 una factura a consumidor final no se puede anular ni cambiar después por una con tus datos.

Si se cancela o se devuelve, total o en parte, un pedido facturado con tus datos, emitimos la nota de crédito electrónica que corresponde.

En el local, si das tu cédula o tu RUC para facturar, la caja puede completar tu nombre, tu correo y tu dirección con los de tu última factura en este restaurante, o tu nombre y tu correo con los de tu cuenta si la tienes con esa cédula, para que no tengas que repetirlos; revísalos antes de pagar. [DECIDE MATEO: (TC-11) base legal de esta consulta; el plazo y los locales ya los decidiste el 30-oct]

Las facturas electrónicas se guardan 7 años, como exige la normativa tributaria.

### T8. Bebidas alcohólicas

Vendemos bebidas alcohólicas solo a mayores de 18 años, conforme a la ley ecuatoriana. Al agregar una bebida alcohólica a tu pedido te pedimos confirmar tu edad, y podemos pedirte un documento al entregarla.

### T9. Alérgenos y alergias

La carta muestra los alérgenos que el restaurante declara para cada plato.

Si alguien tiene una alergia, márcala en su plato o escríbela en «Otra alergia o indicación de salud»: la cocina la ve resaltada. Como es un dato de salud, solo se guarda si marcas la autorización. Preparamos con cuidado, pero no podemos garantizar la ausencia total de trazas.

Cuando la opción esté disponible, podrás guardar tus alergias en tu cuenta para que se marquen solas en los platos de tus pedidos; cámbialas si el plato es para otra persona.

### T10. Tu cuenta

Crear una cuenta es opcional: puedes pedir sin ella. Al crearla confirmas tu correo con el enlace que te enviamos. Eres responsable de tu contraseña y de lo que se haga con ella, y puedes eliminar la cuenta cuando quieras desde «Mi cuenta».

### T11. Clientes frecuentes y promociones

Si tienes cuenta, puedes unirte al programa de clientes frecuentes con dos casillas separadas que vienen sin marcar: «Quiero ser cliente frecuente», para que usemos tus pedidos desde ese día, durante 24 meses, para reconocerte y sugerirte platos, y «Quiero recibir promociones», para escribirte por WhatsApp o correo con novedades y ofertas. También puedes unirte en el local, firmando el formulario de consentimiento. [DECIDE MATEO: (TC-7) publicar esta sección con el programa encendido o apagarlo hasta otra versión]

Es voluntario: puedes pedir sin unirte, y retirar cualquiera de las dos autorizaciones cuando quieras desde «Mi cuenta» o en el local.

### T12. Avisos de tu pedido

En el seguimiento puedes activar un sonido y, si tu navegador lo permite, avisos mientras la página está abierta. Cuando la opción esté disponible, «Avisarme cuando avance» te avisa también con el teléfono bloqueado; en iPhone, solo si agregas esta web a tu pantalla de inicio y la abres desde ahí.

### T13. Reclamos

Si algo no salió bien, escríbenos por WhatsApp o al correo de reclamos [DECIDE MATEO: (TC-2) correo de reclamos] con el código de tu pedido, que aparece en el seguimiento como «Pedido #…». [DECIDE MATEO: (TC-18) ley aplicable, jurisdicción, canal de reclamos y responsabilidad, que el texto vigente no trae]

### T14. Cambios en estos términos

Estos términos son la versión {version}. Si cambian, la web te avisa al entrar y te pide aceptarlos otra vez en tu siguiente pedido, con un resumen de qué cambió. Las traducciones a otros idiomas, salvo el inglés, son automáticas: si hay diferencias, vale la versión en español.

<!-- texto-terminos:fin -->

## 3. Política de privacidad · texto propuesto

<!-- texto-privacidad:inicio -->

- `meta_title`: Política de privacidad | El Ojo del Amo
- `kicker`: Protección de datos
- `title`: Política de privacidad
- `version`: Versión {version}
- `see_also`: Ver los términos del servicio
- `meta_description`: Qué datos personales trata El Ojo del Amo, para qué, con quién los comparte, dónde están sus servidores, cuánto tiempo los guarda y cómo ejercer tus derechos según la LOPDP.
- `intro`: Esta política explica qué datos personales trata {business} cuando usas esta web y cuando el personal registra en el local tu pedido, tu factura o tu afiliación al programa de clientes frecuentes con este mismo sistema [DECIDE MATEO: (TC-16) alcance: solo la web o también lo que se registra en el local]: para qué, con qué base legal, con quién los comparte, cuánto tiempo los guarda y cómo ejercer tus derechos según la Ley Orgánica de Protección de Datos Personales del Ecuador.

### P1. Quién es responsable

{business} es el responsable del tratamiento de tus datos. Su razón social, su RUC y sus datos de contacto, incluido el correo para temas de privacidad, están al final de esta página.

### P2. Qué datos tratamos y para qué

Para preparar y entregar tu pedido: tu nombre, tu teléfono, el tipo de pedido, la mesa, las notas y, si es a domicilio, la dirección y una referencia. En una reserva, además, el nombre del titular, cuántas personas son, los nombres de las cuentas y las notas; si escribes el nombre de otras personas, hazlo con su conocimiento. Base legal: la ejecución del pedido que nos solicitas.

Ubicación de entrega, opcional: si pides a domicilio y la web te muestra el mapa, puedes marcar dónde entregamos moviendo el punto o usando la ubicación de tu teléfono, solo cuando tocas «Usar mi ubicación». Guardamos ese punto redondeado a unos 11 metros, con su precisión y si vino del GPS o del mapa, la parroquia, una cuadrícula de unos 550 metros y la distancia al local, para llegar a tu puerta, calcular el envío y saber, solo en cifras agregadas, en qué zonas se pide más. Nunca guardamos el historial de ubicación de tu teléfono. Base legal: la ejecución del pedido.

Pagos: para verificar una transferencia, la captura o el PDF del comprobante que subes, que puede mostrar datos de tu cuenta bancaria. Si pagas con tarjeta en línea, escribes tu tarjeta en la página de PayPhone; a PayPhone solo le enviamos el monto y un número de referencia, nunca tu nombre ni tu cédula, y de vuelta recibimos el resultado: la marca, el tipo y los últimos dígitos de la tarjeta y el código de autorización. Base legal: la ejecución del pedido. [DECIDE MATEO: (TC-26) el abogado confirma si PayPhone actúa por encargo nuestro o como responsable de lo que escribes en su página]

Facturación: si pides factura con tus datos, tu cédula o RUC, tu nombre o razón social, tu correo y tu dirección; el comprobante se envía al SRI y a tu correo. En el local, si das tu cédula o tu RUC, la caja puede completar los demás datos con los de tu última factura en cualquiera de nuestros locales, mientras esa factura se conserve ({years} años), o tu nombre y tu correo con los de tu cuenta; cada consulta queda registrada con la identificación oculta, salvo sus 3 últimos dígitos. Base legal: la obligación tributaria del restaurante. [DECIDE MATEO: (TC-11) si esta consulta es la misma finalidad tributaria o una nueva; el plazo y los locales los decidiste el 30-oct (D64)]

Alergias y otras indicaciones de salud: son datos de salud. Solo las guardamos si marcas la autorización; la cocina las ve resaltadas en el plato y se usan únicamente para preparar ese pedido. Si son de otra persona, márcalas con su permiso. Base legal: tu consentimiento expreso. [DECIDE MATEO: (TC-24) el abogado confirma el consentimiento cuando la alergia es de un acompañante]

Alergias guardadas en tu cuenta, cuando la opción esté disponible: si las guardas con tu autorización, se marcan solas en los platos de tus pedidos. Las borras cuando quieras en «Mi cuenta» y, si pasan 24 meses sin que pidas ni las cambies, se borran solas. Base legal: tu consentimiento expreso.

Tu cuenta: tu correo, tu nombre y, si los agregas, tu teléfono y tu cédula, que usamos para llenar la factura de tus pedidos, también en el local si das tu cédula al pagar. Tu contraseña no se guarda tal cual: el servicio de cuentas guarda solo una huella protegida. Base legal: tu consentimiento, que retiras eliminando la cuenta.

Clientes frecuentes y promociones, opcional: solo con cada casilla que marques, usamos tus pedidos desde ese día para reconocerte como cliente frecuente y sugerirte platos, o te escribimos por WhatsApp o correo con promociones. Si te unes en el local, te identificamos por tu cédula, que guardamos protegida (no se puede leer tal cual) y vemos enmascarada; nunca la cruzamos con la cédula de tus facturas. Base legal: tu consentimiento, que retiras cuando quieras. [DECIDE MATEO: (TC-7) igual que en los términos]

Avisos con el teléfono bloqueado, cuando estén disponibles: si tocas «Avisarme cuando avance», tu navegador nos da una dirección de su servicio de avisos y dos claves para cifrarlos, y guardamos los textos del aviso en tu idioma. Los usamos solo para avisarte los cambios de ese pedido. Base legal: tu consentimiento.

Prueba de lo que aceptaste: la versión de estos textos y la fecha y hora, tomadas del servidor, en tu cuenta y en cada pedido. Base legal: nuestra obligación de poder demostrarlo.

Seguridad: para frenar abusos limitamos los intentos por dirección IP y por teléfono, que guardamos como una huella que no se puede leer tal cual, durante un día. Base legal: el interés legítimo de mantener el servicio seguro.

Estadísticas internas: el restaurante revisa sus ventas en cifras agregadas, por plato, por horario y por zona; en las cifras por zona o por cliente, un grupo de menos de 3 personas no se muestra. [DECIDE MATEO: (TC-25) el abogado confirma que estas estadísticas no piden un permiso aparte]

No vendemos tus datos ni tomamos decisiones con efectos jurídicos sobre ti basadas en perfiles automáticos (reconocerte como cliente frecuente, solo si lo aceptaste, no tiene esos efectos). [DECIDE MATEO: (TC-28) el abogado matiza esta frase] Solo te escribimos con promociones si marcaste «Quiero recibir promociones». La anulación automática de un pedido que no se pagó a tiempo es una condición del servicio, explicada en los términos.

No enviamos tus datos personales a servicios de inteligencia artificial: la que usa el restaurante para preparar sus publicaciones o traducir la carta solo recibe cifras agregadas y textos públicos, y el sistema revisa cada envío antes de hacerlo.

### P3. Cuánto tiempo los conservamos

Contacto del pedido (teléfono, dirección, referencia, notas, alergias y comprobante de la transferencia): cuando pasaron {days} días desde que hiciste el pedido, esté cerrado o no, la limpieza automática de cada madrugada los retira; el pedido queda a nombre de «Cliente» y la captura se borra; si pediste factura, tu nombre y los datos de la factura siguen el plazo tributario. [DECIDE MATEO: (TC-10) así lo hace el sistema desde D63 y D64 (migración `20261029240000`; un pedido sin pagar que la anulación automática todavía alcanza lo pierde al anularse); el abogado confirma la redacción]

Punto del mapa: se borra a los {days} días de hacer el pedido; quedan solo la parroquia y la cuadrícula, para las estadísticas.

Reservas (titular, teléfono, notas, nombres de las cuentas y capturas del anticipo): {days} días después de la fecha de la reserva, en la misma limpieza mensual.

Datos de facturación del pedido: {years} años desde el pedido. Las facturas electrónicas (el XML y el RIDE): 7 años desde su emisión, como exige la normativa tributaria.

Montos, fechas, platos y estados de los pedidos: se conservan sin tus datos personales, para la contabilidad del restaurante.

Tu cuenta: mientras la mantengas. Al eliminarla, la cuenta se borra al instante, tus pedidos y tus reservas quedan sin tus datos personales y tus capturas pasan a la cola de borrado; tus facturas electrónicas se conservan 7 años, ya sin vínculo con tu cuenta.

Clientes frecuentes: tus pedidos cuentan hasta 24 meses; si retiras tu autorización o pasan 24 meses sin pedidos, se borran tu nombre y tu cédula del programa y queda solo la prueba de tu consentimiento.

Alergias guardadas en tu cuenta: hasta que las borres, o tras 24 meses sin pedidos ni cambios.

Avisos con el teléfono bloqueado: la dirección y las claves de tu navegador se borran cuando tu pedido termina, si el servicio de avisos dice que ya no existen o, a más tardar, en la limpieza mensual.

Registros de seguridad: los límites de intentos, un día; el registro de acciones del personal (quién hizo qué y cuándo, sin tus datos de contacto; los motivos escritos a mano se retiran con el contacto del pedido), 5 años. El registro de lo que se entregó a una autoridad se conserva como prueba de que cumplimos la ley. [DECIDE MATEO: (TC-19) plazo de ese registro: hoy el sistema no lo borra nunca]

Copias de seguridad: guardamos copias cifradas de la base de datos durante 30 días; lo que se borra de la base desaparece de las copias cuando vencen. [DECIDE MATEO: (TC-15) las copias previas a cada publicación hoy no tienen plazo, y quedan respaldos antiguos sin cifrar por borrar]

Lo que guarda tu teléfono tiene sus propios plazos, explicados más abajo.

### P4. Quién puede ver tus datos

El personal del restaurante, cada persona solo lo que necesita su función (cocina, caja, entregas, administración) y en su local. Las consultas a la ficha de un cliente quedan registradas (quién, cuándo y el motivo que escriba). [DECIDE MATEO: (TC-29) si el motivo pasa a ser obligatorio]

Quien entrega tu pedido a domicilio [DECIDE MATEO: (TC-5) personal propio o un servicio externo] recibe por WhatsApp solo el código del pedido, la dirección, la referencia, un enlace de Google Maps con el punto o la dirección (al abrirlo, Google los recibe), el monto por cobrar y la forma de pago; nunca tu cédula, tus alergias ni tus datos de factura.

Proveedores que tratan datos por encargo nuestro, solo para prestarnos su servicio: Supabase (base de datos, cuentas y archivos, con servidores en Estados Unidos, región us-east-1); Vercel (aloja y sirve la web, con sus instalaciones principales en Estados Unidos); el servicio de correo con el que te enviamos la factura [DECIDE MATEO: (TC-12) Gmail por SMTP o Resend con dominio propio]; PayPhone, para el pago con tarjeta en línea cuando esté disponible; y, solo si activas los avisos con el teléfono bloqueado, el servicio de avisos de tu navegador (Google, Apple, Mozilla o Microsoft).

El mapa de entregas usa las imágenes de OpenFreeMap: tu navegador se las pide y, como con cualquier sitio de mapas, ese servicio recibe tu dirección IP y la zona del mapa que miras; no recibe tu nombre, tu pedido ni el punto exacto que marcas.

El SRI recibe cada comprobante electrónico, porque la ley tributaria obliga a enviárselo.

Si nos escribes o te escribimos por WhatsApp, aplica además la política de privacidad de ese servicio.

Si un juez, una fiscalía, la Superintendencia de Protección de Datos Personales u otra autoridad con competencia legal nos pide por escrito datos tuyos, se los entregamos sin pedirte permiso (LOPDP, art. 36.3, sin verificar: lo confirma el abogado), pero solo lo que ese oficio pide y del periodo que indica. Cada entrega queda registrada (qué se entregó, a quién, cuándo y la huella del archivo) y la aprueba la persona responsable con un segundo factor de seguridad. [DECIDE MATEO: (TC-19) si y cuándo se avisa al titular]

No vendemos ni cedemos tus datos a terceros para sus propios fines.

### P5. Servidores fuera del Ecuador

Nuestra base de datos está en servidores de Supabase en Estados Unidos (región us-east-1), y la web se sirve desde Vercel, con sus instalaciones principales en Estados Unidos. Los dos tratan los datos por encargo del restaurante, con sus acuerdos de tratamiento de datos y medidas como el cifrado. [DECIDE MATEO: (TC-22) el abogado confirma la redacción (encargo y no transferencia) y faltan los países de PayPhone, del correo, de los avisos, de OpenFreeMap y de las funciones que firman la factura y mandan el correo y los avisos, sin verificar]

### P6. Tus derechos

Puedes acceder a tus datos, rectificarlos, eliminarlos, oponerte a su tratamiento, pedir su portabilidad y retirar tu consentimiento cuando quieras. [DECIDE MATEO: (TC-17) el abogado confirma la lista completa de derechos y el plazo de respuesta]

Con cuenta: en «Mi cuenta» editas tus datos, descargas en un archivo todo lo que guardamos sobre ti (tu cuenta, tus pedidos, tus reservas, tus facturas, tus consentimientos y tus alergias guardadas) y eliminas la cuenta al instante.

Sin cuenta: escríbenos por los medios de contacto con el código del pedido y el teléfono con el que lo hiciste.

Para retirar un consentimiento: el programa de clientes frecuentes y las promociones, en «Mi cuenta» o en el local; las alergias guardadas, con «Borrar mis alergias»; los avisos con el teléfono bloqueado, en los ajustes de tu navegador. Retirarlo no borra tus pedidos, que necesitamos para la contabilidad, pero dejamos de usarlos para ese fin.

Si consideras que no atendimos tu solicitud, puedes acudir a la Superintendencia de Protección de Datos Personales.

### P7. Menores de edad

El servicio es para mayores de 18 años: al confirmar un pedido declaras tenerlos [DECIDE MATEO: (TC-6) igual que la casilla de los términos]. Vendemos bebidas alcohólicas solo a mayores de edad y pedimos confirmarlo al agregarlas al pedido. Si eres menor, pide a una persona adulta que haga el pedido.

### P8. Lo que se guarda en tu teléfono

> Agregado por la verificación (29-oct): se instala un *service worker* (`/sw.js`) solo si activas los avisos con el teléfono bloqueado. [DECIDE MATEO: (TC-30) el abogado decide cómo se dice]

No usamos cookies de publicidad ni de seguimiento, ni herramientas de analítica de terceros. Lo que la web guarda en tu navegador sirve para que funcione:

Una cookie con tu idioma y, si inicias sesión, las cookies de tu sesión; tu preferencia de tema claro u oscuro; y que ya viste el aviso de términos y privacidad.

El carrito, con las alergias que marques en cada plato, hasta que confirmes el pedido o lo vacíes; y el borrador del pedido, para que no se pierda si recargas la página: el tipo de pedido, tu nombre, tu teléfono, la dirección, la referencia, el punto del mapa, las notas, las cuentas de la reserva y las alergias que escribiste, nunca los datos de tu factura. El borrador dura como máximo 12 horas y se borra al confirmar el pedido.

Los pedidos hechos desde este teléfono, hasta 20 y por 30 días, para que los sigas sin cuenta, con el último estado que viste de cada uno; los pedidos que te avisan con el teléfono bloqueado; y los pagos con tarjeta en línea que quedaron pendientes.

La versión de los términos que aceptaste y cuándo, para no volver a pedírtela si pides sin cuenta; tu preferencia de sonido; y, solo mientras dura la visita, que confirmaste ser mayor de edad.

Puedes borrar todo esto desde la configuración de tu navegador; si lo haces, la web te volverá a pedir lo necesario.

### P9. Seguridad

> Agregado por la verificación (29-oct): los proveedores guardan registros técnicos (dirección IP, navegador, último ingreso a tu cuenta) y la web recibe los avisos de seguridad del navegador (`/api/csp-report`). [DECIDE MATEO: (TC-31) plazo y redacción]

Los datos viajan cifrados y nuestros proveedores los guardan cifrados. El acceso está limitado por persona y por local con reglas en la propia base de datos; los pedidos, los cobros y las devoluciones solo pasan por funciones controladas por el servidor y quedan registrados, y las acciones sensibles del personal piden su contraseña y un motivo.

### P10. Cambios en esta política

Esta es la versión {version}. Si cambia, la web te lo avisa al entrar y te pide aceptar la nueva al registrarte o en tu siguiente pedido, con un resumen de qué cambió.

<!-- texto-privacidad:fin -->

## 4. «Qué cambió» (`legal.changelog.v<AAAA_MM_DD>`)

Una lista de frases cortas (`string[]`, la lee `ConsentBlock`); la clave
lleva la fecha de la versión sin guiones (`lib/legal-consent-pure.ts:79-81`).
[DECIDE MATEO: (TC-21) fecha de publicación, que es la versión.]

1. Formas de pago por tipo de pedido: tarjeta en el local con datáfono y, cuando esté activa, tarjeta en línea con PayPhone.
2. El comprobante de la transferencia se puede subir después: 2 horas para un pedido y 24 para el anticipo de una reserva.
3. El envío a domicilio se calcula por distancia y se suma al total cuando el mapa y las tarifas están activos.
4. Reservas: anticipo de todo o la mitad, cuentas separadas y devolución del anticipo hasta 48 horas antes.
5. Cancelaciones: antes de que la cocina empiece se devuelve todo; después, solo si el error es nuestro.
6. Recargo por servicio en el local, si se aplica, avisado antes de confirmar. [solo si TC-9 lo confirma]
7. Factura electrónica al correo (XML y RIDE), guardada 7 años.
8. Privacidad: proveedores y países de los servidores, el mapa, los avisos con el teléfono bloqueado, las alergias en la cuenta, los clientes frecuentes y lo que guarda tu teléfono.

## 5. Textos relacionados fuera de `legal.*` (mismo commit)

La prueba `legal-textos` solo lee `legal.privacy` y `legal.terms`: estos
textos no los vigila y hoy repiten algunas de las frases que se corrigen.

| Clave (`messages/es.json`) | Dice hoy | Propuesta | Por qué |
| --- | --- | --- | --- |
| `checkout.consent_text` (605) y `auth.register.consent_text` (855) | «Declaro tener 18 años o más y acepto la política de privacidad y los términos del servicio.» | Casilla: «Tengo 18 años o más y acepto los términos del servicio.» Debajo, como información: «Cómo tratamos tus datos: política de privacidad.» | Q-B6.3 (`plan-cierre-2026-10-23.md` §10, pregunta 17); TC-6 |
| `checkout.refund_policy_note` (614) y `admin.orders.charge.refund_policy` (3638) | «Si cancelas antes de que la cocina empiece tu pedido, te devolvemos el dinero. Cuando la cocina ya empezó, no hay devolución, salvo que el error sea nuestro.» | El mismo sentido que T6, con el duplicado: «… salvo que el error sea nuestro o el pedido esté duplicado.» | Un solo texto de devoluciones (R1, LODC art. 45 según `docs/03-pedidos.md:1354-1364`); TC-4 y TC-8 |
| `order.allergy_consent` (267), `guided.dish.allergy_consent` (425), `guided.review.allergy_consent` (451) | «… Se elimina {days} días después de cerrarlo.» | Según TC-10. Sin cambiar la conservación: «Se elimina con los datos de contacto del pedido, a partir de {days} días de hacerlo.» El `{days}` ya sale de la base | F-274 (se cuenta desde que se crea). F-338 ya está hecho (29-oct, migración `20261029340000`): `DishAllergies` y `StepReview` dicen `get_guided_config().contact_retention_days`, no la constante 90 |
| `order.map_privacy` (278) | «Usamos tu ubicación solo para entregarte: la guardamos redondeada (unos 11 m) y la borramos a los 90 días.» | «Usamos tu ubicación para entregarte y calcular el envío: la guardamos redondeada (unos 11 m) y la borramos a los {days} días; para las estadísticas queda solo la zona.» | La zona y la celda se conservan (`docs/03-pedidos.md:484-487`); el plazo es `contact_retention_days`, no 90 fijo |
| `guided.delivery.fee_note` (382) y `guided.delivery.fee` (381); `checkout.delivery_fee_note` (608) | «El envío se calcula por la distancia y se suma al total.» / «Envío: {amount}. Se calcula por la distancia.» / «El costo de envío no está incluido…» | Hecho con F-337 (29-oct): sin tarifa (mapa apagado, sin tramos o más allá del último en modo WhatsApp), «Dirección» dice el mismo texto de «Tu pedido» (`checkout.delivery_fee_note`); `fee_note` solo con el mapa y antes del pin. Ya tienen el sentido de T4: no cambian | F-337: con el mapa apagado los dos pasos se contradecían |
| `tracking.reservation_message` (671) y `tracking.reservation_transfer_message` (685) | «Te confirmamos por WhatsApp lo antes posible.» / «… te confirmamos la reserva por WhatsApp.» | «Tu reserva queda asegurada cuando verifiquemos el anticipo: lo verás aquí.» | La reserva se asegura con el anticipo (T5); TC-23 |
| `notice.text` (7414) | «… solo los usamos para atender tus pedidos y tu cuenta.» | «… los usamos para atender tus pedidos y tu cuenta y, solo si lo autorizas, para lo opcional.» | Clientes frecuentes, promociones (P2) |
| `checkout.guest_hint` (565) | «Tus datos sirven solo para preparar y entregar este pedido.» | «Tus datos sirven para preparar y entregar este pedido y, si pides factura, para emitirla.» | La factura y su consulta por cédula (T7, P2) |
| `account.consent_info`, `consent_missing`, `consent_accept` (763-765) | «Aceptaste la política de privacidad (versión {version})…» | Si TC-6 cambia la casilla: «Aceptaste los términos (versión {version}) el {date}.» y equivalentes | Que diga lo mismo que la casilla |
| `admin.orders.reservations.refund.policy_hint` (4024) | «Hasta 48 horas antes se devuelve todo; después, solo si la causa es del restaurante.» | Igual que T5 cuando TC-3 se confirme | Una sola política de anticipos |

## 6. Decisiones pendientes (marcadores `[DECIDE MATEO]`)

Para el PDF de preguntas; entre paréntesis, quién más decide.

1. **TC-1 · Responsable.** ¿Qué razón social y qué RUC van como responsables? Deben estar cargados en Configuración → Negocio de producción; confirmar que es la entidad del restaurante y no la de pruebas del SRI.
2. **TC-2 · Correos.** ¿Cuál es el correo de privacidad (también contacto de los avisos push) y cuál el de reclamos? ¿Es el mismo?
3. **TC-3 · Anticipos** (con el abogado, LODC 20, 43, 45 y 71 según el plan de cierre §7.6). ¿Se confirman las 48 horas y las tres causas del restaurante (ingrediente acabado, error al registrar, duplicada)? ¿El plazo se mide al recibir el mensaje del cliente (hoy, al registrar la devolución)? ¿Cuánto se tarda como máximo en devolver? ¿Hay una tolerancia antes de marcar «No llegó» (hoy, ninguna)?
4. **TC-4 · Devoluciones de pedidos (R1).** ¿El texto de T6 es la política única (términos, paso de pago y caja)? ¿Cuál es el plazo máximo para devolver?
5. **TC-5 · Motorizados.** ¿Son personal del restaurante o de un servicio externo? Si son externos, el abogado define si son encargados.
6. **TC-6 · Casilla única** (Q-B6.3, la confirma el abogado). ¿La casilla dice solo «Tengo 18 años o más y acepto los términos del servicio» y la política va como información?
7. **TC-7 · Clientes frecuentes.** ¿Se publica T11 con el programa encendido (hoy encendido sin política, `docs/10-estado-y-pendientes.md:538`) o se apaga hasta otra versión? Si va: ¿las promociones solo por WhatsApp a mano con «Responde BAJA» (`docs/dueno/planes/plan-fase-2.md:418`) o también por correo, como dice la casilla?
8. **TC-8 · Texto de cancelaciones del 28-oct.** ¿«Solo antes de que la orden llegue a la parrilla» o «antes de que la cocina empiece», como el paso de pago?
9. **TC-9 · Recargo por servicio** (con el contador y el abogado). ¿Se cobrará (hoy está en 0 %)? Su base depende de la calificación turística (DUDOSO, `docs/22-facturacion-electronica.md:80-82`) y la LODC art. 9 podría pedir que el precio de la carta lo incluya (PROBABLE, `docs/22-facturacion-electronica.md:68`).
10. **TC-10 · Conservación del contacto** (F-273, F-274). ¿Se borra a diario y desde que se cierra el pedido, o se deja como hoy (desde que se crea, el día 1 de cada mes)? ¿Qué pasa con un pedido cobrado que nadie cierra? *Hecho en el sistema (D63 y D64, 29/30-oct):* a diario, desde que se crea el pedido, esté cerrado o no (el dueño confirmó el 30-oct lo del cobrado que nadie cierra); falta la redacción del permiso de salud («después de cerrarlo», F-338).
11. **TC-11 · Datos de la factura por cédula** (F-245, con el abogado). ¿Es la misma finalidad tributaria (`docs/22-facturacion-electronica.md:196`) o una nueva? ¿Se limita a exactamente {days} días? ¿Entre sucursales también? *Respondido por el dueño el 30-oct (D64):* no se limita a {days} días (la factura, mientras se conserve: {years} años), sí entre sucursales y también con la cuenta del cliente; falta que el abogado confirme la finalidad.
12. **TC-12 · Correo de salida** (DR25, Q-B11.4). ¿Gmail por SMTP o Resend con dominio? Se nombra en P4.
13. **TC-13 · Qué se enciende al publicar.** Mapa y tarifas por distancia, envíos con motorizado, tarjeta en línea, avisos con el teléfono bloqueado, alergias en la cuenta: ¿cuáles estarán encendidos? Decide si los párrafos «cuando esté disponible» se quedan así o se quitan.
14. **TC-14 · Factura en transición.** La entidad del restaurante aún no tiene emisor en producción (`docs/10-estado-y-pendientes.md:568-571`): ¿T7 se publica antes del SRI real con una frase de transición? ¿Basta dar el correo como consentimiento para recibir la factura electrónica (`docs/22-facturacion-electronica.md:133`)?
15. **TC-15 · Copias de seguridad.** ¿Qué plazo tienen las copias previas a cada publicación (hoy ninguno, `docs/08-entorno-y-despliegue.md:666`)? ¿Se nombra dónde se guardan (GitHub y la laptop)? Antes de publicar «copias cifradas», borrar los respaldos antiguos en claro (`docs/08-entorno-y-despliegue.md:672-674`, F-234).
16. **TC-16 · Alcance.** ¿La política cubre también lo que el personal registra en el local (pedidos, facturas, afiliación) o solo la web?
17. **TC-17 · Derechos** (abogado). ¿La lista está completa? ¿Qué plazo de respuesta se promete?
18. **TC-18 · Cláusulas que faltan** (abogado). Ley aplicable, jurisdicción, canal de reclamos del consumidor y responsabilidad: el texto vigente no las trae y el sistema no las decide.
19. **TC-19 · Autoridades.** ¿Cuánto se guarda el registro de entregas (`data_disclosures` no tiene borrado; el borrador `docs/32` decía 5 años)? ¿Se avisa al titular y cuándo?
20. **TC-20 · Plazos fijos o variables.** ¿Los plazos que se cambian en Configuración (2 h, 24 h, 48 h, 50 USD, 20 personas, 3 días, 24 meses) se escriben fijos o se pasan desde la base como `{days}`? Lo segundo es un cambio de `LegalDocument` en el commit de publicación.
21. **TC-21 · Fecha de publicación** (la versión `AAAA-MM-DD`).
22. **TC-22 · Servidores fuera del país** (abogado). ¿La redacción de P5 basta (encargo, no transferencia, `docs/30-seguridad-de-la-informacion.md:540-557`, PROBABLE)? ¿En qué países están PayPhone, el correo, los avisos y OpenFreeMap? (sin verificar)
23. **TC-23 · Confirmación de reservas.** ¿El local seguirá escribiendo por WhatsApp para confirmar una reserva? El seguimiento lo promete hoy (`messages/es.json:671, 685`).
24. **TC-24 · Datos de terceros** (abogado). Alergias de acompañantes y nombres de las cuentas de una reserva: ¿basta el permiso de quien pide?
25. **TC-25 · Estadísticas internas** (abogado). ¿Las cifras agregadas con k ≥ 3 no necesitan un permiso aparte?
26. **TC-26 · PayPhone** (abogado). ¿Encargado o responsable de lo que el cliente escribe en su página?
27. **TC-27 · Anticipación de reservas.** ¿60 minutos (provisional en `lib/reservation-window-pure.ts:14-20`) o 24 horas y 48 para grupos grandes, como el plan de la fase 2 (`docs/dueno/planes/plan-fase-2.md:413`)?

28. **TC-28 · Perfiles automáticos** (abogado). Reconocer a alguien como cliente frecuente (desde 3 pedidos, con su permiso) es un perfil: ¿basta decir que no tiene efectos jurídicos?
29. **TC-29 · Motivo de la consulta a la ficha.** Hoy es opcional en el sistema: ¿pasa a ser obligatorio?
30. **TC-30 · El service worker de los avisos** (abogado). ¿Cómo se dice que se instala solo al activar los avisos con el teléfono bloqueado?
31. **TC-31 · Registros técnicos de los proveedores** (abogado). IP, navegador y último ingreso a la cuenta, y los avisos de seguridad del navegador: ¿plazo y redacción?

## 7. Comprobación con `tests/unit/legal-textos.test.ts`

**Qué exige la prueba** (`tests/unit/legal-textos.test.ts`). Lee solo
`legal.privacy` y `legal.terms` de `messages/es.json` y los une en un texto.
Con `PRIVACY_VERSION` posterior a `2026-11-04`, la última de la v1 (D122; antes,
posterior a `2026-10-09`):

- que **no** aparezca ninguna de las 4 frases viejas: «costo de envío no está
  incluido», «tarjeta … aún no está disponible» (en la misma oración),
  «reservas se confirman por WhatsApp» y «no usamos tus datos para
  publicidad»;
- que **sí** aparezcan los 8 temas: comprobante, anticipo, «teléfono
  bloqueado» o «VAPID», PayPhone, alergias y cuenta en la misma oración,
  borrador, «7 años» o «siete años», y Estados Unidos junto a Supabase (D122:
  antes, Canadá).

No mira `legal.contact`, `legal.changelog` ni los textos de §5, ni los otros
idiomas.

**Cómo se corrió (29-oct, sin tocar `messages/` ni `lib/`).** Un script
extrae los bloques `texto-terminos` y `texto-privacidad` de este archivo y
arma un `es.json` con la misma forma; una configuración de Vitest aparte
apunta `@/messages/es.json` a ese archivo y `@/lib/legal` a un módulo con
`PRIVACY_VERSION = "2026-11-02"`, y corre `tests/unit/legal-textos.test.ts`
tal como está. Todo vive en el scratchpad de la sesión
(`…/scratchpad/e10/`: `extraer-borrador.mjs`, `vitest.borrador.mjs`,
`legal-borrador.ts`), fuera del repositorio.

**Resultado:**

| Corrida | Frases viejas | Temas | Resultado |
| --- | --- | --- | --- |
| Texto final (sin los marcadores `[DECIDE MATEO]`) | 0 de 4 | 8 de 8 | 2 pasan, 1 omitida (la de la versión vieja) |
| Texto con los marcadores | 0 de 4 | 8 de 8 | 2 pasan, 1 omitida |
| Control negativo (sin «Canadá» ni «borrador», con «Las reservas se confirman por WhatsApp») | 1 | 6 de 8 | las 2 fallan, como debe |

Dónde cae cada tema en el texto final: comprobante (T1, T3, T7, P2),
anticipo (T3, T5), teléfono bloqueado (T12, P2, P3, P4), PayPhone (T3, P2,
P4), alergias y cuenta en la misma oración (T9, P2, P3, P6), borrador (P8),
7 años (T7, P3) y Canadá (P4, P5). Los temas salen del texto propuesto, no de
los marcadores.

**Desde D122 (4-nov).** La v1 tiene dos versiones, `2026-10-09` y `2026-11-04`
(la del país nuevo de los servidores), así que la versión nueva tiene que ser
posterior a `2026-11-04` (la corrida de arriba usó `2026-11-02`). El tema de
Canadá pasó a «Supabase … Estados Unidos»: P4 y P5 ya lo dicen.

**Al publicar** basta copiar los textos, subir la versión y correr
`npx vitest run tests/unit/legal-textos.test.ts` (dentro de `npm run check`).
Ojo: la prueba no vigila los textos de §5 ni las traducciones; por ejemplo,
`checkout.delivery_fee_note` (`messages/es.json:608`) seguirá diciendo «El
costo de envío no está incluido» y la prueba pasará igual.

## 8. Qué cambia frente al texto vigente y por qué

Evidencia en `archivo:línea` del árbol actual (rama `integracion/2026-10-29`);
las Edge Functions, leídas con `git show HEAD:…`. «T» y «P» son las secciones
de §2 y §3.

| # | Afirmación vigente (`messages/es.json`) | Lo que hace el sistema (evidencia) | Texto propuesto |
| --- | --- | --- | --- |
| 1 | Términos, intro (1041): «Al hacer un pedido aceptas estos términos y la política de privacidad.» | La casilla dice «Declaro tener 18 años o más y acepto la política… y los términos» (605); el plan recomienda términos y edad, con la política como información (Q-B6.3) | Intro y TC-6 |
| 2 | «El servicio» (1047): «El pedido se confirma cuando el restaurante lo recibe y lo pasa a cocina» | Estados «Recibido» a «Entregado»; con transferencia, sin captura no hay cocina (`docs/03-pedidos.md:1551-1563`); el enlace vale 30 días y muestra nombre, platos, total, forma de pago y mesa (`docs/03-pedidos.md:370-375, 1692-1694`); un plato agotado no deja escribir nada (`docs/03-pedidos.md:69-71`) | T1 |
| 3 | «Precios» (1053): «el total lo calcula el restaurante al registrarlo» | Cierto (`create_order` recalcula todo, `docs/03-pedidos.md:53-55`); faltaba que la carta lleva IVA incluido (`docs/22-facturacion-electronica.md:468-472`) y el recargo del 10 % solo en el local, avisado en «Tu pedido» si es mayor que 0 (F-136; `docs/03-pedidos.md:1794-1818`; `lib/billing-rule-pure.ts:51-59`) | T2, TC-9 |
| 4 | «Precios y pago» (1054): «efectivo en el local o transferencia…; el pago con tarjeta en la web aún no está disponible» | Formas por tipo de pedido (`docs/03-pedidos.md:255-260`; `lib/order-flow-pure.ts:129-148`; `create_order`, `20261028021000_agregar_platos_al_ticket.sql:743-752`): tarjeta en el local encendida por defecto (`20261027470000_servicio_aviso_en_la_web.sql:19`), efectivo al retirar y contra entrega opcionales, tarjeta en línea construida y apagada (`docs/03-pedidos.md:336-346`). La frase de la tarjeta es literalmente cierta para la web, pero calla la del local | T3 |
| 5 | (no dice) el plazo del comprobante | La captura puede llegar después: 2 horas, 24 en una reserva (`20261024010000_comprobante_despues.sql:44-53`); sin ella no hay cocina y al vencer se anula sola (`docs/03-pedidos.md:1514-1574`); una captura subida no se cambia desde la web (`docs/03-pedidos.md:1534-1537`); tarjeta en línea a los 20 minutos (`20261027110000_orden_global_del_stock.sql:96`); el pedido nuevo sin pago, a los 3 días (`…:98`, `abandoned_new_days`) | T3 |
| 6 | (no dice) | La anulación del cobro en PayPhone solo el mismo día; después, o si es parcial, por transferencia (`docs/39-bloque-3-sri-y-cancelaciones.md:612-617, 634-636, 702-709`); sobre 50 USD, factura con datos (`docs/22-facturacion-electronica.md:88`) | T3 |
| 7 | «Entregas» (1060): «El costo de envío no está incluido en el total de la web: se acuerda por WhatsApp…» | **Depende:** con `module_mapa`, el pin del local y tramos, `create_order` suma la tarifa por distancia (`20261028021000_agregar_platos_al_ticket.sql:417-426, 454-468`; `docs/03-pedidos.md:513-556`); sin mapa o más allá del último tramo en modo WhatsApp, se sigue acordando por WhatsApp (`lib/delivery-fee-pure.ts:18-19`; F-337). En la base del dueño el mapa estaba apagado el 29-oct; el 4-nov está encendido y con tramos (0/1/2 USD hasta 100/300/400 m), así que la frase vieja era falsa. **Corregido en la versión vigente el 4-nov (D112, lote 4):** ahora dice los dos casos («si la web te muestra el costo del envío… se suma al total…; si no lo muestra, … se acuerda por WhatsApp»), sin cambiar de versión | T4 con los dos casos, TC-13 |
| 8 | (no dice) | Cobertura del Distrito Metropolitano de Quito y local más cercano, solo con el mapa (`docs/03-pedidos.md:477-483, 519-527`); el mensaje al motorizado sin cédula, alergias ni factura (`lib/dispatch-pure.ts:6-8, 46-47`) | T4, TC-5 |
| 9 | «Reservas» (1067): «Las reservas se confirman por WhatsApp. Si pre-ordenas platos…» (desde el 4-nov, D112: «Si pides platos por adelantado…», solo la ortografía) | Anticipo de todo o la mitad por transferencia (`20261028010000_comprobante_al_crear.sql:1410, 1421`), con su captura en 24 horas o se anula (`…:1441`; `20261027110000_orden_global_del_stock.sql:160`); en la web los platos son obligatorios (`docs/03-pedidos.md:724-734`); 1 a 50 personas y 1 a 8 cuentas (`create_reservation`); ventana de 60 minutos a 90 días (`lib/reservation-window-pure.ts:20-22`); especiales desde 20 (`docs/03-pedidos.md:1398-1402`). En producción desde el PR #129 (`docs/10-estado-y-pendientes.md:180-185`). El seguimiento todavía promete confirmar por WhatsApp (671, 685) | T5, TC-23, TC-27 |
| 10 | «Reservas»: «Avísanos con anticipación si no podrás asistir» | Política provisional: devolución total con 48 horas o más; después o «No llegó», se retiene salvo causa del restaurante (`20261027590000_anticipo_revision.sql:170-196`, en especial 176-177 y 191; `docs/03-pedidos.md:1776-1786`); cambiar la fecha con menos de 48 horas cierra la devolución (F-191, `20261027590000_anticipo_revision.sql:659-662`; `docs/03-pedidos.md:1767-1771`); el plazo se mide cuando el personal registra la devolución (`request_reservation_refund`, `20261027590000_anticipo_revision.sql:264`); «No llegó» se marca apenas pasa la hora (`close_no_show_reservation`, `20261027620000_anticipo_revision_2.sql:524`). El seguimiento ya dice «Anticipo retenido según la política de reservas» (708; `ReservationAccountBox.tsx:44`) sin política publicada | T5, TC-3 |
| 11 | «Cancelaciones» (1073): «…si la cocina ya empezó, puede que no sea posible…; si pagaste por transferencia y la cancelación es nuestra, te devolvemos» | Antes de la cocina se devuelve todo aunque cancele el cliente (R2); después, solo error nuestro o duplicado (`void_order`, `20261027160000_cobro_al_registrar.sql:1124-1132`; `docs/03-pedidos.md:1096-1103, 1154-1159`). El paso de pago ya dice otra cosa (614; `StepPayment.tsx:33-38`). Faltaban el plato rehecho o devuelto (`docs/03-pedidos.md:1243-1250`; `20261024035000_decisiones_del_flujo.sql:52-65`), «No retirado» como venta (`docs/03-pedidos.md:1643-1650`) y las devoluciones en dos pasos (`docs/03-pedidos.md:1160-1169`) | T6, TC-4, TC-8 |
| 12 | «Factura» (1079): «te pedimos cédula o RUC, correo y dirección. La factura la emite el restaurante por sus canales oficiales…; la web solo los recoge» | Con Facturación encendida, toda venta cobrada se factura sola al cobrar, también a consumidor final (`docs/03-pedidos.md:626-660`); correo con XML y RIDE (`supabase/functions/sri-invoices/email.ts:1-11` en HEAD; `docs/22-facturacion-electronica.md:132-133`); consumidor final no se anula desde 2026 (`docs/22-facturacion-electronica.md:91`); nota de crédito (`docs/03-pedidos.md:1122-1124`); 7 años (`20261027450000_servicio_en_mesa.sql:1957`). **Matiz:** en producción la entidad del restaurante no tiene emisor y sus ventas quedan «sin comprobante» (`docs/10-estado-y-pendientes.md:568-571`): hoy la frase vieja es cierta por accidente | T7, TC-14 |
| 13 | (no dice) | La caja completa los datos con la última factura de esa cédula o ese RUC del mismo negocio, de cualquier sucursal, mientras la factura se conserva ({years} años), o con el nombre y el correo de la cuenta del cliente, con tope y bitácora (`billing_buyer_lookup` v2, `20261029240000_conservacion_diaria_del_contacto.sql`, D64; F-245) | T7, P2, TC-11 |
| 14 | «Bebidas alcohólicas» (1085) | Sin cambio de fondo: la confirmación de edad al agregar (176) | T8 |
| 15 | «Alérgenos» (1097): «indícala en el campo correspondiente del pedido» | Alergias por plato y texto libre, con permiso de salud (`docs/03-pedidos.md:1395-1397`; `StepReview.tsx:120-146`); alergias en la cuenta construidas y apagadas (`docs/02-base-de-datos.md:6808`) | T9, P2 |
| 16 | «Tu cuenta» (1091) | Cierto; se agrega que se confirma el correo («Confirm email» activo, `docs/10-estado-y-pendientes.md:634-637`) | T10 |
| 17 | (no dice) | Clientes frecuentes con dos casillas sin marcar, en el pedido y en Mi cuenta (`LoyaltyConsents.tsx:26, 42`; `StepConfirm.tsx:136`; `lib/loyalty-pure.ts:9-17`), encendido en producción según `docs/10-estado-y-pendientes.md:538`; en el local, con formulario firmado (`admin.loyalty.register_hint`) | T11, P2, TC-7 |
| 18 | (no dice) | Avisos con el teléfono bloqueado, construidos y apagados (`docs/02-base-de-datos.md:1866-1899`) | T12, P2 |
| 19 | «Cambios» (1103): «Los cambios se publican en esta página.» | Además la web pide aceptar otra vez (`create_order`, línea 338) y avisa al entrar (`WelcomeNotice.tsx:63-65`); los idiomas sin revisión humana avisan que prevalece el español (`i18n/config.ts:48`; `LegalDocument.tsx:32-34`) | T14 |
| 20 | Privacidad (978): «No usamos tus datos para publicidad, no los vendemos y no tomamos decisiones automatizadas sobre ti.» | La casilla «Quiero recibir promociones» existe (`loyalty.contacto_promociones`) y el programa está encendido (`docs/10-estado-y-pendientes.md:538`); la anulación por falta de pago es automática (`cancel_expired_unpaid`, `20261027110000_orden_global_del_stock.sql:85`) | P2 (último bloque), TC-7 |
| 21 | (973): «Para preparar y entregar: nombre, teléfono, dirección y referencia» | Faltan la mesa, las notas, los datos de la reserva (titular, personas, cuentas: `docs/02-base-de-datos.md:6793`) y la ubicación del mapa (redondeo de 4 decimales, ~11 m, y celda de ~550 m: `20261028021000_agregar_platos_al_ticket.sql:425-426`; `docs/03-pedidos.md:477-487`) | P2 |
| 22 | (976): «Para verificar un pago por transferencia: la captura» | Cierto; falta que de PayPhone guardamos marca, tipo, últimos dígitos y autorización (`20261016160000_tarjeta_en_linea.sql:328-331`) y que a PayPhone solo va el monto y un número opaco (`supabase/functions/payphone/index.ts:18-19` en HEAD) | P2, TC-26 |
| 23 | (974): «Para emitir una factura: cédula o RUC, correo y dirección» | Falta el nombre o razón social, el envío al SRI y la consulta por cédula de F-245 | P2, TC-11 |
| 24 | (977): alergias «se usan únicamente para preparar ese pedido» | Cierto para las del pedido (`docs/21-hoja-de-ruta.md`, regla 8); las guardadas en la cuenta son otra finalidad, apagada | P2 |
| 25 | (984): «Datos de contacto…: {days} días después de entregarlo o cancelarlo» | Hasta el 29-oct se contaban desde que **se crea** el pedido y solo si estaba entregado o cancelado, el día 1 de cada mes: entre 90 y ~121 días (F-274), y un pedido cobrado que nadie cierra no se retiraba nunca (F-273). Desde D63 y D64 (`anonymize_expired_contact` y la tarea `contact-retention-daily`, `20261029240000_conservacion_diaria_del_contacto.sql`): desde que se crea, esté cerrado o no, cada madrugada | P3, TC-10 |
| 26 | (985): «Datos de facturación: {years} años» | Cierto para el pedido (`run_scheduled_retention`, paso d); el XML y el RIDE, 7 años fijos desde la emisión (`20261027450000_servicio_en_mesa.sql:1957`) | P3 |
| 27 | (no dice) | Plazos de reservas, cuenta eliminada (`delete_my_account`, `20261027590000_anticipo_revision.sql:1237-1340`), clientes frecuentes (`docs/02-base-de-datos.md:6791, 6795`), alergias en la cuenta y avisos (`20261027590000_anticipo_revision.sql:965, 968`), límites de intentos (`docs/02-base-de-datos.md:6802`), bitácora de 5 años (`purge_old_audit_log`, `20261012120000_g01_bitacora.sql:276`), copias de 30 días y las previas sin plazo (`docs/08-entorno-y-despliegue.md:620, 640, 666`) | P3, TC-15 |
| 28 | (993-996): «Quién puede ver…: Supabase (Canadá) y Vercel» (desde la versión 2026-11-04, D122: Estados Unidos, us-east-1) | Vercel está en Estados Unidos (`docs/30-seguridad-de-la-informacion.md:471-473, 525`); faltan el correo de la factura (`email.ts`), PayPhone, los servicios de avisos (`docs/02-base-de-datos.md:1888-1889`), OpenFreeMap (`lib/csp.ts:44-48`), quien entrega, el SRI y las autoridades (`docs/02-base-de-datos.md:4944-4971`); el personal ve según su permiso y su local (`docs/03-pedidos.md:577-609`) | P4, P5, TC-12, TC-22 |
| 29 | (no dice) | A la IA solo van agregados y textos públicos, y se revisa cada envío (`supabase/functions/_shared/ai/privacy.ts:1-5` en HEAD) | P2 (último párrafo) |
| 30 | «Tus derechos» (1002-1005) | Cierto; la descarga trae cuenta, pedidos, reservas, facturas, consentimientos y alergias (`export_my_data`, `20261027510000_reservas_en_mis_datos.sql:126`); faltaba cómo retirar cada consentimiento | P6, TC-17 |
| 31 | «Menores» (1011) | Sin cambio de fondo | P7, TC-6 |
| 32 | «Cookies» (1017-1018): idioma, sesión, tema, carrito y códigos | Faltan el borrador de 12 horas con nombre, teléfono, dirección, punto y alergias (`lib/guided-draft-pure.ts:16-24, 59-69`; se borra al confirmar: `lib/guided-order/use-guided-order.ts:188`), el carrito con alergias (`lib/cart-store.ts:51`), la aceptación recordada (`lib/legal-consent-pure.ts:12`), el aviso visto (`WelcomeNotice.tsx:15`), el sonido (`lib/order-sounds.ts:11`), los avisos (`lib/push.ts:17-18`), los pagos en línea (`lib/online-payment.ts:8-9`), la edad durante la visita (`lib/allergens.ts:19-20`) y el límite de 20 pedidos y 30 días (`lib/order-tracking.ts:67-70`). No hay analítica de terceros: la CSP solo conecta con la web, Supabase y OpenFreeMap (`lib/csp.ts:79`) | P8 |
| 33 | «Seguridad» (1024) | Cierto; el cifrado en reposo lo declaran los proveedores (`docs/30-seguridad-de-la-informacion.md:397`); se agregan la contraseña y el motivo de las acciones sensibles (R35, `docs/03-pedidos.md:1090-1094`) | P9 |
| 34 | «Cambios en esta política» (1030) | Cierto | P10 |
| 35 | Borrador `docs/32-borrador-politica-v2.md:82`: el registro de entregas a autoridades dura «5 años» | `data_disclosures` solo admite agregar filas y no hay tarea que lo borre (`20261013170000_g06_clientes_y_requerimientos.sql:92-98`) | P3, TC-19 |
