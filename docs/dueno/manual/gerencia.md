# Gerencia · Manual del dueño

La bitácora, las sucursales, los roles y el personal, la caja, los
clientes, el historial de órdenes y la facturación electrónica.

![Gerencia, en el historial de órdenes](capturas/historial.jpg)

## Las pestañas

| Pestaña | Qué hay |
| --- | --- |
| **Bitácora** | Quién hizo qué y cuándo. Solo se agregan filas: nadie las edita ni las borra, y se guardan 5 años. Tú la ves toda; tu personal, solo la de su área (Contabilidad, por ejemplo, los gastos del local), y lo de tu hogar nunca. Desde el 3-nov también quedan el precio, las variantes, el combo, la visibilidad y el objetivo de un plato (con el antes y el después), la receta, cada compra, el alta de cada gasto y qué permisos se agregaron o quitaron de un rol. Desde el 4-nov cada acción se lee en palabras (también las de Contabilidad, RRHH, nómina, activos y los valores legales, con su grupo en el filtro «Tipo»), «Sobre qué» dice el nombre (el módulo, la corrida, el número de la factura, la sucursal) y un rol, una caja o un nivel borrados salen una sola vez. La marca de la tarea del mapa ya no aparece como «Cambió un ajuste» |
| **Sucursales** | Los locales, sus mesas y su punto de emisión de facturas (con el módulo Sucursales, el árbol de la cadena) |
| **Roles** | Cada rol es una lista de permisos. Los del sistema vienen listos y puedes crear los tuyos; nadie puede dar permisos que no tiene |
| **Personal** | Las cuentas de tu personal: creas la cuenta con su rol, ves la **contraseña temporal una sola vez** y se la entregas; la persona la cambia al primer ingreso. Para dar de baja, «Dar de baja»: deja de entrar ese mismo día |
| **Caja** | Los turnos de caja y sus alertas: ver [Caja](caja.md) |
| **Clientes** | La ficha de un cliente registrado (abrirla queda en la bitácora) y los **oficios de una autoridad**: se registra el pedido y se entrega solo lo pedido |
| **Órdenes** | El **historial completo** de cualquier día, de 50 en 50 y sin datos de contacto; «Abrir» lleva la orden a Órdenes con sus acciones. Con dos o más sucursales, cada orden dice de cuál es y puedes filtrar por sucursal |
| **Facturación** | Las facturas al SRI: ver [Facturación](facturacion.md) |

## Sucursales: abrir, cerrar y mover

- **Una sucursal nueva** nace «Por abrir», con su caja principal y su caja
  Web. Al crearla, el sistema te recuerda que **cada sucursal lleva su
  propio stock y empieza en 0** (las recetas son las mismas para todas): la
  llenas con compras en esa sucursal o trasladando desde otra de la misma
  empresa (Inventario → Trasladar). Entre empresas distintas (otro RUC) no
  hay traslado: es una venta y la registra tu contador.
- **Para abrirla** necesita una caja activa. Con Facturación encendida,
  además: el RUC y los datos del emisor de su empresa, su establecimiento y
  el punto de emisión de cada caja activa (en Configuración → Facturación).
  Para que reciba pedidos de la web, también el punto de emisión de su caja
  Web. Si falta algo, al guardar el sistema te dice qué.
- **Si agregas una caja a una sucursal ya abierta** (o enciendes Facturación
  con sucursales abiertas), carga enseguida su punto de emisión en
  Configuración → Facturación: el sistema todavía no te lo exige y, sin él,
  lo que se cobre en esa caja queda sin factura.
- **Para cerrarla** (cerrada o cerrada por un tiempo) no debe quedar nada
  abierto en ella: reservas abiertas, pedidos sin terminar o sin cobrar ni
  turnos de caja abiertos. El aviso dice cuántos hay de cada uno. Para
  dejarla **cerrada** del todo, además, sin stock: trasládalo a otra
  sucursal o regístralo como merma (el aviso dice cuántos insumos quedan).
- **Moverla a otra empresa (otro RUC)** pide tu contraseña, el código de tu
  app y el motivo. Si esa empresa ya tiene un establecimiento con el mismo
  código, cambia primero el código en Configuración → Facturación.
- **En «Nueva orden»**, con dos o más sucursales donde la persona registra
  pedidos, primero se elige la sucursal; sus mesas, su servicio y su tope de
  consumidor final son los de esa sucursal. Quien trabaja en una sola
  sucursal la tiene elegida desde el inicio.

## Qué hacer si…

- **Una persona del personal no ve una pantalla:** su rol no tiene ese
  permiso. Cámbialo en Roles o dale otro rol.
- **Al restablecer una contraseña sale «La contraseña se cambió pero no se
  pudo registrar el restablecimiento…»:** restablécela otra vez y entrega la
  nueva. Nadie recibió esa temporal, y la contraseña de antes ya no sirve.
- **Te piden datos de un cliente por oficio:** regístralo en Clientes con su
  número, fundamento y alcance, y los titulares por correo, cédula, RUC,
  teléfono o cuenta; para exportar, el sistema te pide el código de tu app y
  deja la huella del archivo. Con la cédula o el RUC salen también los
  pedidos y las facturas de quien compró en el local sin cuenta.
- **No encuentras una orden de hace días:** búscala aquí, en Órdenes, por
  fecha, estado, tipo o nombre (y, con varias sucursales, por sucursal).
- **Al cerrar una sucursal sale «Antes de cerrarla, termina o mueve lo que
  queda abierto en ella…»:** cierra o cancela esas reservas, cobra o
  termina esos pedidos y cierra esos turnos de caja; después vuelve a
  guardar.
- **Al abrir una sucursal sale «Con Facturación encendida, … necesita…»:**
  completa lo que dice en Configuración → Facturación y vuelve a guardar.

## Más detalle

- [RRHH y Contabilidad](../guias/rrhh-y-contabilidad.md) (qué revisa cada rol)
