> Copia en el repositorio del PDF para el abogado (5-nov-2026, en el escritorio del dueño; actualizado a las 17:40). La revisión la hizo una herramienta de IA con fuentes oficiales; no es asesoría legal. El correo va redactado.

# El Ojo del Amo · Revisión de los textos legales

**Para:** el abogado o la abogada que revisa los textos.
**De:** Mateo Puga, autor del sistema.
**Fecha:** 5 de noviembre de 2026 (actualizado a las 17:40).

## Qué se le pide

El Ojo del Amo es un restaurante de Quito (Carcelén Alto). Tiene una web de pedidos y reservas publicada en https://ojo-del-amo.vercel.app y un panel interno para el personal. La web muestra dos textos legales:

- **Términos del servicio:** https://ojo-del-amo.vercel.app/terminos
- **Política de privacidad:** https://ojo-del-amo.vercel.app/privacidad

Los dos dicen «Versión del 4 de noviembre de 2026» y van completos en los anexos A y B.

Le pedimos cuatro cosas:
1. Revisar los textos de los anexos.
2. Revisar las observaciones de las secciones 2 y 3.
3. Responder las preguntas de la sección 4.
4. Dar su dictamen y su firma en la sección 7.

Hasta que firme, los textos publicados siguen como están. Los cambios que usted apruebe se publican con una versión nueva, y el sistema pide a los clientes que vuelvan a aceptarla.

**Cómo se hizo esta revisión previa.** La preparó una herramienta de inteligencia artificial (Claude, de Anthropic). Comparó los textos con las normas oficiales de la sección 6 y con lo que el sistema hace de verdad. **No es asesoría legal:** la decisión es suya.

### Datos del negocio que importan para la revisión

| Dato | Valor |
|---|---|
| Titular | Persona natural, RIMPE negocio popular. No es contribuyente especial, no es agente de retención y no está obligada a llevar contabilidad |
| Comprobantes | Facturas electrónicas con IVA 0 %, que el negocio popular puede elegir (LRTI art. 97.7 c) |
| Formas de pago | Efectivo al retirar en el local, tarjeta con datáfono en el local y transferencia bancaria con comprobante. No hay pago contra entrega ni pago con tarjeta por la web |
| Domicilio | Motorizados propios, tarifa según la distancia, sin aplicaciones de terceros |
| Reservas | Se aseguran con un anticipo por transferencia, del 50 % o del 100 % |
| Bebidas alcohólicas | Cerveza, vino y cócteles; solo para mayores de 18 años |
| Dónde están los datos | Base de datos en Supabase (Estados Unidos, región us-east-1). La web, en Vercel (Estados Unidos, región iad1, Washington D. C.); las páginas públicas se copian en la red mundial de Vercel |
| Módulos opcionales | Hoy están **apagados**: clientes frecuentes, alergias guardadas en la cuenta, correo de facturas y pago con tarjeta en línea |
| Correo de privacidad (para los clientes) | [el Gmail de la titular], el Gmail de la titular. Saldrá publicado en la política de privacidad |
| Abrió en | 2023 |
| Horario de atención | Lunes cerrado; martes a viernes de 12:30 a 22:00; sábado de 12:00 a 22:00; domingo de 12:00 a 21:00. La web solo acepta pedidos y reservas dentro de ese horario; cada feriado se decide por separado |

## 1. Lo más importante

1. **Anticipo de reservas: es lo más grave.** El sistema cobra el 50 % o el 100 % para asegurar la reserva. Lo devuelve si el cliente cancela con 48 horas de anticipación y lo retiene si el cliente no llega. Nada de eso está en los términos ni en la pantalla donde se paga el anticipo. El seguimiento dice «Anticipo retenido según la política de reservas», pero esa política no está publicada. Choca con la LODC (arts. 4.4, 17 y 41: el contrato no puede remitir a textos que no se entregaron antes) y con la Ley de Comercio Electrónico (art. 50).
2. **El responsable no está bien identificado.** Aparece el nombre comercial, sin el nombre del titular, sin RUC y sin correo. La LOPDP (art. 12.8) pide identidad, domicilio, teléfono y correo. Además, la frase «escríbenos… por correo» no da ninguna dirección. La web ya tiene los campos para el nombre del titular, el RUC y el correo, y los muestra en cuanto el dueño los carga en el panel. Hoy están vacíos; el dueño los carga esta semana, con el correo de la fila «Correo de privacidad».
3. **Hay dos reglas de devolución distintas.** Los términos dicen que solo se devuelve si cancela el restaurante. La pantalla de pago dice que se devuelve si el cliente cancela antes de que la cocina empiece. Hay que dejar una sola.
4. **No hay una sección de reclamos.** Faltan el registro de reclamos (LODC art. 4.12 y art. 5 del reglamento) y la mención de la Defensoría del Pueblo (LODC art. 81).
5. **Servidores en Estados Unidos: el texto actual parece suficiente.** La Resolución SPDP-SPD-2026-0004-R (art. 23) dice que el encargo de tratamiento no es una transferencia. Falta poner el país de Vercel y confirmar que los contratos con Supabase y Vercel cumplen el art. 34 de la LOPDP (pregunta 1).

## 2. Observaciones por tema

### 2.1 LOPDP: el deber de informar (art. 12)

| Requisito (fuente) | Qué dice hoy | Estado | Cambio sugerido |
|---|---|---|---|
| Identidad del responsable, con domicilio, teléfono y correo (art. 12.8) | Nombre comercial, dirección y teléfonos. Sin nombre del titular, sin RUC y sin correo | **Falta** | Nombre del titular como consta en el RUC, el RUC y un correo real (redacción 3.1) |
| Fines y base legal (arts. 7 y 12.1 a 12.3) | Pedido, factura, cuenta, comprobante y alergias, cada uno con su base | Cumple en lo principal | Faltan el punto del mapa (coordenadas), los datos de la reserva y la IP o el teléfono que se guarda un día para frenar abusos (interés legítimo, art. 7.8). Para la cuenta, decidir si la base es el consentimiento o la ejecución del contrato (pregunta 6) |
| Tiempo de conservación (art. 12.4) | «90 días después de entregarlo o cancelarlo»; 7 años la factura | Cumple, con un detalle | El sistema cuenta los 90 días desde que se hizo el pedido, así que borra antes, no después. Decir «desde que hiciste el pedido» y agregar el punto del mapa (redacción 3.5) |
| Destinatarios, nacionales o internacionales (art. 12.10) | Personal, Supabase (EE. UU.), Vercel sin país, WhatsApp | Falta en parte | Nombrar al SRI como destinatario de los datos de la factura, el país de Vercel y el servicio de mapas (redacción 3.4) |
| Consecuencias de no dar los datos o darlos mal (art. 12.11 y 12.12) | Solo en los términos: «si no podemos ubicarte…» | Falta (menor) | Una frase en la política (redacción 3.6) |
| Derechos (art. 12.14) | Acceso, rectificación, eliminación, oposición, portabilidad y retiro del consentimiento | Dudoso | Agregar actualización, suspensión o limitación (art. 19), no ser objeto de decisiones automatizadas (art. 20) y anulación (redacción 3.3) |
| Plazo de respuesta (arts. 13 a 16: 15 días) | «Dentro de los plazos que fija la ley» | Dudoso | «En un máximo de 15 días» (redacción 3.2 y pregunta 14) |
| Cómo reclamar ante la autoridad (art. 12.16) | Solo nombra a la Superintendencia | Falta en parte | Explicar el trámite gratuito de la Superintendencia en gob.ec |
| Delegado de protección de datos, «cuando sea del caso» (arts. 12.9 y 48) | No hay | Dudoso | Pregunta 4 |
| Perfiles y decisiones automatizadas (art. 12.17) | «No tomamos decisiones automatizadas sobre ti» | Cumple mientras el módulo de clientes frecuentes siga apagado | Ese módulo arma perfiles por persona. Si se enciende, hay que cambiar el texto antes |
| Informar en el momento de pedir el dato (art. 12, inciso final) | Enlaces y avisos junto al mapa y a las alergias | Cumple | — |

### 2.2 Datos de salud: las alergias

| Requisito (fuente) | Qué dice hoy | Estado | Cambio sugerido |
|---|---|---|---|
| La salud es dato sensible (arts. 4 y 25.c). Pide consentimiento explícito con fines claros (art. 26.a). Antes de pedirlo hay que informar fines, conservación, protección y consecuencias (RGLOPDP art. 5) | Casilla aparte: «Es un dato de salud: autorizo usarlo solo para preparar este pedido. Se elimina 90 días después de cerrarlo.» | Cumple en lo esencial | Agregar quién lo ve (la cocina y el personal del pedido) y qué pasa si no se da (la cocina no lo sabrá) |
| Alergias guardadas en la cuenta, por 24 meses | Hoy el módulo está apagado | No aplica hoy | Si se enciende, la política debe contarlo antes |
| Anonimizar o seudonimizar los datos de salud «siempre que sea posible» (art. 31.2) | — | Dudoso | Pregunta 7 |

### 2.3 Servidores en Estados Unidos

| Requisito (fuente) | Qué dice hoy | Estado | Cambio sugerido |
|---|---|---|---|
| «El encargo de tratamiento no constituye una transferencia ni comunicación» (Res. 2026-0004-R, art. 23; LOPDP art. 34) | «Proveedores… por encargo: Supabase (… Estados Unidos, región us-east-1) y Vercel (alojamiento de la web)» | **Cumple** | Agregar «en Estados Unidos» a Vercel |
| Contrato escrito con el encargado: solo instrucciones del responsable, con siete contenidos mínimos y con la subcontratación por escrito (LOPDP art. 34; RGLOPDP arts. 41 y 45) | No es un texto de la web | Dudoso | Pregunta 1: hoy son los acuerdos estándar de Supabase y Vercel, aceptados en línea |

### 2.4 Deberes internos: registro de tratamientos, solicitudes, menores y brechas

| Requisito (fuente) | Qué hay hoy | Estado | Cambio sugerido |
|---|---|---|---|
| Registro de actividades de tratamiento, también con menos de 100 trabajadores si el tratamiento no es ocasional o incluye datos sensibles (RGLOPDP art. 39) | Un borrador interno | Falta | Parece obligatorio por las alergias (pregunta 5) |
| Registrar las solicitudes de derechos y pedir aclaración una sola vez, en 5 días (RGLOPDP arts. 14 y 15). El titular demuestra que es él (arts. 12 y 13) | Sin cuenta, se pide el código del pedido y el teléfono | Dudoso | Pregunta 15 |
| Menores: desde los 15 años pueden consentir; antes, con su representante (RGLOPDP art. 19) | Servicio solo para mayores de 18, con casilla «Declaro tener 18 años o más» | Cumple | — |
| Brechas de seguridad: avisar a la Superintendencia, al organismo de control competente y al CSIRT en 5 días (art. 43, reformado el 22 de mayo de 2026), y al titular en 3 días (art. 46) | El plan interno todavía nombra a ARCOTEL | Desactualizado | Corregir el plan interno; la política no necesita describirlo |
| Registro nacional de protección de datos (LOPDP arts. 47.12 y 51) | — | Pendiente | La Superintendencia tiene 12 meses para abrir el portal (Res. 2026-0004-R, disposición transitoria cuarta) |

### 2.5 Defensa del consumidor y comercio electrónico

| Requisito (fuente) | Qué dice hoy | Estado | Cambio sugerido |
|---|---|---|---|
| El precio al público incluye impuestos y recargos (LODC art. 9). El valor final se conoce antes de cerrar la compra (art. 19) | «Los precios… vigentes al momento del pedido; el total lo calcula el restaurante al registrarlo» | Dudoso | Decir que el precio de la carta es el final y que en el local puede sumarse el servicio, que se ve antes de confirmar (redacción 3.8) |
| Valor del envío antes de cerrar la compra (LODC art. 19) | Si la web no puede calcularlo: «se acuerda por WhatsApp al despachar» | Dudoso | Que el cliente pueda rechazarlo y cancelar sin costo, o publicar las tarifas (redacción 3.9 y pregunta 10) |
| Información veraz y completa (LODC arts. 4.4 y 17). Informar «todos los requisitos, condiciones y restricciones» (LCE art. 50) | Pagos: «efectivo en el local o transferencia». Reservas: «se confirman por WhatsApp» | No coincide con lo que hace el sistema | Las formas de pago por tipo de pedido (también la tarjeta en el local), el horario y que la reserva se asegura con el anticipo verificado (redacción 3.14) |
| **Anticipo de reservas** (LODC arts. 4.4, 17, 41 y 43; LCE art. 50) | Nada | **Falta** | Publicar el monto, el plazo para pagarlo, las 48 horas, qué pasa si no llega y cómo y cuándo se devuelve, y mostrarlo antes de pagar (redacción 3.10 y pregunta 8) |
| Devolución en ventas por internet o a domicilio: 3 días, «siempre y cuando lo permita su naturaleza» (LODC arts. 2 y 45), con la interpretación más favorable al consumidor (art. 1) | Los términos y la pantalla de pago dicen cosas distintas | Dudoso | Un solo texto, con el medio y el plazo de la devolución (redacción 3.11 y pregunta 9) |
| Entregar el comprobante de venta (LODC art. 21) | «La factura la emite el restaurante por sus canales oficiales…; la web solo recoge los datos» | Dudoso | Decir que toda venta lleva comprobante y cómo llega |
| Registro de reclamos con nombre, cédula, contacto, motivo y fecha, y constancia si se pide (LODC art. 4.12; reglamento art. 5). La Defensoría del Pueblo atiende reclamos (LODC art. 81) | No hay sección | **Falta** | Una sección de reclamos (redacción 3.12) |
| Contrato de adhesión claro, en castellano, sin remitir a textos no entregados (LODC arts. 41 y 42) | Claro; prevalece el español | Cumple, salvo la «política de reservas» | Ver «Anticipo de reservas» |
| Cláusulas nulas (LODC art. 43.1, 43.3 y 43.5) | «Eres responsable de tu contraseña y de lo que se haga con ella»; «no podemos garantizar la ausencia total de trazas» | Dudoso, riesgo bajo | Pregunta 7 |
| En contratos con consumidores manda el domicilio del consumidor (LCE art. 47) | Sin cláusula de domicilio | Cumple | Si se agrega una, no puede fijar otro |
| Antes de entregar documentos por medios electrónicos, informar del derecho a recibirlos en papel y a objetar (LCE art. 49) | Nada | Dudoso | Pregunta 13 |

### 2.6 Venta de alcohol a menores

| Requisito (fuente) | Qué dice hoy | Estado | Cambio sugerido |
|---|---|---|---|
| Vender u ofrecer alcohol a menores es contravención de cuarta clase (COIP art. 396.2). Prohibida la venta a menores de 18 (reglamento de la LODC, art. 54) | «Únicamente a mayores de 18 años». Al agregar una bebida: «Confirmo que tengo 18 años o más. La venta de alcohol a menores está prohibida.» | Cumple | — |
| Avisos visibles en los puntos de venta (reglamento de la LODC, art. 54) | El aviso sale solo al agregar la bebida | Dudoso | «Venta prohibida a menores de 18 años» junto a cada bebida (pregunta 12) |
| Verificar la edad y, si hay duda, exigir cédula o licencia (art. 54) | «Podemos solicitar un documento al entregar» | Dudoso | «Te pediremos» y no entregar la bebida si no se muestra (redacción 3.13) |

### 2.7 Comprobantes del SRI (RIMPE negocio popular)

| Requisito (fuente) | Qué dice hoy | Estado | Cambio sugerido |
|---|---|---|---|
| El negocio popular emite notas de venta o facturas electrónicas, a su elección, con la leyenda «Negocio Popular – Régimen RIMPE» (SRI; LRTI art. 97.7 c) | Opciones «Factura» y «Consumidor final» | Cumple: el negocio emite facturas electrónicas | — |
| IVA: el negocio popular no cobra ni declara IVA (SRI, página del RIMPE) | Nada | Cumple | Escribir «precio final», no «incluye IVA» |
| Conservar los comprobantes 7 años (Reglamento de Comprobantes de Venta, art. 41) | 7 años | Cumple | — |

### 2.8 Cookies y almacenamiento en el navegador

No se encontró una norma ecuatoriana específica sobre cookies. Rige la LOPDP en general: lealtad y transparencia (art. 10) y el deber de informar (art. 12).

**Lo que guarda la web en el navegador del cliente.** Se revisó en el programa:
- **Cookies:** el idioma y la sesión de la cuenta.
- **Almacenamiento local:**
  - tema y carrito;
  - el borrador del pedido, hasta 12 horas: nombre, teléfono, dirección, notas, alergias con su autorización y punto del mapa;
  - los pedidos que se siguen y la versión de los términos que se aceptó.
- **No hay analítica ni publicidad:** no se carga ningún programa de terceros.
- **El mapa de entregas** se descarga de OpenFreeMap.

| Requisito | Qué dice hoy | Estado | Cambio sugerido |
|---|---|---|---|
| Informar qué se guarda y para qué (arts. 10 y 12) | Idioma, sesión, tema, carrito y códigos de pedidos; «no hay cookies de publicidad ni de seguimiento» (es cierto) | Cumple en lo esencial | Agregar el borrador del pedido (tiene datos personales y de salud), la versión aceptada y OpenFreeMap (redacción 3.7) |

## 3. Redacción propuesta

Los corchetes [ ] los completa el dueño con los datos reales.

1. **Responsable** (LOPDP art. 12.8): «Responsable: [nombres y apellidos del titular, como constan en el RUC], nombre comercial El Ojo del Amo. RUC: [ ]. Dirección: [ ]. Teléfono: [ ]. Correo: [correo de privacidad].»
2. **Cómo ejercer los derechos** (arts. 13 a 16 y 12.16): «Escríbenos por WhatsApp o a [correo] con tu nombre y, si pediste sin cuenta, el código del pedido y el teléfono con el que lo hiciste. Te respondemos en un máximo de 15 días. Si no te respondemos o no estás de acuerdo, puedes reclamar sin costo ante la Superintendencia de Protección de Datos Personales (trámite «Atención de solicitudes de titulares de datos personales», en gob.ec).»
3. **Derechos** (art. 12.14): «Puedes acceder a tus datos, rectificarlos y actualizarlos, eliminarlos, oponerte a su tratamiento, pedir que lo suspendamos, pedir su portabilidad, retirar tu consentimiento y no ser objeto de decisiones basadas solo en procesos automatizados.»
4. **Destinatarios** (art. 12.10): «Los datos de la factura se envían al Servicio de Rentas Internas (SRI), porque la ley tributaria lo exige.» Y en la lista de proveedores: «Vercel (alojamiento de la web, en Estados Unidos)».
5. **Conservación** (art. 12.4): «Datos de contacto del pedido: 90 días desde que hiciste el pedido. El punto del mapa, también a los 90 días.»
6. **Consecuencias** (art. 12.11 y 12.12): «Sin tu nombre y tu teléfono no podemos tomar el pedido. Sin cédula o RUC, el comprobante sale a consumidor final cuando el monto lo permite. Si la dirección está mal, puede que no podamos entregar.»
7. **Navegador** (art. 12): «Mientras haces un pedido, tu navegador guarda un borrador hasta 12 horas, para que no lo pierdas: tus datos de contacto, la dirección y, si las escribiste, tus alergias. Se borra al enviar el pedido o al vaciarlo. Si usas el mapa de entregas, tu navegador lo descarga de OpenFreeMap, que recibe tu dirección IP y la zona que miras.»
8. **Precios** (LODC arts. 9 y 19): «Los precios de la carta están en dólares y son el valor final de cada plato. En el local puede sumarse el [x] % de servicio, que ves antes de confirmar.»
9. **Envío sin mapa** (LODC art. 19): «Si la web no te muestra el costo del envío, te lo decimos por WhatsApp antes de despachar. Si no lo aceptas, cancelamos sin costo y te devolvemos lo pagado.»
10. **Reservas y anticipo** (LODC arts. 4.4, 17 y 41; LCE art. 50): «Tu reserva queda asegurada cuando verificamos tu anticipo por transferencia (todo o la mitad de lo pedido). Si el comprobante no llega antes de la hora límite, la reserva se anula sola. Si cancelas con al menos 48 horas de anticipación, te devolvemos todo. Con menos de 48 horas, o si no llegas, no se devuelve, salvo que la causa sea nuestra. Te devolvemos en efectivo o por transferencia en un máximo de [x] días.» Este texto también va en la pantalla donde se paga el anticipo.
11. **Cancelaciones** (LODC arts. 1 y 45). El mismo texto en los términos y en la pantalla de pago: «Mientras la cocina no empiece tu pedido, puedes cancelarlo por WhatsApp y, si ya pagaste, te devolvemos todo. Cuando la cocina ya empezó, no se cancela ni se devuelve, salvo que el error sea nuestro. Si cancelamos nosotros, te devolvemos todo en un máximo de [x] días.»
12. **Reclamos** (LODC art. 4.12; reglamento art. 5; LODC art. 81): «Si algo no salió bien, escríbenos por WhatsApp o a [correo] con el código de tu pedido. Registramos tu reclamo y, si lo pides, te damos una constancia. También puedes acudir a la Defensoría del Pueblo.»
13. **Alcohol** (reglamento de la LODC, art. 54; COIP art. 396.2): «Venta prohibida a menores de 18 años. Si hay duda sobre la edad de quien recibe o retira, pediremos su cédula o licencia de conducir. Si no la muestra o es menor de edad, no entregamos la bebida.» Y el aviso junto a cada bebida de la carta.
14. **Pagos y reservas** (LODC art. 4.4): cambiar «Las reservas se confirman por WhatsApp» por «Tu reserva queda asegurada cuando verificamos tu anticipo; lo ves en el seguimiento». Y listar las formas de pago: efectivo al retirar en el local, tarjeta con datáfono en el local y transferencia con comprobante. No hay pago contra entrega.

## 4. Preguntas para el abogado

| # | Pregunta | Respuesta |
|---:|---|---|
| 1 | ¿Los acuerdos de tratamiento de datos de Supabase y Vercel, aceptados en línea, cumplen el art. 34 de la LOPDP y los arts. 41 y 45 del RGLOPDP? ¿Hace falta un anexo propio? | |
| 2 | Con el art. 23 de la Res. 2026-0004-R, ¿se confirma que no hay transferencia internacional? ¿Hace falta algún paso ante la Superintendencia? | |
| 3 | WhatsApp: ¿es un encargado, un tercero o un canal que elige el cliente? ¿Basta con «aplica la política de ese servicio»? | |
| 4 | ¿Debe designarse un delegado de protección de datos (art. 48)? El titular es persona natural. | |
| 5 | ¿Son obligatorios el registro de actividades de tratamiento (RGLOPDP art. 39) y la inscripción en el registro nacional (art. 51)? ¿Desde cuándo? | |
| 6 | Base legal de la cuenta: ¿consentimiento o ejecución del contrato? ¿Sirve una sola casilla que junta la edad, la privacidad y los términos como consentimiento «específico» (art. 8)? | |
| 7 | ¿Basta la casilla de alergias como consentimiento explícito (art. 26.a; RGLOPDP art. 5)? ¿Se aplica a un restaurante el art. 31.2? ¿Valen las frases de las trazas y de la contraseña frente al art. 43 de la LODC? | |
| 8 | ¿Es válida la retención del anticipo si el cliente no llega (LODC art. 43)? ¿Cómo debe aceptarse antes de pagar (art. 41)? | |
| 9 | ¿El derecho de devolución del art. 45 de la LODC alcanza a la comida preparada? | |
| 10 | ¿Cumple el art. 19 de la LODC un envío cuyo costo se acuerda por WhatsApp después de hacer el pedido? | |
| 11 | ¿Basta con mostrar el recargo de servicio antes de confirmar (LODC art. 9)? | |
| 12 | ¿La web cuenta como «punto de venta» para el aviso de alcohol? ¿Qué pasa con el pago si no se entrega la bebida? ¿Hay reglas municipales o de horario para entregar alcohol a domicilio en Quito? | |
| 13 | ¿Qué forma debe tener el consentimiento para entregar la factura por correo (LCE art. 49)? | |
| 14 | Los «15 días» de la LOPDP, ¿son días corridos o hábiles? | |
| 15 | ¿Basta el código del pedido más el teléfono para que un cliente sin cuenta demuestre que es el titular (RGLOPDP arts. 12 y 13)? | |
| 16 | Cuando cambia la versión de los textos, el sistema pide a cada cliente que vuelva a aceptarla. ¿Es necesario o basta con avisar? | |

## 5. Lo que no se pudo verificar

- Reformas de la LODC posteriores al 13 de octubre de 2011 (la copia oficial leída llega hasta ahí) y la vigencia actual del art. 54 de su reglamento.
- Los textos oficiales de las resoluciones SPDP-SPD-2025-0028-R (delegado), 2026-0040-R (brechas) y 2026-0005-R (gran escala).
- Si la Superintendencia declaró algún país con nivel adecuado de protección.
- Otras reformas de la LOPDP en 2026, aparte de la del art. 43.
- Reformas del COIP posteriores al 4 de abril de 2024.
- El monto máximo de una venta a consumidor final para un negocio popular. El sistema usa 50 USD; una fuente no oficial dice 200 USD. Lo confirma el contador.
- Las reglas municipales sobre alcohol y las obligaciones de ARCSA o del MSP sobre alérgenos.

## 6. Fuentes consultadas

Todas se consultaron el 5 de noviembre de 2026.

| Norma | Publicación | Copia leída |
|---|---|---|
| Ley Orgánica de Protección de Datos Personales (LOPDP) | R. O. 5.º Supl. 459, 26-may-2021 | gob.ec (texto anterior a la reforma de 2026) |
| Reforma del art. 43 de la LOPDP (Ley de Ciberseguridad, art. 14) | R. O. 5.º Supl. 290, 22-may-2026 | Registro Oficial, en esacc.corteconstitucional.gob.ec |
| Reglamento General de la LOPDP (RGLOPDP), D. E. 904 | R. O. 3.er Supl. 435, 13-nov-2023 | gob.ec |
| Resolución SPDP-SPD-2026-0004-R (transferencias) | R. O. 3.er Supl. 225, 13-feb-2026 | Registro Oficial, en esacc.corteconstitucional.gob.ec |
| Trámites de la Superintendencia (solicitudes de titulares y registro del delegado) | — | gob.ec/spdp/tramites |
| Ley Orgánica de Defensa del Consumidor (LODC) | R. O. Supl. 116, 10-jul-2000 | gob.ec (última modificación: 13-oct-2011) |
| Reglamento General de la LODC, D. E. 1314 | R. O. 287, 19-mar-2001; art. 54 reformado en el R. O. 344, 11-jun-2001 | quito.gob.ec (copia de 2013) |
| Ley de Comercio Electrónico, Firmas y Mensajes de Datos (LCE) | R. O. Supl. 557, 17-abr-2002 | arcotel.gob.ec (última modificación: 7-feb-2023) |
| Código Orgánico Integral Penal (COIP) | R. O. Supl. 180, 10-feb-2014 | lotaip.bomberosquito.gob.ec (última modificación: 4-abr-2024) |
| SRI, página del RIMPE | — | sri.gob.ec/rimpe |
| Reglamento de Comprobantes de Venta, D. E. 430 | R. O. 247, 30-jul-2010 | gob.ec (última modificación: 9-ene-2017) |
| Proyecto de reforma de la LODC | Presentado el 7-ene-2026; no aprobado | asambleanacional.gob.ec |


## 7. Dictamen y firma

Revisé los textos de los anexos A y B y las observaciones de este documento.

| Dictamen | Marque una |
|---|---|
| **Aprobado:** los textos pueden publicarse como están | ☐ |
| **Aprobado con cambios:** pueden publicarse con los cambios que indico abajo | ☐ |
| **No aprobado:** no deben publicarse hasta corregir lo que indico abajo | ☐ |

**Cambios de la sección 3 que aprueba** (marque los números): ☐ 1 ☐ 2 ☐ 3 ☐ 4 ☐ 5 ☐ 6 ☐ 7 ☐ 8 ☐ 9 ☐ 10 ☐ 11 ☐ 12 ☐ 13 ☐ 14

**Observaciones:**

| |
|---|
|   |
|   |
|   |
|   |
|   |
|   |

| Para completar | Escriba aquí |
|---|---|
| Nombres y apellidos | |
| Matrícula del Foro de Abogados | |
| Correo o teléfono | |
| Fecha | |
| Lugar | Quito |
| **Firma** |   |


## Anexo A · Términos del servicio (texto publicado)

### Términos del servicio

Versión del 4 de noviembre de 2026

Estas son las condiciones para hacer pedidos y reservas en línea con El Ojo del Amo. Al hacer un pedido aceptas estos términos y la política de privacidad.

#### El servicio

El Ojo del Amo ofrece pedidos en línea para comer en el restaurante, para llevar, a domicilio y reservas de mesa. El pedido se confirma cuando el restaurante lo recibe y lo pasa a cocina; puedes seguir su estado desde el enlace de seguimiento.

#### Precios y pago

Los precios se muestran en dólares de los Estados Unidos y son los vigentes al momento del pedido; el total lo calcula el restaurante al registrarlo.

Puedes pagar en efectivo en el local o por transferencia bancaria subiendo el comprobante: el pedido queda en verificación hasta que confirmemos el depósito. El pago con tarjeta en la web aún no está disponible.

#### Entregas a domicilio

Si la web te muestra el costo del envío, se calcula por la distancia y se suma al total antes de que confirmes el pedido. Si no lo muestra, el costo de envío no está incluido en el total de la web: se acuerda por WhatsApp al despachar, según la distancia.

La dirección y la referencia que escribes deben ser correctas; si no podemos ubicarte, te contactaremos al teléfono del pedido.

#### Reservas

Las reservas se confirman por WhatsApp. Si pides platos por adelantado, se preparan para la hora reservada. Avísanos con anticipación si no podrás asistir.

#### Cancelaciones y cambios

Para cancelar o modificar un pedido contáctanos cuanto antes por WhatsApp; si la cocina ya empezó a prepararlo, puede que no sea posible cancelarlo. Si pagaste por transferencia y la cancelación es nuestra, te devolvemos el valor.

#### Factura

Si eliges Factura, te pedimos cédula o RUC, correo y dirección. La factura la emite el restaurante por sus canales oficiales con esos datos; la web solo los recoge.

#### Bebidas alcohólicas

Vendemos bebidas alcohólicas únicamente a mayores de 18 años, conforme a la ley ecuatoriana. Te pediremos confirmarlo al agregarlas y podemos solicitar un documento al entregar.

#### Tu cuenta

Crear una cuenta es opcional. Eres responsable de tu contraseña y de lo que se haga con ella; puedes eliminar la cuenta en cualquier momento desde Mi cuenta.

#### Alérgenos

La carta indica los alérgenos declarados de cada plato según la información del restaurante. Si tienes una alergia, indícala en el campo correspondiente del pedido: la cocina la tendrá en cuenta, pero no podemos garantizar la ausencia total de trazas.

#### Cambios

Estos términos son la versión del 4 de noviembre de 2026. Los cambios se publican en esta página.

#### Responsable del tratamientoResponsableEl Ojo del AmoDirecciónFrancisco del Campo Oe3-189 y Miguel Muñoz, Carcelén Alto, Quito, EcuadorTeléfono+593 98 620 4760096 752 4227WhatsApp+593 98 620 4760

Para ejercer tus derechos escríbenos por WhatsApp o por correo con tu nombre y, si pediste sin cuenta, el código del pedido y el teléfono con el que lo hiciste. Te respondemos lo antes posible y dentro de los plazos que fija la ley.

Ver la política de privacidad

## Anexo B · Política de privacidad (texto publicado)

### Política de privacidad

Versión del 4 de noviembre de 2026

Esta política explica qué datos personales recoge El Ojo del Amo cuando usas esta web, para qué, cuánto tiempo los guarda y cómo ejercer tus derechos según la Ley Orgánica de Protección de Datos Personales del Ecuador.

#### Quién es responsable

El Ojo del Amo es el responsable del tratamiento de los datos que entregas al usar esta web. Sus datos de contacto están al final de esta página.

#### Qué datos recogemos y para qué

Para preparar y entregar un pedido: tu nombre, tu teléfono y, si es a domicilio, la dirección y una referencia. Base legal: la ejecución del pedido que nos solicitas.

Para emitir una factura: cédula o RUC, correo y dirección. Base legal: la obligación tributaria del restaurante.

Para una cuenta: correo, nombre, teléfono y, si la agregas, cédula. Base legal: tu consentimiento, que puedes retirar eliminando la cuenta.

Para verificar un pago por transferencia: la captura del comprobante que subes. Base legal: la ejecución del pedido.

Alergias alimentarias: son un dato de salud. Solo las guardamos si las escribes en el campo específico y marcas la autorización, y se usan únicamente para preparar ese pedido.

No usamos tus datos para publicidad, no los vendemos y no tomamos decisiones automatizadas sobre ti.

#### Cuánto tiempo los conservamos

Datos de contacto del pedido (teléfono, dirección, notas, alergias y comprobante): 90 días después de entregarlo o cancelarlo. Luego se retiran del pedido y el comprobante se borra.

Datos de facturación: 7 años, por la normativa tributaria ecuatoriana.

Montos, fechas y estados de los pedidos se conservan sin tus datos personales, para la contabilidad del restaurante.

Los datos de tu cuenta se conservan mientras la mantengas abierta.

#### Quién puede ver tus datos

El personal del restaurante que prepara y entrega los pedidos, y quien administra el sistema.

Proveedores que nos prestan infraestructura por encargo: Supabase (base de datos y archivos, servidores en Estados Unidos, región us-east-1) y Vercel (alojamiento de la web).

Si te contactamos por WhatsApp, aplica además la política de privacidad de ese servicio.

No cedemos tus datos a terceros con otros fines.

#### Tus derechos

Puedes acceder a tus datos, rectificarlos, eliminarlos, oponerte a su tratamiento, pedir su portabilidad y retirar tu consentimiento.

Con cuenta: desde Mi cuenta puedes editar tus datos, descargar todo lo que guardamos sobre ti y eliminar la cuenta al instante.

Sin cuenta: escríbenos por los medios de contacto indicando el código del pedido y el teléfono con el que lo hiciste.

Si consideras que no atendimos tu solicitud, puedes acudir a la Superintendencia de Protección de Datos Personales.

#### Menores de edad

El servicio es para mayores de 18 años. Vendemos bebidas alcohólicas solo a mayores de edad y pedimos confirmarlo al agregarlas al pedido. Si eres menor, pide a una persona adulta que haga el pedido.

#### Cookies y datos en tu navegador

Usamos solo lo necesario para que la web funcione: una cookie con tu idioma, las cookies de sesión si inicias sesión, tu preferencia de tema, el carrito y los códigos de tus pedidos, guardados en tu propio navegador para que puedas seguirlos sin cuenta. No hay cookies de publicidad ni de seguimiento.

Si lo permites, el navegador puede mostrarte avisos cuando tu pedido avance; puedes desactivarlo en la configuración del navegador.

#### Seguridad

Los datos viajan cifrados y se guardan cifrados en reposo. El acceso está limitado por usuario con reglas en la propia base de datos, y los pedidos solo se crean por una vía controlada por el servidor.

#### Cambios en esta política

Esta es la versión del 4 de noviembre de 2026. Si cambia, te pediremos aceptar la nueva al registrarte o al hacer tu siguiente pedido.

#### Responsable del tratamientoResponsableEl Ojo del AmoDirecciónFrancisco del Campo Oe3-189 y Miguel Muñoz, Carcelén Alto, Quito, EcuadorTeléfono+593 98 620 4760096 752 4227WhatsApp+593 98 620 4760

Para ejercer tus derechos escríbenos por WhatsApp o por correo con tu nombre y, si pediste sin cuenta, el código del pedido y el teléfono con el que lo hiciste. Te respondemos lo antes posible y dentro de los plazos que fija la ley.

Ver los términos del servicio
