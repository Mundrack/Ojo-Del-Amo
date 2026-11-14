# 10 · Estado del proyecto y pendientes

> **Lee esto al empezar una sesión.** Dice qué está en producción, qué está
> en la rama sin publicar, qué falta y qué está roto a sabiendas. Es corto
> (menos de 300 líneas, `docs/40` mejora 2). El detalle está en `docs/historial/`:
> lo publicado hasta el 20-oct ([`10-estado-hasta-2026-10-20.md`](historial/10-estado-hasta-2026-10-20.md))
> y del 20 al 27-oct ([`10-estado-hasta-2026-10-27.md`](historial/10-estado-hasta-2026-10-27.md)),
> y la rama, frente por frente ([`10-integracion-2026-10-29-por-frente.md`](historial/10-integracion-2026-10-29-por-frente.md)).
> **Regla:** al publicar una fila, su detalle va a `docs/historial/` y aquí
> queda una línea; un frente nuevo deja su párrafo en el historial por frente
> y su fila en la tabla de la rama.

## Estado actual (5-nov-2026)

**Producción** = `main` en `3d07387a` (el PR #134, publicado el 5-nov con el
permiso del dueño, sobre el PR #132 del 4-nov), en `ojo-del-amo.vercel.app` (las funciones de Vercel
corren en `iad1`, Washington D. C.), con la base `pbfzrteqrbbbzzordvgp`
(`us-east-1`). La base vieja (`ewsjwcqnklixhgfstrix`, `ca-central-1`) la borró
el dueño; lo de entonces está en
[`historial/10-estado-hasta-2026-11-04.md`](historial/10-estado-hasta-2026-11-04.md).

- **Migraciones:** 263, la última `20261105150000` (F-490 y F-491), con su historial en
  `supabase_migrations.schema_migrations`. Se aplican con `db push`, ensayo y
  respaldo antes (`docs/08`).
- **Variables de Vercel:** las de Production y Preview apuntan a pbfz.
- **Verificada (4-nov):** `/api/health` responde con la base, y la portada,
  `/menu` y `/login` dan 200, sin errores en los registros.
- **Limpia:** los datos de prueba se borraron el 4-nov, con respaldo
  (`herramientas-claude/prod-pbfz-2026-11-04/limpieza/`). Hay 0 pedidos, 0
  movimientos y el stock en 0; la bitácora guarda solo los cambios de rol y la
  limpieza.
- **Respaldos:** el nocturno de GitHub y el vigilante apuntan a pbfz. La
  restauración se probó en una pila aislada (issue #133, cerrado).
- **Cuentas:** dos de administración; una ya tiene la app autenticadora.
- **Módulos opcionales:** todos apagados.
- **Horario:** el de ejemplo (lunes de 18:00 a 22:00 y los demás días de
  12:00 a 22:00). D123 lo hace cumplir al público.
- **Carta (5-nov, con la autorización total del dueño):** se cargaron los
  precios, las opciones y las recetas que dio la dueña, con respaldo antes
  (`2026-11-05-antes-antes-carta-5nov`) y por las RPC del panel, con la sesión
  del dueño (`herramientas-claude/prod-pbfz-2026-11-05/carta/`):
  - 47 platos visibles: 46 salen «Agotado» por el stock en 0, y el Café
    americano queda sin receta (la excepción de D124);
  - 13 platos ocultos, sin receta;
  - 56 insumos y 259 líneas de receta;
  - en las hamburguesas doble y triple sube solo la carne, y la Big Smash no
    tiene doble.

## Para abrir las ventas

**El dueño, en el panel.** Los datos privados se escriben solo ahí, nunca en el
repositorio:
1. La app autenticadora en la segunda cuenta de administración.
2. **Gerencia → Sucursales → Entidades legales:** el régimen «RIMPE negocio
   popular». Sin régimen, la factura saldría con la tarifa general (15 %);
   `sri_tax_rate` da 0 %, código 0, con `rimpe_popular` (comprobado el 5-nov).
3. **Configuración → Facturación:** el emisor, el establecimiento 001, el
   punto 002, el siguiente secuencial (731) y la firma, primero en el ambiente
   de pruebas del SRI (`celcer`). Antes, pedir en SRI en Línea el ambiente de
   pruebas para el RUC del restaurante.
4. **Configuración → Pagos:** la cuenta bancaria. Con ella aparecen el
   domicilio y las reservas en la web.
5. **Configuración → Negocio:** el horario real y, porque la LOPDP pide
   identificar al responsable, la razón social, el RUC, el correo de
   privacidad, el año de apertura y el pin del local. El 5-nov los cinco
   estaban vacíos; la política los muestra en cuanto se cargan.
6. **Configuración → Envíos:** los tramos reales. Hoy están los de prueba
   (100, 300 y 400 m).
7. **Correo:** el SMTP de Supabase Auth y el de facturas, con la contraseña de
   aplicación de Google (plantillas en
   `docs/dueno/plantillas-correo-supabase.md`).
8. **La toma de inventario** con sus costos.

**Recetas y porciones (5-nov, la salida pasa a la semana del 9-nov, decisión del
dueño):** la revisión de la carta real encontró recetas que no cuadran:
- la opción «papas cocinadas» de los 9 platos fuertes no descuenta papas;
- «1 puñado» de vegetales;
- la hamburguesa infantil sin carne;
- las picadas sin pollo ni chorizo;
- el combo sin gaseosa;
- la de pollo, que sube queso y tocino.

Pan, queso, tocino, lechuga y piña se compran por paquete o enteros. La idea
del dueño, contar por porciones, ya la hace D128. El plan y las hojas para
llenar están en el Excel del escritorio, «Recetas y porciones»; lo genera
`herramientas-claude/prod-pbfz-2026-11-05/informe-recetas/`, con la carta
leída en solo lectura. Después del día de cocina se cargan con respaldo y
ensayo las unidades de uso, los factores y las recetas. Queda pendiente un
cambio chico: Compras sugeridas, también en la unidad de compra.

**Horario, año y correo de privacidad: cargados el 11-nov.** Los cargó Claude
con la autorización del dueño en el chat. Antes hubo un respaldo
(`2026-11-11-antes-horario-y-correo`) y un ensayo con rollback, y se cargaron
por `update_business_profile` con la sesión del dueño
(`herramientas-claude/prod-pbfz-2026-11-11/horario/`).
- **El horario:** lunes cerrado; martes a viernes de 12:30 a 22:00; sábado de
  12:00 a 22:00; domingo de 12:00 a 21:00. Queda con `hours_confirmed`.
- **El año** es 2023, y el **correo de privacidad**, el Gmail de la titular.
- **Lo que no se tocó:** el RUC, la razón social y el pin siguen vacíos, porque
  los carga el dueño.
- **Comprobado en vivo:** la política muestra el correo, y la portada muestra
  el año y el horario.

**Preguntas abiertas a la dueña:**
[`dueno/informes/revision-2026-11-05/pendientes.md`](dueno/informes/revision-2026-11-05/pendientes.md).
Son los precios por aclarar, las recetas que faltan, las cantidades sin
confirmar, lo que trae cada paquete, los feriados y los tramos de envío.

**Abogado:**
[`dueno/informes/revision-2026-11-05/revision-legal-para-el-abogado.md`](dueno/informes/revision-2026-11-05/revision-legal-para-el-abogado.md).
El PDF, con espacio para el dictamen y la firma, está en el escritorio del
dueño. Lo más grave es que el anticipo de las reservas (50 % o 100 %, 48 horas,
retención si el cliente no llega) no está publicado en ningún lado.

## Publicado el 5-nov: el lote de la dueña (PR #134)

Salió de `origin/main` el 5-nov y se publicó el mismo día (`fase/post-publicacion-5nov`). Primero la
documentación (este `docs/10` y su historial, D124, las dos revisiones para el
dueño y las correcciones de la revisión legal); después el lote de la dueña,
un commit por punto, con sus migraciones aplicadas en la base local del dueño
(respaldo antes de cada una en `herramientas-claude/respaldos-local/`):

| Punto | Qué | Migración | Hecho en local | Falta |
| --- | --- | --- | --- | --- |
| 1 · F-487 | El menú «Más» del ticket ya no queda recortado (abre hacia arriba si no cabe) | — | Unitarias; e2e de `cobro.spec.ts` y `celular-tableta.spec.ts` (ver abajo) | Que la dueña lo vea en su teléfono |
| 2 · D125 | Los feriados uno por uno (Configuración → Negocio) | `20261105100000` | `verificar-horario-de-pedidos.sql` §1–§8 y unitarias | Qué feriados abren y con qué horario (`pendientes.md` §3.1); el calendario de 2027 |
| 3 · D126, D127, F-488 | Platos solo ciertos días, cambios sin costo y el stock por línea (`create_order` v32) | `20261105110000` | `verificar-carta-por-dias.sql`, `verificar-personalizacion.sql` §5–§6 (§6a falla con la v31) y unitarias | Marcar el Yaguarlocro; qué ingredientes de cada hamburguesa van en el grupo; si a medianoche cuenta el día del calendario |
| 4 · D128 | Compras por paquete (`register_purchase` v8) | `20261105120000` | `verificar-gastos-y-compras.sql` §5 y unitarias | Cuánto trae cada paquete (`pendientes.md` §3.6) |
| 5 · D129 | Alérgenos piña y ajo; el tope de alergias es el del tipo (`create_order` v33) | `20261105130000` | `verificar-personalizacion.sql` §7 y unitarias | Si la mostaza se quita |
| 6 · D130, F-489 | Fijar o cambiar el número de las facturas pide la reautenticación fuerte | `20261105140000` | `verificar-sri-s15.sql` §11 (falla con la v2) y unitarias | — |
| 7 · F-490, F-491 | De la revisión adversaria: un «quitar» repetido con el id en mayúsculas dejaba extras gratis; la cuenta no guardaba 13 o 14 alergias | `20261105150000` | `verificar-personalizacion.sql` §8 y `verificar-alergias-cuenta.sql` §6 (las dos fallan sin la migración) | — |

- **Migraciones:** las 6 aplicadas en pbfz con `db push` (263; la última,
  `20261105150000`), y en la base local del dueño, restaurada después de la corrida.
- **Corrida 7 sobre una base nueva (5-nov, 14:27):**
  - las 118 suites SQL, el candado, la carga y el build, en verde;
  - 402 e2e pasaron;
  - fallaron dos cosas:
    - el SRI de `verify:schema` (12) y `facturacion.spec.ts`, porque las
      funciones se levantaron sin el proxy de npm (trampa 14; `docs/08`);
    - la e2e nueva de F-487 desde 430 px, porque la prueba no dejaba el botón
      al pie (se arregló la prueba).

  Lo que falló se repitió en verde:
  - `verify:schema`, 2934/2934 con las funciones por el proxy;
  - las 15 e2e, con `CI_LOCAL_E2E_ONLY`.

  Con F-490 y F-491, otra vez sobre una base nueva: las 118 suites SQL y
  `verify:schema` sola (2934/2934). F-492 y F-493 son de las pruebas, no del
  código.
- **Cómo se publicó (5-nov, con el permiso del dueño:** «revisa todo… testea
  sino corrige y súbelo a producción»):
  1. El respaldo cifrado `2026-11-05-antes-antes-lote-5nov`, con las 4 huellas.
  2. El ensayo de las 6 migraciones sobre los datos de pbfz en una transacción
     que se deshizo: los conteos no cambiaron y anon no ve nada nuevo.
  3. `db push`.
  4. El PR #134, con la CI liviana y Vercel en verde.
  5. La función `translate`, desplegada con `--use-api`: cambió el glosario
     de los alérgenos.
- **Lo que se comprobó después:**
  - `/api/health` con la versión `3d07387` y la base;
  - la portada, `/menu`, `/login`, `/pedido` y los textos legales en 200;
  - por la API pública: 46 agotados, el horario abierto y 47 platos;
  - anon recibe 401 en la tabla de feriados y en las RPC nuevas;
  - ningún error en los registros de Vercel.
- **Para la dueña:** marcar el Yaguarlocro solo para sábados y domingos y los
  grupos de cambio de cada hamburguesa (en Menú), los feriados que abren y lo
  que trae cada paquete (`dueno/informes/revision-2026-11-05/pendientes.md`).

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

## SRI

- **La base nueva no tiene emisor, puntos de emisión ni firma** (5-nov).
  `module_facturacion` está apagado. La entidad de pruebas del autor y sus
  facturas de prueba eran de la base vieja (el historial).
- **Datos del restaurante (5-nov, de la dueña):** RIMPE negocio popular,
  factura electrónica con IVA 0 % (el negocio popular puede elegirla, LRTI
  art. 97.7 c), establecimiento 001, punto 002 y siguiente secuencial 731,
  con la misma firma. Los carga el dueño en el panel.
- **El paso a producción:** pruebas en `celcer` con el RUC del restaurante;
  después, la autorización de producción en SRI en Línea (factura y notas de
  crédito). Desde ese día se deja de facturar a mano.

## Datos de prueba en producción

Ninguno desde la limpieza del 4-nov.

## Pendiente del dueño

- **De los lotes 4 y 5 (4-nov):** confirmar el signo de los negativos y la
  compra entera de lo que se cuenta por piezas (D109); cerrar octubre en
  Activos (D111); corregir en Configuración la razón social, el correo de
  privacidad, el nombre comercial y la dirección del Emisor, y revisar en
  Facturación el remitente, la copia y el RUC del proveedor (el Emisor se
  guardó el 28-oct con la dirección «VERIF»); tras la próxima limpieza
  `--confirmar`, el correo de privacidad (la LOPDP pide un contacto) y el
  presupuesto de octubre (hallazgos del frente p7); si se reanuda
  `unpaid-expiry` (F-269); y, del lote 5, qué informes se parten por sucursal (D116); del lote 6,
  confirmar lo de negocio del stock por sucursal (D117: una receta, el
  objetivo y el mínimo para cada sucursal; una nueva empieza en 0; a
  domicilio la web mira la principal, y con dos o más sucursales el aviso
  de agotado al confirmar no siempre es cierto; D-2 de `docs/29` queda decidida).
- **Contador y abogado, lo nuevo:** la sección H de `preguntas.md` (nómina);
  las de `docs/dueno/informes/revision-2026-10-30/contabilidad-segunda-revision.md`
  (el IVA del anticipo, la cuenta de la baja de un bien y el impuesto diferido
  de una persona natural); la de D100 (la factura a consumidor final con la
  forma de pago equivocada); las de `docs/37`, y F-434 y F-437.

- **Comprobar en sus equipos:** 2.1 en su iPhone y 2.4 en su PC (crear un
  plato de prueba y ver que se traduce).
- **De la marca (lote 7, 4-nov):** el dibujo del cordero no es el mismo en el
  logo claro y en el oscuro (cabeza, cuello y hoja): decidir si se igualan;
  ver en local el tema claro nuevo (F-485) y el logo en la web, el panel, la
  pestaña y el iPhone; aprobar las fotos recreadas con IA antes de publicarlas
  (su LEEME lo pide; en el fondo de tres se lee un letrero «El Ojo del
  Amo» en un salón que pudo dibujar la IA); subir en Menú la foto del Rack de Cordero, el
  Yaguarlocro y la Super Parrillada para que sus tarjetas de la portada la
  tengan; si quiere el logo en la ficha de Google (`logo` del JSON-LD), y si
  el ícono de la app y la imagen al compartir van con la versión oscura o la
  clara.
- **Envíos:** el pin del local y los tramos de envío reales.
- **RRHH:** confirmar que los errores se muestran como información y no se
  descuentan del sueldo.
- **Contador:** el régimen del restaurante y confirmar dos decisiones del
  dueño (20-oct): el anticipo no se factura hasta cerrar la cuenta (8c) y la
  cuenta de las pérdidas.
- **Botones del pedido:** ya en producción (PR #112). Probarlos en Órdenes
  y responder la pregunta 3 de §7 de
  `docs/dueno/negocio/flujo-del-pedido-y-botones.md` (el pedido pagado que
  no se retira).
- ~~**F-46 de `docs/41`**~~: decidido (Q-B6.4, «Volver a la cocina» con
  motivo) y en producción desde el PR #129.
- **Abogado:** la revisión del 5-nov con su dictamen y su firma (fila 9.1;
  «Para abrir las ventas»).
- **App autenticadora (MFA):** falta en la segunda cuenta.

**Decisiones de la revisión de P2** (el 20-oct el dueño decidió que nada se
borra, R6; en `docs/41`, F-19 y F-20 cerradas y F-18 mitigada):
1. La semilla de demostración nace como invitado, así que su marca la puede
   poner cualquiera al crear un pedido; ese pedido, sin factura, lo puede
   cobrar o revertir la sesión del dueño por PATCH junto con una fecha nueva.
   El vaciado del 27-oct borró la semilla, pero la exención (R37) sigue en
   producción. El 28-oct se decidió quitarla, no dejarla «solo local»: la
   migración `20261028017000` (en `integracion/2026-10-29` y aplicada en la
   base del dueño; sin publicar) la saca
   de `orders_action_guard`, `orders_auto_invoice` y `create_order`, y borra
   `is_demo_order` y las dos `demo_*_delivery_locations`; el sembrador R37 se
   retiró (lo reemplaza B5, `npm run demo:operacion`). Faltan el `ci:local`
   sobre base nueva y publicarla antes de cargar la carta real (F-18 de
   `docs/41`; las fechas que el dueño todavía cambia por PATCH van aparte,
   F-241).
2. ~~El dueño puede borrar pedidos por la API~~: cerrada en P4c (PR #112).
   Nadie borra pedidos por la API (R6).
3. ~~La semilla genera cédulas sintéticas válidas~~: el vaciado del 27-oct
   las borró de producción (F-20).

## Bloqueantes para operar de verdad

1. **Faltan recetas y stock.** Desde el 5-nov hay 46 platos con receta en
   producción, pero el stock está en 0, así que salen «Agotado» hasta la toma
   de inventario. Las recetas que faltan son las de la sección 3.4 de
   `dueno/informes/revision-2026-11-05/pendientes.md`; sin receta, el plato
   queda oculto ([D3](09-decisiones.md); la única excepción es D124).
2. **«Confirm email» está activo** (`mailer_autoconfirm: false`): quien se
   registra no entra hasta confirmar por correo. La recomendación (DR21) es
   mantenerlo y configurar un SMTP propio: el correo de Supabase tiene un
   límite bajo por hora. Es ajuste del dashboard, no SQL.
3. **Credenciales:** ninguna contraseña se escribe en el repo ni en el chat;
   si ocurre, se rota. La `sb_secret_` del proyecto anterior
   (`vqxcjiuhyldmbonpxvrd`) circuló en texto plano: rotarla si sigue vivo.
4. **Datos del responsable en la política de privacidad y en los
   términos:** desde DR43 no están en `lib/legal.ts` (que solo guarda el
   nombre comercial y el WhatsApp de respaldo): la razón social, el RUC, la
   dirección, el correo para ejercer derechos y el año de apertura salen de la
   base (Configuración → Negocio), y `/privacidad` y `/terminos` muestran los
   cuatro primeros si están cargados (`components/public/LegalDocument.tsx:89`
   y siguientes). La LOPDP pide identificar al responsable, y en producción
   están vacíos (consulta de solo lectura, 5-nov): los carga el dueño
   («Para abrir las ventas», punto 5).

## Deuda técnica conocida

| Qué | Dónde | Gravedad |
| --- | --- | --- |
| Cédulas sin cifrar en reposo | `profiles.cedula`, `orders.billing_id` | Media: protegidas por RLS y cifrado de disco; H16 solo cifra (HMAC) la del programa de clientes frecuentes. Riesgo aceptado provisional en `docs/00` |
| Textos fijos en español en pantallas viejas del panel | Unas 50 líneas: el inicio del panel, los gastos, los extras del plato, Datos y otras pantallas viejas | Cerrada en el PR #129 (B7.6, F-104 de `docs/41`): pasaron a claves `admin.*` y `i18n:check` revisa todo el panel. Quedan el panel en los otros 5 idiomas (8.1, F-23) y el formato de los números en tres tablas de Marketing (B7.7) |
| La CPU de la Edge Function del SRI | `sri-invoices` | Baja: medida el 20-oct (~75 ms por factura), tandas de 5 (`docs/22` §3.8) |
| La nota de crédito parcial (P6b) | `issue_credit_note`, `electronic_invoice_lines` | Cerrada en el PR #123: quitar un plato de un pedido con factura con datos pide su nota parcial (`docs/39` §9). Solo las facturas de antes de P6b siguen bloqueadas |
| Dos pedidos «cancelados y cobrados» de antes (la conservación los dejaba así) | Producción, datos de la semilla o de pruebas | Cerrada el 27-oct: los borró el vaciado total de producción (F-22 de `docs/41`) |
| La merma de un pedido anulado iba al costo de ventas | `acct_inventory_day_target` | Cerrada en el PR #113 (R5): va a «Cortesías y pérdidas de servicio», que el dueño elige en Contabilidad → Plan de cuentas |
| E9, el resto: índices de las claves foráneas, CHECK de rango, `anon` con privilegios por omisión y el despertador de la limpieza | Migraciones `20261030170000` y `20261030175000` (rama `lote2b/w5`, 3-nov) | Baja. Integrado en `integracion/2026-10-29` (`f38591af`, 4-nov) y aplicado en la base del dueño (`f3a7d1aa`, 237 migraciones): D105 (102 índices y 78 CHECK; F-358, F-359), D106 (`anon` sin secuencias ni lectura sin policy; F-374) y F-367 (las capturas sin usar y los archivos de facturas de prueba despiertan la limpieza); espera la corrida completa de E11. Quedan los CHECK de las 24 columnas de activos e impuesto diferido (B4, ciclo siguiente) |

## Trampas que ya costaron tiempo

1. **`lib/supabase/server.ts` en un Client Component** rompe el build de
   Vercel. Por eso existen los módulos `-pure.ts` ([D9](09-decisiones.md)).
2. **`--ojo-black` es crema en tema claro.** No es un error de nombres
   ([D11](09-decisiones.md)).
3. **La conexión directa a Postgres es IPv6.** Usar el «Session pooler», el
   de `us-east-1` desde D122 ([doc 08](08-entorno-y-despliegue.md)).
4. **`create_order` no lanza excepciones.** Revisar `error` **y**
   `result.ok` ([D6](09-decisiones.md)).
5. **Git en esta máquina se autentica como `ojodelamo`** para todo. Los repos
   personales de `Mundrack` fallarán al hacer push.
6. **`purchases.total` es columna generada.** No insertarla.
7. **GitHub Actions tiene 2 000 minutos al mes** (repositorio privado
   gratis). Se acabaron el 13-oct: la pesada corre a pedido (`ci-completa`,
   «Run workflow» o `npm run ci:local`, `docs/08`). Hasta el 1-nov los jobs
   fallaban sin pasos; después no se volvió a comprobar (la rama local no tiene
   push). Se publica con `ci:local` en verde y el preview de Vercel.
8. **El tope de CPU de una Edge Function es de 2 s por petición** y, en el
   runtime local, se suma entre peticiones a la vez del mismo worker. Dos
   tandas grandes del SRI a la vez dieron 503 («CPU time hard limit
   reached» en los registros del contenedor `supabase_edge_runtime_*`).
9. **Python en Windows escribe CRLF** con `write_text` si no se pasa
   `newline="\n"`; Prettier y Git lo corrigen al guardar, pero el archivo
   queda distinto mientras tanto.
10. **Claude Code corta los procesos en segundo plano** si la sesión queda
    quieta con poca memoria: `ci:local` se lanza en segundo plano y se vigila
    con bucles en primer plano de menos de 10 minutos.
11. **Las pruebas solo con el dueño no ven los huecos del personal**: él lo
    puede todo. Las pruebas SQL de permisos crean también personal con
    permisos acotados (`pg_temp.mk_staff`, `verificar-cancelar.sql`). Así se
    escaparon F-06, F-07 y F-09 de `docs/41`.
12. **`supabase migration up` en la base local vuelve a aplicar** lo que
    se aplicó a mano con psql (el historial no lo tiene) y la deja
    inconsistente (F-26). En local, las migraciones nuevas van con
    `npx supabase db reset` (rehace todo en orden, con la semilla) y después
    `npm run ci:local`.
13. **Si un build se corta (falta de memoria), borra `.next` antes del
    siguiente:** la caché de Turbopack queda dañada y el build falla en 2 s con
    «node process exited… 0xc0000142» (F-42). `rm -rf .next` y listo.
14. **Avast intercepta el HTTPS de Docker** (su «escaneo HTTPS» firma con
    «Avast Web/Mail Shield Root») y el runtime de las Edge Functions no confía
    en esa raíz: las que importan `supabase-js` no arrancan en local
    («worker boot error … invalid peer certificate: UnknownIssuer» en
    `docker logs supabase_edge_runtime_*`) y fallan el SRI, RRHH y las
    declaraciones (F-228); tampoco llegan al SRI de pruebas (`celcer`), que
    Avast también intercepta. Arreglo de fondo: en Avast, excepciones del Escudo
    web para `registry.npmjs.org`, `jsr.io` y `celcer.sri.gob.ec`; para probar el
    SRI, el análisis HTTPS apagado mientras dura la prueba. Mientras tanto: un proxy local del
    registro de npm con la raíz de Avast (`NODE_EXTRA_CA_CERTS`) y
    `functions serve --env-file` con `NPM_CONFIG_REGISTRY` apuntando a él
    (`docs/08`, «`npm run ci:local`»). Reiniciar el contenedor a mano lo apaga.
15. **Desde las 19:00 de Quito, `current_date` de Postgres (UTC) ya es
    mañana.** La app cuenta los días en hora de Ecuador; una prueba que
    pregunta por «hoy» con `current_date` o `toISOString()` falla solo de
    noche. En SQL, `(now() at time zone 'America/Guayaquil')::date`; en JS,
    `toLocaleDateString("en-CA", { timeZone: "America/Guayaquil" })` (F-227).
16. **Una suite que pasa sobre la base del dueño puede fallar sobre una base
    nueva** (su emisor, sus puntos de emisión, Facturación encendida, avisos
    legales confirmados). La CI corre siempre sobre una nueva: cada suite arma
    lo suyo (F-227, F-229).

Última actualización: **2026-11-05**: la producción nueva (pbfz) con la carta
de la dueña, y el lote de la dueña publicado (D125 a D130, F-487 a F-491); lo de la
producción vieja y de `integracion/2026-10-29` pasó tal cual a
`docs/historial/10-estado-hasta-2026-11-04.md`.
