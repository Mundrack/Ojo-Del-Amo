# Fase 2 · Pulido y correcciones importantes · Plan

El Ojo del Amo · 14 de octubre de 2026 · actualizado el 15 de octubre (madrugada).
Empezó el 15-oct con tu autorización total para trabajar de noche. Lo nuevo está en la sección 0.

**Cómo leerlo**

- Tamaños, como en la hoja de ruta: XS = menos de una sesión · S = 1 sesión de trabajo · M = 2 · L = 3.
- «Yo» = Claude. «Tú» = lo que solo tú puedes hacer o decidir.
- «Pregunta N» = las de la sección 4. «Fila 2.3» = una fila de la sección 2.
- Al terminar cada pieza te aviso en corto. Al cerrar cada bloque lo publico con respaldo, lo anoto en la Bitácora de tu escritorio y lo puedes probar en tu iPhone y en la PC.

**En corto**

- Son unas 78 sesiones (de 75 a 82, según tus respuestas) en 10 bloques. Primero va lo rápido que hoy te frena. Al final, lo que depende de lo legal.
- Tres cosas no esperan. «Clientes frecuentes» está encendido sin la política nueva (pregunta 1). No hay respaldo nocturno desde que GitHub se bloqueó el 13-oct (fila 1.2). Y el lote de la IA del lunes 19 a las 06:00 va a fallar si antes no arreglo la llamada al modelo (fila 1.4).
- Si hay que recortar, lo primero que puede esperar sin tocar a tus clientes: la IA de imágenes y video (bloque 7) y el visor 3D nuevo (fila 5.2). Son unas 5 sesiones menos.

---

## 0 · Novedades del 15 de octubre (madrugada)

| Tema | Qué cambia | Dónde |
| --- | --- | --- |
| Tarjeta en línea | Ya abriste tu cuenta de PayPhone. El cobro en línea deja de esperar al final: lo construyo como bloque 3b y sirve para domicilio y para llevar. La reserva sigue sin tarjeta (anticipo de al menos 50 % por transferencia). Se enciende con la política nueva, porque PayPhone pasa a recibir datos del pago. | Bloque 3b |
| Automatizaciones | Pantalla nueva Configuración → Automatizaciones: las 16 tareas automáticas, qué hacen, cuándo corren y su último resultado. Solo tú las pausas o les cambias la hora. Cambiar una automatización o un valor legal (como el IVA) pide tu contraseña, el código de tu app autenticadora y un motivo; queda en la bitácora y lo exige la base de datos. | Fila 2.5 |
| SRI | Automático, solo al confirmar el pago. Lo que pasa si se cancela, en 3.7. | Bloque 3 |
| Cancelar y corregir pedidos | Me dejaste el diseño. Va en 3.8: la regla depende de si la cocina ya empezó, no de si ya se pagó. | Fila 3.5 |
| Diseño | Proporcional en todos los tamaños (celular, tableta y PC). Lo decido yo, con el mismo cuidado del código. | Bloques 2 y 6 |
| 3D | La Oveja Negra ya se ve en 3D en la web, armada y separada (fila 5.5). | Bloque 5 |

## 1 · Lo que decidiste

| Tema | Lo que decidiste | Nota |
| --- | --- | --- |
| Reservas | Siempre con platos. Precio especial para reservas grandes (por ejemplo, de 8 a 5,50 USD desde unas 30 personas); esos platos salen primero. Anticipo de al menos 50 % por transferencia. Sin tarjeta. | Bloques 1 y 4 |
| Pago por transferencia | Comprobante obligatorio. El personal lo verifica y pasa el pedido a «preparando»; el seguimiento se actualiza. | Entendí que el pedido se crea al confirmar y la captura se sube luego (pregunta 12) |
| Estado «lista» | Solo para retirar. | Sin cambios |
| Alergias | Por pedido (sin cuenta) y recordadas en la cuenta. Van en términos y política. | Avisan al cliente al pedir, y la cocina y la caja las ven en el pedido (6.5) |
| Avisos al cliente | Tu celular es iPhone. Web instalable y una notificación por cada cambio de estado. Además, sonido y voz con la web abierta. | Bloque 6; la notificación se enciende con la política nueva |
| Órdenes | En Órdenes, solo el día. Todas, con filtros, en Gerencia, y no para todos. | Bloque 2 |
| Celular, tableta y PC | Todo debe verse bien en todos los tamaños y sistemas (iOS y Android). El pedido en PC, igual que en el teléfono: cada lista con su propio desplazamiento y el botón de seguir siempre a la vista. | Bloques 2 y 6 |
| Tope de la IA | 1 USD por semana (máximo 1,50) y 6 USD por mes, los dos en Configuración. | Bloque 1: el 1,50 pasa a ser el máximo que acepta la base (1.8) |
| Mapa | Encenderlo. | Ya estaba encendido; no carga por un fallo nuestro (3.6) |
| Personalización y 3D | Todo se puede personalizar. Tu boceto («oveja_negra_personalizador (1).html», 14-oct, 21:12) es la guía de la pantalla del plato: idea, no diseño exacto. Al abrir la carta, los platos en 3D. GPT puede hacer los modelos si le doy el prompt correcto. | Bloque 5. Faltan 5 respuestas (pregunta 10); el prompt se corrige antes de usarlo (5.4) |
| Idiomas | Quitar los campos de idiomas del editor del plato. La web y el panel, traducidos solos con el traductor gratuito (sin IA de pago). | Bloques 2, 5 y 8 |
| Módulos | Los 11 encendidos en producción (lo hiciste el 14-oct a las 18:54). | Ojo con tres: «Clientes frecuentes» (pregunta 1); RRHH, sin datos reales de tu personal hasta su evaluación de impacto (EIPD, docs/25); y Caja: cobrar en efectivo pide abrir antes un turno de caja |
| Clientes frecuentes | Va sí o sí, en los términos y la política nueva. | Bloque 9 |
| Envíos | Como están: el restaurante llama a un motorizado de confianza y le manda la ruta por WhatsApp. | Sin cambios |
| SRI | Un apartado en Gerencia con todos los comprobantes y el botón «Confirmar envío al SRI». Quitar «Facturar» de Órdenes: un cajero no debe aprobarlo. | La ley cambia el sentido del botón (3.1) |
| Tarjeta | Quitar «Tarjeta (próximamente)». Cobro en línea si es viable, configurable en Configuración → Pagos. Si no, solo con datáfono en el local o al retirar. Nunca en reserva. | Dos partes (3.2). 15-oct: datáfono en el local, y PayPhone ya, también a domicilio (sección 0) |
| Términos | Pedirlos una vez y recordarlos. Usar esa aceptación para la analítica de marketing. | Solo la analítica que no identifica a nadie (3.4) |
| IA de marketing | Imágenes y, si se puede, videos con personas generadas. Claude escribe el guion. | Sí se puede (3.3) |
| Panel | «Cerrar sesión» visible, junto a tema e idioma. Configuración ordenada para pantallas chicas. | Bloques 1 y 2 |
| Forma de trabajo | (1) Terminar el código. (2) Pulir mientras tú pruebas y aprendes la app. (3) Reportes de lo legal, el SRI y el manual. Lo legal lo trabajas con GPT; el SRI real va después. GitHub sin pagar: esperar al 1 de noviembre. Al final, limpiar la base. Recetas reales después de las auditorías y lo legal. | Este plan es el paso 2; tu guía de RRHH y contabilidad llega antes, en 6.10 |

---

## 2 · El plan, en orden

| Bloque | Sesiones |
| --- | --- |
| 1 · Desbloquear ya | 9 a 10 |
| 2 · Celular y panel más cómodos | 9 a 10 |
| 3 · Facturación electrónica en Gerencia (SRI), y cancelar y corregir pedidos | 6 |
| 3b · Tarjeta en línea (PayPhone) | 3 |
| 4 · Reservas grandes y anticipo | 8 a 9 |
| 5 · Carta, plato, capas y 3D | 7 a 8 |
| 6 · El pedido guiado en pasos, y tu guía de RRHH y contabilidad | 19 a 20 |
| 7 · Marketing con IA: imágenes y video | 3 |
| 8 · Cierre técnico y traducción completa | 8 a 9 |
| 9 · Lo que depende de lo legal | 3 a 4, más tus trámites |
| **Total** | **75 a 82** |

### Bloque 1 · Desbloquear ya

Lo que hoy te frena o tiene fecha.

| # | Qué | Tamaño | Depende de | Quién |
| --- | --- | --- | --- | --- |
| 1.1 | Hoy mismo: apagar «Clientes frecuentes» en Configuración → Módulos hasta publicar la política nueva (o dejarlo, si decides publicarla primero). | XS (1 minuto) | Pregunta 1 | Tú, o yo con tu permiso |
| 1.2 | Respaldo sin GitHub. Hoy no hay respaldo nocturno: corría en GitHub, bloqueado desde el 13-oct, y Supabase gratis no guarda copias descargables (solo existen las que saco antes de publicar). Hasta el 1-nov, el mismo respaldo cifrado corre en tu laptop cada noche y antes de cada publicación, con el Programador de tareas de Windows (si la laptop estuvo apagada, corre al encenderla). El vigilante normativo, a mano cada lunes. | XS–S | Pregunta 2 | Yo |
| 1.3 | Cerrar G02b (cajas que se borran, árbol de bloques y confirmación antes de borrar o editar algo importante): repetir las pruebas tras las 17 correcciones, PR, respaldo y publicar. Va antes que el resto del código porque ya está escrito y todo lo demás se construye encima. Reglas nuevas que verás: la única caja activa de una sucursal abierta no se puede desactivar ni borrar, y abrir o reabrir una sucursal pide una caja activa. Los bloques hermanos del árbol salen por nombre; ordenarlos a mano y la «matriz hija» esperan tus puntos 12 y 11 de «Decisiones pendientes». | S | Pregunta 2 | Yo |
| 1.4 | IA: arreglar la llamada al modelo. Hoy toda corrida real falla: el código fuerza una opción que Claude Opus 5.5 rechaza. Además, en este modelo el «pensamiento» siempre está activo y cuenta dentro del límite de cada paso (hoy, de 2 500 a 4 000 tokens): hay que fijar el esfuerzo y subir esos límites, o la respuesta sale cortada. Con límites más altos, cada paso puede costar más: lo mido en la primera corrida real y te digo si 1 USD por semana alcanza. | S | Nada. Antes del lunes 19-oct a las 06:00, cuando corre el lote semanal | Yo |
| 1.5 | Cerrar sesión siempre a la vista. Panel: el menú de la izquierda se desplaza, y arriba a la derecha hay una barra con idioma, tema y un botón «Salir» con su icono, en celular y en PC. Web pública: hoy «Salir» solo está dentro de «Mis pedidos»; va también junto a tema e idioma. | S | 1.3 | Yo |
| 1.6 | Mapa a domicilio: arreglar la pieza del mapa que se pierde al armar la web. Arregla también el mapa de sectores y el pin del local. Una prueba automática avisará si vuelve a fallar. | XS–S | 1.3 | Yo |
| 1.7 | Tarjeta fuera de la web y reservas que funcionen. Sale «Tarjeta (próximamente)». La tarjeta queda solo con datáfono en el local (mesa y para llevar). Domicilio y reserva, por transferencia. La reserva, siempre con platos y con tope de personas en la pantalla. Interruptores nuevos en Configuración → Pagos: tarjeta en el local, efectivo al retirar y efectivo contra entrega. La regla la hace cumplir la base de datos, no la pantalla. Cambian dos textos: «Puedes reservar sin ordenar todavía…», que ya hoy no es cierto, y, según lo que me digas del datáfono, el «Aceptamos efectivo, tarjetas y pagos móviles con NFC» de la portada. | M | Preguntas 3 y 4 | Yo |
| 1.8 | IA: topes. Mensual de 6 USD, y el semanal no podrá pasar de 1,50 (hoy la base acepta hasta 50). El freno vive en la base de datos: dos corridas a la vez ya no pasan el tope, y la cuenta suma lo que hoy se escapa (la definición de la herramienta y la escritura en caché, que cuesta 1,25 veces la entrada). En el panel, «gastado esta semana / este mes» y el motivo guardado cuando la IA frena. La ayuda de la clave deja de decir que también sirve para traducir. Como segunda barrera, te recomiendo poner también un límite en la consola de Anthropic. | M | 1.4 | Yo; el límite en la consola, tú |
| 1.9 | GitHub sin pagar: dejar lista una revisión automática barata (la rápida en cada PR, la pesada solo a pedido, nada por cambios de documentos, con caché), devolver a GitHub el respaldo nocturno y el vigilante, y un solo comando que la repite en tu laptop. | S | Se estrena el 1-nov, cuando vuelven los minutos | Yo |

Ojo: quitar la tarjeta sin arreglar el pago de las reservas bloquearía todas las reservas web (hoy solo pasan eligiendo «Tarjeta»). Por eso van juntos en 1.7.

### Bloque 2 · Celular y panel más cómodos

| # | Qué | Tamaño | Depende de | Quién |
| --- | --- | --- | --- | --- |
| 2.1 | Base para celular y tableta. Ninguna ventana atrapa el desplazamiento del fondo. El botón de seguir, siempre a la vista (carrito, pago, nueva orden del panel). Zona segura del iPhone. Botones de al menos 44 px. Letra de 16 px en los campos, para que el iPhone no haga zoom. Las 14 tablas del panel se deslizan de lado. El aviso de bienvenida y la barra «Abrir pedido» ya no tapan nada. En tableta vertical, el menú del panel puede abrirse como cajón para dar espacio (opcional). Pruebas automáticas en tamaño de teléfono y de tableta (vertical y horizontal), empezando por las pantallas que más usas. Con esto ya puedes pedir desde tu iPhone mientras llega el pedido guiado. | M | Bloque 1 y pregunta 5 | Yo |
| 2.2 | Pestañas que no se esconden, en las 8 secciones que tienen pestañas (Activos, Configuración, Contabilidad, Finanzas, Gastos, Gerencia, Marketing y RRHH) y en las subpestañas de RRHH y de Finanzas avanzadas. En PC y tableta bajan a otra fila (máximo 2 filas en laptop y 3 en tableta). En el celular, un selector con la lista completa. Configuración en 4 grupos: El negocio · Cobros y facturas · Clientes · Sistema. Lo mismo para los filtros de Órdenes. | S–M | 1.3 | Yo |
| 2.3 | Órdenes solo de hoy, más lo de días anteriores que siga en cocina o sin pagar (con su fecha) y las reservas que vienen. Gerencia → Órdenes: todas, con filtros por fechas, estado, tipo y nombre. Un permiso nuevo, «Ver el historial de órdenes», que la base de datos hace cumplir. De paso, quien solo tiene permisos de Clientes podrá entrar a Gerencia (hoy no puede). Exportar a CSV sin datos de contacto: +S, opcional. | M | 2.2 | Yo |
| 2.4 | Traducción al guardar el plato. Desaparecen los 24 campos de idiomas (propuesta: queda un enlace plegado «Ver o corregir traducciones»; ver la tabla del final). Al guardar, el plato se traduce solo en tu PC (unos 5 s; unos 20 s el primero cada vez que abres el panel; la primera vez descarga unos 680 MB), con aviso de avance y reintento. Si guardas desde el celular, se traduce después, al abrir el panel en la PC. Los nombres de los platos quedan en español. Guardar los ingredientes ya no borra sus traducciones, y desde la fila 5.1 también se traducen solos. Las 14 categorías son textos fijos de la web: entran en la revisión de la fila 8.5. | M | 2.2 | Yo |
| 2.5 | Configuración → Automatizaciones (nuevo, 15-oct). Las 16 tareas automáticas: qué hacen, cuándo corren y cómo les fue la última vez. Solo tú las pausas o les cambias la hora. Cambiar una automatización o un valor legal (como el IVA) pide contraseña, código de la app autenticadora (de hace menos de 5 minutos) y motivo, y queda en la bitácora. La base de datos lo exige, no la pantalla. | M | 2.2 | Yo |

### Bloque 3 · Facturación electrónica en Gerencia (SRI), y cancelar y corregir pedidos

| # | Qué | Tamaño | Depende de | Quién |
| --- | --- | --- | --- | --- |
| 3.1 | Base del envío: automático e inmediato al cobrar. El reloj automático queda de respaldo cada minuto (hoy, cada 5) y reintenta como máximo cada 15 minutos (hoy, hasta cada 6 horas). Toda venta cobrada se factura sola, también a consumidor final (hoy no). Si una venta no se puede facturar, queda a la vista como «Venta cobrada sin comprobante». Permisos nuevos «ver facturas» y «enviar facturas»; la base de datos impide que quien cobra en caja envíe. | S | Preguntas 6 y 7 | Yo |
| 3.2 | Gerencia → «Facturación electrónica»: todas las facturas (por enviar, enviadas, autorizadas y rechazadas), filtros, avisos de plazo con colores y el botón «Confirmar envío al SRI», que manda al instante todo lo pendiente. La lista de facturas y las notas de crédito se mudan aquí desde Configuración. Sale «Facturar» de Órdenes; queda una etiqueta con el número y el estado. | S | 2.2 y 3.1 | Yo |
| 3.3 | «Cobrar» pide confirmación: consumidor final o con datos (si pasa de 50 USD, cédula o RUC). «Revertir pago» se bloquea si el pedido ya tiene factura. Pruebas con un SRI simulado y documentos. | S | 3.2 | Yo |
| 3.4 | R35: un pedido «pagado» no vuelve a «sin pagar» sin un motivo de una lista y un permiso aparte. | S | Punto 13 del documento de decisiones | Yo |
| 3.5 | Cancelar y corregir pedidos (nuevo, 15-oct; el diseño está en 3.8): cancelar con motivo antes de la preparación, «Anular con autorización», «Corregir plato», «Agregar cortesía» y «Quitar plato con devolución», con merma, stock, caja, Finanzas y SRI al día. | M | 3.3 y 3.4 | Yo |

Ojo: el código queda listo y probado con un SRI simulado. Enviar de verdad espera la firma, el contador y lo legal (fila 9.4). Además, una factura solo cuenta como entregada si el cliente recibe por correo el XML y el RIDE, y sin proveedor de correo (DR25) no sale ninguno. Mientras tanto, con Facturación encendida, las facturas de prueba no valen ante el SRI, pero ensucian la lista hasta la limpieza final.

### Bloque 3b · Tarjeta en línea (PayPhone)

Antes era la fila 9.3. Sube porque ya tienes la cuenta.

| # | Qué | Tamaño | Depende de | Quién |
| --- | --- | --- | --- | --- |
| 3b.1 | Base: el pago en línea guardado aparte, la RPC que lo registra y dos funciones del servidor que hablan con PayPhone (preparar, confirmar y anular el mismo día). El sistema confirma con PayPhone antes de marcar «pagado». A PayPhone solo van el monto y un número opaco del pedido, nunca el nombre ni la cédula. Pruebas con un PayPhone simulado. | S | 1.7 | Yo |
| 3b.2 | Web y panel: «Pagar con tarjeta» en domicilio y para llevar, la página de regreso y el seguimiento; en el panel, «Pagado en línea · Visa crédito · aut. 123456» y «Anular cobro» (solo tú, solo el mismo día). Interruptor en Configuración → Pagos y claves en Integraciones. | S | 3b.1 | Yo |
| 3b.3 | Factura con la forma de pago de tarjeta, documentos y una prueba real en el modo de pruebas de PayPhone (sin cobros reales). | S | 3b.2 y tus claves | Yo |

Tus trámites: en PayPhone Developer, crear las claves de la tienda (token y storeId) y pegarlas tú en Configuración → Integraciones, nunca en el chat; registrar la web (hoy ojo-del-amo.vercel.app; si cambias a dominio propio, se registra otra vez) y pedir la «notificación externa» (3 a 5 días hábiles). Al contador: las retenciones que hace PayPhone (pregunta 8d).

### Bloque 4 · Reservas grandes y anticipo

| # | Qué | Tamaño | Depende de | Quién |
| --- | --- | --- | --- | --- |
| 4.1 | Precio especial para reservas grandes. En el editor del plato: «Precio especial para reservas grandes», con su precio; en los platos con variantes, uno por variante (las 7 hamburguesas se venden como Normal, Doble o Triple). En la reserva, esos platos salen primero como «Platos especiales para reservas», con el precio normal tachado. Lo decide la base de datos, no la pantalla: solo desde 30 personas (lo cambias en Configuración → Operación) y con al menos 30 platos especiales. | M | 1.7 | Yo |
| 4.2 | Anular a tiempo lo que no se paga. Hoy un pedido sin pagar solo se anula el día 1 de cada mes y, hasta entonces, deja el stock apartado; en una reserva, el plazo además cuenta desde su fecha. Una tarea nueva, cada 15 minutos, anula lo vencido según los plazos de Configuración y devuelve el stock. La usan el anticipo (4.3) y el comprobante (6.4). | S | Nada | Yo |
| 4.3 | Anticipo del 50 %. La reserva se crea, la web dice cuánto transferir (por ejemplo, 82,50 de 165 USD) y deja subir el comprobante, también más tarde. Tu personal lo revisa con «Verificar anticipo» y la reserva queda «Confirmada · saldo 82,50». El saldo se cobra el día de la reserva, en el local, en efectivo, datáfono o transferencia. Si el anticipo no llega a tiempo, la reserva se anula sola (4.2). Ajusta caja, Finanzas, contabilidad y factura. | L | 4.1, 4.2 y 3.3. Para encenderlo: preguntas 8c y 9 | Yo |
| 4.4 | Los ingredientes de una reserva se descuentan el día de la reserva (hoy, al reservar, aunque sea para dentro de 3 semanas). En Finanzas, la venta cuenta el día del evento (hoy, el día en que se hizo). | M | 4.3 | Yo |
| 4.5 | Solo si el contador lo pide: una factura por el anticipo y otra por el saldo. | S | Pregunta 8c | Yo |

Ojo: hoy la caja, Finanzas, la contabilidad y la factura suponen un solo pago por pedido. Sin este ajuste, la caja esperaría 165 USD en efectivo en vez de los 82,50 del saldo. No enciendo los anticipos sin la respuesta del contador.

### Bloque 5 · Carta, plato, capas y 3D

| # | Qué | Tamaño | Depende de | Quién |
| --- | --- | --- | --- | --- |
| 5.1 | Personalización desde la receta, con tu boceto como guía. Lo que se quita, se agrega o se pide extra sale de la receta del plato (Inventario), y desaparece «Ingredientes personalizables» del editor. Cada ingrediente con − y + y su propio tope (en tu boceto: carne y queso hasta 6, salsa y cebolla 5, tocino 4; hoy la base deja como mucho 3 extras y 10 cambios por plato). El pan se parte en base y tapa, con controles propios, aunque la receta lo cuente como un solo pan. Alergias por ingrediente, y el plato las hereda. Los ingredientes se traducen al guardar, como los platos (hoy Inventario no guarda traducciones). El precio lo calcula la base: sube con cada extra y baja al quitar solo si así lo decides. | L | Pregunta 10 | Yo |
| 5.2 | Visor 3D, versión 2. Encuadra cualquier modelo. Ordena las capas por altura. Al quitar un ingrediente, bajan las de arriba; al agregar, suben. Cada extra es una capa más (la tercera carne se ve). «Ver qué lleva» pasa a ser «Separar ingredientes / Juntar», como en tu boceto, y no se sale de la pantalla. Al subir un modelo, el panel lo revisa antes de guardarlo (peso, triángulos, nombres que faltan o sobran). | M | Nada | Yo |
| 5.3 | Capas en 2D, como tu boceto, para los platos sin modelo 3D: un dibujo por ingrediente (pan, carne, queso, salsa, tocino, cebolla, lechuga, piña, huevo), apilados; lo que quitas desaparece y cada extra es otra capa. Así la personalización se ve en esta fase sin esperar los modelos, pesa poco y funciona en cualquier celular. | M | 5.1 y pregunta 11 | Yo |
| 5.4 | Prompts 3D para toda la carta. **Hecho el 14-oct:** «Prompt para los modelos 3D.md» está en tu escritorio, corregido según tu boceto (cada ingrediente una sola vez y la web repite los extras; todo se puede quitar o agregar), con un prompt corto para los otros 14 platos y otro para las capas en 2D. Falta: qué lleva la hamburguesa infantil y elegir los platos estrella. | — | Respuestas de la cocina (al inicio del archivo) | Hecho **Desde el 21-oct manda `docs/dueno/3d/especificaciones-3d-para-gpt.txt`** (kit de hamburguesas, platos servidos con ranuras y kit de porciones); el prompt del 14-oct quedó en `docs/dueno/3d/prompt-modelos-3d.md` |
| 5.5 | Modelo de prueba: la Oveja Negra hecha con ChatGPT (estilo dibujo, gratis), con el prompt corregido. La subimos y la pruebas en tu iPhone. **Avance del 15-oct:** tu archivo trajo todas las capas en el piso. Las apilé en orden, sin tocar su forma, y la subí: ya se ve en la web, armada y separada, también en el celular. Saqué la piña y el huevo por ahora, porque el visor de hoy deja un hueco al esconder una capa; vuelven como opcionales con el visor 2 (5.2). | — | Falta: el orden de capas confirmado con la cocina | Hecho en parte |

### Bloque 6 · El pedido guiado en pasos, y tu guía de RRHH y contabilidad

| # | Qué | Tamaño | Depende de | Quién |
| --- | --- | --- | --- | --- |
| 6.1 | Pedido guiado en pantallas completas: tipo → datos del tipo → carta → tu pedido y alergias → tus datos → pago → comprobante → seguimiento. Barra de progreso, «Atrás» y el botón de seguir fijo abajo. En PC, los mismos pasos, cada lista con su propio desplazamiento. Incluye las pantallas de reserva y anticipo del bloque 4. | L | Bloques 2, 4 y 5 | Yo |
| 6.2 | Pantalla del plato, como tu boceto: en PC y tableta, el plato a la izquierda (3D, capas o foto) y los controles a la derecha; en el celular, uno debajo del otro. «Contiene…», cuántos quieres, − y + por ingrediente, «Separar ingredientes», el precio que cambia al momento, «Restablecer» y «Agregar al pedido →». | M | 5.1 a 5.3 y pregunta 11 | Yo |
| 6.3 | El pedido no se pierde: el borrador (tipo, mesa o dirección o reserva, pago, datos y paso) se guarda en el teléfono, vuelve al regresar y se borra al crear el pedido. La política nueva lo nombrará (9.1). | S | 6.1 | Yo |
| 6.4 | Comprobante después. «Confirmar pedido» crea el pedido, y la captura se sube luego, desde la pantalla del pedido o desde «Mis pedidos», con «Subir captura» (galería) o «Tomar foto» (cámara). Sin captura no pasa a cocina: el personal la verifica y lo pasa a «preparando». Si no llega a tiempo, el pedido se anula solo (4.2). | M | 6.1, 4.3 (usa la misma pieza para subir comprobantes) y pregunta 12 | Yo |
| 6.5 | Alergias: las 12 alergias para marcar, más texto libre, con su autorización. Aviso «La hamburguesa X contiene huevo» con «Personalizar», «Cambiar plato» o «Dejar así», uno por uno o en lista. La cocina y la caja ven en la tarjeta del pedido las alergias marcadas y, resaltados, los platos que el cliente dejó con «Dejar así» (hoy solo ven el texto libre). Recordarlas en la cuenta queda listo, pero apagado hasta la política nueva; entonces el personal también las ve al tomar un pedido de ese cliente. | M (+S la cuenta) | 5.1 (alergias bien cargadas en cada plato) | Yo |
| 6.6 | Términos una vez: la aceptación se recuerda en la cuenta y, sin cuenta, en el teléfono. En lugar de la casilla se ve «Aceptaste los términos (versión X) el [fecha] · Ver». La política se muestra como información. Las casillas opcionales nunca vienen marcadas. La parte de la base de datos va con 4.3, para tocar una sola vez la función que crea los pedidos. | M | 6.1 | Yo |
| 6.7 | Sonido y voz con la web abierta: un tono corto distinto por estado (y otro si se cancela), una voz que dice el estado, botón «Activar sonido» y vibración en Android. | S | 6.1 | Yo |
| 6.8 | Tonos configurables en Configuración → Avisos: elegir el tono de cada estado de una lista de fábrica, apagar la voz y «Probar». | S | 6.7 | Yo |
| 6.9 | Notificación con el teléfono bloqueado: la web se puede instalar en la pantalla de inicio y manda un aviso por cada cambio de estado. En iPhone solo funciona con la web instalada y usa el sonido del sistema. Queda lista, pero se enciende con la política nueva (fila 9.2). | M–L | 6.7 | Yo |
| 6.10 | Tu guía de RRHH y contabilidad, para que los pruebes y aprendas: qué hace cada pantalla, en qué orden se usan (personal, nómina, asientos, cierres) y qué revisa cada rol, con ejemplos sobre los datos de demostración. Es el adelanto del manual (D1). | M (documentos) | Cerrar el bloque 6: la pediste para después del pedido (si la quieres antes, la adelanto) | Yo |

Ojo: aquí se construyen una sola vez las pantallas de reserva, anticipo y términos, para no programarlas dos veces.

### Bloque 7 · Marketing con IA: imágenes y video

| # | Qué | Tamaño | Depende de | Quién |
| --- | --- | --- | --- | --- |
| 7.1 | Prueba piloto a mano en Google AI Studio, por menos de 1 USD: 2 platos reales, 3 imágenes de cada uno y un video de 8 s. Tú juzgas si la comida se ve igual y si las personas se ven naturales. | — | Pregunta 13 | Tú y yo |
| 7.2 | Guion con tomas y prompts de imagen y video en el mismo paso del guion: una respuesta más larga (con el límite que se sube en 1.4), no otra llamada. Video en modo «copiar prompt» (0 USD). Clave de Google en Integraciones. Topes propios para imágenes y video en Configuración → Marketing. | S | 1.4, 1.8 y 7.1 | Yo |
| 7.3 | Imágenes hechas desde la foto real del plato. Para usar una, hay que marcar «El plato se ve igual al real». El gasto se frena en la base de datos al llegar al tope, aunque se aprieten dos botones a la vez. | S | 7.2 y fotos reales de los platos | Yo |
| 7.4 | Video por API (si lo eliges); la etiqueta de IA es obligatoria al marcar «publicada»; lo generado se borra solo (lo descartado a los 7 días, todo a los 90); pruebas y documentos. | S | 7.3 | Yo |

### Bloque 8 · Cierre técnico y traducción completa

| # | Qué | Tamaño | Depende de | Quién |
| --- | --- | --- | --- | --- |
| 8.1 | El panel, traducido entero. Primero paso a traducción unos 150 textos fijos de 31 pantallas viejas, que hoy siguen en español aunque cambies el idioma. Después traduzco los 2 311 textos del panel que hoy salen en inglés en francés, italiano, alemán, portugués y chino, con el traductor gratuito, en tu laptop (unas 2 horas de procesador; se puede pausar). Quedan marcados como automáticos y se revisan con capturas de 10 pantallas en cada idioma. Desde ahí, cada texto nuevo se traduce en el mismo cambio. | L | Bloques 1 a 7 (para incluir sus textos nuevos) | Yo; tú dejas la laptop enchufada |
| 8.2 | Deuda técnica: sucursal obligatoria en cada pedido, purga de nóminas de más de 7 años, mensajes de error por página, borrar un plato y sus alérgenos de una sola vez, pasar a permisos las pantallas que aún dicen «solo el administrador» y rehacer el grafo del código. | M | DR34 (tabla de permisos) para la parte de permisos | Yo |
| 8.3 | «Las facturas no cargaron al cambiar de idioma»: reproducirlo y arreglarlo. | S | Punto 18 del documento de decisiones | Yo |
| 8.4 | Documentación al día (docs/10, 13, 15, 16, 21, 23 y 25) y todo lo que hoy solo está en mi memoria. | S | Nada | Yo |
| 8.5 | La web pública, revisada en los otros 5 idiomas: entre 489 y 529 textos por idioma siguen marcados como traducción automática sin revisar, entre ellos las categorías (en alemán, «Cervezas» salió «Beeren», bayas). Los reviso uno por uno, corrijo lo que esté mal y los saco de la lista de pendientes. | S–M | Nada | Yo |

### Bloque 9 · Lo que depende de lo legal (al final)

| # | Qué | Tamaño | Depende de | Quién |
| --- | --- | --- | --- | --- |
| 9.1 | Una sola versión nueva de la política y los términos: mapa y envíos, clientes frecuentes, alergias guardadas, factura electrónica, reservas con anticipo y cancelación, formas de pago, notificaciones, aceptación recordada y lo que se guarda en el teléfono (el borrador del pedido de 6.3 y la aceptación sin cuenta de 6.6; la política de hoy solo nombra el idioma, la sesión, el tema, el carrito y los códigos de pedido). Corrige las frases que hoy no son ciertas. Cuando dejes en tu escritorio los documentos y el prompt que preparas con GPT, los reviso contra el código y te marco lo que no cuadre. | S (mi revisión) | Pregunta 14 y tus documentos de GPT | Tú, con GPT y tu abogado; yo te doy la lista de cambios y reviso tus documentos |
| 9.2 | Publicarla: textos en español e inglés (los otros 5 con el traductor), un resumen «Qué cambió» al volver a pedir la aceptación, y encender lo que la esperaba: clientes frecuentes (reconfirmando los permisos ya dados), alergias en la cuenta, notificaciones y promociones con «darme de baja». | S–M | 9.1 aprobada | Yo |
| 9.3 | Encender la tarjeta en línea (ya construida en el bloque 3b) en Configuración → Pagos. | XS | 3b, tus trámites con PayPhone y 9.2 | Tú, o yo con tu permiso |
| 9.4 | SRI de verdad: cargar la firma .p12 desde el sistema, probar en el ambiente de pruebas del SRI qué responde a una factura con un día de atraso, y pasar a producción. | S | Lo legal, el contador (pregunta 8), la firma y el correo (DR25) | Tú y yo |
| 9.5 | Encender los anticipos de reservas. | XS | Preguntas 8c y 9, y 9.2 | Tú, o yo con tu permiso |

Ojo: cada versión nueva obliga a todos tus clientes a aceptar otra vez. Por eso conviene una sola.

### Después de la fase 2 (bloque D de la mini planificación)

| # | Qué | Tamaño | Depende de | Quién |
| --- | --- | --- | --- | --- |
| D1 | Manual del dueño completo: cómo funciona cada módulo, sobre la guía de RRHH y contabilidad de 6.10, y lo que me pidas explicar. | M–L (documentos) | Terminar el código | Yo |
| D2 | Reportes para lo legal y el SRI: qué datos tratamos y cómo, y el flujo de facturación paso a paso. | M (documentos) | D1 | Yo |
| D3 | Tus pruebas de cada módulo y los ajustes que salgan. | ? | Tu tiempo | Tú |
| D4 | Limpieza final de la base: borrar lo de prueba y de demostración, salvo el administrador y los datos reales del negocio, con un comando que pide confirmación. | S | Tu «ahora sí» | Yo |
| D5 | Auditorías minuciosas; R40 (importar comprobantes electrónicos); R41 (panel central de módulos, proyecto aparte). | L cada uno | Cuando digas | Yo |
| D6 | Recetas reales, conteo físico, ingredientes con extra y los modelos 3D (las hamburguesas y los platos que elijas). | ? | Tú, después de las auditorías y lo legal | Tú |

Sigue en tus manos (no cuenta en las sesiones): la política nueva (H18, con GPT y tu abogado), la EIPD de RRHH, los modelos 3D (H30), el documento «Decisiones pendientes», los datos del checklist, las claves de YouTube y Meta, la firma .p12 y el contador.

---

## 3 · Respuestas a tus preguntas

### 3.1 SRI: ¿era «el mismo día»?

**No: es más estricto.** Desde el 1 de enero de 2026, cada factura se envía al SRI en el momento mismo en que se genera, sin ningún margen. Antes había 4 días hábiles; el SRI los quitó, y en 2026 no hubo cambios (revisado el 14-oct-2026).

**Si llega tarde, cuenta como «no enviada».** La multa es por cada factura: 4.820 USD si el RUC es de una sociedad o está obligado a llevar contabilidad; 2.410 USD si es de una persona natural no obligada; 482 USD si es negocio popular (RIMPE). Además, el SRI puede rechazarla por «fecha extemporánea».

**Por eso tu botón cambia de sentido.** El envío normal lo hace el sistema solo, en segundos, al cobrar. «Confirmar envío al SRI», en Gerencia, sirve para mandar al instante lo que haya quedado pendiente, por ejemplo después de una caída del SRI. No puede ser una aprobación previa: esa espera ya sería un envío tarde.

**Lo que queda igual o mejora.** El número y la clave de acceso se asignan en el instante de la venta. El RIDE (la factura en PDF o impresa) se le puede dar al cliente en ese momento, porque la clave vale como número de autorización. El reloj automático no se apaga: revisa cada minuto y reintenta como máximo cada 15 minutos (hoy, hasta cada 6 horas).

**Consumidor final (hasta 50 USD): cuidado.** Desde 2026 esa factura no se puede anular ni corregir con nota de crédito. Por eso «Cobrar» pedirá confirmación y, si la venta pasa de 50 USD, la cédula o el RUC. Las demás facturas se anulan en línea hasta el día 7 del mes siguiente.

**Encontré un hueco.** Hoy la factura automática solo se crea si el cliente pidió factura con sus datos. Las ventas a consumidor final quedan sin factura si nadie aprieta «Facturar», y si algo falla no se ve en ninguna pantalla. Se corrige en el bloque 3 (unas 3 sesiones, más 1 de R35).

**Ojo con GPT, blogs y prensa.** Muchos repiten reglas viejas: 72 horas, anular hasta el día 10, «claves de contingencia». En el manual y en los documentos legales solo citamos los textos oficiales del SRI.

**Sin confirmar.** El SRI no publica cuántos minutos tolera antes de rechazar por «fecha extemporánea», y los proveedores se contradicen: lo probamos en su ambiente de pruebas antes de producción (fila 9.4). Tampoco encontré una norma que perdone la multa por una caída del SRI: guardaremos cada intento con su hora, como evidencia.

### 3.2 Tarjeta en línea

**Sí se puede, como Rappi o Multicines, pero no con Stripe.** Stripe no trabaja con negocios de Ecuador (en Latinoamérica solo atiende a Brasil y México). Lo más sencillo para un restaurante pequeño es PayPhone.

**Cuánto cuesta.** PayPhone cobra 5 % más IVA por venta, sin mensualidad: en un pedido de 20 USD te quedan 18,85. El cliente escribe su tarjeta en la página de PayPhone, nunca en la nuestra. Con Datafast, el banco cobra menos (su calculadora usa 2,30 % con débito y 4,62 % con crédito), pero hay que afiliarse con los bancos y hay más papeleo. Kushki no publica sus precios. PayPal cobra 5,40 % más 0,30 USD.

**La comisión la pagas tú.** La Ley de Defensa del Consumidor (art. 50) no deja cobrar más a quien paga con tarjeta.

**Tres riesgos.** Si un cliente desconoce un cobro, el restaurante pierde ese dinero, salvo que respondas con pruebas en 2 días hábiles. Un cobro solo se anula el mismo día, hasta las 23:59. Y PayPhone puede retener entre 5 % y 10 % de lo cobrado, de 30 a 180 días, como garantía.

**Propuesta: dos partes.** Ya (fila 1.7): fuera «Tarjeta (próximamente)»; tarjeta solo en el local, con datáfono (mesa y para llevar); reserva y domicilio por transferencia. Al final (fila 9.3, 3 sesiones): el cobro en línea, con su interruptor en Configuración → Pagos.

**Tus trámites para el cobro en línea (1 a 2 semanas).** Abrir PayPhone Business con el RUC y una cuenta bancaria del negocio. Crear las claves y pegarlas en Integraciones, nunca en el chat. Pedir el aviso automático de pagos (tarda de 3 a 5 días hábiles). Tener el dominio definitivo, porque PayPhone solo funciona en el dominio que se registre. Preguntar al contador por las retenciones que hace PayPhone.

**Sin confirmar.** Los requisitos exactos de registro en PayPhone (probablemente RUC y representante legal), cuánto cobra por cada contracargo (no lo publica) y las condiciones de Nuvei y PlacetoPay en Ecuador. El tarifario actual de PayPhone rige desde el 1-nov-2026 y puede cambiar con 30 días de aviso.

### 3.3 IA de imágenes y video

**Sí se puede, pero el mercado cambió hace poco.** OpenAI cerró su API de video (Sora) el 24-sep-2026, y Google apaga Veo 3.1 el 22-oct-2026. Para video, en Google queda «Gemini Omni Flash».

**Propuesta: una sola cuenta de Google, con una sola clave en Integraciones.** Imágenes con «Nano Banana 2.1», a 0,034 USD cada una. Video con «Omni Flash», a unos 0,10 USD por segundo, con sonido incluido: un video de 8 s cuesta unos 0,81 USD. Claude escribe el guion, la lista de tomas y los prompts en el mismo paso del guion: una respuesta más larga, no otra llamada. (Otras opciones, cada una con otra clave: GPT Image 2, de 0,041 a 0,053 USD por imagen, y MiniMax-H3, a 0,08 USD por segundo.)

**Cuánto sale.** Con 3 propuestas aprobadas por semana y 3 imágenes por propuesta: imágenes, de 0,30 a 0,36 USD por semana; un video, 0,81. Juntos son 1,16 USD, más que todo el tope de Claude (1 USD por semana). Por eso van con topes propios: 0,50 USD por semana para imágenes y 4 USD por mes para video. En total, unos 8 USD al mes con video por API (Claude incluido) o unos 5 con «copiar prompt». El peor mes posible, con los tres topes llenos: 12,50 USD.

**Para empezar, el video en «copiar prompt» (0 USD).** El sistema te da el prompt listo y lo pegas en la app que prefieras.

**La regla de oro: la comida es la real.** La Ley de Defensa del Consumidor castiga la publicidad que engaña sobre ingredientes, cantidad, calidad o el lugar, con multas de 1.000 a 4.000 USD. Por eso la IA trabaja sobre la foto real del plato, y tú marcas «El plato se ve igual al real» antes de usar cada imagen. Sin foto real, no se generan imágenes de ese plato.

**Personas y etiquetas.** Personas inventadas, solo adultas, que nunca hablan como «clientes que opinan» (eso sería un testimonio falso). Al publicar hay que activar la etiqueta de IA en Instagram/Facebook, TikTok y YouTube. El sistema no te deja marcar la propuesta como publicada sin confirmarlo, y el texto lleva la línea «Hecho con IA: las personas no son reales; el plato es el de nuestra carta».

**Datos.** A Google solo van fotos de platos y textos, nunca datos de clientes ni fotos del personal. Si alguien de tu equipo sale en un video grabado de verdad, firma antes una autorización escrita para ese uso.

**Fuera de esta fase.** Los avatares que hablan (HeyGen, Synthesia, D-ID) y las voces clonadas. Cobran suscripción mensual (desde unos 35 USD, según sitios no oficiales) y se parecen más a un «deepfake».

**Antes de nada.** Hay que arreglar la llamada a Claude (fila 1.4): hoy ningún guion real sale. Después, una prueba piloto a mano, por menos de 1 USD, con 2 platos reales (fila 7.1).

**Sin confirmar.** Los precios de Kling, FLUX, Ideogram, Pika, HeyGen, D-ID y Synthesia (sus páginas no los muestran sin JavaScript). Si Nano Banana 2.1 genera en formato 4:5 y 9:16 (está confirmado solo para la versión Lite). El tope de gasto de Google es experimental y puede pasarse un poco: por eso el tope fuerte vive en nuestra base de datos. Según la prensa, Ecuador no tiene una ley general de IA aprobada; hay proyectos que piden etiquetar el contenido hecho con IA, y el diseño ya etiqueta.

### 3.4 Términos una sola vez (y la analítica)

**Sí se puede.** Con cuenta ya funciona a medias: si aceptaste la versión vigente (2026-10-09), la casilla ya no sale, pero en su lugar no aparece nada. Sin cuenta, la casilla sale en cada compra.

**Propuesta.** Recordar la aceptación en la cuenta y, si no hay cuenta, en el teléfono. En las compras siguientes se ve una línea como «Aceptaste los términos (versión 2026-10-09) el 14 oct 2026 · Ver» en vez de la casilla. Y junto al botón final: «Al confirmar aceptas los términos (versión X) · Ver».

**Nunca una casilla ya marcada.** El reglamento de la ley de protección de datos dice que el silencio o no hacer nada no cuenta como aceptación. La aceptación se vuelve a pedir solo cuando publiques un cambio importante (precio, pago, envío, para qué usamos los datos o quién los recibe). Corregir una coma no cambia la versión.

**La política de privacidad se informa, no se acepta.** La Superintendencia de Datos dijo en 2025 y en 2026 (en respuestas a consultas, que no son obligatorias) que no hace falta «aceptarla» y que no conviene condicionar la compra a eso. Por eso la casilla obligatoria diría solo «Acepto los términos y tengo 18 años o más», y la política iría como enlace informativo.

**Analítica: sí, pero solo la que no identifica a nadie.** Platos más vendidos, días y horas, sectores con al menos 3 pedidos y el informe semanal de la IA. Esa aceptación no sirve para saber qué pide cada persona ni para mandarle promociones. Para eso ya existen dos casillas aparte («cliente frecuente» y «promociones»): opcionales, sin marcar y que se quitan desde Mi cuenta. WhatsApp exige permiso previo, y la ley pide un «darme de baja» en cada mensaje.

**Alergias guardadas en la cuenta.** Son dato de salud: necesitan su propio permiso, explícito y aparte. Sirven para avisar al cliente cuando pide y para que la cocina y la caja las vean en su pedido; no se pueden usar para promociones ni para estadísticas. Si el cliente retira el permiso, se borran.

**Ojo, hoy.** «Clientes frecuentes» está encendido en producción, y sus casillas piden un permiso que la política publicada no explica (incluso dice «No usamos tus datos para publicidad»). Hay que apagarlo o publicar primero la versión nueva (pregunta 1). El mapa y los envíos también esperaban su texto (la v1.1): como ya están encendidos, conviene que la versión nueva salga pronto.

**Una sola versión nueva.** Te recomiendo juntar todo lo pendiente para que tus clientes acepten una sola vez. Los términos de hoy ya tienen frases que no son ciertas: «el costo de envío no está incluido» (ya se suma por distancia) y «el pago con tarjeta aún no está disponible». Son unas 2 sesiones de código (fila 6.6), más la revisión de tu abogado.

**Sin confirmar.** Que las estadísticas internas no necesiten un permiso aparte es nuestra lectura de la ley: que lo confirme tu abogado. La Superintendencia no tiene ninguna guía sobre casillas ni sobre cómo recordar una aceptación.

### 3.5 Modelos 3D (resumen)

**Sí, con un matiz.** ChatGPT puede fabricar él mismo el archivo 3D (.glb), pero solo con formas sencillas y aspecto de dibujo. Eso sirve para probar ya el visor, los nombres y el peso. Para que se vea como comida real hay que usar un programa que convierte una foto en 3D (Meshy o Tripo), un ingrediente a la vez, y después unir y nombrar las piezas en Blender (gratis), con un script que te escribe ChatGPT.

**Las reglas que importan.** Un archivo por hamburguesa, de máximo 1,5 MB y 50.000 triángulos. Una pieza por ingrediente, con el nombre exacto de la ficha (pan_abajo, carne_cordero, queso_cheddar, pina…, sin tildes ni ñ), apiladas de abajo hacia arriba y a tamaño real (unos 11 cm de ancho). El archivo trae también lo opcional (huevo y piña) en su sitio: la web esconde lo que el cliente quita y muestra lo que agrega.

**Antes de subir los modelos reales hay que ajustar el visor (fila 5.2, 2 sesiones).** Hoy una hamburguesa a tamaño real se vería de unos 13 píxeles de alto. Las capas se separan según el orden del archivo (nuestro modelo de prueba se abre al revés). Con 10 capas, «Ver qué lleva» se sale de la pantalla. Y el queso extra no se nota.

**Costo.** Meshy cuesta 0 USD (hasta 10 piezas al mes, pero hay que darle crédito visible en la web) o 20 USD al mes (10 USD el primer mes) con licencia privada. Con unas 12 piezas se arman las 7 hamburguesas; las 4 salsas se hacen en Blender.

**Cómo empezar.** Con una sola hamburguesa, la Oveja Negra, probada en tu iPhone. Antes de modelar, confirma con la cocina el orden real de las capas, qué son «Doble» y «Triple», si la Big Smash lleva una carne de 200 g o dos de 100 g, y qué lleva la infantil (su descripción no lo dice).

**En la carta.** Pediste ver los platos en 3D al abrir la carta. Te recomiendo una imagen fija del modelo en la lista y el 3D al tocar el plato: la carta entera en 3D cargaría de 7 a 10 MB en el celular (pregunta 11).

**Mientras no haya modelos.** Te propongo que cada hamburguesa se vea por capas en 2D, como en tu boceto (fila 5.3, pregunta 11). Así ves la personalización funcionando en esta fase, aunque los modelos lleguen después.

**El prompt ya está en tu escritorio** («Prompt para los modelos 3D.md»): ficha técnica, nombres, capas de las 7 hamburguesas, el prompt listo para pegar en ChatGPT, el paso a paso con Meshy y Blender, un prompt corto para los otros 14 platos y otro para las capas en 2D. Lo corregí según tu boceto: cada ingrediente va una sola vez en el archivo y la web repite el queso o la carne extra; todo se puede quitar o agregar. Al inicio del archivo están las 5 cosas que hay que confirmar con la cocina antes de modelar.

**Sin confirmar.** Los precios oficiales de Tripo y Rodin, y una función oficial de ChatGPT para hacer 3D (no encontré ninguna).

### 3.6 Lo demás que revisé

- **Cerrar sesión en el panel.** El botón existe, pero queda al final del menú de la izquierda, y ese menú no se desplaza. Con tus 13 secciones, el menú mide 987 píxeles y el botón queda a 971: más abajo de lo que muestra cualquier laptop. En tu iPhone, el menú se corta antes de «Mi ficha». Además, hoy «Cerrar sesión» cierra la sesión en todos tus aparatos a la vez.
- **Mapa.** No era el interruptor: los 11 módulos están encendidos. Al armar la web, el mapa pierde una pieza que necesita para dibujar (la consola dice «Worker failed to load»). Nunca se notó porque el módulo estuvo apagado. En tu iPhone, además, el aviso de bienvenida tapa las tarjetas del tipo de pedido y la barra «0 items · Abrir pedido» tapa el pie del mapa.
- **Configuración.** Tiene 11 pestañas. En una pantalla de 1280 píxeles se esconden 2, en una de 1024 se esconden 5 y en el celular solo se ven 3, sin ninguna señal de que hay más. Contabilidad, Finanzas y Marketing tienen el mismo problema. Descarté la barra deslizable con flechas: sigue escondiendo opciones.
- **Órdenes.** Hoy no se filtra por fecha. «Ver órdenes más antiguas» ya funciona como historial, de 50 en 50, para todo el personal con «Ver pedidos». Esconderlo en la pantalla no basta: por eso el permiso nuevo lo hace cumplir la base de datos.
- **Reservas.** Dos fallas. La web dice «Puedes reservar sin ordenar todavía…», pero el sistema rechaza la reserva sin platos. Y con transferencia (la opción marcada por defecto) la web pide un comprobante que no deja subir: hoy una reserva web solo pasa si el cliente elige «Tarjeta». Además, el botón + de personas no tiene tope, pero el sistema corta en 50.
- **Idiomas.** El traductor gratuito traduce bien las frases completas, pero deforma los nombres: «Piña Lamb» salió en inglés «Pineapple, not further worked than hot-rolled», y «Bife de Res» en chino salió «fundación de recuperación». En el celular no conviene traducir (680 MB y un solo hilo de trabajo): se hace al abrir el panel en la PC. Y hoy, guardar los ingredientes de un plato borra sus traducciones (se arregla en la fila 2.4).
- **IA.** Hoy toda corrida real falla: el código fuerza una opción que el modelo actual (Claude Opus 5.5) rechaza. Lo confirmé el 14-oct con la referencia oficial. Se arregla en la fila 1.4, antes del lote del lunes 19 a las 06:00.

### 3.7 ¿Y si se cancela, qué pasa con el SRI?

- **Antes de cobrar no hay factura:** cancelar no toca al SRI. En la mesa el cliente paga al final, así que lo que se cancela antes nunca llega al SRI.
- **Al confirmar el pago, la factura sale al SRI en ese instante.** Si el cliente dio cédula o RUC, se puede anular en línea hasta el día 7 del mes siguiente, o hacer una nota de crédito.
- **A consumidor final, desde 2026, no se puede anular ni corregir.** Devolver el dinero es perder el plato, y el impuesto igual se paga.
- **Conclusión:** el SRI respalda tu regla. Lo cobrado que ya está en cocina no se cancela; si el error es nuestro, se repone el plato y la factura no cambia.

Fuentes: Res. NAC-DGERCGC25-00000014 (art. 3) y NAC-DGERCGC25-00000017 (literales a y f), en el anexo.

### 3.8 Cancelar y corregir pedidos (lo diseñé yo, como pediste)

La regla depende de si la cocina ya empezó, no de si ya se pagó (en la mesa se paga al final).

| Caso | Qué se puede | Cómo |
| --- | --- | --- |
| Todavía no se prepara | Cancelar | Motivo de una lista. El stock vuelve. Si ya estaba cobrado, la devolución queda registrada (y nota de crédito si la factura tiene datos). |
| En preparación | No se cancela | Excepción: «Anular con autorización»: gerente, contraseña y motivo. Va como merma y el stock no vuelve. |
| Lista o entregada, y pagada | Se entrega | Es comida preparada: no hay devolución por arrepentimiento (Ley de Defensa del Consumidor, art. 45). |
| Plato equivocado o con defecto (error nuestro) | «Corregir plato» | Eliges el plato, un motivo de la lista y confirmas con tu contraseña. El plato malo va a merma, el correcto vuelve a cocina y el ticket se cierra al entregarlo. La factura no cambia. |
| Cortesía (por ejemplo, papitas para la mesa) | «Agregar cortesía» | A 0 USD, con motivo y autorización. Descuenta el stock y sale en los reportes como cortesía. |
| El cliente no acepta el reemplazo | «Quitar plato con devolución» | Con autorización. Si la factura tiene datos, nota de crédito; si es consumidor final, devolución sin nota (pérdida). |

- **Lo exige la base de datos**, no la pantalla: cada acción revisa el estado del pedido, el permiso y que la contraseña se haya confirmado hace menos de 5 minutos. Todo queda en la bitácora.
- **La ley:** si el error es nuestro, el cliente tiene derecho a reposición o devolución (arts. 20 y 71), y una cláusula «no hay devoluciones» sería nula (art. 43). Por eso los términos dirán: «no se cancela desde que empieza la preparación, salvo error del restaurante».

---

## 4 · Lo que todavía necesito que decidas

Solo lo indispensable, en el orden en que lo necesito. Para todo lo demás uso mis propuestas (tabla al final de esta sección): dime solo lo que cambias.

**Ya, antes de empezar**

1. **Clientes frecuentes.** Está encendido en producción sin la política nueva, y sus casillas piden un permiso que la política publicada no explica. ¿Lo apago hasta publicarla (recomendado) o publicamos primero la política?
2. **Pruebas y respaldo en tu laptop.** GitHub no tiene minutos hasta el 1 de noviembre. ¿Me das permiso para correr en tu laptop, durante toda la fase 2, las pruebas completas (las de la base de datos y las de punta a punta), siempre contra la base local, y el respaldo nocturno de producción (fila 1.2), que solo lee la base y la guarda cifrada con tu llave? Las vistas previas de Vercel hoy apuntan a producción (punto 16), así que no pruebo en ellas.

**Para el bloque 1**

3. **Datáfono.** Tu portada dice «Aceptamos efectivo, tarjetas y pagos móviles con NFC»: ¿tienes datáfono en el local? ¿De qué banco o empresa? Si no tienes, ¿usamos el celular como datáfono (PayPhone TAP o Deuna Negocios) o corrijo esa frase? Sin datáfono no ofrezco «tarjeta en el local».
4. **Reservas mientras no exista el anticipo.** ¿Pagan el total de los platos por transferencia, con comprobante (cumple tu «al menos 50 %»), o entran sin pago hasta que esté listo el anticipo (bloque 4)?

**Para el bloque 2**

5. **Tu tableta y tus pantallas.** ¿Qué tableta usas (iPad o Android, y qué modelo)? ¿Y qué modelo de iPhone? Del panel, ¿cuáles son las 3 a 5 pantallas que más abres en el celular (punto 17)? Las pruebo primero.

**Para el bloque 3 (SRI)**

6. **Envío automático.** ¿Aceptas que el envío al SRI sea automático e inmediato, como pide la ley, y que «Confirmar envío al SRI» sirva para mandar al instante lo pendiente, y no como aprobación previa?
7. **¿Todas las ventas?** ¿Este sistema debe facturar todas las ventas, de la web y del local? ¿O el local ya factura con otra caja, el Facturador del SRI o un talonario? Lo pregunto para no facturar dos veces la misma venta.
8. **Para tu contador** (la «a» y la «b» ya están en su lista, en docs/22 §6, preguntas 1, 2 y 15; la «c», la «d» y lo de los 4 USD son nuevos):
   - a) ¿El RUC es de sociedad o de persona natural? ¿Está obligado a llevar contabilidad o en RIMPE? Define la multa que mostrará el aviso y si las ventas de hasta 4 USD van en una factura resumen diaria.
   - b) ¿La factura se emite al cobrar (como hoy) o al entregar o retirar el pedido? En servicios la ley deja elegir; al entregar, un pedido cancelado antes no deja una factura imposible de anular.
   - c) Reservas con anticipo: ¿una sola factura al final, con las dos formas de pago, o una por el anticipo y otra por el saldo? Depende de si la comida del restaurante cuenta como servicio o como venta de bienes.
   - d) Si activamos la tarjeta en línea: ¿qué retenciones hace PayPhone y cómo se registra su comisión?

**Para el bloque 4 (reservas)**

9. **Cancelar una reserva con anticipo.** ¿Se devuelve el anticipo? ¿Hasta cuántas horas antes? ¿Y si el cliente no llega? Va en los términos.

**Para el bloque 5 (carta y plato)**

10. **Personalización desde la receta** (faltan 5 de tus respuestas). (b) El precio del extra, ¿por ingrediente en Inventario (un precio para todos los platos) o por plato? (c) Las alergias, ¿por ingrediente, y el plato las hereda (recomendado)? (d) ¿Se pueden agregar ingredientes que la receta no trae, como huevo (1,00) o piña (1,50) en las 7 hamburguesas? Si sí, ¿de una lista de extras por categoría? (e) Quitar un ingrediente, ¿baja el precio? En tu boceto sí (quitar el tocino resta 0,90); hoy no. Recomiendo que no baje, o que baje sin pasar de un mínimo por plato. (f) En tu boceto la Oveja Negra arranca con 3 carnes y 8,50 USD, el precio de su Triple. ¿Normal, Doble y Triple pasan a ser 1, 2 o 3 carnes con el − y el + (recomendado; es la DR27 de la hoja de ruta), o siguen como tamaños aparte?
11. **3D en la carta.** Pediste ver los platos en 3D al abrir la carta. ¿Te sirve una imagen fija del modelo en la lista y el 3D al tocar el plato (recomendado)? La carta entera en 3D cargaría de 7 a 10 MB en el celular. Y mientras un plato no tenga modelo, ¿lo mostramos por capas en 2D, como tu boceto (recomendado), o solo con su foto?

**Para el bloque 6 (pedido guiado)**

12. **Comprobante de transferencia.** Entendí: el pedido se crea al confirmar, la captura es obligatoria y sin ella el pedido no pasa a cocina. ¿Es así? ¿En cuánto tiempo se anula solo si no llega la captura? Propongo 2 horas en un pedido para hoy; en las reservas, 24 h, como en la tabla. (Hoy el sistema anula lo que lleva más de 3 días sin pagar, pero solo lo revisa el día 1 de cada mes: un pedido puede quedar casi un mes con el stock apartado. Se arregla en la fila 4.2.)

**Para el bloque 7 (IA de imágenes y video)**

13. **Montos y cuenta.** (a) Video: ¿empezamos en «copiar prompt» (0 USD) o lo genera el sistema por API, con tope de 4 USD al mes? (b) Imágenes: ¿tope de 0,50 USD por semana y 3 por propuesta? ¿En 1K (0,034 USD cada una) o en 2K (0,050, más nítidas)? (c) ¿Abres una cuenta de Google AI Studio con tarjeta (hay que ser mayor de 18), cargas la clave en Integraciones y pones allí también un tope de 7 USD al mes? (d) ¿Tienes, o vas a tomar, una foto real de cada plato que quieras promocionar?

**Para el bloque 9 (lo legal)**

14. **Una sola versión nueva.** ¿Juntamos todo lo pendiente en una sola versión de la política y los términos, para que tus clientes acepten una sola vez? ¿Y la casilla obligatoria dice solo «Acepto los términos y tengo 18 años o más», con la política como información, como sugiere la Superintendencia? Tu abogado ajusta la redacción.
15. **Tarjeta en línea.** ¿La hacemos en esta fase con PayPhone (5 % + IVA, sin mensualidad, alta rápida) o pides antes una cotización a Datafast o Kushki? ¿La web tendrá dominio propio antes de activarla (DR2)? PayPhone solo funciona en el dominio registrado.

**Del documento «Decisiones pendientes» (en tu escritorio):** para esta fase pesan el 1 (DR30: colores y enlaces, para las pantallas nuevas de los bloques 2 y 6), el 4 (DR34, tabla de permisos, fila 8.2), el 6 (DR2, dominio, pregunta 15), el 8 (DR25, correo: sin él, el cliente no recibe el XML y el RIDE, y la factura no cuenta como entregada; filas 3.1, 3.3 y 9.4), el 10 (DR1, fecha de la defensa: me dice qué recortar si no alcanza el tiempo), el 11 y el 12 (matriz hija y orden del árbol, fila 1.3), el 13 (R35, fila 3.4), el 16 (las vistas previas de Vercel apuntan a producción; importa con la pregunta 2), el 17 (R36, pregunta 5) y el 18 (facturas al cambiar de idioma, fila 8.3). El 14 y el 15 ya los respondiste: traductor gratuito, y topes de 1 USD por semana (máximo 1,50) y 6 USD por mes. El 25 queda anulado: no pongas tarjeta en GitHub; esperamos al 1 de noviembre.

### Si no me dices nada, uso esto

| Tema | Mi propuesta |
| --- | --- |
| Cerrar sesión | Cierra solo el aparato donde lo tocas (hoy cierra todos tus aparatos a la vez). |
| Historial de órdenes | Lo ven tú y el rol Contabilidad; Caja y Empleado, no. A una persona concreta se lo das después en Gerencia → Roles. |
| Órdenes de hoy | Lo de días anteriores que siga en cocina o sin pagar se queda a la vista, con su fecha, hasta cerrarse. |
| Nombres de los platos | En español en todos los idiomas; se traducen la descripción, el combo y el aviso. Puedes poner a mano un nombre traducido («Black Sheep»). |
| Campos de idiomas | Se quitan los 24 del editor del plato; queda solo un enlace plegado «Ver o corregir traducciones», para arreglar a mano lo que salga mal. Si lo quieres fuera del todo, dímelo. |
| Facturas | «Ver» y «enviar» facturas: solo tú. Se lo das a quien quieras en Gerencia → Roles. Quien cobra en caja nunca envía. |
| Cobrar más de 50 USD | El cajero escribe la cédula o el RUC del cliente. |
| Efectivo | Al retirar y contra entrega: apagados. Los enciendes tú en Configuración → Pagos. |
| Reserva grande | Desde 30 personas (un solo número para todo el local, en Configuración) y con al menos 30 platos especiales. |
| Precio especial con variantes | Uno por variante (Normal, Doble, Triple). |
| Reservas | Máximo 50 personas, como hoy. Anticipo del 50 % (lo puedes subir hasta 100 %) en toda reserva web. 24 h para pagarlo. Por la web se reserva con 24 h de anticipación (grupos grandes, 48 h). |
| Reservas por teléfono | El personal sigue pudiendo registrarlas sin platos, como hoy. |
| Inventario y Finanzas | La reserva descuenta los ingredientes el día de la reserva y cuenta como venta el día del evento (fila 4.4). |
| Tonos | De fábrica. Subir los tuyos queda para después (+M). |
| Tarjeta en línea (si va) | En domicilio y para llevar; nunca en reserva ni en la mesa. Anular un cobro: solo tú. |
| Promociones | Por WhatsApp a mano, solo a cuentas web con permiso, y cada mensaje termina en «Responde BAJA y no te escribimos más». |
| IA | Reglas fijas en el código: personas inventadas y adultas, sin testimonios, sin inventar el local, foto real obligatoria y «Hecho con IA» en el texto. |
| 3D | Piloto con ChatGPT (gratis) y una sola hamburguesa; Meshy, solo si el piloto convence. Van en 3D (o en capas 2D) las 8 hamburguesas, con la infantil; de los otros 14 platos, solo los 3 a 5 que elijas como estrella; porciones y bebidas, con foto. |

---

## Anexo · Fuentes principales (consultadas el 14-oct-2026)

**SRI**
- Envío inmediato desde el 01-ene-2026: Res. NAC-DGERCGC25-00000014 (27-jun-2025), https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar?id=137046a6-787c-47fb-a2d7-176595d292dc&nombre=NAC-DGERCGC25-00000014.pdf, y Res. NAC-DGERCGC25-00000017 (29-jul-2025), https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar?id=e98fc8a6-299e-4ea9-8de7-2f6c70dbb4f5&nombre=NAC-DGERCGC25-00000017.pdf
- Boletín SRI NAC-COM-25-072 (30-dic-2025): https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/871db08d-cefa-467e-b418-4e4b24427334/BOLET%C3%8DN%20072%20-%20SRI%20FORTALECE%20LA%20MODERNIZACI%C3%93N%20TRIBUTARIA%20CON%20LA%20TRANSMISI%C3%93N%20OBLIGATORIA%20DE%20COMPROBANTES%20DE%20VENTA.pdf
- Página del SRI (envío «de forma inmediata»; ficha offline v2.34, julio 2026): https://www.sri.gob.ec/facturacion-electronica
- Ficha técnica offline v2.34 (error 65, «fecha de emisión extemporánea»): https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/f8d9bb36-5632-4f96-b463-b9265b55338c/FICHA%20TE%cc%81CNICA%20COMPROBANTES%20ELECTRO%cc%81NICOS%20ESQUEMA%20OFFLINE%20Versio%cc%81n%202.34.pdf
- Multas por comprobante: Res. NAC-DGERCGC24-00000022 (06-jun-2024), https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar?id=02272baf-02db-4b03-bf07-67b85a46629b&nombre=NAC-DGERCGC24-00000022.pdf
- Salario básico 2026 = 482 USD (Acuerdo MDT-2025-195; NMS Law, 22-dic-2025): https://nmslaw.com.ec/blog/2025/12/22/ecuador-salario-basico-unificado-2026/
- Tope de 50 USD a consumidor final y momento de emisión: Reglamento de Comprobantes de Venta (codificación del 29-dic-2023), https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/9fb49475-f058-49a1-b08a-f31bf4deb074/Reglamento_Comprobantes_Venta_RetencionYDC_29122023.pdf
- Ley de Régimen Tributario Interno, art. 61 (cuándo nace el IVA): https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/12c884d5-c8d9-4171-becc-1513b990b87a/LEY_DE_REGIMEN_TRIBUTARIO_INTERNO_LRTI.pdf

**Tarjeta**
- Stripe, países: https://stripe.com/global
- PayPhone, comisión y tarifario: https://www.payphone.app/business y https://www.payphone.app/tarifas
- PayPhone, términos (contracargos, retención, devoluciones): https://www.payphone.app/en-ec/terms-and-conditions
- PayPhone, botón de pago, reversos y aviso de pagos: https://docs.payphone.app/boton-de-pago, https://docs.payphone.app/reversar-pago y https://docs.payphone.app/notificacion-externa
- Datafast: https://www.datafast.com.ec/ · Kushki: https://preview.kushki.com/en/markets/ecuador · PayPal Ecuador: https://www.paypal.com/ec/webapps/mpp/merchant-fees
- Ley Orgánica de Defensa del Consumidor (arts. 2, 6, 7, 50 y 72): https://www.wipo.int/wipolex/edocs/lexdocs/laws/es/ec/ec128es.pdf

**IA de imágenes y video**
- OpenAI, retiros (Sora): https://developers.openai.com/api/docs/deprecations
- Google, precios, retiros, Omni y topes de gasto: https://ai.google.dev/gemini-api/docs/pricing, https://ai.google.dev/gemini-api/docs/deprecations, https://ai.google.dev/gemini-api/docs/omni y https://ai.google.dev/gemini-api/docs/billing
- Etiquetas de IA: Meta, https://about.fb.com/news/2024/02/labeling-ai-generated-images-on-facebook-instagram-and-threads/ · YouTube, https://support.google.com/youtube/answer/14328491 · TikTok, https://newsroom.tiktok.com/en-us/partnering-with-our-industry-to-advance-ai-transparency-and-literacy
- Derecho a la imagen (COESCCI, arts. 160 y 161): https://casadelacultura.gob.ec/lotaip/19/2019/Julio/codigo_organico_economi_social_conocimientos.pdf

**Claude (la IA del guion)**
- Opus 5.5: forzar una herramienta da error 400, el pensamiento no se apaga y el esfuerzo viene en «medium»: https://platform.claude.com/docs/en/models/opus-5-5/migration-guide
- El límite de salida cubre pensamiento y respuesta juntos: https://platform.claude.com/docs/en/build-with-claude/thinking-steering-and-cost
- Escribir en la caché cuesta 1,25 veces la entrada: https://platform.claude.com/docs/en/build-with-claude/prompt-caching

**Términos y datos personales**
- Ley Orgánica de Protección de Datos Personales: https://consejodecomunicacion.gob.ec/wp-content/uploads/downloads/2021/07/lotaip/Ley%20Org%C3%A1nica%20de%20Protecci%C3%B3n%20de%20Datos%20Personales.pdf
- Reglamento de la ley (art. 5, el silencio no es aceptación): https://esacc.corteconstitucional.gob.ec/storage/api/v1/10_DWL_FL/eyJjYXJwZXRhIjoicm8iLCJ1dWlkIjoiMGYxZjliNDctODQzNC00ZmExLTgwNDYtN2UyZGVlZDNiNzMzLnBkZiJ9
- Superintendencia de Datos, respuestas a consultas (no obligatorias): https://spdp.gob.ec/consultas2025/ y https://spdp.gob.ec/consultas2026/
- Interés legítimo y mercadotecnia (Res. SPDP-SPD-2025-0041-R): https://spdp.gob.ec/wp-content/uploads/2025/11/41.01.01-SPSP-SPD-2025-0041-R-Normativa-general-para-la-aplicacion-del-interes-legitimo-y-su-anexo.pdf
- Ley de Comercio Electrónico, art. 50 (darse de baja): https://www.arcotel.gob.ec/wp-content/uploads/2023/11/22_ley_de_comercio_electronico_firmas_y_mensajes_de_datos.pdf
- Política de WhatsApp Business (permiso previo): https://whatsappbusiness.com/es-la/policy/

**Modelos 3D:** las fuentes están en la sección 8 de `docs/dueno/3d/prompt-modelos-3d.md`.

**Archivos relacionados** (desde el 15-oct viven en el proyecto, en `docs/dueno/`)
- Bitácora: `docs/dueno/bitacora.md`
- Tu boceto del personalizador: quedó en tu escritorio (`oveja_negra_personalizador (1).html`)
- Mini planificación: `docs/dueno/planes/mini-planificacion-2026-10-14.md`
- Decisiones pendientes: `docs/dueno/planes/decisiones-pendientes-2026-10-14.md`
- Prompt de los modelos 3D: `docs/dueno/3d/prompt-modelos-3d.md` (el vigente desde el 21-oct: `docs/dueno/3d/especificaciones-3d-para-gpt.txt`)
- Este plan: `docs/dueno/planes/plan-fase-2.md`; el plan de cierre (23-oct): `docs/dueno/planes/plan-cierre-2026-10-23.md`
