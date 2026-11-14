# Avisos con el teléfono bloqueado (6.9)

Hoy, mientras el cliente tiene abierta la página de su pedido, la web le
avisa cada cambio: con un sonido, una voz y una notificación. Con esto, el
teléfono le avisa **aunque esté bloqueado o con la página cerrada**.

**Está apagado.** Antes de encenderlo, la política de privacidad tiene que
contarlo (el borrador ya lo trae: `docs/32`, «Avisos con el teléfono
bloqueado»).

## Cómo encenderlo

1. **Configuración → Negocio:** escribe el **correo de privacidad** del
   negocio. Google, Apple y Mozilla lo reciben como contacto si algo falla.
2. **Configuración → Avisos → «Preparar los avisos»:** se hace una sola vez.
   Crea dos claves. La privada, con la que se firman los avisos, queda
   guardada en el servidor y ninguna pantalla la muestra; del servidor solo
   sale en los respaldos, cifrada: se abre con tu llave del respaldo. Hasta
   el 27 de octubre, las copias de antes de cada publicación quedaban sin
   cifrar en la laptop: si ya habías preparado los avisos, la privada también
   está en ellas hasta que permitas borrarlas. La pública no es secreta: con
   los avisos encendidos la recibe cada teléfono que abre el seguimiento de
   un pedido en curso, y también la ven los servicios de avisos de Google,
   Apple y Mozilla.
3. Marca **«Enviar avisos con el teléfono bloqueado»**.

Para apagarlo, desmárcalo. Los teléfonos que esperaban un aviso dejan de
recibirlos.

## Qué ve el cliente

| Teléfono | Qué pasa |
| --- | --- |
| Android, o una computadora | Toca «Avisarme cuando avance», acepta el permiso y listo |
| iPhone (iOS 16.4 o más) | Primero agrega la web a la pantalla de inicio (Compartir → Agregar a inicio) y la abre desde ahí; después, igual que en Android. La página se lo explica |

Cada aviso dice lo mismo que el aviso con la página abierta («Tu pedido: En
camino», «Tu pago fue confirmado ✔»), en el idioma de la página. Al tocarlo
se abre el pedido.

## Lo que se guarda

Solo la dirección del servicio de avisos del teléfono y sus claves, para
ese pedido. Se borran cuando el pedido termina; queda la cuenta de cuántos
avisos se mandaron.
