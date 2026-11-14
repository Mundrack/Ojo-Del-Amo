# Acta de revisión · 22 de octubre de 2026

**Tipo:** retroactiva. Se redactó el 27-oct desde la bitácora del 22-oct
(`docs/dueno/bitacora.md`: «Mañana (10:30–11:30)» y «Mediodía
(11:30–13:30)») y desde `docs/41`. No agrega nada que esas fuentes no digan.

| Campo | Valor |
| --- | --- |
| Fecha y hora | 22-oct-2026, de 10:30 a 13:30 (hora de Quito) |
| Dónde | La copia local en la PC del dueño (`http://localhost:3000`), con su base local. Producción no se tocó |
| Quién revisó | El dueño del producto (Mateo, por el restaurante) |
| Qué se revisó | El pedido guiado de la web (6.1 A), las reservas por cuentas (6.1 B) y la «Nueva orden» guiada del panel (6.1 C), terminados la madrugada del 22-oct con su `ci:local` en verde: 36 suites SQL, 2 372 verificaciones del esquema y 230 de 231 pruebas de punta a punta (la que faltaba se arregló esa misma madrugada) |
| Versión | Rama `fase/pedido-guiado`, hasta el commit `36efc01` |

## Lo que se encontró

| # | Hallazgo | Qué se hizo | Registro |
| --- | --- | --- | --- |
| 1 | En la copia local, la reserva con comprobante fallaba con «El comprobante no tiene una dirección válida»: la base esperaba la dirección de las fotos de producción | Se ajustó solo la copia local; producción no cambia | F-71 |
| 2 | Una prueba automática le dejaba al «Rack de Cordero» una foto de prueba de 1 píxel | La prueba deja el plato como estaba | F-72 (`a684832`) |
| 3 | Seis pruebas automáticas apagaban módulos que el dueño había encendido, como el mapa | Las pruebas dejan los módulos como estaban | F-73 (`98bb2ee`) |

## Lo que el dueño pidió o decidió al revisar

| # | Pedido o decisión | Qué se hizo ese día | Commit |
| --- | --- | --- | --- |
| 1 | Dividir la cuenta al llegar: agregar cuentas (hasta 20), cambiarles el nombre y pasar un plato o algunas porciones de una cuenta a otra | Hecho. Lo que el anticipo ya pagó va con el plato | `b8e90f8` |
| 2 | Las reservas en Órdenes, con borde dorado, titilan recién a su hora | Hecho | `b8e90f8` |
| 3 | El domicilio de la web lo lleva el local abierto más cercano al punto del mapa, y la tarifa se mide desde él | Hecho | `27cef17` |
| 4 | Probar el cambio de régimen tributario, que pide la clave y el código de una app autenticadora registrada hace más de 24 horas | Su app se registró en la base local para que pudiera probarlo desde el 23-oct a las 11:37 | Bitácora del 22-oct |
| 5 | Probar las facturas con el ambiente de pruebas del SRI desde su PC | Hecho: la PC manda solo al ambiente de pruebas, nunca al de producción, y los correos caen en un buzón local | `520dc8d` |

## Resultado

Revisión con cambios pedidos. Los cambios se hicieron el mismo día y quedaron
en local, sin publicar. **La aceptación formal de lo revisado queda para la
revisión final antes de la Publicación 1.**

**Conformidad del dueño:** pendiente de firma.

Nombre: ______________________ Fecha: ____________
