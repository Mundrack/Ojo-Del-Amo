# Recorrido con datos de prueba · El Ojo del Amo

Para que aprendas cada módulo con tres meses de operación que parecen
reales (B5 del plan de cierre). El sembrador llena tu base **local** con
pedidos, turnos de caja, envíos, reservas, facturas, compras, gastos, libros
y activos fijos, cada cosa en su fecha. Aquí está, pantalla por pantalla,
qué mirar y qué cifra tiene que cuadrar con cuál.

> **Todo lo sembrado es de prueba.** Los nombres dicen «PRUEBA · …», no hay
> datos de personas reales y nada de esto existe en producción. Se borra
> entero con un comando (sección 7).

## 1. Antes de empezar

1. **Enciende los módulos** en Configuración → Módulos: **Caja**, **Envíos**,
   **Contabilidad** y **Activos fijos**. La siembra los usa y los deja como
   estaban; si estaban apagados, no los ves.
2. **Lo de hoy no se sembró.** Los datos llegan hasta ayer, así que
   Órdenes de hoy queda libre para practicar: crea pedidos, cóbralos y
   cierra el turno como un día normal.
3. **Las facturas sembradas no fueron al SRI.** Tienen su número, su clave de
   acceso y un estado (autorizada, devuelta…), pero el estado es simulado y
   no tienen XML firmado. Las de hoy, las que hagas tú, sí siguen el camino
   real.
4. **Las recetas:** los platos que no tenían receta recibieron la de la
   semilla de demostración (R37) o una genérica de prueba, para que Finanzas
   pueda calcular costos. No son tus recetas reales (esas van al final del
   plan, B10).

## 2. El orden del recorrido

Ve en este orden, porque cada módulo sale del anterior:
**Tickets → SRI → Contabilidad → Finanzas → Activos fijos.**

| Lo sembrado (91 días, del 24-jul al 22-oct) | Cuánto, más o menos |
| --- | --- |
| Pedidos (local, para llevar, a domicilio, web y reservas) | 1 270, unos 8 000 dólares al mes |
| Turnos de caja | uno por día abierto (91) |
| Reservas por cuentas | 2 o 3 por fin de semana (33) |
| Facturas | una por cada venta cobrada (1 210) |
| Compras | la de cada lunes, más carbón, desechables y gas |
| Bienes | 7 (cocina, POS, mesas, licuadora, camioneta, terreno y freidora) |

## 3. Tickets: Gerencia → Órdenes y Gerencia → Caja

| Mira | Qué debe cuadrar |
| --- | --- |
| **Órdenes** (las de hoy) | Solo lo de hoy. Lo sembrado es de ayer para atrás y está en Gerencia → Órdenes |
| **Gerencia → Órdenes**, un pedido cualquiera | Su historia en orden: creado, preparando, en camino o listo para retirar, entregado, y el pago. A domicilio, con su motorizado («PRUEBA · Moto Norte», «Centro» o «Sur») |
| Un pedido **cancelado** | Cancelado sin cobrar, con su motivo (el cliente lo pidió, duplicado, no llegó, error al registrar) |
| Un pedido **devuelto** | Cobrado y cancelado antes de que la cocina empiece: la devolución completa, autorizada |
| Un pedido **con cortesía** o **rehecho** | La cortesía es una línea a 0; el plato rehecho no cambia el total. Los dos dicen su motivo |
| Un pedido **con un plato quitado** | El total bajó en lo que se devolvió |
| **Entregados sin cobrar** (unos 20) | Son lo «por cobrar» de Finanzas |
| El pedido de las **00:35** del 25-jul | Cuenta para el día 24: el turno de esa noche cerró a las 02:00 |
| **Gerencia → Caja**, cada turno | Esperado = fondo + lo cobrado en efectivo − las salidas (hielo, limpieza, taxi, el pago a los motorizados y el retiro para depositar). La diferencia es contado − esperado |
| El fondo de cada turno | Es lo que se contó al cerrar el turno anterior: el retiro de la noche deja unos 50 dólares |
| Un turno con un **faltante de más de 5 dólares** | Quedó para revisar y está revisado al día siguiente, con su nota |
| **Reservas** pasadas (en Gerencia → Órdenes, tipo «Reserva») | Cada cuenta con sus platos; lo que pagó el anticipo está repartido en sus platos y la cuenta pagó el resto el día de la reserva. Alguna está cancelada |
| **Marketing → Sectores y Clientes** | Cada domicilio sembrado tiene su sector (desde el lote 2b; tu base se completó el 3-nov). Los de los últimos 90 días guardan también el punto del mapa; los más viejos ya no, como manda la regla de privacidad. Cada cliente de prueba tiene su propio teléfono, así que un sector sale con cifras cuando lo pidieron 3 o más personas distintas; los demás quedan «ocultos» (D11, D96) |

## 4. SRI: Gerencia → Facturación

| Mira | Qué debe cuadrar |
| --- | --- |
| Las facturas de un mes | Una por cada venta cobrada, con la fecha del cobro |
| **Autorizadas** | Casi todas |
| **Rechazadas** (devueltas) | Dos o tres de la última semana, con el mensaje del SRI (35 estructura, 39 firma o 52 diferencias) y sus intentos. **No las reintentes:** una sembrada no debe ir al SRI, y tu copia local todavía puede mandar al SRI de pruebas de verdad |
| **Ventas sin comprobante** | Solo una: la mesa larga del primer sábado, cobrada sin los datos del cliente aunque pasaba del tope de 50 dólares para consumidor final. El mensaje es el de la base |
| **Notas de crédito** | Una devolución con datos (el RUC de prueba) tiene su nota de crédito; las devoluciones a consumidor final no, porque desde 2026 el SRI no la admite (su solicitud queda «bloqueada») |
| Los números | Siguen a los de tus pruebas reales con el SRI: una factura sembrada de julio puede tener un número más alto que una tuya de octubre. En la vida real eso no pasa |

## 5. Contabilidad

| Pestaña | Qué debe cuadrar |
| --- | --- |
| **Periodos** | Los libros empiezan el 1-jul; julio, agosto y septiembre están cerrados y octubre abierto |
| **Resumen** | Nada por clasificar y ningún borrador |
| **Asientos** y **Libro diario** | Las ventas de cada día, los turnos, las compras, los gastos fijos al último día del mes, «Depreciación de MM/AAAA» al último día de cada mes, y los asientos manuales de la siembra: la apertura del 1-jul, la compra de la freidora, y cada domingo el depósito del efectivo, el pago a proveedores y la liquidación de las tarjetas; cada día 5, el pago de los gastos fijos del mes anterior |
| Los meses cerrados | Sus asientos están numerados del 1 en adelante, sin huecos, con la apertura primero |
| **Mayor** de Caja | Su saldo es lo contado en el último turno (Gerencia → Caja) |
| **Balance de comprobación** | El debe es igual al haber |
| **Conciliaciones** · Caja | Cuadra con el último conteo. **Excepción:** si un turno cruza la medianoche del último día del mes, ese mes muestra además el efectivo de esa noche; se cuenta al cerrar, ya en el mes siguiente |
| **Conciliaciones** · Ventas más IVA | Cuadra con los pedidos cobrados, salvo los anticipos de reservas pagados un mes y consumidos el siguiente |
| **Conciliaciones** · Lo cobrado | **No cuadra, y es correcto:** el banco también lleva los depósitos, los pagos a proveedores, las tarjetas liquidadas y los gastos pagados (los asientos manuales de la siembra) |
| **Conciliaciones** · Motorizados y Por clasificar | En cero: a los motorizados se les paga cada noche por la caja |
| **Conciliaciones** · Finanzas frente a Contabilidad | La diferencia es lo no cobrado, el IVA y las tarifas de envío, como dice la pantalla |

## 6. Finanzas y Activos fijos

**Finanzas:**

| Pestaña | Qué debe cuadrar |
| --- | --- |
| **Resultados** | Por mes y por canal: el costo de ventas entre el 25 y el 28 % de lo vendido, los gastos fijos (arriendo, luz, agua, internet, la publicidad que terminó en el segundo mes y la licencia anual), las compras que no son inventario (carbón, gas, desechables), las mermas y los motorizados. **Sin sueldos:** los sueldos salen solo de la nómina de RRHH, y el mes sembrado no tiene nómina (D96). Julio sale en pérdida: tiene solo 8 días de ventas y el mes entero de gastos fijos |
| **Flujo de caja** | Las entradas caen el día del cobro, en días distintos; los lunes salen las compras; «por cobrar» son los entregados sin cobrar, más los pedidos abiertos que ya tenías (tus pruebas de reservas del 22-oct) |
| **Platos** | Ningún plato vendido dice «sin receta» |
| **Presupuesto** | El de septiembre y el de octubre, con sus seis rubros |
| **Hogar** | El súper de la casa cada semana, la pensión del colegio y el plan del celular |
| **Pérdidas** | Los platos rehechos, las cortesías y los platos quitados, con su costo y lo devuelto |

**Activos fijos:**

| Pestaña | Qué debe cuadrar |
| --- | --- |
| **Ajustes** | El primer mes del sistema es julio: lo anterior es saldo de apertura |
| **Resumen** | Julio, agosto y septiembre cerrados; el siguiente para cerrar es octubre (cuando termine) |
| **Bienes** | Siete «PRUEBA»: la cocina, el POS (dado de baja el 5-oct, vendido en 150), las mesas, la licuadora de 2022 (ya terminó su vida útil), la camioneta (su avalúo pasa del tope: no deduce nada), el terreno (no se deprecia) y la freidora |
| **Depreciación** | La freidora llegó el 1-jul, pero se registró en agosto: al cerrar agosto se puso al día con dos meses de golpe |
| La baja del POS | Sus cifras quedaron congeladas y no deprecia en octubre; en Contabilidad está su asiento del 5-oct |
| **Reportes** | El movimiento por clase fiscal y la baja |

## 7. Comandos (los corro yo o tú, en la carpeta del proyecto)

| Comando | Qué hace |
| --- | --- |
| `npm run demo:operacion -- --estado` | Qué hay en la base y qué impide sembrar |
| `npm run demo:operacion -- --plan` | Siembra y lo deshace: muestra el resumen sin escribir nada |
| `npm run demo:operacion` | Siembra los últimos 91 días |
| `npm run demo:operacion -- --borrar` | Borra todo lo sembrado y deja la base como estaba |
| `npm run demo:operacion -- --rehacer` | Borra y siembra otra vez |

- Antes de sembrar en tu base: `node scripts/respaldar-local.mjs`.
- La primera vez hace falta `--limpiar-libros`: las pruebas automáticas
  dejaron tres asientos y tres bienes «e2e» que impiden empezar los libros
  en julio. Solo los borra si todo lo que hay es de prueba.
- Nunca corre contra producción: se niega si la base no es la de tu PC.

**Si algo no cuadra como dice esta guía, anótalo:** es justo lo que buscamos
antes de publicar.
