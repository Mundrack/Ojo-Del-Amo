# Configuración · Manual del dueño

Los datos del negocio, los pagos y los plazos de conservación viven aquí, no
en el código. Las pestañas están en cuatro grupos; cada valor lo valida la
base, y debajo de cada campo dice entre qué valores puede ir.

![Configuración → Operación: la sugerencia de preparación y las reservas (la captura es de antes de la tarjeta «Compra sugerida»)](capturas/configuracion-operacion.jpg)

## Las pestañas

| Grupo | Pestaña | Qué hay |
| --- | --- | --- |
| El negocio | **Negocio** | La razón social, el RUC y el nombre comercial; el contacto, las redes, la ubicación en el mapa y el horario de atención. La razón social va tal como consta en el RUC (si eres persona natural, tus apellidos y nombres; el campo lo dice debajo): sale como «Responsable» en la política de privacidad y en los términos, y si la dejas vacía sale el nombre comercial. El horario manda en los pedidos de la web (ver «El horario de atención y los pedidos de la web», abajo), y «Cerrar en los feriados» está al final |
| | **Operación** | La sugerencia de preparación (cuántas semanas mira y qué percentil usa), desde cuántas personas una reserva es grande y los días de la compra sugerida (cuánto tarda en llegar lo que compras y el margen; los usa Marketing → Compras) |
| | **Envíos** | Los motorizados de confianza, el mensaje y el plazo, y la tarifa de envío por distancia (con el mapa apagado o sin tarifas, la web le dice al cliente que el envío no está incluido y se acuerda por WhatsApp; los términos del servicio dicen los dos casos) |
| Cobros y facturas | **Pagos** | Los datos para transferencias y las formas de pago de la web |
| | **Facturación** | El emisor y el ambiente en que está (pruebas o producción; si su nombre comercial no es el de **Negocio**, el formulario lo avisa: en la factura sale el del emisor; contribuyente especial y agente de retención solo si el SRI te designó con una resolución), la firma electrónica, los puntos de emisión con sus números de pruebas y de producción, las tarifas de IVA por fecha, la carta en la factura, el correo remitente y la copia de cada factura a tu correo, el enlace a las facturas (Gerencia → Facturación) y el paso a producción |
| Clientes | **Marketing** | El perfil de marca con el que escribe la IA (voz, público, nicho, pilares, lo que nunca se dice, metas, redes en las que publicas y platos insignia de la carta), el programa de clientes frecuentes y el mínimo de personas para mostrar un número agregado |
| | **Datos y retención** | Los plazos de conservación (los años de facturación no bajan de 7: la ley pide guardar las facturas 7 años), la versión de la política de privacidad, la última corrida de la conservación y las alergias en la cuenta del cliente |
| | **Avisos** | Los avisos del pedido en la web y los avisos con el teléfono bloqueado |
| Sistema | **Módulos** | Encender o apagar cada módulo |
| | **Seguridad** | La app autenticadora (el segundo paso al entrar) y exigir el código a todo administrador |
| | **Idiomas** | Los idiomas de la web y la traducción en el servidor con IA |
| | **Integraciones** | El correo de salida, PayPhone, YouTube e Instagram |
| | **IA** | Las claves de la IA (cifradas), sus topes de gasto, cuánto se lleva gastado y sus últimos frenos |
| | **Automatizaciones** | Las tareas que corren solas (el envío al SRI de respaldo, la conservación mensual —el día y la hora que fijes aquí— y la del contacto cada madrugada, los asientos automáticos…) y los respaldos nocturnos; si a una le falta el despertador, lo avisa en ámbar. Bajo cada tarea, «Avisos de los últimos 7 días» con lo que no pudo hacer: los 5 más nuevos, enteros, porque dicen dónde actuar |

![Configuración → Módulos: cada módulo con su interruptor](capturas/configuracion-modulos.jpg)

**Módulos:** apagado, un módulo responde «módulo apagado» y la web no lo
muestra. Se encienden cuando su parte está lista (por ejemplo, Turnos de
caja, Personal y nómina, Contabilidad y Activos fijos). Con el SRI en
producción, si Facturación está apagada, cada venta cobrada queda en
Facturación → «Ventas sin comprobante» para emitirla a mano.

**Facturación:** arriba dice en qué ambiente estás (pruebas o producción).
Cada caja numera aparte sus facturas y sus notas de crédito; mientras estás
en pruebas, ahí mismo fijas sus primeros números de producción (1 si la caja
es nueva, o el siguiente si ya facturabas con otro sistema). El número no se
le pide al SRI: lo pone quien emite, y cada sistema lleva su propio
contador. Seguir desde el siguiente de otro sistema sirve solo si ese
sistema deja de facturar por ese punto; si el mismo RUC sigue facturando
con él (por ejemplo, otro negocio por el 002), la caja de la app necesita su
propio punto de emisión (por ejemplo, el 003, desde el 1), o los dos sacarían
los mismos números. Un número que ya se usó queda fijo. Si llenas «Copia oculta de cada factura a tu correo», te
llega una copia de cada factura que se manda a un cliente con correo (a
consumidor final no se manda nada). Las tarifas de IVA se eligen de una
lista (la Tabla 17 del SRI) y no se pueden cruzar; para cambiar la tarifa
general, agrega la nueva sin fecha de fin: la anterior se cierra sola el día
antes y queda en la bitácora. Si el Gobierno cambia la tarifa solo por un
tiempo, se cargan dos: la temporal sin fecha de fin, desde su primer día, y
la de siempre otra vez sin fecha de fin, desde el día siguiente a su último
día. Una general con fecha de fin no entra: dejaría días sin tarifa.

**Automatizaciones:** si una tarea dice en ámbar «Esta tarea no hace nada en
esta base: al despertador le falta su dirección o su clave en Vault…», esa
base no tiene el despertador que llama a las funciones (el envío al SRI, el
borrado de archivos vencidos, los recordatorios…) y lo pendiente espera en la
cola. El aviso sale una vez al día por tarea, solo cuando hay algo pendiente.
«Archivos vencidos» cuenta como pendiente también una captura de pago que
nadie usó en 24 horas y el archivo de una factura de prueba que ya se borró.
En tu base de pruebas es normal: las facturas se mandan a mano con
«Confirmar envío al SRI» en Gerencia → Facturación. En producción, llama al
técnico: faltan dos claves en Vault.

## El horario de atención y los pedidos de la web

Desde el 4-nov (D123), **la web recibe pedidos y reservas solo dentro del
horario de Negocio**, en hora de Quito. Lo decide el sistema, no la
pantalla: tampoco entra un pedido que alguien mande «por detrás» de la web.

- **Fuera del horario**, la carta y el pedido guiado dicen «Cerrado ahora ·
  abrimos hoy a las …». El cliente puede ver la carta y armar su pedido,
  pero no enviarlo hasta que abras.
- **Una reserva** se mira por la hora reservada, no por la hora en que se
  hace: de noche se puede reservar para mañana, pero no para una hora en
  que estás cerrado (la web lo avisa debajo de la hora).
- **Tú y tu personal** (quien puede registrar pedidos) registran siempre
  desde «Nueva orden»: la venta del cierre, el pedido que tomaron por
  teléfono o un evento. La pantalla avisa que es fuera del horario.
- **Pasada la medianoche:** si un día cierras a una hora igual o anterior a
  la de abrir, el cierre es del día siguiente (de 18:00 a 02:00). De 00:00 a
  00:00 es el día entero.
- **Cerrar en los feriados** (al final de Negocio, nace apagado): encendido,
  la web no recibe pedidos ni reservas para un feriado nacional o del cantón
  de cada sucursal (el calendario de feriados de RRHH). Apagado, el feriado
  se atiende con el horario de ese día.
- **Sin horario** (ninguna fila guardada) la web recibe a cualquier hora y
  Negocio avisa que falta.

**Para activarlo:** el sistema trae un horario de ejemplo (lunes de 18:00 a
22:00, los demás días de 12:00 a 22:00). **Antes de que se publique este
cambio, revisa tu horario real en Negocio y guárdalo**; si dejas el de
ejemplo, la web no recibirá pedidos antes de las 12:00 (los lunes, antes de
las 18:00) ni después de las 22:00. Marcar «Confirmo que este horario es el
oficial» solo lo publica en Google: el bloqueo usa el horario guardado, lo
confirmes o no.

## Los ajustes sensibles

Algunos cambios piden **tu contraseña, el código de tu app autenticadora y
el motivo**, que queda en la bitácora; la contraseña y el código valen unos
minutos:

- los plazos de conservación de los datos;
- subir un tope de gasto de la IA;
- el tope de consumidor final y el recargo de servicio;
- las tarifas de IVA, la categoría de IVA de un plato, el régimen y el
  catastro turístico;
- una automatización, y mover una sucursal a otra entidad legal;
- apagar Facturación con el SRI en producción;
- pasar la facturación a producción y quitar la firma electrónica;
- cambiar el RUC o la razón social del negocio, y lo que sale en cada
  factura (nombre comercial, matriz, contribuyente especial, agente de
  retención, código de pago con tarjeta y RUC del proveedor del sistema);
- en **Seguridad**, apagar «Exigir el código de la app para administrar»
  (encenderlo no lo pide);
- en **Marketing**, guardar un cambio del perfil de marca: la IA escribe con
  él todo lo que propone, así que una sesión robada no debe poder cambiarlo
  en silencio (si guardas sin cambios, no pide nada);
- en **Pagos**, guardar la cuenta donde te transfieren, también la primera
  vez, y cambiar su banco, su tipo, su número, su titular o su cédula. El
  correo y «Mostrar la cédula» no lo piden. La bitácora guarda la cuenta de
  antes y la de ahora sin el número completo (solo sus últimos 4 dígitos); la
  primera dice «primera cuenta».

Estos ajustes, la cuenta incluida, solo se cambian desde estas pantallas: la
base no deja escribirlos por otro lado, ni siquiera con tu sesión.

## Qué hacer si…

| Aviso | Qué hacer |
| --- | --- |
| «Primero activa tu app autenticadora.» | Configuración → Seguridad |
| «Tu app autenticadora se registró hace menos de … horas: sirve para estos cambios desde el …» | Espera a esa fecha: protege por si alguien agregó una app con tu sesión |
| «El código no es correcto o ya cambió: escribe el que muestra ahora la app.» | Escribe el código nuevo de la app |
| «Demasiados intentos seguidos: espera unos minutos.» | Espera y vuelve a intentar |
| «Tu cuenta tiene … apps autenticadoras…» | Si no reconoces alguna, quítala ya en Configuración → Seguridad |
| «… está apagado (Configuración → Módulos).» | Enciende ese módulo |
| En **Negocio**, en color de alerta: «Falta el horario de atención: mientras no lo cargues, la web recibe pedidos y reservas a cualquier hora.» | Carga los siete días en «Horario de atención» y guarda |
| Un cliente te escribe que la web le dice «Estamos cerrados. Abrimos …» | Es tu horario de Negocio. Si de verdad estás abierto, corrígelo y guarda; mientras tanto, registra su pedido tú desde «Nueva orden» |
| En **Pagos**, en color de alerta: «Todavía no hay una cuenta guardada…» | Sin la cuenta, la web no ofrece transferencia: a domicilio solo se puede pedir con contra entrega o tarjeta en línea (si los encendiste) y no entran reservas por la web. Guarda la cuenta con tu contraseña, el código de tu app autenticadora y el motivo: la app tiene que tener más de 24 horas registrada |

## Más detalle

- [Marketing con IA](../guias/marketing-con-ia.md) (§1: las claves y los topes) · [Avisos con el teléfono bloqueado](../guias/avisos-con-el-telefono-bloqueado.md) · [Facturación](facturacion.md)
- No hay captura de **Negocio** ni de **Pagos**: muestran el RUC y la cuenta
  bancaria del dueño.
