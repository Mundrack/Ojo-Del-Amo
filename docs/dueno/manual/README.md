# Manual del dueño · El Ojo del Amo

Una página por pantalla del panel: para qué sirve, lo que ves, lo que haces
y qué hacer si algo sale con un aviso (B10.1 del plan de cierre). Está
escrito para ti y para tu personal, sin términos técnicos.

> **Las capturas son de tu base local con los datos de prueba** (los nombres
> dicen «PRUEBA · …»; ninguno es de una persona real). En la laptop, Caja,
> Contabilidad, Activos fijos y RRHH están apagados, así que sus capturas
> muestran las pestañas y el aviso de dónde se encienden. Se rehacen con
> `node scripts/capturas-manual.mjs`.

## Entrar al panel

1. En la web, toca **Ingresar** y escribe tu correo y tu contraseña. El
   sistema te lleva al panel porque tu cuenta es de administración.
2. Si tienes la app autenticadora, escribe su código de 6 dígitos.
3. Tu personal entra igual, con la cuenta que le creaste en Gerencia →
   Personal; la primera vez cambia la contraseña temporal.

Cada persona ve solo lo que su rol le permite. Tú ves todo.

## Moverse

- **En la computadora,** el menú está a la izquierda. Abajo están el idioma
  del panel (español o inglés), el tema claro u oscuro, **Mi ficha** y
  **Cerrar sesión**. El logo sigue al tema: el café en el claro y el dorado
  en el oscuro (desde el 4-nov, los oficiales).
- **En el celular,** el menú se abre con ☰ arriba a la derecha.

## Cómo se escriben los números

En español, el panel escribe las cifras con la coma decimal y el punto de
miles; en inglés, al revés. Todas las pantallas siguen las mismas reglas:

- **Dinero:** «$1.234,50»; lo negativo, con el signo delante: «-$15,00».
- **Cantidades y decimales:** con coma: «0,381 kg», «1,3 meses», «350 g».
- **Porcentajes:** «94,0 %» (en inglés, «94.0%»).
- **Fechas:** «28 oct 2026, 11:25»; los meses, «jun 2026» o «junio de 2026»,
  y las semanas, «Semana del 19 oct 2026».

Los archivos CSV siguen su propia regla (punto y coma y coma decimal, para el
Excel en español), y la dirección de la página guarda la fecha como
2026-06 para que el enlace funcione en cualquier idioma.

## Las pantallas

| Pantalla | Para qué |
| --- | --- |
| [Panel](inicio.md) | El resumen del día y los atajos |
| [Órdenes](ordenes.md) | Los pedidos de hoy: estados, cobro y correcciones |
| [Reservas](reservas.md) | Las reservas por cuentas, con su anticipo |
| [Menú](menu.md) | Los platos de la carta |
| [Inventario](inventario.md) | El stock, las alertas y las recetas |
| [Gastos](gastos.md) | Las compras, los gastos del local y los del hogar |
| [Finanzas](finanzas.md) | Cuánto entra, cuánto sale y la meta del mes |
| [Marketing](marketing.md) | Qué se vende, cuándo y a quién; el contenido con IA |
| [Datos personales](datos.md) | Los comprobantes por borrar y la política de conservación |
| [Gerencia](gerencia.md) | Bitácora, sucursales, roles, personal, clientes e historial |
| [Caja](caja.md) | Los turnos de caja y sus alertas |
| [Facturación](facturacion.md) | Las facturas al SRI |
| [Contabilidad](contabilidad.md) | Los libros contables |
| [Activos fijos](activos.md) | Los bienes del negocio y su depreciación |
| [RRHH](rrhh.md) | Las fichas del personal y la nómina |
| [Configuración](configuracion.md) | Los datos del negocio y los módulos |

## Si sale un aviso en cualquier pantalla

| Aviso | Qué hacer |
| --- | --- |
| «Tu sesión expiró. Vuelve a ingresar.» | Entra de nuevo; lo que estabas haciendo no se guardó. |
| «No tienes permiso para hacer esto.» | Tu rol no lo permite. El dueño revisa los roles en Gerencia → Roles. |
| «Esta función todavía no está disponible.» | Su módulo está apagado: Configuración → Módulos. |
| «Demasiados intentos seguidos. Espera un minuto y vuelve a intentar.» | Espera un minuto: es una protección contra abusos. |
| «No pudimos conectar con el servidor. Revisa tu conexión.» | Revisa el internet del local y vuelve a intentar. |
| «No encontramos el registro. Puede que alguien lo haya borrado.» | Otra persona lo cambió; recarga la pantalla. |

Los avisos de cada acción (cobrar, cancelar, devolver…) los da la base con
su motivo; están en la página de cada pantalla, en «Qué hacer si…».

## Las guías

Para lo que pide más pasos, hay guías aparte en `docs/dueno/guias/`: la
captura de la transferencia después, volver a la cocina y «No lo retiraron»,
las reservas (fecha, juntar y cancelar cuentas), RRHH y Contabilidad, el
marketing con IA, las recetas, los avisos con el teléfono bloqueado y el
recorrido con los datos de prueba.
