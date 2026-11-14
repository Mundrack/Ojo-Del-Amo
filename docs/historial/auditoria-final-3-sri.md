# Auditoría final · parte 3: facturación electrónica (SRI)

**Fecha:** 25-oct-2026 (B9.3 del plan de cierre). **Rama:** `fase/b9-cierre`.
**Base:** la local del dueño (sembrada), con todas las migraciones hasta
`20261027250000` al empezar. **Quién:** un revisor independiente (Claude
Opus 5.5 en un agente aparte, sin ver los arreglos) reprodujo cada hallazgo
en transacciones que se deshacen; Claude (Opus 5.5) verificó cada uno,
escribió la prueba que fallaba y lo corrigió. Cada hallazgo va a `docs/41`.

## Método

Se recorrió el camino completo de un comprobante: el disparador que factura
al cobrar (`orders_auto_invoice`), `prepare_invoice`, las notas de crédito
(`issue_credit_note` y su tope), la cola (`sri_claim_invoices`,
`sri_send_authorize`, `record_invoice_result`), la Edge Function
`sri-invoices` (firma, recepción, autorización, RIDE y correo), los cambios
del emisor y su reautenticación (S15), y la conservación de 7 años. Se
probó con sesiones del dueño (con y sin el segundo factor), de quien envía
facturas y de la caja.

## Hallazgos y arreglos

| Falla | Severidad | Qué pasaba | Arreglo |
| --- | --- | --- | --- |
| F-161 | Alta | Con Facturación apagada, una venta cobrada no dejaba factura ni aviso, y en producción se apagaba sin reautenticarse | En producción la venta queda en «Ventas sin comprobante»; apagarla pide S15 y un motivo (`20261027360000`) |
| F-162 | Media | Una reserva cobrada que nadie cierra no se factura nunca | Abierta: va con el cierre de reservas de B11.5 |
| F-163 | Media | Una nota de crédito rechazada se reenviaba después de su reemplazo: la factura quedaba acreditada dos veces | No se reenvía una nota que ya no cabe (`credit_note_fits`, `20261027370000`) |
| F-164 | Media | Sin reautenticarse: pasar a producción, quitar la firma, cambiar el RUC o la razón social y lo que sale en cada factura | Los cuatro piden S15 y el motivo, con el antes y el después en la bitácora; una firma borrada no deja secretos en Vault (`20261027380000`, `390000`) |
| F-165 | Media | Los datos del comprador sobrevivían a la purga de 7 años en la foto de lo borrado | La foto de una factura no guarda al comprador; las de antes se tacharon (`20261027400000`) |
| F-166 | Media | Un salto de línea del comprador rompía el XML y la rechazada de producción no tenía salida | `xml_safe_text` y «Emitir de nuevo» (estado `reemplazada`, `20261027410000`, `420000`) |
| F-167 | Baja | `prepare_invoice` facturaba a mano una reserva sin servir | La niega (`20261027410000`); la semilla de demostración queda a criterio (ver `docs/41`) |
| F-168 | Media | Quien envía facturas emitía una nota de crédito sin solicitud | Sin solicitud, solo el dueño (`20261027430000`) |
| F-169 | Baja | Se quitaba un plato con la factura no autorizada | `order_removal_blocker` la frena (`20261027440000`) |
| F-170 | Baja | Un error del emisor dejaba cada factura devuelta en vez de cortar la cola | `receptionOutcome` en la Edge Function |
| F-171 | Baja | El correo de una factura de prueba decía «autorizada por el SRI» | En pruebas dice que no tiene validez tributaria |
| F-172 | Baja (por verificar) | El IVA por línea puede diferir del redondeo por grupo en centavos | Abierta: se comprueba en celcer con las pruebas del SRI del dueño |

## Lo que se revisó y está bien

- **Numeración:** con dos sesiones a la vez, la segunda espera el candado
  del punto de emisión y toma el mismo secuencial si la primera se deshace:
  sin duplicados ni huecos.
- **Separación de funciones:** la caja no envía ni corre las siete RPC de
  facturación, tampoco con dos roles, un permiso temporal o un rol futuro.
- **Acceso a los datos:** las tablas del SRI son de solo lectura para la
  API; Vault y el `.p12` no se alcanzan; las policies del bucket de
  facturas están bien.
- **XML y RIDE:** el XML escapa los datos del comprador y el RIDE los
  limpia.
- **La Edge Function:** autoriza por la base (token o JWT) y no confía en
  ids ni montos del cliente.
- **Reglas del negocio:** la tarifa del IVA por fecha, el tope de
  consumidor final, sin nota de crédito a consumidor final, sin factura
  para pedidos cancelados o reembolsados, la cola y un
  `record_invoice_result` que no vuelve atrás.

## Pruebas

Una suite SQL por arreglo, que falla con la versión anterior y pasa con la
nueva: `verificar-facturacion-apagada.sql`, `verificar-nota-reemplazada.sql`,
`verificar-sri-s15.sql`, `verificar-factura-borrada-sin-comprador.sql`,
`verificar-factura-reemitida.sql`, `verificar-nota-sin-solicitud.sql` y
`verificar-quitar-con-rechazada.sql`; y las puras de la Edge Function en
`tests/unit/sri-recepcion.test.ts`. Se ajustaron
`verificar-reautenticacion-ajustes.sql`, `verificar-automatizaciones.sql`,
`verify:schema` (el RUC y el emisor con service_role) y la e2e
`facturacion.spec.ts` (quitar la firma pide reautenticarse). En verde el
25-oct: esas suites y las de SRI, reserva, quitar, cancelar, dinero y el
sembrador del SRI, `verify:privileges`, `npm run check` (1 420 pruebas), el
build y las e2e de facturación, configuración, cuenta, alergias y pedidos
contra la base local.

## Para el dueño

- **Apagar Facturación** con el SRI en producción ahora pide tu contraseña,
  el código de tu app y un motivo; si se apaga, las ventas quedan en
  «Ventas sin comprobante».
- **Pasar a producción, quitar la firma y cambiar el RUC, la razón social o
  lo que sale en la factura** también piden reautenticarte.
- **«Emitir de nuevo»** aparece en una factura de producción rechazada: la
  deja «Reemplazada» y saca otra con el siguiente número.
- **Tus pruebas en celcer** (Q-B3.3) cierran F-172: incluye una factura de
  12 platos con precios que redondean distinto.
