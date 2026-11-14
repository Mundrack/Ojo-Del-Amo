# Facturación · Manual del dueño

Las facturas electrónicas al SRI: lo que salió, lo que falta y lo que hay
que corregir. Está en **Gerencia → Facturación**; los datos del emisor, la
firma y el paso a producción, en Configuración → Facturación.

![Gerencia → Facturación, con sus grupos y filtros](capturas/facturacion.jpg)

## Lo que ves

- **El color dice qué tan urgente es:** azul, en curso; ámbar, requiere
  atención; rojo, urgente.
- **Los grupos:** Por enviar, Esperan autorización, Autorizadas, Devueltas o
  no autorizadas, **Ventas sin comprobante** y Notas de crédito por revisar,
  cada uno con su número.
- **Los filtros:** desde y hasta, buscar por número o comprador, y el
  ambiente (pruebas, producción o los dos).
- **Cada comprobante:** su número, estado y ambiente, el próximo intento, sus
  intentos con el SRI (al cobrar, reloj automático, a mano o reintento), el
  RIDE y el XML. Una autorizada dice **cuándo la autorizó el SRI y su número
  de autorización** (los 49 dígitos se seleccionan enteros con un clic o, en
  el teléfono, manteniendo el dedo encima, para copiarlos); una devuelta o no
  autorizada, la primera vez que el SRI la rechazó (desde ahí corren las 24
  horas), junto al plazo. Si la reenviaste y la volvió a rechazar, esa
  respuesta está en sus intentos.

## Lo que haces

1. **Casi nada:** al cobrar sale la factura, y el reloj manda lo que falta al
   SRI cada minuto.
2. **«Confirmar envío al SRI»** envía ahora lo que falta. No es una
   aprobación: el SRI autoriza cada comprobante.
3. **Una devuelta o no autorizada:** lee el mensaje del SRI en sus intentos,
   corrige la causa y pulsa **«Reintentar»**. Hay 24 horas: la pantalla dice
   hasta cuándo, y se pone roja cuando faltan menos de 6. Ojo: cada factura
   guarda los datos del emisor de cuando se preparó, así que corregirlos en
   Configuración → Facturación no cambia esa factura: «Reintentar» la manda
   igual. Si el SRI no la aceptará aunque la reenvíes (un dato mal escrito,
   por ejemplo), en producción pulsa **«Emitir de nuevo»** con el motivo:
   esa queda «Reemplazada» y sale otra para el mismo pedido, con los datos de
   ahora y el siguiente número. En pruebas no existe «Emitir de nuevo»: una
   factura de prueba solo se puede borrar (el dueño).
4. **Ventas sin comprobante:** **«Emitir comprobante»**, o **«Descartar»**
   solo si ya se facturó por otro lado (por ejemplo, a mano); queda quién la
   descartó y por qué.
5. **Notas de crédito por revisar:** un pedido facturado se canceló o se
   reembolsó, le quitaste un plato o le corregiste la forma de pago
   («Forma de pago corregida»: la factura nueva ya salió y esta nota anula
   la anterior por el total; emítela ese mismo día). Revisa el motivo y
   **«Emitir y enviar»**: la nota sale al SRI y le llega al cliente. Cada una dice
   cuándo se canceló, se reembolsó o se quitó el plato, cuándo se emitió la
   factura y cuándo la autorizó el SRI, con sus intentos. Si la factura fue
   a consumidor final no hay nada que emitir: **«Entendido»** solo quita
   esa solicitud de la lista, y queda guardado quién la quitó y cuándo.

## Qué hacer si…

| Aviso | Qué hacer |
| --- | --- |
| «Se paró: el SRI no respondió o no hay firma vigente. Queda en la cola y el reloj reintenta.» | Nada si el SRI está caído. Si la firma venció, carga la nueva en Configuración → Facturación |
| «La función de envío no está publicada en este proyecto.» | Llama al técnico: falta publicar la función que envía al SRI |
| Una factura dice **«Preparada»** | Todavía no salió: **«Enviar al SRI»** la manda ya |
| En Configuración → Automatizaciones, «Envío de facturas al SRI (respaldo)» dice en ámbar «Esta tarea no hace nada en esta base: al despertador le falta su dirección o su clave en Vault…» | En la base de pruebas es normal: manda las facturas a mano con **«Confirmar envío al SRI»** en Gerencia → Facturación. En producción, llama al técnico: faltan cargar esas dos claves |
| «Una factura a consumidor final no admite nota de crédito desde 2026 (SRI).» | Es la ley: lo devuelto a consumidor final queda como pérdida |

**El correo de la factura:** del cliente solo hace falta su correo (lo
escribes en «Factura con datos» al cobrar, o lo pone él en la web). Lo que se
configura una sola vez es el correo desde el que salen: Configuración →
Integraciones → Correo de salida (tu Gmail con una contraseña de aplicación,
o un dominio propio). Sin eso, en producción la factura se autoriza igual
pero el correo no sale, y la factura lo dice («sin proveedor de correo»). A
consumidor final no se manda correo. Si en Configuración → Facturación pones
la copia a tu correo, te llega una copia oculta de cada una.

**Hoy todo sale en el ambiente de pruebas.** El paso a producción se hace
una sola vez, en Configuración → Facturación («Pasar a producción»), con la
lista de chequeo y el visto bueno del contador. Lo de pruebas no vale ante el
SRI: cada factura de prueba se borra sola, con sus archivos, pasado el plazo
del contacto de un pedido (Configuración → Datos, 90 días); las de producción
se guardan 7 años, como pide la ley.

**El 10 % de servicio** (Configuración → Facturación, hoy en 0): si lo
enciendes, se suma solo a los pedidos en el local (en mesa y reservas),
sobre el precio sin IVA; para llevar y a domicilio no lo pagan. La web lo
avisa antes de pedir, la tarjeta del pedido lo muestra como «Servicio», la
factura lo lleva como propina y en los libros queda «por distribuir al
personal» (no es venta). Antes de encenderlo, confirma con el contador si
tu categoría lo permite.

## Más detalle

- [Recorrido con datos de prueba](../guias/recorrido-con-datos-de-prueba.md) (§4, el SRI) · [Órdenes](ordenes.md) (el cobro y quitar un plato)
