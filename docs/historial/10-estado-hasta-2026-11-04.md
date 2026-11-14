# 10 · Estado hasta el 4-nov-2026 (antes de la producción nueva)

> Copiado tal cual de `docs/10` el 5-nov-2026, al publicar el PR #132 en la
> producción nueva (`pbfzrteqrbbbzzordvgp`, `us-east-1`). Describe la
> producción vieja (`ewsjwcqnklixhgfstrix`, borrada por el dueño), la rama
> `integracion/2026-10-29` antes de fusionarse y la entidad de pruebas del SRI
> de esa base. Lo vigente está en `docs/10`.

## Estado actual (4-nov-2026)

**`origin/main`** = `f78f0cde` (el PR #130, solo `docs/10`) sobre `cde65b44` (el
PR #129), con 183 migraciones (`git ls-tree`, 4-nov); lo demás de esta sección
sigue igual desde el 27-oct.

**Producción** = `main` hasta el PR #129 (`cde65b4`), en
`ojo-del-amo.vercel.app`, con la base `ewsjwcqnklixhgfstrix` (región
`ca-central-1`). Última migración aplicada: `20261027640000`. En producción no
existe `supabase_migrations.schema_migrations`: las migraciones se aplican con
respaldo antes (`docs/08`); las 81 del PR #129 entraron en una sola
transacción con `herramientas-claude/aplicar-lote.mjs`, después de ensayarlas
sobre los datos reales en una transacción que se deshizo.

**Publicación total del 27-oct (PR #129, con el permiso del dueño):** todo lo
del plan de cierre que estaba en local (B1 a B11, la revisión a detalle y la
revisión final F-227 a F-232), con el `ci:local` final en verde sobre base
nueva (12 de 12 pasos, 370 e2e; `docs/historial/pruebas/2026-10-27-fase-b9-cierre-7.md`)
y las 17 Edge Functions desplegadas (`--use-api`: el empaquetado local no
pasa por Avast, F-228). Antes, el PR #128 (seguridad, Next.js 16.4.3).

**Producción vacía desde el 27-oct (decisión del dueño, con LIMPIAR):** se
vaciaron 104 tablas (14 236 filas de prueba: pedidos, carta, inventario,
compras, gastos, contabilidad, personal, marketing y bitácoras), la cuenta de
prueba del personal y los 21 archivos de Storage. Quedan la cuenta del dueño,
la empresa (las dos entidades legales, el emisor, el establecimiento, los
puntos de emisión y la firma), los dos locales con sus cajas y zonas, y la
configuración (`docs/08`, «Vaciado total de producción»). La web pública
queda sin carta hasta que el dueño cargue la real; los datos de la empresa
están en su escritorio. Pendiente en el panel: confirmar, como RRHH y como
contabilidad, el aviso de la tabla del IR de 2026 (G07) antes de aprobar una
nómina.

## Rama única sin publicar: `integracion/2026-10-29`

Solo en local y sin push: `origin/main` más `fase/cierre-post-sri`, los
arreglos del plan maestro del 29-oct y los lotes de la revisión, cada uno por
su rama `lote<N>/integracion` (`CONTRIBUTING.md`). Con el lote 6, 255
migraciones, 72 fuera de producción (`comm` de los dos `git ls-tree`, 4-nov);
la base del dueño tiene 246 (consulta de solo lectura a
`supabase_migrations.schema_migrations`, 4-nov: la última, `20261104110000`):
las 9 del lote 6 están sin aplicar. Las ramas del 15-oct no se fusionan.

| Lote | Frentes | Decisiones | Filas nuevas de `docs/41` | Migraciones, en el orden en que se aplican | En la base del dueño |
| --- | --- | --- | --- | --- | --- |
| 28 y 29-oct | `fase/cierre-post-sri` | — | — | `20261028010000`, `016000`, `017000`, `018000`, `019000`, `020000` y `021000` | Aplicadas el 28 y el 29-oct |
| 29-oct | A1 a A9, B1 a B5 y E8a (plan maestro) | D48, D50 a D60 | F-253 a F-364 (la revisión E5) | `20261029100000`, y las diez de `20261029110000` a `20261029220000` | Aplicadas el 29-oct |
| Lote 1 (3-nov) | `lote1/t1` a `t9` | D61 a D84 | F-365 y F-366; F-367 a F-386 al ponerse al día (`7281163a`) | Las 16 de `20261029230000` a `20261029345000` | Aplicadas (217, `1fb48ec1`) |
| Lote 2a (3-nov) | `lote2/u1` a `u4` | D49, D85 a D92 | — | Las 9 de `20261030010000` a `20261030048000` | Aplicadas (226, `66054802`) |
| Lote 2b (4-nov) | `lote2b/v1` a `v5`, `w1`, `w2` y `w5` | D52, D93 a D106 | — | Las 11 de `20261030100000` a `20261030175000` | Aplicadas (237, `f3a7d1aa`) |
| Lote 4 (4-nov) | `lote4/p1` a `p4`, `p6` y `p7` | D109 a D113 | F-387 a F-415 | `20261103120000`, `121000`, `122000`, `123000`, `124000` y `126000` | Aplicadas (243, según la integración del lote 5, `42d02333`) |
| Lote 5 (4-nov) | `lote5/nomina` y `lote5/sucursales` | D114 a D116 | F-440 y F-441 | `20261104100000`, `105000` y `110000` | Aplicadas (246, `7c34564f`) |
| Lote 6 (4-nov) | `lote6/k1`, `r1`, `r2`, `r3` y `r4` (integrados en `lote6/integracion`) | D117 a D121 | F-467 a F-482 | `20261104120000`, `125000`, `130000`, `135000`, `136000`, `137000`, `140000`, `145000` y `150000` | Sin aplicar (ensayadas juntas y en orden con rollback, 4-nov) |
| Lote 7 (4-nov) | `lote7/marca`: el logo oficial, el tema claro y las fotos de la portada (`docs/07`) | — | F-485 | Ninguna | — |
| Lote 7 (4-nov) | `lote7/produccion-pbfz`: la producción pasa a `pbfzrteqrbbbzzordvgp` (`us-east-1`), el host de los comprobantes y la política `2026-11-04` con los servidores en Estados Unidos; el orden, en `docs/08`, «Publicar en un proyecto nuevo» | D122 | — | `20261104160000` | Sin aplicar (ensayada con rollback, 4-nov) |
| Lote 7 (4-nov) | `lote7/horario-de-pedidos`: la web recibe pedidos y reservas solo dentro del horario de Configuración → Negocio (también por la API); el panel registra siempre y avisa. **Con el horario sembrado (12:00 a 22:00; lunes desde las 18:00) el bloqueo actúa al aplicarla: antes, el dueño guarda su horario real** | D123 | F-486 | `20261104170000` | Sin aplicar (ensayada con rollback, 4-nov) |
| Lote 3 (4-nov, en curso) | `lote3/x1`, `x2` y `x3` | D107 (x1) y D108 (x2) | F-416 a F-439, F-442 a F-449 y F-451 a F-466 (x3); x1 y x2 no suman filas: ponen al día F-354 a F-357 y F-361 | Ninguna | — |

**Antes de publicar** (en una ventana, con el permiso del dueño, «a limpio»):
1. E11: la corrida completa sobre una base nueva, con respaldo, `db reset`,
   `npm run ci:local -- --guardar` y la base del dueño restaurada (F-106,
   `docs/08`). La primera, el 4-nov sobre `7c34564f` (los lotes 1, 2a, 2b, 4 y
   5), tuvo fallas (1 suite SQL, 2 verificaciones del esquema y 5 e2e) que se
   arreglaron sin tocar la app, y lo arreglado se volvió a correr en verde
   (`a8e62e25`; el detalle, en el historial por frente). La del código con el
   lote 3, sobre `02bf8a44`, en verde (12 pasos, 389 e2e;
   `docs/historial/pruebas/2026-11-04-integracion-2026-10-29-3.md`). Falta
   repetirla entera con el lote 6.
2. Los tipos tienen las 255: el generador de la CLI (pg-meta v0.100.0) con las
   9 del lote 6 aplicadas dentro de una transacción que se deshizo da byte a
   byte `lib/database.types.ts` (D121); al aplicarlas, `npm run types:gen` lo
   confirma, y se regeneran si entra otra migración.
3. La limpieza de restos con D113 (`scripts/limpiar-restos-de-pruebas.mjs
   --confirmar`, con respaldo), pendiente desde el lote 4 (sin verificar).
4. Las 63 migraciones en producción, en orden y con respaldo (`docs/08`), y las
   Edge Functions que cambian (`git diff --name-only origin/main HEAD --
   supabase/functions` y sus importaciones, 4-nov): `ai-weekly`,
   `compliance-reminders`, `sri-invoices` y `staff-accounts`, más `integrations`
   y `translate`, que importan `_shared/smtp.ts` o `_shared/ai`.
5. `npm run ai:eval` con una clave real (`docs/16` §9): D85 cambió el esquema,
   la skill y los ejemplos sin medirla (hallazgo del frente u2).

## El plan del dueño (fase 2): qué falta

| Fila | Qué | Estado |
| --- | --- | --- |
| 1.1–1.9 | Desbloquear ya (G02b, IA, cerrar sesión, mapa, formas de pago, topes de la IA, CI barata, respaldo en la laptop) | Hecho; 1.1 (clientes frecuentes) está apagado en la base local del dueño: el panel pide encenderlo recién con la política v2 (`docs/32`, H18; `admin.loyalty.module_off`). En producción, sin verificar |
| 2.1–2.5 | Celular y panel más cómodos | Hecho (2.1, 2.2 y 2.4 el 20-oct) |
| 3.1–3.4 | SRI en el acto, Gerencia → Facturación, cobrar con comprobante, revertir con huella | Hecho el 20-oct |
| 3.5 | Cancelar y corregir pedidos (P4, P5 y P6) | P4 hecho el 20-oct (PR #103), **P4b** (PR #111: la devolución en dos pasos y R1/R2 en la base) y **P4c** (PR #112, 21-oct: los botones, revertir en dos pasos y nada se borra, R6). Después, **R5 y F-16b** (PR #113: la cuenta de pérdidas y los avisos de las tareas) y **R4 y R1** (PR #114: la reserva se factura al consumirse; la política de devolución, antes de cobrar). **P5** (PR #115, 21-oct): corregir un plato y dar una cortesía. **P6a** (PR #117): quitar un plato con devolución en dos pasos. **P5b** (PR #119): las pérdidas por plato, motivo y turno, y la calidad por plato en Marketing. **P6b** (PR #123): la nota de crédito parcial al quitar un plato de un pedido facturado. **Hecho** |
| 3b | Tarjeta en línea (PayPhone), construida apagada | **Hecho el 21-oct, apagado** (PR #126 y #127). 3b.1: la base y las Edge Functions. 3b.2: la opción en la web, la vuelta desde PayPhone, «Pagar con tarjeta» en el seguimiento, el interruptor y la tarjeta de Integraciones. 3b.3: anular el mismo día por la devolución en dos pasos y la tarjeta en la factura. Se enciende en 9.3, con las claves de PayPhone, el dominio propio y la política nueva |
| 4.1–4.5 | Reservas grandes y anticipo: precio especial, anular a tiempo lo que no se paga, anticipo del 50 %, stock el día de la reserva, factura del anticipo (si el contador lo pide) | En producción: **4.2** (PR #105: cada 15 minutos, con los plazos de Configuración → Datos), **4.4** (PR #118) y **4.5** (PR #114: la reserva se factura al consumirse y el anticipo no se factura, R4; falta que el contador lo confirme). **4.1 y 4.3 en producción desde el PR #129 (27-oct)**, dentro de 6.1: los especiales para reservas desde 20 personas (el dueño descartó el precio rebajado) y el anticipo, todo o la mitad, con «Pagos de la reserva» |
| 5.1–5.5 | Carta, plato, capas y 3D | **5.4 hecho** el 14-oct (los prompts) y **5.5 en parte** (la Oveja Negra de prueba). **5.3 (capas en 2D) en producción desde el PR #129**, en la pantalla del plato de 6.1. **5.2, parte 1, también** (B1 del plan de cierre): los platos servidos con su opción y sus porciones en las ranuras, el panel revisa el GLB al subirlo, y Corte de Brazo y Pierna, Seco de Chivo y Parrillada de pollo cargados en la base local (`docs/14`; F-74 y F-75). Lo que queda de 5.2 (orden por altura, extra = capa, armar desde la receta) y **5.1** (personalización desde la receta) quedan como **trabajo futuro** (decisión del dueño del 25-oct: faltan las recetas reales y los datos de cocina de Q-B1.3); las 7 hamburguesas siguen en capas 2D y los ingredientes personalizables se cargan a mano en cada plato |
| 6.1–6.10 | El pedido guiado en pasos (6.1), la pantalla del plato, el pedido que no se pierde, el comprobante después, alergias, términos una vez, sonido y avisos, y la guía de RRHH y contabilidad | **6.7, 6.8 y 6.10 en producción** (PR #125): el tono de cada estado, la voz y la vibración con «Activar sonido», Configuración → Avisos y la guía de RRHH y Contabilidad. **6.9 hecho, apagado** (commit `0c3537f`, en producción desde el PR #129): los avisos con el teléfono bloqueado; se encienden cuando la política nueva los cuente. **6.1 completo, en producción desde el PR #129** (`docs/42`): A (el pedido guiado), B (las reservas por cuentas, B-1 a B-5, con la revisión adversaria F-58 a F-70 y dividir la cuenta al llegar), C («Nueva orden» del panel) y el domicilio desde el local más cercano. Dentro de 6.1 quedaron **6.2** (la pantalla del plato), **6.3** (el pedido no se pierde) y **6.5** (alergias por plato, con el diseño del prototipo; falta el visto bueno final del dueño). **6.6** (B6.2: sin cuenta, el teléfono recuerda la versión) y **6.4** (B6.1, el comprobante después), también en producción desde el PR #129 |
| 7.1–7.4 | Marketing con IA: imágenes y video | **7.2 y 7.3 en producción desde el PR #129** (B8.4 a B8.6: los prompts en el guion y las imágenes desde la foto real, con su tope); 7.1 es una prueba a mano del dueño y el video por la API (B8.7) queda para después del piloto |
| 8.1–8.5 | Cierre técnico: panel traducido entero, deuda técnica, «las facturas no cargaron al cambiar de idioma», documentación y la web en los otros 5 idiomas | **8.5 hecho el 21-oct** (PR #120: la web pública revisada en los 5 idiomas, F-48). **8.2 hecho, en producción desde el PR #129** (PR #124: los alérgenos de un plato de una vez, F-54; la sucursal obligatoria; los mensajes por página. PR #129: lo vencido de RRHH se anonimiza, R6, commits `0da208a` y `1eb54d4`, y las pantallas con permisos, DR34; el grafo se rehízo el 21-oct). La auditoría súper exhaustiva por partes fue B9.3, cerrada. **8.3 hecho** (F-01 cerrada en el PR #110: la e2e `idiomas-panel` abre Gerencia → Facturación con los 7 idiomas). Lo demás sigue pendiente. 8.1: los textos fijos de las pantallas viejas ya son claves (B7.6, F-104, PR #129), pero el panel tiene unas 2.900 frases en inglés en fr, it, de, pt y zh; mientras tanto, el panel ofrece solo es y en (F-23) |
| 9.1–9.5 | Lo legal: política y términos nuevos, publicarlos, encender la tarjeta, SRI de verdad y los anticipos | Pendiente; depende del abogado y del contador |

## SRI: pruebas con el RUC del autor

- El SRI aprobó el RUC del autor para **pruebas**, solo «Factura» (17-oct;
  RIMPE Negocio Popular, persona natural, sin contabilidad). No pudo pedir
  notas de crédito: ya tenía una solicitud aprobada.
- En producción hay una **entidad de pruebas aparte**: sucursal «Pruebas SRI
  (no usar)» (la web pública no la ve), «Caja pruebas SRI» con el
  establecimiento 001 y el punto 001, y el emisor en ambiente 1. La entidad
  del restaurante no se tocó. Su firma vale hasta el 2027-09-04.
- **Configuración → Facturación maneja cualquier entidad desde el 20-oct**
  (PR #106): un selector arriba elige la de pruebas o la del restaurante.
  «Pasar a producción» solo aparece en la principal. La entidad de pruebas se
  creó con las RPC del panel desde `herramientas-claude/sri-pruebas/` (fuera
  del repositorio, con los datos personales).
- Facturas de prueba: la 1 volvió NO AUTORIZADA (error 39, arreglado en el PR
  #95); la 2 quedó AUTORIZADA (13:10); con P1+P2 en producción, la 3 se
  facturó sola al cobrarla y quedó **AUTORIZADA en 4 segundos** (16:48). El
  vaciado del 27-oct las borró de Gerencia → Facturación.
- **`module_facturacion` está encendido** (lo exige la entidad de pruebas).
  La entidad del restaurante no tiene emisor: una venta cobrada del
  restaurante queda como «venta cobrada sin comprobante» (`not_configured`),
  sin enviar nada al SRI. Desde el 11-oct no hay ventas reales en el sistema.
- **Desde la PC del autor (22-oct, rama `fase/pedido-guiado`):** con
  `SRI_REAL_TEST_FROM_LOCAL=1` en las variables de `functions serve`, la copia
  local manda el ambiente 1 al SRI de pruebas (docs/22 §3.4); el 2 nunca sale
  desde local. Sirve para probar las facturas de las reservas (anticipo y
  resto) antes de publicar. La firma cargada en local se borra al terminar.
- **Para producción:** el RUC y la firma del restaurante, el régimen que
  confirme el contador, pedir en SRI en Línea la autorización de producción
  (factura y notas de crédito) y dejar de facturar a mano el mismo día. La
  entidad de pruebas nunca pasa a producción.

## Datos de prueba en producción

Solo la entidad de pruebas del SRI (ver «SRI: pruebas con el RUC del autor»):
su sucursal, su caja, el emisor en ambiente 1 y la firma del autor, que se
quitan en S13. El vaciado del 27-oct borró lo demás: los 9 pedidos «PRUEBA
Claude», su motorizado y las ventas de prueba del SRI (`docs/08`, «Vaciado
total de producción»).
