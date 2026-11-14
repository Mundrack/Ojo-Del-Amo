# Auditoría final · parte 6: permisos del panel

**Fecha:** 25-oct-2026 (B9.3 del plan de cierre). **Rama:** `fase/b9-cierre`.
**Base:** la local del dueño (sembrada), con todas las migraciones hasta
`20261027250000` al empezar. **Quién:** un revisor independiente (Claude
Opus 5.5 en un agente aparte, sin ver los arreglos) reprodujo cada hallazgo
en transacciones que se deshacen; Claude (Opus 5.5) verificó cada uno,
escribió la prueba que fallaba y lo corrigió. Cada hallazgo va a `docs/41`.

## Método

La tabla de roles y permisos que el dueño confirmó (`docs/25` §6.2, DR34) es
la referencia: para cada fila se probó, con cada rol del sistema (RRHH,
Contabilidad, Encargado de caja, Empleado) y con roles propios de una sola
sucursal, lo que la base deja hacer y leer, por las funciones y por la API
(las policies). Se buscó también lo contrario: lo que el panel ofrece y la
base niega.

## Hallazgos y arreglos

| Falla | Severidad | Qué pasaba | Arreglo (migración) |
| --- | --- | --- | --- |
| F-150 | Alta | Contabilidad (`finance.view`) leía los gastos y las compras del hogar por las policies y sus totales por día (`household_purchase_totals`), y el Resumen de Finanzas los mostraba | Las policies dan a Finanzas solo lo del local; los totales del hogar son del dueño; el Resumen esconde el hogar (`20261027260000`) |
| F-151 | Baja | El aviso de la meta del mes decía que los gastos del hogar entran en ella; no entran | Texto en los 7 idiomas (sin migración) |
| F-152 | Alta | La bitácora completa para cualquiera con `audit.view` («la de su área» en la tabla) | Cada acción tiene un área; cada uno ve las suyas y lo que hizo; lo demás es del dueño (`20261027270000`) |
| F-153 | Media | RRHH no podía crear Empleados ni Encargados de caja, restablecerles la contraseña ni dar el permiso temporal | Los roles operativos los da quien tiene `staff.manage`; los demás siguen con D31 (`20261027280000`) |
| F-154 | Baja | «Dar permisos temporales» también autorizaba salidas grandes y cerraba turnos ajenos (RRHH manejaba dinero) | Permiso nuevo `cash.supervise` (`20261027290000`) |
| F-155 | Alta | Con solo la contraseña del dueño, sin su segundo factor, se borraba su cuenta; y el personal borraba la suya | «Eliminar mi cuenta» solo para clientes (`20261027300000`) |
| F-156 | Media | Contabilidad leía la ficha completa (dirección, teléfono, cargas, notas de permisos) en vez de «solo datos de nómina» | Sin `hr.view` y con una vista solo de nómina (`20261027310000`) |
| F-157 | Media | La ficha «propia» se reconocía por cédulas que la persona cambia (perfil y su propia cuenta del personal) | Solo la cuenta del personal y las fichas vinculadas; nadie cambia su propia cuenta (`20261027320000`) |
| F-158 | Media (latente) | Un permiso de una sola sucursal abría turnos, alertas y personal de las demás | Cada fila con el permiso de su sucursal (`20261027330000`) |
| F-159 | Baja | Un permiso temporal programado y revocado valía un segundo | Se borra si no empezó (`20261027340000`) |
| F-160 | Baja | «Ver comprobante» fallaba siempre a la caja; quien lleva la carta no refrescaba la web | La caja lee los comprobantes de su sucursal; `refreshPublicMenu` con `menu.manage` (`20261027350000`) |

F-155 (lo del dueño) y F-157 (la cuenta del personal) los vio la revisión al
arreglar lo que el revisor encontró; F-151, al leer el código de la meta.

## Lo que se revisó y está bien

- **Cuatro ojos:** la nómina, las declaraciones, las liquidaciones y las
  utilidades separan revisar de aprobar por persona; los asientos manuales,
  las reversiones y el cierre del año, también. Las devoluciones y los
  movimientos de caja comparan con quien los pidió o abrió el turno.
- **Pedidos:** con pedidos reales, solo la caja confirma o pide; RRHH,
  Contabilidad y Empleado reciben `forbidden` y un `UPDATE` directo no toca
  filas.
- **Lo del dueño:** Marketing, Configuración y Datos personales piden
  `is_admin()`.
- **Salud y RRHH sensible:** `employee_sensitive` y los documentos de salud
  piden `hr.sensitive`; los recibos de pago, solo los propios y cerrados.
- **Edge Functions:** autorizan con el JWT de quien llama antes de usar la
  clave secreta.
- **Permisos temporales:** lista cerrada de cuatro, 31 días como máximo, sin
  dárselos a uno mismo ni re-delegarlos, por sucursal.

## Pruebas

Una suite SQL por arreglo, que falla con la versión anterior y pasa con la
nueva (registradas en `scripts/sql/suite.json`):
`verificar-permisos-finanzas-inventario.sql` §1 y §6,
`verificar-bitacora-por-area.sql`, `verificar-rrhh-cuentas-operativas.sql`
(§4 para F-159), `verificar-caja-supervision.sql`,
`verificar-borrar-mi-cuenta.sql`, `verificar-ficha-solo-nomina.sql`,
`verificar-ficha-propia.sql`, `verificar-sucursal-por-fila.sql` y
`verificar-comprobantes-caja.sql`. Se ajustaron `verificar-rrhh.sql`
(g13sec-2, g13sec-8 y D35, por las reglas nuevas) y `verify:schema` (la
matriz §4b, contabilidad sin datos personales y la limpieza de las cuentas
de prueba del personal con la API de Auth). En verde el 25-oct: todas esas
suites, `verify:privileges`, `npm run check` (1 414 pruebas), el build y las
e2e `roles`, `personal`, `caja`, `cobro`, `ordenes`, `rutas-panel` y
`finanzas-avanzadas` contra la base local.

## Para el dueño

- **Supervisar la caja** (F-154) no lo trae ningún rol de fábrica: lo tiene
  el dueño. Si alguien más debe autorizar salidas grandes o cerrar turnos
  ajenos, se lo da a un rol propio.
- **Contabilidad** (F-156) ya no ve la dirección ni el teléfono de los
  empleados; si el contador los necesita, el dueño le da `hr.view`.
- **Una cuenta convertida** de cliente al personal, sin cuenta del personal
  (F-157), no mueve pagos de nadie hasta que RRHH vincule su ficha.
