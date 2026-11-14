# Auditoría final · partes 4 y 7: datos personales y Edge Functions

**Fecha:** 25-oct-2026 (B9.3 del plan de cierre). **Rama:** `fase/b9-cierre`.
**Base:** la local del dueño (sembrada), con las migraciones hasta
`20261027490000` al empezar los arreglos. **Quién:** un revisor independiente
(Claude Opus 5.5 en un agente aparte, sin ver los arreglos) reprodujo cada
punto en transacciones que se deshacen y llamó a cada función de la pila
local; producción no se tocó. Claude (Opus 5.5) verificó cada hallazgo,
escribió la prueba que fallaba y lo corrigió. Cada uno va a `docs/41`.

## Método

Parte 4, los datos personales: el mapa de conservación de `docs/02` contra lo
que de verdad borran `run_scheduled_retention`, `hr_anonymize_expired`,
`delete_my_account` y las tareas diarias; «Descargar mis datos»; lo que lee
cada rol; y los archivos de los buckets. Parte 7, las Edge Functions y los
secretos: cómo se autoriza cada función, el uso de Vault, los tokens del
despertador, lo que se registra en los logs y lo que sale en las respuestas.

## Hallazgos y arreglos

| Falla | Severidad | Qué pasaba | Arreglo |
| --- | --- | --- | --- |
| F-179 | Media | A los 5 años de la salida se anonimizaba la ficha, pero el nombre, la cédula, el correo y el teléfono seguían en `staff_members`, `profiles` y Auth | También `staff_members` y se borra la cuenta del panel, salvo la del dueño o una activa otra vez (`20261027500000`) |
| F-180 | Media | Las reservas no entraban en «Eliminar mi cuenta» ni en «Descargar mis datos», y una «abierta» que nadie cerró no se anonimizaba nunca | Las tres funciones las cubren; «Mi cuenta» lo dice en los siete idiomas (`20261027510000`) |
| F-181 | Media (latente) | Un cliente frecuente que se retiraba conservaba el nombre y la cédula para siempre | Se borran al retirarse o tras 24 meses sin pedidos; queda la prueba del consentimiento (`20261027520000`) |
| F-182 | Baja | Borrar una factura de prueba dejaba en el bucket su XML y su RIDE, con el comprador | La limpieza diaria borra los archivos de pruebas sin factura, por la clave de acceso (`20261027530000`); en local, 268 |
| F-183 | Baja | El motivo escrito a mano seguía en la bitácora y en las devoluciones después de la conservación (F-126 incompleta) | Se va con el contacto; en la bitácora queda la marca (`20261027540000`) |
| F-184 | Baja | Los topes de intentos guardaban el teléfono y la IP en claro | HMAC con una llave de Vault y purga mensual (`20261027550000`) |
| F-185 | Baja | PayPhone volvía a cualquier sitio y confirmaba sin tope; el correo propio aceptaba un servidor interno; el respaldo de Vault estaba mal documentado | Sitios permitidos, tope por IP, sin redes internas (`20261027560000`) y la documentación del respaldo |
| F-186 | Baja | Buscar clientes no dejaba rastro y la ficha se abría sin motivo | La ficha pide motivo y buscar deja huella (`20261027570000`); lo que ven los roles de los pedidos de hoy, riesgo aceptado (R31) |

Uno más de la parte 4 ya estaba cerrado: las capturas de pago sin usar no
vencían nunca. Lo arregló F-174 (partes 5 y 8) con la limpieza diaria.

## Lo que se revisó y está bien

- **Las funciones autorizan antes de usar la clave secreta.** Con la clave
  pública, un token equivocado o ninguno, todas se negaron. Los tokens del
  despertador y del vigilante son distintos, de 32 caracteres o más, y se
  comparan contra Vault. Las `*-simulado` responden 404 fuera de la pila
  local.
- **Vault:** ni `anon` ni `authenticated` lo leen; cada función que lo toca
  es solo de `service_role`; cambiar un secreto borra el anterior. Ninguna
  respuesta devuelve un secreto y los 9 `console` del código no registran
  datos personales.
- **Cuentas y avisos:** la primera contraseña del personal solo vale en su
  propia cuenta y las temporales salen al azar y se ven una vez; los avisos
  push aceptan solo los servicios conocidos, 3 aparatos y con tope.
- **Lo que cada quien lee:** las tablas de clientes frecuentes,
  consentimientos, perfiles, borrados, bitácora, avisos y topes son del
  dueño o están cerradas; Empleado, Caja, Contabilidad y RRHH leyeron 0
  filas.
- **La conservación que ya funcionaba:** el contacto de los pedidos, las
  coordenadas, los motorizados, las alergias de 24 meses, los avisos, la
  salud y los archivos de RRHH, las fotos de la nómina y el comprador de una
  factura borrada (F-165).

## Por verificar en producción

- `auth.audit_log_entries` (correo e IP de cada ingreso) lo maneja Supabase:
  queda anotado en `docs/30` §8.5.
- Que existan en Vault `jobs_dispatch_token` y `jobs_base_url`: sin ellos, la
  limpieza diaria y la cola de facturas no hacen nada (está en la lista de
  los paneles del dueño, B11.6).

## Pruebas

Una suite por arreglo, que falla con la versión anterior y pasa con la
nueva: `verificar-cuenta-ex-personal.sql`, `verificar-reservas-en-mis-datos.sql`,
`verificar-clientes-frecuentes-borrado.sql`,
`verificar-archivos-de-facturas-de-prueba.sql`,
`verificar-motivos-en-conservacion.sql`, `verificar-topes-sin-datos-en-claro.sql`,
`verificar-correo-sin-red-interna.sql` y `verificar-clientes-con-motivo.sql`;
`payphone.test.ts` para PayPhone. Se ajustó `verificar-rrhh-conservacion.sql`
(la segunda corrida suma `accounts: 0`). En verde el 25-oct: esas suites y
las de conservación, cuenta, reservas, alergias, dinero, cancelar y quitar,
`verify:privileges`, `npm run check` (1 432 pruebas) y las e2e de clientes,
tarjeta en línea e integraciones contra la base local; la limpieza diaria,
corrida en la pila local, borró los 268 archivos de facturas sin fila.

## Para el dueño

- **Cuando alguien del personal cumple 5 años de salida,** su cuenta del
  panel se borra con su ficha (la tuya nunca).
- **«Eliminar mi cuenta» y «Descargar mis datos»** incluyen ahora las
  reservas del cliente.
- **Abrir la ficha de un cliente** pide escribir para qué; buscar queda en la
  bitácora.
- **Con dominio propio,** hay que poner `SITE_ORIGINS` en la función de
  PayPhone (lo hago yo en la publicación).
