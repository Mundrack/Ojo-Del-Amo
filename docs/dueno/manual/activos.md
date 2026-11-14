# Activos fijos · Manual del dueño

Los bienes del negocio con su depreciación de cada mes, lo que acepta el SRI
y lo que no, las bajas y la toma física. Se enciende en Configuración →
Módulos («Activos fijos»).

![Activos fijos con el módulo apagado: sus pestañas](capturas/activos.jpg)

## Las pestañas

Resumen, **Bienes**, **Depreciación**, Reportes, **Toma física** y Ajustes.

## Lo que haces

1. **Una sola vez, en Ajustes:** el primer mes que deprecia el sistema. Lo
   anterior es saldo de apertura.
2. **Registrar un bien** (Bienes → «Nuevo bien»): nombre, categoría (su clase
   fiscal y su tope), sucursal, fecha de compra y desde cuándo se usa, costo
   con instalación y transporte, valor residual y vida útil en meses. Antes de
   guardar, la pantalla dice cuánto depreciará al mes en libros y cuánto es
   deducible.
3. **Cerrar el mes** (Resumen → «Cierre del mes»), en orden. Con el módulo
   de Contabilidad encendido, su depreciación pasa a Contabilidad como
   borrador («Depreciación de MM/AAAA»).
4. **Dar de baja** un bien: venta (con su factura), desecho, donación, robo o
   siniestro (con el número de la denuncia). Sus cifras quedan congeladas y la
   baja no se deshace. La fecha va desde el primer mes que la depreciación
   todavía no cerró: una baja de un mes ya cerrado se arregla con el contador
   (D91).
5. **Un vehículo:** si su avalúo pasa de 35 000, el SRI no acepta como gasto
   nada de su depreciación (LRTI art. 10 num. 18); bajo ese tope, deduce como
   los demás bienes, aunque sea de antes de 2023 (D92). Si es blindado,
   eléctrico o tiene una exoneración, pregúntale al contador: el sistema no lo
   sabe.
6. **La toma física:** «Empezar», y cada bien se marca visto con su código, con
   el QR de su etiqueta («Imprimir etiquetas QR»: cada una con el código, el
   nombre en hasta dos líneas y la sucursal) o en la lista. Al cerrar la
   toma, lo que no se vio queda como faltante en su historia.
7. **Cerrar el ejercicio** (Reportes → «Cierre del ejercicio»): se puede
   cuando la depreciación de diciembre está cerrada. El primer año cuenta
   desde el primer mes del sistema: si empezó en julio, Reportes dice «3 de
   6 meses cerrados», no «de 12». Ese año la columna «Dep. al 30 jun …» es lo
   depreciado hasta el día antes del primer mes (el saldo de apertura, que
   va en el asiento de apertura de Contabilidad), y la conciliación
   tributaria cuenta solo los meses del sistema: los anteriores los toma el
   contador de la apertura.

## Qué hacer si…

| Aviso | Qué hacer |
| --- | --- |
| «El módulo de Activos fijos está apagado (Configuración → Módulos).» | Enciéndelo ahí |
| «Primero elige el primer mes que deprecia el sistema (Activos fijos → Ajustes).» | Elígelo en Ajustes |
| «Los meses cierran en orden: el que sigue es MM/AAAA.» | Cierra ese mes primero |
| «Antes de la baja cierra la depreciación hasta …» | Cierra los meses que faltan y vuelve a dar la baja |
| «La depreciación de MM/AAAA ya está cerrada: la baja va desde …» | Pon una fecha desde el mes que dice; si la baja fue antes, háblalo con el contador (un asiento) |
| «El sistema lleva la depreciación desde …: una baja de antes es parte del saldo de apertura…» | Esa baja no se registra aquí: el contador la deja en la apertura |
| «Un robo o un siniestro llevan el número de la denuncia.» | Escribe el número de la denuncia |
| «Primero da de baja sus componentes.» | Da de baja antes las partes del bien |
| «Este bien ya tiene un mes cerrado: lo que cambia su cálculo… se registra con el contador.» | Esos datos ya no se cambian aquí: háblalo con el contador |
| «Primero cierra la depreciación de AAAA hasta diciembre.» | Cierra en Depreciación los meses que faltan hasta diciembre y vuelve a cerrar el ejercicio |

## Más detalle

- [Recorrido con datos de prueba](../guias/recorrido-con-datos-de-prueba.md) (§6, Finanzas y Activos fijos)
