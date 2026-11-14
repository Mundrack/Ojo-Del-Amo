# 10 · La rama `integracion/2026-10-29`, frente por frente (sin publicar)

> **Nada de esto está publicado.** Es lo que `docs/10-estado-y-pendientes.md`
> decía de la rama local `integracion/2026-10-29` (sin push) hasta el
> 4-nov-2026, movido aquí tal cual: un párrafo por integración y por frente,
> con sus decisiones, sus fallas, sus migraciones y su ensayo con rollback. El
> resumen por lote y lo que falta antes de publicar están en
> [`docs/10`](../10-estado-y-pendientes.md). Los párrafos van en el orden en que
> estaban; cada frente nuevo suma aquí el suyo.

**Rama única sin publicar (29-oct, plan maestro):** `integracion/2026-10-29`,
solo en local y sin push: `origin/main` más lo que no está en producción
(`fase/cierre-post-sri` y lo de la orden maestra del 28-oct). Las cinco ramas
locales del 15-oct no se fusionan: son copias de PR ya publicados
(`docs/dueno/informes/revision-2026-10-29/ramas.md`). El plan, con su avance,
está en `docs/dueno/planes/plan-maestro-2026-10-29.md`. Lleva F-233, F-85,
F-80, F-18, F-238 y F-242, F-235, las fechas del SRI en Gerencia →
Facturación, la cédula que trae los datos del comprador en «Cobrar» (F-245),
los platos agotados al elegir en «Nueva orden» (F-244, con F-252: con
Personalización apagada lo que se puede quitar sí cuenta), la orden del panel
cobrada al crearla que va a la cocina (F-246) y el ticket sin cobrar que admite
más platos con «Más» → «Agregar platos» (F-247 a F-250). Migraciones sin
publicar: `20261028010000`, `016000`, `017000`, `018000`, `019000`, `020000`,
`021000` y `20261029100000`, las diez del 29-oct (`20261029110000` a
`20261029220000`, aplicadas ese día en la base del dueño) y las 16 del lote 1
(abajo). Las siete del 28-oct están aplicadas y
registradas en la base local del dueño (la séptima el 29-oct a las 01:39, con
respaldo antes); `20261029100000` se ensayó con rollback en su base y en una
base nueva y se aplicó en su base el 29-oct a las 02:20, con el respaldo
`2026-10-29-0220` antes (191 migraciones). **Primer ciclo de base nueva (29-oct 01:38–02:17):** respaldo,
`db reset`, `ci:local` con 11 de 12 pasos en verde (las 371 e2e, las 2 749
verificaciones del esquema; la suite SQL 92 de 93 por F-252, ya arreglada) y la
base del dueño restaurada con las mismas filas
(`docs/dueno/informes/revision-2026-10-29/ciclo-base-nueva.md`). Antes de
publicar pasa el segundo ciclo (E11, 30-oct de madrugada). Quedan en GitHub, ya
fusionadas, las ramas de cada PR.

**Integración del lote 1 (3-nov, en la rama local `integracion/2026-10-29`,
aplicado a la base del dueño y sin publicar):** las nueve ramas `lote1/t1` a
`lote1/t9`, fusionadas en ese orden.
Además de los frentes de abajo trae la seguridad transversal (`lote1/t8`: D79,
D80 y D83; F-348, F-351 a F-353, F-360, F-362 y F-365; migración
`20261029330000`) y la web pública (`lote1/t9`: D81 y D82; F-244, F-337,
F-338, F-339 y F-349; migraciones `20261029340000` y `20261029345000`). D84:
dos parejas de frentes redefinían la misma función y la segunda deshacía a la
primera; `finance_pnl` v8 y `create_order` v29 se arman sobre la versión del
frente anterior, y queda F-366 para el contador. Al ensayar, la policy nueva de
los ajustes (D76) pasó a mirar el negocio, como pide F-127
(`verificar-policies-del-negocio.sql` §1). Ensayo con rollback de las 16
migraciones en orden sobre la base del dueño, una sesión por suite: las 91
suites de `scripts/sql/suite.json` que se corren así, en verde, con la base
como estaba el 30-oct (el 3-nov encendió nueve módulos, puso su sucursal en
Quito y cargó una firma del SRI: F-365) y la cuenta de prueba de D82; las
cinco del sembrador (`\gset`) y la de la limpieza final (`\ir`) no se corrieron;
la foto de la base, igual antes y después. Las 16 migraciones, en el
orden en que se aplican: `20261029230000`, `240000`, `250000`, `255000`,
`258000`, `270000`, `275000`, `278000`, `290000`, `300000`, `305000`,
`320000`, `325000`, `330000`, `340000` y `345000`. Se aplicaron a la
base del dueño el 3-nov a las 14:48, con el respaldo `2026-11-03-1448` antes
(217 migraciones), y `npm run types:gen` coincide con los tipos escritos a mano
salvo la forma de un arreglo de `orders_touch` (`1fb48ec1`). Faltan la corrida
de E11 y, al publicar, desplegar las Edge Functions que cambiaron
(`compliance-reminders`, `sri-invoices` y su `_shared/smtp.ts`).

**Integración del lote 2a (3-nov, en la rama local `lote2/integracion`, sin
aplicar ni publicar):** `lote2/u1` a `lote2/u4` fusionadas en ese orden
sobre `integracion/2026-10-29` (`7281163a`, ya con el lote 1), con D49 y
D85 a D92. Dos frentes redefinían `ai_week_input` desde la misma v3 (u2,
D86, y u3, D87): la de u3 se armó sobre la de u2 con una fusión a tres vías
de los cuerpos (v5) y `cadena-lote2a.test.ts` fija la cadena (D83, D84);
ninguna otra función tiene dos versiones en el lote y ninguna parte de una
del lote 1. Al juntarlos, «Copiar texto» usa la etiqueta «Hecho con IA» que
nombra lo que hay (D88) y el modelo ve hasta 8 fichas de la competencia y no
10, porque con el esquema de D85 el peor caso del resumen en el modelo de
respaldo pasaba el tope por llamada (D87). En `docs/00` la versión de u4
pasa a 1.73 y en `docs/43` sus casos, a CP-40 a CP-44. Ensayo con rollback
de las 9 migraciones en orden sobre la base del dueño (217), una sesión por
suite: 88 de las 97 suites que se corren así, en verde; las 9 que fallan
(`verificar-rrhh`, `verificar-sri-s15`, `verificar-automatizaciones`,
`verificar-pedido-guiado`, `verificar-decisiones-del-flujo`, F-365, y
`verificar-reservas`, `verificar-domicilio-cercano`,
`verificar-comprobante-despues` y `verificar-auditoria-dinero`, D82) dan
los mismos errores sin las migraciones, también corridas hasta el final; las
cinco del sembrador (`\gset`) y la de la limpieza final (`\ir`) no se
corrieron; la foto de la base, igual antes y después. Las 9 migraciones, en
el orden en que se aplican: `20261030010000`, `020000`, `025000`,
`030000`, `032000`, `035000`, `040000`, `045000` y `048000`. Faltan
aplicarlas en la base del dueño (con respaldo antes), la corrida de E11 y, al
publicar, desplegar `ai-weekly` (su `ledger.ts` y el espejo
`_shared/ai`).

**Integración del lote 2b (4-nov, en la rama local `lote2b/integracion`, sin
aplicar ni publicar):** `lote2b/v1`, `v2`, `v3`, `v4`, `v5`, `w1`, `w2` y
`w5` fusionadas en ese orden sobre `integracion/2026-10-29` (`27067ce9`, ya
con el lote 2a), con D52 y D93 a D106. Ninguna función tiene dos versiones en
el lote, y ninguna de las del lote la redefine el lote 2a. Al juntarlas: v3
(D96) y w2 (D103) quitaban del sembrador el mismo gasto de sueldos y queda un
solo cambio (D103 lo anota); la e2e nueva de D94 también borra su motorizado
(F-331); `lib/audit-pure.ts` junta lo de D93, F-373 y F-323 con la partición
de v4 (266 líneas); y la premisa de §5 de `verificar-indices-rangos-y-permisos`
(w5) pasa a mañana, dentro de su transacción, las facturas de pruebas
vencidas que trae D101 (w1), que en la base del dueño (190 el 4-nov) la
hacían omitir. En `docs/00` las filas del historial de v4, v5 y w5
pasan a 1.74, 1.75 y 1.76, y en `docs/43` el caso de v5, a CP-45; la lista
de e2e de `docs/00` suma las cinco que faltaban (`orden-de-la-cocina`,
`corregir-cobro` y, del lote 2a, `marketing-perfil`, `competencia-perfil` y
`contenido-video`). Las filas F-367 a F-369 y F-371 a F-375 de `docs/41`
llevan el arreglo de su frente. Ensayo con rollback de las 11 migraciones en
orden sobre la base del dueño (226, ya con el lote 2a), una sesión por suite
y con el preludio de los frentes (los módulos como el 30-oct y la cuenta de
prueba de D82): 99 de las 103 suites que se corren así, en verde; las 4 que
fallan (`verificar-rrhh`, `verificar-sri-s15`, `verificar-automatizaciones`
y `verificar-pedido-guiado`, F-365) dan los mismos errores sin las
migraciones, también corridas hasta el final; las cinco del sembrador
(`\gset`), la del mapa y la de la limpieza final (`\ir`) no se corrieron; la
foto de la base, igual antes y después. Las 11 migraciones, en el orden en
que se aplican: `20261030100000`, `105000`, `110000`, `130000`, `135000`,
`150000`, `155000`, `160000`, `165000`, `170000` y `175000`. Faltan
aplicarlas en la base del dueño (con respaldo antes), la limpieza de restos
(`limpiar-restos-de-pruebas.mjs --confirmar`, sin `--incluir-ia-simulada`),
regenerar `lib/database.types.ts`, la corrida de E11 y, al publicar,
desplegar `staff-accounts`.

**Integración del lote 4 (4-nov, en la rama local `lote4/integracion`, sin
aplicar ni publicar):** `lote4/p1`, `p2`, `p3`, `p4`, `p6` y `p7`
fusionadas en ese orden sobre `integracion/2026-10-29` (`f3a7d1aa`, ya con
los lotes 1, 2a y 2b aplicados), con D109 a D113; `lote4/p5` no existe y su
hallazgo (el 60) lo hizo p2. Ninguna función tiene dos versiones en el lote.
Al juntarlas: `lib/format.ts` pasaba de 300 líneas y las fechas se mudaron a
`lib/format-dates.ts`, con su `Intl` todavía armado en `lib/format.ts`
(D109); el peso del plato queda con `formatQuantity` de D109 y sin el
`formatGrams` de p6, con la tarjeta sin `uppercase` de p6 (D112);
`formatPeriod` queda sin el `capitalize` de p3, porque D109 ya escribe el mes
en minúscula; «Lo que dicen los datos» pasa los números con `formatNumber`
y la frase no usa `{pct, number}` (D110); el aviso de Activos es el de p2,
que concuerda también la segunda frase (D110); `formatTimeOrDate` (p4) y
`formatLongDateKey` (p6) piden el idioma; y la guarda de D109 suma, con su
motivo, el «%» de CSS del carrusel de p6. Cuatro pruebas del mismo lote
siguen esas decisiones, citándolas: `textos-legibles.test.ts`,
`contabilidad-presentacion.test.ts`, `web-publica-revision-visual.test.ts`
y `formatos-a-mano.test.ts`. `docs/41` suma F-387 a F-415: una fila por
falla de la revisión visual del 3-nov que se arregló y no tenía fila.
Ensayo con rollback de las 6 migraciones en orden sobre la base del dueño
(237, con la limpieza del 4-nov ya corrida): dos veces seguidas sin error y,
una sesión por suite, 103 de las 113 suites de `scripts/sql/suite.json` en
verde (`verificar-servicio-en-mesa` dio un `deadlock detected` la primera
vez y pasó al repetirla, y también sin las migraciones); las 10 que fallan dan el
mismo error sin las migraciones: nueve por las premisas de la base del dueño
(`verificar-rrhh`, `verificar-sri-s15`, `verificar-automatizaciones`,
`verificar-pedido-guiado` y `verificar-decisiones-del-flujo`, F-365, y
`verificar-reservas`, `verificar-domicilio-cercano`,
`verificar-comprobante-despues` y `verificar-auditoria-dinero`, D82) y
`verificar-limpieza-final`, que no se corre así (`\ir`). Después, la base
sigue con 237 migraciones y sin `asset_year_ready`.
Las 6 migraciones, en el orden en que se aplican: `20261103120000`,
`121000`, `122000`, `123000`, `124000` y `126000`. Faltan aplicarlas en la
base del dueño (con respaldo antes), regenerar `lib/database.types.ts`
(`asset_year_ready` va escrita a mano), correr otra vez la limpieza de
restos con lo nuevo de D113 (`--confirmar`, con respaldo), la corrida de E11
y lo del dueño: confirmar el signo de los negativos y la compra entera
(D109), cerrar octubre en Activos (D111) y corregir en Configuración la
razón social, el correo de privacidad, el nombre comercial y la dirección
del Emisor.

**Lote 4 · Números, fechas y montos (4-nov, frente p1, rama local
`lote4/p1`, sin aplicar ni publicar; D109):** un solo juego de formateadores
que piden el idioma (`lib/format.ts`; las fechas, en `lib/format-dates.ts`
desde la integración): los negativos «-$15,00», las cifras con coma en
español, «94,0 %», «350 g», los ejes «$3.000», los meses y las semanas como
fecha, y la compra sugerida de lo que se cuenta por piezas en enteros
(`inventory_coverage_rows` v4, migración `20261103120000`, ensayada con
rollback). La guarda `formatos-a-mano.test.ts` falla si una pantalla o
`lib/` vuelve a formatear a mano. Cambian pruebas existentes citando D109
(las e2e, escritas y no corridas). Quedan pendientes, anotados en D109,
`formatCap` (espeja el mensaje SQL de la factura) y los textos de la IA de
`lib/ai/` (espejo de la Edge Function). Filas F-387 a F-391.

**Lote 4 · Finanzas, Contabilidad y Activos (4-nov, frente p3, rama local
`lote4/p3`, sin aplicar ni publicar; D111):** una sola proyección al cierre
(`finance_projection` v4, con las cifras sin IVA), el neto de hoy contra ayer
en dólares y la depreciación de un mes sin cerrar a la vista (`finance_pnl`
v9), en la migración `20261103124000`; el primer ejercicio de Activos cuenta
desde el primer mes del sistema (`asset_year_ready`, `asset_reports` v2 y
`asset_close_year` v2) y Clasificar pone primero lo que no tiene cuenta
(`acct_classification_list` v3), en la migración `20261103123000`. En
pantalla: el balance con el activo y el pasivo corrientes por su nombre, los
plurales de Contabilidad y Activos, el año del cierre contable, el Resumen de
Finanzas en el celular y los textos de sus gráficos. Ensayadas con rollback
sobre la base del dueño (`verificar-activos` §3, `verificar-contabilidad`
§17 y `verificar-finanzas` §19 y §20). La depreciación de octubre aparece al
cerrar el mes en Activos (el dueño). Filas F-398 a F-402 y partes de F-389,
F-394, F-396, F-397, F-403 y F-404.

**Lote 4 · Diseño y celular (4-nov, frente p4, rama local `lote4/p4`, sin
migración ni publicar):** «Últimas órdenes» con la fecha de lo que no es de
hoy (`formatTimeOrDate`), los nombres del Menú, de los bienes y de las
etiquetas enteros, el RUC de las utilidades, «Quitar el tramo» solo con un
tramo, Datos personales dentro de la pantalla del celular, el aviso de una
tarea entero, «104 unidades · 73 pedidos» y un solo tema de gráficos
(`components/admin/charts/chart-theme.ts`), que se lee en el tema claro.
Prueba: `diseno-y-celular.test.ts`. Filas F-405 a F-407 y partes de F-397,
F-403 y F-404. Quedan dos casos del mismo patrón, vistos en el código y sin
captura: el mensaje de una corrida fallida (`AutomationCard.tsx:40`) y el
nombre del insumo (`InventoryRow.tsx:93`).

**Lote 4 · Lo que los lotes 2a y 2b debían arreglar (4-nov, frente p7, rama
local `lote4/p7`, sin aplicar ni publicar; D113):** Caja dice «Cuenta
eliminada» de una cuenta que ya no existe (`cash_voids_report` v3, migración
`20261103126000`, ensayada con rollback; F-80); el valor del inventario
redondea la suma, como la base (F-327); Datos personales, Idiomas y Módulos,
sin palabras de programador (F-347); la nota del sembrador dice qué es
(F-415); la limpieza de restos reconoce los eventos de los pedidos de prueba
borrados, los presupuestos y las corridas de la competencia de las pruebas,
las fotos de 1×1 px (F-72) y el correo de privacidad de pruebas, y lista lo
que se queda con su motivo (el emisor «VERIF» y los movimientos de prueba del
libro de inventario, que es inmutable); `verify:schema` y tres e2e dejan el
emisor, el presupuesto, las corridas y la foto como estaban (escritos, no
corridos). Falta correr otra vez la limpieza con `--confirmar` (el
orquestador, con respaldo); después, el dueño escribe su correo de
privacidad, el presupuesto de ventas de octubre y la dirección del Emisor.

**Lote 4 · La bitácora y los textos legibles (4-nov, frente p2, rama local
`lote4/p2`, sin aplicar ni publicar; D110):** los hallazgos de texto de la
revisión visual del 3-nov. Gerencia → Bitácora dice en palabras toda acción
que las migraciones escriben (159 que pintaban su código, con su grupo en el
filtro «Tipo»; `bitacora-acciones-de-la-base.test.ts` lee las migraciones y
falla si aparece una sin texto), «Sobre qué» nombra el módulo, la corrida, la
cuenta del sistema, la factura y la sucursal, un rol o una caja borrados salen
una vez y la marca de la tarea del mapa ya no se anota como ajuste
(`20261103121000`). La base escribe en singular el aviso de una reserva de
días pasados, el 107 de Mi ficha dice que no hay ficha en vez de «Elige la
persona y el año» y el resumen de las declaraciones trae los cantones y las
regiones de hoy (`20261103122000`): el cantón se elige de una lista, el
décimo cuarto propone la región de hoy y el 103 de un RIMPE, el último
semestre cerrado. En el panel: los plurales con 1, «insumo» en vez de
«item», los números de «Lo que dicen los datos» con coma, la sugerencia de
preparación en su día (`formatShortDate` con un día suelto), «Consejo», el
subtítulo de Marketing, las compras de Contenido con su fecha, la merma, la
cola de comprobantes, las métricas de la IA y las categorías del inventario
en palabras, el nombre comercial del emisor con su aviso y el gasto de la
traducción con el formato del panel. Ensayo con rollback de las dos
migraciones sobre la base del dueño (237): la suite nueva
`verificar-textos-legibles.sql` en verde (sin ellas fallan sus cuatro
bloques) y `verificar-anticipo-devolucion`, `verificar-anticipo-revision`,
`verificar-cola-y-ajustes-con-bitacora` y `verificar-rrhh` (con las
sucursales sin cantón y los módulos apagados, como la CI) iguales con y sin
ellas. Cambian cuatro e2e («Nuevo insumo», D110). Faltan aplicarlas en la
base del dueño (con respaldo antes) y la corrida completa de E11; del dueño:
reanudar o no «Pedidos sin pagar vencidos» (F-269) y corregir en
Configuración → Facturación → Emisor el nombre comercial y los dos números de
resolución de prueba. El hallazgo 60 (la región del décimo cuarto), que la
asignación daba a p5, quedó hecho aquí: un frente que vuelva a definir
`compliance_overview` parte de su v2 (`20261103122000`) y usa
`defaultD14Region`. Filas F-392, F-393, F-395 y F-408 a F-412, y partes de
F-394, F-396 y F-397.

**Lote 4 · La web pública (4-nov, rama local `lote4/p6`, sin migración ni
publicar; D112):** lo que la revisión visual del 3-nov vio en la web. La
carta: la descripción recortada ya no pinta líneas debajo de los «…» (el
espacio sobrante va antes de «Ordenar»), el peso sale «350 g»
(`formatQuantity` de D109, en minúscula, también en la fila del panel) y
el buscador dice «Busca un plato o bebida…» y corta con «…» si no cabe. La
portada: el carrusel de categorías mueve justo una copia de la lista por
vuelta y ya no salta cada 45 s (`lib/home-categories.ts`). El pedido
guiado: un `?tipo=` que no existe abre la elección del tipo sin ninguno
elegido (D112; cambia la e2e de `rutas.spec.ts`, citándola). Las páginas legales: la versión con la fecha
escrita («Versión del 9 de octubre de 2026», `formatLongDateKey`), los
términos dicen cómo se cobra el envío con el mapa encendido o apagado (F-337,
hallazgo 93) y «pides platos por adelantado» en lugar de «pre-ordenas», sin
cambiar la versión (D112 §2; nota para el abogado en
`docs/dueno/informes/revision-2026-11-03/textos-legales-para-el-abogado.md`).
Configuración → Negocio explica bajo «Razón social» qué va (el nombre del RUC;
la persona natural, sus apellidos y nombres). En francés, italiano, alemán,
portugués y chino los textos cambiados quedan con la copia del inglés
(`copia_en`). Prueba: `web-publica-revision-visual.test.ts`. Quedan para el
orquestador dos datos de la base del dueño (la razón social «Persona Natural»
y el correo de privacidad de pruebas) y, para E11, la corrida completa.
Filas F-413 y F-414 y partes de F-389, F-390, F-396 y F-404.

**Integración del lote 5 (4-nov, en la rama local `lote5/integracion`, sin
aplicar ni publicar):** `lote5/nomina` y `lote5/sucursales` fusionadas en
ese orden sobre `integracion/2026-10-29` (`68c0a3bd`, con los lotes 1, 2a,
2b y 4; 243 migraciones), con D114 a D116. Las dos salieron de `f3a7d1aa`,
antes del lote 4, y ninguna de sus 18 funciones ni la vista `order_history`
la redefinió el lote 4 ni la otra rama: no hubo que rearmar ninguna (la
versión anterior de cada una es la de la que partió su rama, según
`sql:vigente --historial`), y `calculate_payroll` (sucursales) llama a
`payroll_calculate_slip` (nómina) con la misma firma. Conflictos: `docs/09`
y `docs/10` juntan las partes; `messages/pendientes/*.json`, fusión clave
por clave a tres vías; `lib/database.types.ts` y `scripts/sql/suite.json`,
las dos partes. Al ensayar, `verificar-pedido-guiado.sql` §6f fallaba solo
con las migraciones (con Facturación encendida, dar la web a otra sucursal
pide el punto de emisión de su caja «Web», D116); el frente no lo vio porque
la suite se detiene antes, en §2a, por el stock de la base del dueño. Su §6
apaga Facturación en su bloque, citando D116, como `verificar-cajas-y-arbol.sql`
§5. `docs/41` suma F-440 y F-441, los dos pendientes de D116 que no tenían
número. Ensayo con rollback de las 3 migraciones en orden sobre la base del
dueño (243), una sesión por suite, con los `begin`/`rollback` de cada
suite como savepoints: con las migraciones, 98 de las 107 suites de
`scripts/sql/suite.json` que se corren así en verde; sin ellas, 96 (mejoran
`verificar-nomina-revision` y `verificar-sucursales-separadas`; ninguna
empeora). Las 9 que fallan dan el mismo error con y sin ellas, también
bloque por bloque (sin `ON_ERROR_STOP`), por las premisas de la base del
dueño: `verificar-rrhh`, `verificar-sri-s15`, `verificar-automatizaciones`,
`verificar-pedido-guiado` y `verificar-decisiones-del-flujo` (F-365) y
`verificar-reservas`, `verificar-domicilio-cercano`,
`verificar-comprobante-despues` y `verificar-auditoria-dinero` (D82). Con
las premisas de la CI dentro de la misma transacción (la sucursal sin cantón
y los módulos apagados), `verificar-rrhh` pasa entera con las migraciones y
sin ellas falla en el IR de febrero (68,02 en vez de 74,21: D114), y
`verificar-decisiones-del-flujo` y `verificar-contabilidad` pasan con y sin
ellas. Las seis del sembrador (`gset`) y la de la limpieza final (`ir`)
no se corrieron así. La foto del esquema (funciones, vistas, columnas y
policies) es igual antes y después, con 243 migraciones. Las 3 migraciones,
en el orden en que se aplican: `20261104100000`, `105000` y `110000`.
Faltan aplicarlas en la base del dueño (con respaldo antes), regenerar
`lib/database.types.ts` con `types:gen` (las cuatro funciones nuevas y las
dos columnas de la vista van escritas a mano), la corrida de E11, desplegar `compliance-reminders` al
publicar y lo del dueño: D-2 (el stock por sucursal o uno compartido
declarado), qué informes se parten por sucursal y la sección H de
`preguntas.md` (nómina, para el contador y el abogado).

**Primera corrida completa (4-nov, `ci:local` sobre base nueva con las 246
migraciones, `7c34564f`):** fallaron 1 de 114 suites SQL, 2 de 2877
verificaciones del esquema y 5 e2e (más 1 intermitente). Lo arreglado, sin
tocar la app: `verify:schema` no devolvía las formas de pago (F-450) y por
eso caía también DR39; `verificar-sucursales-separadas.sql` §8 enciende RRHH
en su transacción (en una base nueva está apagado); las e2e, por sus
premisas: la bitácora nombra el módulo (D110), el «Agotado» de la web
esperaba dos veces el aviso de términos y abría el plato por id (F-244), el
aviso «Prompt copiado» chocaba con la casilla del video (D88), la casilla
del video refleja la base (como la de la imagen) y el «Rating» de la ficha
de la competencia se busca por su nombre accesible. Vueltas a correr: la
suite SQL (8/8), `ci:local --solo esquema` (2879/2879) y las seis e2e en
Chromium y WebKit, en verde.

**La nómina confirmada con la ley (lote 5, 4-nov, en la rama local
`lote5/nomina`, sin aplicar ni publicar):** dos investigaciones
independientes leyeron la ley de la nómina; se programó solo lo que las dos
leen igual (D114 y D115): enero sin retención del IR y el año en 11 (RLRTI
art. 104), las cargas del SRI por año (F-202), la última mejor remuneración
en la salida, la protección de quien cuida a una persona con discapacidad
(parte de F-204), el aviso del tiempo de espera del IESS, el 30-abr-2026
(D.E. 354) en las suspensiones (F-294), los fondos de reserva confirmados,
siete citas y el formulario 107 de quien sale en el calendario. Migraciones
`20261104100000` y `20261104105000`; ensayo con rollback en verde
(`verificar-nomina-revision` 16 de 16, con §12b del recargo del eventual
que pidió la verificación; `verificar-rrhh` 28 de 28 y las vecinas). Lo
demás, con las dos lecturas, en la sección H de `preguntas.md` (F-200,
F-203, el 10 % de los anticipos, el 50 % o 100 %; H23: quien sale en enero
y los hijos hasta el año de sus 21, que una de las dos pidió confirmar).
Siguen F-201 y los campos de F-204 (columnas y pantallas). Faltan aplicarlas
con respaldo, la corrida de E11 y, al publicar, desplegar
`compliance-reminders`.

**Las sucursales, bien separadas (lote 5, 4-nov; rama local `lote5/sucursales`,
sin aplicar ni publicar; D116, migración `20261104110000`):** «Nueva orden»
elige la sucursal (`my_order_branches`) y manda la misma al pedido, a la
reserva y a la cotización del servicio; la web y el panel avisan el servicio
y el tope de la sucursal elegida; con Facturación encendida `save_branch` no
abre una sucursal sin su establecimiento y sus puntos de emisión, y ninguna
se cierra con reservas, pedidos o turnos abiertos; mover de RUC con un código
que choca responde `duplicate`; revisar un turno o una alerta pide el permiso
donde está la fila; el costo de ventas va a la sucursal del pedido dentro de
la entidad del stock; los feriados locales se miden con la sucursal de cada
día; Gerencia → Órdenes muestra y filtra la sucursal; Gerencia → Sucursales
avisa que el stock es uno solo. Prueba: `verificar-sucursales-separadas.sql`
(sin la migración fallan sus ocho bloques). Queda del dueño D-2 (stock por
sucursal), qué informes se parten por sucursal y los gastos y compras por
sucursal; queda la tarifa de envío de «Nueva orden» (F-384), la sucursal en
la lista de Órdenes de hoy (F-441) y que una caja nueva en una sucursal
abierta (o encender Facturación con sucursales abiertas) no pide su punto de
emisión (F-440; D116, «Pendiente técnico»). Falta aplicarla en la base del dueño (con su OK y
respaldo) y la corrida de E11.

**Lote 3 · Una sola capa de servicios (4-nov, frente x2, rama local
`lote3/x2`, sin migración ni publicar; D108):** las RPC del navegador pasan
por `lib/services/rpc.ts` (`callRpc` y `rpcWith`), tipadas contra
`lib/database.types.ts`: un nombre que no existe, una RPC que no devuelve
jsonb o un argumento que falta, sobra o cambió no compila. `ServiceResult` y
`failureMessage` viven ahí (Configuración los reexporta); siete servicios
dejan su `call()`, Configuración pasa sus cuatro RPC directas a `callRpc`, y
`strongRpc` y `authorizedRpc` quedan tipados. Ninguna pantalla cambia ni
cambia ninguna prueba existente. Prueba: `rpc.test.ts`. Los seis servicios
de nómina y sucursales (`annual`, `rrhh`, `rrhh-documents`, `branches`,
`cash` y `sri`) esperan un pase después del lote 5 (la prueba los lista y la
lista solo se achica). Fila F-357. Falta la corrida completa de E11.

**Lote 2a · Marketing: perfil de marca, competencia y nicho (u3, 30-oct y
3-nov, rama local `lote2/u3`, sin aplicar ni publicar; D87):** el perfil de
marca tiene pantalla en Configuración → Marketing (voz, público, nicho,
pilares, lo que nunca se dice, metas, redes activas con Facebook, platos
insignia de la carta y una nota del equipo); guardarlo pide la contraseña, el
código y un motivo, y por la API la tabla solo se lee (F-344, migración
`20261030030000`). Con el perfil vacío la IA recibe la nota «perfil de marca
vacío», no la plantilla con corchetes. En Marketing → Competencia, la ficha de
cada competidor (sector, cocina, precios, platos, apps de domicilio, rating y
su fuente, cómo se presenta, notas que no van a la IA) y el informe para
imprimir o guardar en PDF; la IA recibe las fichas en el lote semanal
(`ai_week_input` v5, migración `20261030032000`). Ensayadas con rollback
sobre la base del dueño (217 migraciones); las aplica el orquestador al
integrar, después de la de u2 que también cambia `ai_week_input` (D83, D84):
al integrar el lote 2a la de las fichas se rearmó sobre la suya (v5) y
`competencia-perfil.test.ts` falla si la pisa (ensayado el 3-nov con las dos). Falta la corrida completa de E11.

**Lote 2a · Marketing: el video hecho (u3, 3-nov, rama local `lote2/u3`, sin
aplicar ni publicar; D88):** en Marketing → Contenido, «Subir el video hecho»
(MP4 de hasta 50 MB, sin costo) en una propuesta elegida con guion, con la
casilla «Este video se hizo con IA»; la base reserva la ruta, el dueño sube
solo ahí y la base cierra el pedido mirando el archivo que llegó. Publicar
pide «El plato se ve igual al real» también en el video y la etiqueta solo si
algo es IA, con la línea que dice lo que hay (migración `20261030035000`). El
video por la API de Google sigue apagado (revisado el 3-nov: Veo se apagó y su
reemplazo no deja fijar la duración). Ensayada con rollback sobre la base del
dueño (217 migraciones, más las dos de D87): su suite y `verificar-ia-medios`
en verde, catorce mutaciones atrapadas y, desde la verificación del 3-nov,
también la ruta sin el estado de la propuesta y la ruta y el cierre sin el
negocio. La conservación de 365 días es de
F-345 (otro frente). Falta la corrida completa de E11.

**Frente «Gastos, Inventario y Activos» (lote 2a, rama `lote2/u4`, 30-oct y
3-nov; sin aplicar ni publicar):** D89 a D92 y tres migraciones, en orden:
`20261030040000` (la fecha y la unidad de una compra, el motivo al bajar el
stock, el insumo que se archiva en 0, el objetivo de producción solo con
`inventory.manage`, el último día de un gasto contra los meses que
Contabilidad cerró y el gasto mayor que 0; F-317, F-318, F-324 a F-327,
F-330), `20261030045000` (la huella del precio, las variantes, el combo, la
visibilidad y el objetivo de un plato, del alta de un gasto y de los permisos
de un rol; con la A, también la compra y la receta; F-323) y
`20261030048000` (la baja desde el primer mes abierto y el tope del avalúo de
los vehículos según la LRTI vigente; F-320, F-321). Sin migración: los textos
de la fila de un gasto y «Últimos 200» sin anuladas (F-328 a, F-329).
Ensayadas con rollback sobre la base del dueño (217 migraciones), con sus
suites en verde, las demás que tocan iguales con y sin ellas y un mutante
por regla atrapado. Faltan aplicarlas en la base del dueño (con respaldo
antes), la corrida de E11 y las dos preguntas nuevas al contador (`docs/37`
§8).

**Lote 2b · Nómina: lo que falta en pantalla y en los CSV (3-nov, rama
`lote2b/v5`, sin migración; D99):** F-299, F-300 y F-301 en código, sin
publicar. La tabla de RRHH → Nómina muestra «Total de ingresos», el rol
impreso las horas de cada rubro, y los CSV de Finanzas e Inventario llevan
la coma decimal con los ayudantes de `lib/csv-pure.ts` (Marketing queda con
punto). Falta la corrida completa de E11 y que el contador confirme el
separador de su Excel (pregunta 17).

**Corregir el cobro y las facturas de pruebas (lote 2b, frente w1, 3-nov;
rama local `lote2b/w1`; D100 y D101):** migraciones `20261030150000` y
`20261030155000`, ensayadas con rollback sobre la base del dueño y sin aplicar.
«Más» → «Corregir el cobro» corrige la forma de pago de un cobro, con o sin
factura, en dos pasos y como dice la ley: antes de autorizarse, la misma
factura con su clave; autorizada con datos, factura nueva y nota de crédito
por el total; a consumidor final, solo la caja (F-256). Las facturas del
ambiente de pruebas se guardan lo que el contacto de un pedido y la limpieza
diaria las borra con sus archivos (F-372), y un requerimiento de autoridad
encuentra al comprador por la cédula o el RUC de su factura (F-371). Faltan
aplicarlas en la base del dueño (con respaldo antes) y la corrida de E11.

**La orden y el plato registrados por error (lote 1, 30-oct; D61 y D62):**
migración `20261029230000`, ensayada con rollback en la base del dueño y
aplicada el 3-nov. Una orden registrada por error la anula solo el dueño y los
ingredientes vuelven sin merma (F-253); «Más» → «Quitar un plato sin cobrar»
saca de una mesa sin cobrar un plato registrado por error (sin merma, el
dueño) o el que salió y el cliente no quiere (merma, quien anula) (F-254); el
aviso de «Revertir pago» con factura dice el camino que existe (F-256; la
corrección de la forma de pago con factura queda para su bloque). Falta la
corrida de E11.

**La conservación de los datos personales (lote 1, 29-oct; rama `lote1/t2`):**
F-273 y F-274 en código con D63 y D64 (migración `20261029240000`): el
contacto y las alergias de un pedido se retiran a los 90 días aunque nadie lo
haya cerrado, cada madrugada (`contact-retention-daily`, que además avisa de
los cobrados de días pasados sin «Entregado»; lo que la anulación automática
de los abandonados todavía alcanza se anula primero). Con la respuesta del
dueño del 30-oct (F-245), la cédula de «Cobrar» reusa la factura mientras se
conserva (7 años), de cualquier sucursal, y si no hay, el nombre y el correo
de la cuenta del cliente. Ensayada con rollback sobre la base del dueño (20
suites y 17 mutaciones) y aplicada el 3-nov; falta la corrida completa de E11.

**Frente «La nómina como dice la ley» (30-oct, rama `lote1/t3`; aplicadas el
3-nov, en este orden):**
- `20261029250000`: la enfermedad repartida por omisión (F-293, D65), las
  suspensiones de jornada por decreto en las horas (F-294, D66) y el aviso de
  la sucursal sin cantón de feriados (F-297).
- `20261029255000`: el salario digno con las utilidades del ejercicio anterior
  pagadas en el año y su plazo del 31 de marzo (F-296, D67).
- `20261029258000`: ese plazo en el calendario de Declaraciones (F-296, D67).
  Su nombre en el correo de recordatorio cambia la Edge Function
  `compliance-reminders` (`text.ts`): se despliega al publicar.

**Lote 1 · Contabilidad según la norma (30-oct, rama `lote1/t4`, aplicada el
3-nov):** D68 (las provisiones de la nómina contra su pasivo: las
vacaciones gozadas y el mes del pago de un décimo; F-278, F-279), D69 (la
conciliación de ventas y de nómina, la depreciación en Finanzas y el pedido
cancelado con anticipo comparan lo mismo; F-277, F-291, F-292), D70 (el gasto
anulado se revierte, el método de inventario fijo con asientos aprobados, el rol
`tips_payable` retirado y TRUNCATE bloqueado en los libros; F-280, F-284,
F-289, F-290) y el CSV de los estados con sus totales (F-287). Migraciones
`20261029270000`, `20261029275000` y `20261029278000`, ensayadas con
rollback en la base del dueño (veinte suites en verde, 28 mutantes atrapadas,
idempotentes). Falta la corrida completa de E11.

**Lote 2b · Contabilidad recontra revisada (3-nov, rama `lote2b/w2`, sin
aplicar a ninguna base):** D102 (el ejercicio se cierra completo y en orden:
un mes no cierra sin su nómina ni con salidas sin aprobar; diciembre, sin las
utilidades si tocan ni con resultados fuera del cierre, que se rearma como
complemento; lo que nace en otro mes avisa; F-281, F-282), D103 (el
sembrador sin sueldos como gasto fijo; F-285) y D104 (la depreciación en
5.4.01 bajo 5.4; F-286). Migraciones `20261030160000` y `20261030165000`,
ensayadas con rollback en la base del dueño (las suites de contabilidad,
activos, finanzas, sembrador y rol general en verde con ellas, salvo
`verificar-rrhh.sql` por F-365, que falla igual sin ellas; sin ellas
`verificar-contabilidad.sql` falla en §15, y con solo la primera en §16; diecisiete mutantes
atrapados, dos de ellos pedidos por la verificación adversaria; idempotentes). La
segunda revisión contra la norma, con sus sondas y las preguntas para el
contador: `docs/dueno/informes/revision-2026-10-30/contabilidad-segunda-revision.md`.
En la base del dueño, el gasto de prueba «Sueldos del personal» se anula en la
limpieza de restos de pruebas (con respaldo). Falta la corrida completa de E11
y aplicarlas en orden.

**Frente «Finanzas e Inicio con una sola regla» (30-oct, rama
`lote1/t5`, integrada el 3-nov):** D57 y D71–D73 (F-302, F-328 b, F-258,
F-283, F-303 a F-306, F-308 a F-310): una sola regla de gasto vigente; el
Inicio es el Resumen; utilidad, margen, meta y meses de costos sin IVA y con
la nómina del mes; el Contraste con sus puntos y sus avisos; el flujo que no
borra las devoluciones hacia atrás, con la nómina estimada; «Salidas y
utilidades» en Resultados. Migración `20261029290000`, ensayada con rollback
en la base del dueño (13 suites SQL en verde y doce mutantes que fallan) y
aplicada el 3-nov; espera la corrida de E11.

**Frente «Órdenes: cobro, servicio y avisos» (lote 1, rama `lote1/t6`):** D74 y
D75, migración `20261029300000` («Nueva orden» cobra el total con el servicio
que calcula la base, el servicio de un ticket es el de todas sus líneas, y
«Cobrar» cobra el total que mostró al abrirse y, en una cuenta de reserva, lo
que faltaba; F-257, F-261, F-262, F-266), y D76, migración `20261029305000`
(el panel en vivo se entera de los pagos del anticipo y al motorizado, y el
cliente no lee lo interno de su pedido; F-270, F-275). Ensayo con rollback
sobre la base del dueño en verde; integradas y aplicadas el 3-nov, esperan E11.

**El flujo del SRI completo y el correo al cliente (frente t7, 29/30-oct, rama
`lote1/t7`):** Configuración → Facturación en producción, el remitente y la
copia oculta del correo, el RUC del proveedor y las tarifas de la Tabla 17
(D77, D78; F-311 a F-314), y el aviso de Automatizaciones cuando al
despertador le falta su clave en Vault (D78; F-336). Migraciones
`20261029320000` y `20261029325000`, ensayadas con rollback sobre la base
del dueño y aplicadas el 3-nov; faltan reiniciar el servidor de funciones (la copia
en Mailpit) y la corrida completa de E11.

**Lote 2a · «Cuándo vendo» (30-oct y 3-nov, rama `lote2/u1`):** D49, pedido
5b: el mapa de calor de Finanzas (día × hora, con la migración
`20261030010000` y la cuadrícula compartida con Marketing) y su calendario del
mes (sobre `daily_points`, sin migración). Hecho en local sobre la integración
del lote 1 y ensayado con rollback en la base del dueño (con el lote 1
aplicado), sin aplicar ni publicar; espera la integración del lote 2 y la
corrida completa de E11 (las e2e están escritas, no corridas).

**Marketing: la IA visible y nada se pierde (lote 2a, frente u2, 30-oct y
3-nov; rama `lote2/u2`, sin aplicar):** D85 (F-343, F-345; migración
`20261030020000`): cada propuesta guarda lo que escribió la IA, sus redes y el
texto listo para pegar («Copiar texto»), la semana su nota de calidad, cada
llamada lo que se le mandó y lo que volvió (`ai_run_io`, 180 días, solo el
dueño; lo escribe la Edge Function `ai-weekly`), las imágenes su foto de
entrada y se conservan 7/365/90 días; el panel muestra los patrones, «Qué se
envió y qué volvió», «Cómo se hizo» cada imagen y el informe para guardar como
PDF. D86 (F-341, F-342; migración `20261030025000`): Marketing → Platos y el
lote de la IA cuentan por la fecha de venta y solo lo vendido, como Finanzas
(1–28 oct: 1 105 platos y 7 055,65 en las dos). Ensayadas con rollback sobre
la base del dueño (217 migraciones; seis suites en verde y 19 mutantes SQL
atrapados), sin aplicar. Faltan aplicarlas en orden, desplegar `ai-weekly`
(su `ledger.ts` y `_shared/ai`) al publicar, la evaluación de `docs/16` §9
con una clave real y la corrida completa de E11.

**Lote 2b · frente v1, la mesa al cambio de turno y el domicilio que no
vuelve (3-nov, rama local `lote2b/v1`; D93 y D94):** con Caja encendida, una
mesa (o cualquier pedido del panel) sin cobrar ya no impide contar ni cerrar
el turno: pasa al siguiente y la cobra quien la cobre, en su turno (respuesta
4 del dueño; F-259). El cierre propio y el forzado dicen cuántos pasan y los
anotan en la bitácora. Un domicilio que ya salió («En camino» o entregado) no
vuelve a la cocina, un viaje registrado no se pisa, y el despacho y el pago al
motorizado quedan en la bitácora (respuesta 6; F-268). Migraciones
`20261030100000` y `20261030105000`, ensayadas con rollback sobre la base del
dueño (las 92 suites que se preparan, en verde salvo las cuatro de F-365, que
fallan igual sin ellas) y sin aplicar; falta aplicarlas (las aplica el
orquestador al integrar) y la corrida de E11. Queda «Corregir un plato», que
todavía pasa a «Preparando» un domicilio que salió (hallazgo aparte).

**Restos de pruebas y el sembrador (lote 2b, frente v3, 3-nov; rama
`lote2b/v3`, sin migración):** D96 (F-285): el sembrador ya no siembra el
gasto de sueldos (salen solo de RRHH), le da a cada cliente de fantasía su
teléfono de prueba (`0900002NNN`) y a cada domicilio su punto, su sector y su
celda con `delivery_location_info`, con las coordenadas solo dentro del plazo
(el job `clear_old_delivery_coords`) y la vista del mapa refrescada; suite
nueva `verificar-sembrador-mapa.sql` y los dos rellenos del 3-nov
versionados. F-331: `scripts/limpiar-restos-de-pruebas.mjs` limpia lo que
las pruebas dejaron en la base del dueño, por patrones exactos y por el
camino de la app (el asiento se revierte, el gasto se anula, los platos se
archivan; el bien de prueba, que nunca entró en los libros, se borra para
que Activos y los libros cuadren; nunca una cuenta de dueño, y lo de la IA
simulada solo con `--incluir-ia-simulada`), y `verify:schema` y cuatro e2e
ya borran lo suyo. Ensayado con rollback sobre la base del dueño (las seis
suites del sembrador con y sin el cambio, sus mutantes, el giro de 90° de
§1e y la limpieza entera, con y sin la opción y con un dueño `@ci.test`; la
foto de la base, igual). Falta correr la limpieza con `--confirmar` (el
orquestador, con respaldo antes y sin la opción en la base del dueño) y la
corrida completa de E11.

**Lote 2b · Configuración y textos (3-nov, rama `lote2b/v4`, sin aplicar ni
publicar):** la primera cuenta bancaria también pide la contraseña, el código
de la app y el motivo (D97, pregunta 37 del dueño; F-335) y el plazo de
facturación de Configuración → Datos no baja de 7 años (F-368), migración
`20261030130000`. Ensayada con rollback sobre la base del dueño (217
migraciones); la aplica el orquestador al integrar. Los días de la compra
sugerida pasan de Configuración → IA a Configuración → Operación (D98,
pregunta 54; F-340), sin migración. La Edge Function `staff-accounts` revisa
el cierre al restablecer una contraseña y, si la base no lo cerró, no entrega
la temporal (F-332): se despliega al publicar. Migración `20261030135000`
(D97, F-373, F-346 b): la cola de comprobantes se marca solo con
`mark_receipts_removed` (con bitácora) y nadie la escribe por la API; la
bitácora de los ajustes guarda el antes y el después; la conservación cuenta
las reservas, y la tarea de clientes frecuentes ya no dice «24 meses».
Ensayada con rollback sobre la base del dueño; la aplica el orquestador al
integrar. «Mi cuenta» avisa de las facturas que se conservan al eliminar la
cuenta (F-369), y los textos del panel ya no llevan códigos internos ni el
día y la hora de la conservación escritos a mano (F-346, F-347). Falta la
corrida completa de E11.
