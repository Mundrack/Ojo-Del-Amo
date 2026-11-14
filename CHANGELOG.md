# Registro de cambios

Formato inspirado en [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/).
Cada fase de la hoja de ruta ([`docs/21`](docs/21-hoja-de-ruta.md)) agrega su
entrada al cerrarse (regla 16). Las fechas son las del commit en `main`.

## Sin publicar

Lo que está en la rama local `integracion/2026-10-29`, sin push ni
producción. El detalle de cada falla está en `docs/41` y el de cada decisión
en `docs/09`; antes de publicar pasa el segundo ciclo sobre una base nueva
(E11 del plan maestro, `docs/dueno/planes/plan-maestro-2026-10-29.md`).
Va por frente, en el orden en que cada uno entró a la rama (`git log
--first-parent`), del 28-oct al 4-nov.

### 28 y 29-oct · `fase/cierre-post-sri`

- En «Cobrar», la cédula o el RUC de quien ya facturó trae su nombre, su
  correo y su dirección (F-245).
- En «Nueva orden», un plato sin stock para prepararlo sale «Agotado» al
  elegir (F-244), también con la personalización apagada (F-252).
- Una orden cobrada al crearla va a la cocina, no nace entregada (F-246), y
  una orden sin cobrar admite más platos con «Más» → «Agregar platos» (F-247
  a F-250).
- La captura de la transferencia se revisa al crear el pedido (F-85).
- Los pedidos con la marca de la semilla de demostración (R37) ya no tienen
  excepciones en la base: se cobran, se revierten y se facturan como los
  demás, y el sembrador viejo se retira (lo reemplaza `demo:operacion`, B5;
  F-18).
- Una cuenta no queda sin perfil ni se crea uno por la API (F-238 y F-242).
- Gerencia → Facturación muestra, en cada factura, cuándo la autorizó el SRI
  o la rechazó por primera vez y, en cada nota de crédito por revisar,
  cuándo se canceló el pedido, cuándo se emitió la factura, qué respondió el
  SRI y sus intentos.
- El respaldo local restaura por archivo y con el host de Storage del
  respaldo (F-233), vuelve a enlazar los secretos de Vault (F-235) y dos
  respaldos del mismo minuto ya no se pisan (F-251).
- Las pruebas borran sus turnos de caja (F-80) y `ci:local` ya no deja
  pausada la tarea `unpaid-expiry` (F-269).

### 29-oct · los arreglos A1 a A9 y B1 a B5 del plan maestro, y E8a

- El tope de avisos de ESLint baja de 5 a 2.
- Por la API, a un pedido solo se le cambia el estado (D51; F-264, F-265 y
  F-276).
- La cabecera de Órdenes muestra «Ventas de hoy» y «Cobrado hoy» con la
  definición de Finanzas, calculadas en la base (D50, F-260).
- La reserva descuenta su stock al empezar en la cocina aunque la receta se
  haya cargado después (D53, F-255), y pasar un plato a otra cuenta lleva el
  permiso de salud (F-272).
- Los CSV del panel no ejecutan fórmulas (S17, F-288).
- Inventario → Producción posible dice cuánto se puede vender con el stock de
  hoy siguiendo la mezcla de ventas, y Finanzas lo muestra en su tarjeta (D48;
  F-307 y F-322; migración `20261029220000`).
- RRHH → Nómina baja el rol general del mes en CSV para el contador, con el
  motivo de la descarga en la bitácora; el gasto del mes de los décimos sale
  de una sola función, la misma del asiento (D54; F-298).
- La configuración solo se escribe por sus RPC y `anon` no escribe ninguna
  tabla (D55; F-333, F-335 y F-350).
- Apagar la exigencia del código y cambiar la cuenta bancaria ya guardada
  piden la reautenticación fuerte (D56; F-334 y F-335).
- La bitácora decide «hogar» por el registro, y los cambios de rubro de un
  gasto caen en el área de finanzas (D60, F-315).
- Anular una compra deshace también su aporte al costo promedio (D58, F-316).
- Un plato nuevo nace oculto hasta tener sus alérgenos guardados (D59, F-319).
- La documentación se corrigió contra el código: 118 de los 134 errores
  confirmados de la revisión E5 (E8a, F-363;
  `docs/dueno/informes/revision-2026-10-29/errores-de-documentacion.md`).

### Lote 1 (3-nov) · t1 a t9, D61 a D84

#### t1 · La orden y el plato registrados por error (D61, D62)

- Una orden o un plato registrados por error se deshacen sin merma: con la
  cocina empezada, solo el dueño, con su contraseña. «Más» → «Quitar un plato
  sin cobrar» saca de una mesa sin cobrar el plato registrado por error (sin
  merma) o el que salió equivocado (como merma), con su historial. El aviso de
  «Revertir pago» con factura dice el camino que existe (D61 y D62; F-253,
  F-254 y F-256).

#### t2 · La conservación de los datos personales (D63, D64)

- El contacto y las alergias de un pedido se retiran a los 90 días aunque
  nadie lo haya cerrado, cada madrugada con la tarea nueva «Contacto de los
  pedidos vencido», que además avisa de los cobrados de días pasados sin
  «Entregado»; lo que la anulación automática de los abandonados todavía
  alcanza se anula primero. La cédula de «Cobrar» reusa la factura mientras
  se conserva (7 años), de cualquier sucursal, y si no hay, trae el nombre y
  el correo de la cuenta del cliente (D63 y D64; F-245, F-273 y F-274).

#### t3 · La nómina como dice la ley (D65, D66, D67)

- Una enfermedad se registra repartida por omisión: los 3 primeros días el
  empleador y desde el 4.º el IESS, y el formulario lo dice (D65; F-293).
- Lo trabajado en una jornada suspendida por decreto (2-ene, 26-jun y
  20-nov-2026) se paga con el 100 %, como un feriado, sin mover los plazos
  (D66; F-294).
- La marca de enfermedad catastrófica dice que cubre al trabajador o a una
  carga (rara o huérfana; la casilla del SRI-GP) y la guía de las cargas dice
  dónde se marca (F-295).
- El salario digno cuenta las utilidades del ejercicio anterior pagadas en
  el año y avisa su plazo del 31 de marzo, que también sale en el calendario
  de Declaraciones (D67; F-296).
- La nómina avisa cuando una sucursal con personal no tiene su cantón de
  feriados locales y su región tiene feriados locales cargados (F-297).

#### t4 · La contabilidad según la norma (D68, D69, D70)

- Las provisiones de la nómina se liquidan contra su pasivo: lo gozado de
  vacaciones sale de su provisión y el pago de un décimo acumulado la deja en
  cero (D68; F-278 y F-279).
- Conciliaciones, Finanzas y el pedido cancelado con anticipo comparan lo
  mismo (D69; F-277, F-291 y F-292), y los libros siguen a la operación: el
  gasto anulado se revierte, el método de inventario no cambia con asientos
  aprobados, un rol retirado no se pide y los libros no se vacían de golpe
  (D70; F-280, F-284, F-289 y F-290). El CSV de los estados financieros trae
  sus totales (F-287).

#### t5 · Finanzas e Inicio con una sola regla (D57, D71, D72, D73)

- Gastos, Finanzas e Inicio usan una sola regla del gasto vigente (D57; F-302
  y F-328 b); el Inicio da la misma «Utilidad del mes» que el Resumen, sin IVA
  y restando la nómina, y «Salud financiera» pasa a «Meses de costos
  cubiertos» (D71 y D72; F-303 a F-306 y F-308 a F-310); el flujo de caja no
  borra hacia atrás las devoluciones y resta la nómina cerrada, y Resultados
  resta «Salidas y utilidades» (D73; F-258 y F-283).

#### t6 · Órdenes: cobro, servicio y avisos (D74, D75, D76)

- «Cobrar» cobra el total que vio la caja: en «Nueva orden» el servicio lo
  calcula la base y `create_order` no cobra un total distinto; el servicio
  de un ticket es el de todas sus líneas; el cuadro cobra el total con que se
  abrió y, en una cuenta de reserva, lo que faltaba (D74 y D75; F-257, F-261,
  F-262 y F-266).
- El panel en vivo se entera de los pagos del anticipo y al motorizado, y el
  cliente ya no lee por la API los ajustes, la entrega ni los insumos de su
  pedido (D76; F-270 y F-275).

#### t7 · El flujo del SRI completo y el correo al cliente (D77, D78)

- Configuración → Facturación sirve para producción: muestra el ambiente
  real, fija los cuatro secuenciales de cada punto por ambiente mientras ese
  punto no haya emitido, guarda el remitente y la copia del correo de la
  factura, y cambiar el RUC del proveedor pide la reautenticación fuerte (D77;
  F-311, F-312 y F-314).
- Las tarifas de IVA por fecha son las de la Tabla 17 del SRI y no se cruzan,
  y la tarea que no puede despertar su función por falta de su clave deja un
  aviso al día en Automatizaciones (D78; F-313 y F-336).

#### t8 · La seguridad transversal (D79, D80, D83)

- Apagar los límites de intentos del público pide la reautenticación fuerte,
  y las pruebas los pausan con `service_role` (D79; F-351).
- Contabilidad ya no muestra el texto de Postgres de un asiento que falló, y
  los servicios de la carta devuelven el error para que la pantalla lo
  traduzca (F-360 y F-362; D83).
- El escáner de secretos reconoce las llaves de age, Google, GitHub, Resend y
  Telegram (F-353), y el proxy ya no corre en los archivos estáticos de
  `public/`, mientras el service worker conserva su CSP (F-348).
- En la laptop del dueño, el build se arma con `ci:local` y `servir-build`
  solo sirve ese build (D80; F-352).
- Las suites de los libros, del rol general y de activos fijan su sucursal,
  su cantón y sus módulos, para no fallar en una base que dura (F-365), y
  `verify:schema` avisa si no pudo pausar los límites (D79).

#### t9 · La web pública (D81, D82)

- La carta del pedido marca «Agotado» el plato que no alcanza con el stock de
  hoy (F-244), el permiso de salud dice el plazo que fija la base (F-338) y el
  paso «Dirección» dice lo mismo que hará la base con el envío, también con
  el mapa apagado o sin tarifa (F-337).
- El pedido solo acepta la versión vigente de los términos (D81, F-339), y
  sin cuenta bancaria guardada la web no ofrece transferencia ni la base la
  acepta (D82, F-349).

### Lote 2a (3-nov) · u1 a u4, D49 y D85 a D92

#### u1 · «Cuándo vendo» en Finanzas (D49)

- Finanzas → Cuándo vendo: el mapa de calor de las ventas por día y hora (el
  mismo de Marketing → Días y horas, ahora una tabla que se lee con el teclado
  y el lector de pantalla) y el calendario del mes con los ingresos de cada
  día (D49; migración `20261030010000`).

#### u2 · Marketing con la IA visible y nada se pierde (D85, D86)

- Lo que la IA recibe y escribe no se pierde, y cada propuesta dice su red y
  trae el texto listo para pegar (D85; migración `20261030020000`);
  Marketing → Platos y el lote de la IA cuentan lo vendido por la fecha de la
  venta, como Finanzas (D86; migración `20261030025000`).

#### u3 · Perfil de marca, fichas de la competencia y video subido (D87, D88)

- El perfil de marca tiene su pantalla en Configuración → Marketing y
  guardarlo pide la reautenticación fuerte; las fichas de la competencia se
  escriben solo por su RPC y van al lote semanal, y el video se sube hecho, a
  0 USD, con la etiqueta «Hecho con IA» según lo que hay (D87 y D88;
  migraciones `20261030030000`, `20261030032000` y `20261030035000`).

#### u4 · Gastos, Inventario y Activos con sus reglas en la base (D89 a D92)

- La base valida la fecha y la unidad de una compra, pide motivo para bajar
  el stock, archiva un insumo solo en cero y cuida los meses cerrados en el
  último día de un gasto y en la fecha de una baja; el tope del avalúo de los
  vehículos sigue la LRTI vigente, y la bitácora guarda los cambios del precio,
  las variantes y el combo de un plato y los permisos de un rol (D89 a D92;
  migraciones `20261030040000`, `20261030045000` y `20261030048000`).

### Lote 2b (4-nov) · v1 a v5, w1, w2 y w5, D52 y D93 a D106

#### v1 · La mesa al cambio de turno y el domicilio que no vuelve (D93, D94)

- Con Caja encendida, una mesa sin cobrar ya no impide cerrar el turno: pasa
  al turno siguiente, la cobra quien la cobre y el cierre dice y anota cuántos
  pedidos pasaron (D93, F-259).
- Un domicilio que ya salió no vuelve a la cocina, despacharlo otra vez no
  pisa el primer viaje, y el despacho y el pago al motorizado quedan en la
  bitácora (D94, F-268).

#### v2 · El orden de la cocina en la base (D52, D95)

- Por la API, la cocina avanza solo al paso siguiente de su tipo y marca el
  paso con la revisión de los platos que vio (D52 y D95; F-263 y F-267;
  migración `20261030110000`).

#### v3 · Restos de pruebas y el sembrador (D96)

- El sembrador lleva sector, coordenadas con su plazo y un teléfono por
  cliente, sin el gasto de sueldos, y un script limpia los restos de las
  pruebas de la base local (D96; F-285 y F-331;
  `scripts/limpiar-restos-de-pruebas.mjs`).

#### v4 · Configuración y textos (D97, D98)

- La primera cuenta bancaria también pide tu contraseña, el código de tu app y
  el motivo, y la bitácora dice que es la primera (D97, F-335).
- El plazo de facturación de Configuración → Datos no baja de 7 años, el que
  pide la ley para las facturas (F-368).
- Los días de la compra sugerida se cambian en Configuración → Operación, y
  Marketing → Compras lleva ahí (D98, F-340).
- Restablecer la contraseña de alguien del personal no entrega la temporal si
  la base no registró el cambio (F-332).
- «Borrar de Storage» en Datos personales queda en la bitácora y la cola de
  comprobantes ya no se escribe por la API (D97, F-373).
- La bitácora de los ajustes dice el valor de antes y el de ahora (sin el
  correo de avisos de la IA), y la última corrida de la conservación cuenta
  las reservas (F-373).
- «Eliminar mi cuenta» dice que las facturas electrónicas se conservan 7 años
  por obligación tributaria, antes y después de borrarla (F-369).
- Configuración → Datos dice el día y la hora de hoy de la conservación y qué
  tarea aplica cada plazo, y los textos del panel ya no muestran códigos
  internos ni pasos de programador (F-346, F-347).

#### v5 · La nómina en pantalla y la coma decimal de los CSV (D99)

- La tabla de la nómina muestra «Total de ingresos» y el rol impreso las horas
  de cada rubro, y los CSV de Finanzas e Inventario llevan la coma decimal con
  el ayudante de Contabilidad (D99; F-299, F-300 y F-301; `lib/csv-pure.ts`).

#### w1 · Corregir un cobro con factura como dice la ley (D100, D101)

- «Corregir el cobro» cambia en dos pasos la forma de pago de un cobro con
  factura, como pide el SRI, y las facturas del ambiente de pruebas se guardan
  lo que el contacto de un pedido (D100 y D101; F-256, F-371 y F-372;
  migraciones `20261030150000` y `20261030155000`).

#### w2 · Contabilidad recontra revisada (D102, D103, D104)

- El ejercicio contable se cierra completo y en orden, los datos de prueba no
  llevan sueldos como gasto fijo y la depreciación tiene su propio grupo del
  plan de cuentas (D102 a D104; F-281, F-282, F-285 y F-286; migraciones
  `20261030160000` y `20261030165000`).

#### w5 · Índices, rangos y sin permisos por omisión para anon (D105, D106)

- Cada columna numérica con rango lleva su CHECK y cada clave foránea su
  índice, `anon` no recibe nada por omisión, y la limpieza diaria también
  despierta por las capturas sin usar y los archivos de facturas de prueba
  (D105 y D106; F-358, F-359, F-367 y F-374; migraciones `20261030170000` y
  `20261030175000`).

### Lote 4 (4-nov) · p1 a p4, p6 y p7, D109 a D113

#### p1 · Números, fechas y montos como se escriben en español (D109)

- Las cifras, el dinero y las fechas se escriben como en el idioma del panel,
  con un solo juego de formateadores (`lib/format.ts` y `lib/format-dates.ts`),
  y la compra sugerida de lo que se cuenta por piezas sale entera (D109; F-387,
  F-388, F-390 y F-391; migración `20261103120000`).

#### p2 · La bitácora y los textos legibles (D110)

- La bitácora dice cada acción con su texto y cada objetivo con su nombre, sin
  el ruido de las automatizaciones, y los textos que guarda la base se leen
  como habla el dueño (D110; F-392, F-393, F-395 y F-408 a F-412; migraciones
  `20261103121000` y `20261103122000`).

#### p3 · Finanzas, Contabilidad y Activos con cifras que cuadran (D111)

- Finanzas tiene una sola proyección al cierre y compara el neto de hoy con
  ayer en dólares, y Finanzas, Contabilidad y Activos dan cifras que cuadran y
  dicen su estado (D111; F-398 a F-402; migraciones `20261103123000` y
  `20261103124000`).

#### p4 · Diseño y celular

- En el celular las pantallas ya no se salen ni cortan los nombres, el
  gráfico del Explorador se lee en el tema claro y «Últimas órdenes» dice la
  fecha de lo que no es de hoy (F-403 a F-407; `lib/utils.ts`,
  `formatTimeOrDate`).

#### p6 · La web pública (D112)

- En la web, un `?tipo=` que no existe abre la elección del tipo, los términos
  dicen cómo se cobra el envío y su versión sale con su fecha, y el carrusel de
  la portada ya no salta (D112; F-413 y F-414; `lib/home-categories.ts`).

#### p7 · Lo que los lotes 2a y 2b debían arreglar (D113)

- Lo sembrado se marca «PRUEBA · dato de demostración», Caja dice «Cuenta
  eliminada» cuando la persona ya no existe y la limpieza de los restos de
  pruebas alcanza lo que no veía (D113; F-80 y F-415; migración
  `20261103126000`).

### Lote 5 (4-nov) · nómina y sucursales, D114 a D116

#### Nómina confirmada con la ley (D114, D115)

- Enero no lleva retención del impuesto a la renta y el impuesto del año se
  reparte desde febrero (RLRTI art. 104; D114).
- Para el SRI, un hijo cuenta hasta el año en que cumple 21 (RLRTI art. 34;
  D114, F-202).
- La liquidación usa la última mejor remuneración (el último mes completo o
  el de la salida) y protege a quien mantiene a una persona con discapacidad
  (D114; F-204 en parte).
- Una enfermedad o una maternidad antes del tiempo de espera del IESS avisan
  que puede pagarla el empleador (LSS art. 107; D114).
- El 30-abr-2026 (D.E. 354) también es jornada suspendida, los fondos de
  reserva ya no son provisionales y siete parámetros citan la ley vigente
  (D114; F-294).
- El calendario de Declaraciones recuerda el formulario 107 de quien sale,
  a los 30 días (RLRTI art. 96; D115).

#### Cada cosa en su sucursal (D116)

- «Nueva orden» elige la sucursal y la base la exige al abrir y al cerrar; el
  costo de ventas, los feriados locales y los permisos de revisar un turno o
  una alerta siguen a la sucursal de la fila, y Gerencia → Órdenes muestra y
  filtra la sucursal (D116; migración `20261104110000`).

### Lote 6 (4-nov) · k1 y r1 a r4, D117 a D121

#### k1 · El stock por sucursal (D117)

- Cada sucursal tiene su stock y su costo promedio: la venta descuenta de la
  sucursal del pedido, la compra entra a la sucursal que se elige en «Nueva
  compra», el traslado entre sucursales de la misma empresa va al costo y el
  costo de ventas de los libros sale donde salió el insumo (D117; migraciones
  `20261104120000` y `20261104125000`).

#### r1 · Órdenes, cobros y caja (D118)

- Con Envíos encendido, un domicilio sale a «En camino» solo con el despacho
  del dueño, ni por el botón de cocina ni por la API, y tampoco nace así
  (D118 §1; F-467 y F-468; migraciones `20261104130000` y `20261104136000`).
- Una salida o un retiro que dejaría la caja bajo lo esperado lo autoriza
  otra persona, que lo ve al autorizar (D118 §2; F-469; migraciones
  `20261104135000` y `20261104137000`).

#### r2 · Finanzas: cada cifra cuadra con la base (D119)

- El saldo proyectado, Resultados con una devolución de otro mes, el flujo
  de un gasto prorrateado, Pérdidas, el envío con turismo, el Contraste y
  Platos (sin IVA) cuadran con la base, y cada pantalla dice de qué sale su
  cifra (D119; F-470 y F-471; migraciones `20261104140000` y
  `20261104145000`).

#### r3 · Contabilidad con la carta real (D120)

- Con el inventario perpetuo, solo la compra que sumó al stock entra al
  inventario de los libros (D120; F-472; migración `20261104150000`).

#### r4 · Las pruebas e2e prueban lo que dicen

- La limpieza de las e2e corre aunque una prueba se pase de tiempo, la
  corrida devuelve y avisa lo que quedó cambiado y hay e2e con cifras de la
  factura, Finanzas, el domicilio, «Nueva orden», el stock, la nómina,
  Pérdidas y «Eliminar mi cuenta» (F-474, F-475 y F-398).

#### Integración (D121)

- `acct_purchase_target` v4 junta D117 y D120 en la migración de D120, que
  si no deshacía la sucursal de la compra (D121; F-473); el manual dice
  cuándo la factura puede seguir el número de otro sistema (F-476).

### Lote 7 (4-nov) · la producción pasa a `pbfzrteqrbbbzzordvgp`, D122

- Las capturas de transferencia valen en el proyecto de producción nuevo:
  `app_storage_host()` devuelve su host, con los mismos atributos y permisos
  (D122; migración `20261104160000`).
- La política dice que los servidores de Supabase están en Estados Unidos
  (región us-east-1), no en Canadá, en los 7 idiomas, y sube a la versión del
  4 de noviembre de 2026 en el código y en la base a la vez: quien aceptó la
  anterior la vuelve a aceptar, con «Qué cambió» (D122).
- `docs/08` dice cómo se publica en un proyecto nuevo, paso a paso, y qué
  secretos de Vault van a mano.

### Lote 3 (4-nov, en curso)

#### x1 · Limpieza del código muerto (D107)

Lo que solo usaban las pruebas sale de `lib/` (D107, pregunta 57). Cada
borrado dice qué era, por qué y dónde queda la copia en
`docs/dueno/informes/revision-2026-10-29/limpieza.md`.

- Pruebas nuevas de lo puro que la app usa y no tenía ninguna: las pérdidas
  de Finanzas, el nombre de cada origen en Contabilidad y los días hábiles
  del vigilante legal (F-354).
- Se borra el generador de la semilla R37 (`lib/demo/plan.ts` y seis
  módulos más, 1 343 líneas, con `demo-plan.test.ts`): su ejecutor se retiró
  con F-18 y los datos de prueba los siembra B5. En `lib/demo/` quedan las
  recetas, los pines y su generador.
- Se borra `supabase/borradores/`: la migración que guardaba es idéntica a
  la aplicada `20261027590000_anticipo_revision.sql`, y los dos `.py` eran su
  armador del 25-oct.
- Se borran los validadores del checkout de antes del pedido guiado
  (`detailsError`, `cartCountOf`, `adminDetailsError` y `checkoutFormError`):
  eran una segunda copia de las reglas que la app aplica con el pedido
  guiado y solo los usaban sus pruebas. Los casos que valían pasan a probar
  el código que corre (F-356). Con ellos salen otras exportaciones y tipos
  sin uso y las reexportaciones que nadie pedía (D107.1, D107.3 y D107.5).
- Los gemelos con que las pruebas comprueban a la base (la clave de acceso y
  los montos del SRI, las cuentas del vigilante legal, la tarifa por
  distancia y el dígito de la cédula) pasan de `lib/` a
  `tests/unit/oraculos-*.ts`, sin cambiar sus aserciones (D107.2).
- `npm run dead-code` corre knip también en modo producción, con las
  entradas de la app marcadas: lo que solo usan las pruebas hace fallar
  `npm run check`. Las excepciones son una lista cerrada con JSDoc que vigila
  `knip-etiquetas.test.ts` (D107.4 y D107.6; F-355).
- `npm run check` audita también las dependencias de producción y de las
  Edge Functions (`audit:deps:check`): sin red avisa y sigue; cualquier otro
  fallo lo corta, y la CI la sigue corriendo sin esa tolerancia (D107.8,
  F-361).
- Un solo botón «Descargar CSV» en el panel (`components/admin/CsvButton.tsx`)
  para Finanzas, Marketing, Contabilidad e Inventario, en lugar de tres
  copias; en alemán, francés, italiano, portugués y chino dice el texto
  traducido (antes, en Finanzas e Inventario, el inglés).
- Un día en milisegundos se escribe una vez (`DAY_MS` de `lib/time-pure.ts`)
  en lugar de diecisiete copias con tres nombres; una prueba lo vigila.
- La web pública ya no carga lo del panel: Mis pedidos abre la factura con
  `lib/services/invoice-files.ts` y el registro lee los módulos con
  `lib/services/module-switches.ts`, sin la reautenticación fuerte ni el
  SRI del panel; una prueba recorre sus importaciones (W6).

#### x2 · Una sola capa de servicios, tipada (D108)

- Las llamadas del panel a la base que el compilador no revisaba
  (Contabilidad, Activos, Declaraciones, Clientes, Roles, la consola de la
  plataforma y las que piden una contraseña) pasan por una sola puerta que
  revisa, al compilar, el nombre y los datos de cada una contra el esquema;
  las de Nómina y Sucursales, después del lote 5 (D108, F-357).

#### x3 · La documentación que ve el jurado, al día

- `docs/41` registra los hallazgos sin número de los lotes 2a, 2b y 4 (F-416
  a F-439, F-442 a F-449 y F-451 a F-466; F-440 y F-441 son del lote 5, y
  F-450, de la primera corrida completa), y `docs/00`, `docs/23`, los
  documentos de entrada y los de los módulos dicen lo que hace el código; lo
  que cita la matriz de trazabilidad lo vigila
  `tests/unit/trazabilidad-codigo.test.ts` (F-363).
- El subtítulo del Menú dice que los platos se archivan, no que se eliminan
  (F-363).
- Se quita la clave `admin.orders.invoice_prepare` de los 7 idiomas: no la usa
  ningún componente desde el 20-oct (F-363; detalle y copia en
  `docs/dueno/informes/revision-2026-10-29/limpieza.md`).

## 2026-10-27 · en producción (PR #128 y #129)

### Seguridad: Next.js 16.4.3 (F-78, PR #128, 27-oct)

- Next.js pasa de 16.3.8 a 16.4.3 por los avisos publicados el 22-oct
  (GHSA-2464-fhr4-w9xw, GHSA-673q-mjm6-r5xr y GHSA-p3m5-59mp-jv5r). La app
  queda sin vulnerabilidades conocidas en sus dependencias de producción.

### El resto del plan de cierre (PR #129, 27-oct)

- Todo lo de abajo, la rama `fase/pedido-guiado` incluida, llegó a
  producción el 27-oct con el PR #129 (la publicación total del plan de
  cierre, `docs/dueno/planes/plan-cierre-2026-10-23.md`).
- El PR #129 trajo también lo que no tiene entrada propia aquí: B8 (la IA:
  el historial de las propuestas, Configuración → IA con sus topes y las
  imágenes con IA), B9 (el cierre técnico: la reautenticación fuerte de más
  cambios, las ocho partes de la auditoría final, WCAG 2.2 AA, WebKit y la
  prueba de carga), B10 (el manual del dueño, el importador de recetas y
  la herramienta de la limpieza final de la base),
  B11.5 (devolver el anticipo en dos pasos, «No llegó» y el cierre diario de
  reservas), B11.6 (la lista de los paneles del dueño) y la revisión final
  (F-227 a F-232). El detalle está en `docs/10` y en `docs/41`.

### El pedido guiado en pasos (6.1 A, 22-oct)

- `/pedido` es ahora un pedido en pasos a pantalla completa: cómo lo quieres
  (en el restaurante, para retirar, a domicilio o reserva), la mesa, el
  retiro, la dirección o la fecha, la carta estilo quiosco, tu pedido, el
  pago, el comprobante y confirmar. Un paso por pantalla y el botón de
  seguir siempre abajo.
- La pantalla del plato (6.2): el 3D, las capas o la foto, los
  ingredientes con − y +, «Agrégale» con Extras y Porciones a su precio de la
  carta, y las alergias de ese plato (6.5), que la cocina ve resaltadas.
- El pedido no se pierde (6.3): si se cierra la página, se retoma.
- Especiales para reservas grandes (4.1): la parrillada de pollo desde 20
  personas.

### Reservas por cuentas y su anticipo (6.1 B y 4.3, 22-oct)

- Una reserva puede tener varias cuentas, cada una con su pedido, su cobro y
  su factura. El anticipo (todo o la mitad) se registra en «Pagos de la
  reserva» y se reparte en los platos.
- En el panel, la pestaña «Reservas» de Órdenes titila con las reservas sin
  abrir; el detalle tiene sus cuentas, los pagos y «Agregar platos».
- Al llegar, la cuenta se divide: «Agregar cuenta», cambiarle el nombre y
  pasar platos de una a otra (B-5). Las reservas tienen borde dorado y
  titilan recién a su hora.

### «Nueva orden» del panel con el pedido guiado (6.1 C, 22-oct)

- El personal arma el pedido con los mismos pasos y la misma pantalla del
  plato de la web, y lo guarda sin cobrar o lo cobra; también la reserva
  por teléfono con sus cuentas y lo pagado.

### A domicilio, el local más cercano (22-oct)

- Con dos o más locales, el domicilio lo entrega el local abierto más
  cercano al punto del mapa, y la tarifa se mide desde él. Cada local tiene
  su punto (Gerencia → Sucursales).

### El 3D de los platos servidos (5.2, parte 1, 23-oct)

- Un plato servido muestra la opción elegida (papas cocinadas o fritas) y lo
  que se agrega con «Agrégale» aparece en el plato. El panel revisa el
  modelo al subirlo y avisa si le falta algo o pesa mucho.

### El pedido guiado revisado en los 5 idiomas (F-76, 23-oct)

- Los 141 textos nuevos estaban con la traducción automática sin revisar
  (con errores como «Alergia» → «Agarrafa» en portugués). Se revisaron los
  705 uno por uno, y `npm run i18n:revisar` avisa esos errores antes de
  publicar.

### Herramientas (B2 y B3.1, 23-oct)

- Las pruebas automáticas entran con `pruebas@local.test`: la cuenta del
  dueño en su base local tiene su app autenticadora y no se toca.
- `scripts/respaldar-local.mjs` respalda y restaura la base local del dueño
  antes de un `supabase db reset`.

### Datos de prueba por módulo y el cierre de un mes real (B5 y F-79, 23-oct)

En la rama `fase/b5-sembrador` (Publicación 2 del plan de cierre).

- `npm run demo:operacion` llena la base **local** con semanas o meses de
  operación con fechas reales, de los tickets a los activos fijos: pedidos
  con su historia, turnos de caja, envíos, devoluciones, cortesías, reservas
  por cuentas, facturas con su estado del SRI (simulado), compras, gastos,
  presupuesto, libros cerrados y bienes con su depreciación. La misma
  semilla da los mismos datos y `--borrar` deja la base como estaba. Nunca
  contra producción. La guía para recorrerlo:
  `docs/dueno/guias/recorrido-con-datos-de-prueba.md`.
- Cinco pruebas SQL nuevas siembran seis semanas y comprueban cada módulo
  contra sus reglas (la caja, las facturas, los libros, las finanzas y los
  activos).
- **Arreglo (F-79):** un mes con la operación de un mes real (más de 150
  orígenes) ya se puede cerrar en Contabilidad; antes, ninguno cerraba.

### La traducción de la carta en el servidor, lista y apagada (B7.1, 24-oct)

En la rama `fase/b7-traduccion` (Publicación 2b del plan de cierre).

- La base ya tiene la cola para que la carta se traduzca sola en el
  servidor, sin depender de una computadora: platos, el título y el nombre
  de cada opción, ingredientes y categorías, y el nombre del plato si es un
  «nombre común». Lo que corregiste a mano no se toca.
- Si escribes un plato en otro idioma, queda en español en la carta, la
  cocina y la factura, y lo que escribiste queda como su traducción.
- Tiene su propio tope de gasto (0,50 USD al mes). Nace apagada: hasta que
  la enciendas, todo sigue como hoy.
- La traduce Haiku, el modelo barato de la IA: un plato cuesta menos de una
  décima de centavo. Antes de guardar, cada traducción se revisa sola: si
  rompe un dato o dice una palabra de los errores que ya hubo, queda en
  español en vez de mostrarse mal.
- La carta en otros idiomas muestra traducidas las opciones de cada plato
  («Tamaño: Grande» → «Size: Large») y, si marcas «Nombre común» en el
  editor, también el nombre («Limonada» → «Lemonade»).
- Si un plato no está escrito en español, el traductor de la computadora ya
  no lo traduce mal: lo deja pendiente y te avisa.
- En Configuración → Idiomas, la tarjeta «Traducción en el servidor»: la
  enciendes (te dice el tope del mes antes), ves cuánto hay en la cola y
  cuánto llevas gastado, y puedes «Traducir ahora» o «Reintentar fallidos».
  Al guardar un plato, te avisa que se traduce en el servidor.
- El panel en inglés ya no tiene textos en español: Finanzas, Gastos, el
  editor del plato y la carta de «Nueva orden» pasaron a claves, y las
  fechas salen en el idioma del panel (F-104).
- Los textos nuevos del panel se completan solos en francés, italiano,
  alemán, portugués y chino (`npm run i18n:completar`, con la IA del
  servidor o los modelos de la computadora) y quedan marcados para
  revisarlos; si uno queda en inglés sin que nadie lo sepa, el chequeo
  falla.
- Lo que encontró la revisión (F-108 a F-119): si escribes un plato en un
  idioma que la carta no maneja (japonés, ruso…), ya no se pierde: queda
  como lo escribiste y la cola te dice por qué. Las categorías solo llenan
  los idiomas que les faltan, apagar la traducción a mitad de una tanda deja
  el plato pendiente, la descripción del combo llega hasta 600 caracteres
  como la del plato, y los scripts de traducción ya no cierran tu sesión en
  tus otros equipos.

### Más fácil con el teclado y los lectores de pantalla (B6.8, 24-oct)

En la rama `fase/b6-pulido` (Publicación 2 del plan de cierre).

- El menú del celular y la hoja de un plato se manejan con el teclado: Tab no
  se escapa detrás, Esc los cierra y el foco vuelve donde estaba.
- En el pedido, un dato que falta (el nombre, el teléfono, la dirección, la
  fecha de la reserva, los datos de la factura o la casilla de los términos)
  se marca en su campo, dice por qué justo debajo y el cursor va ahí.
- El buscador de la carta se anuncia como buscador.

### Reservas: cambiar la fecha, juntar y cancelar cuentas (B6.7, 24-oct)

En la rama `fase/b6-pulido` (Publicación 2 del plan de cierre).

- **«Cambiar fecha»** en una reserva: pasa con todas sus cuentas a otro día u
  otra hora, mientras la cocina no haya empezado.
- **«Juntar con…»**: los platos de una cuenta pasan a otra, con lo que ya
  pagó el anticipo. La cuenta que se junta queda «Juntada».
- **«Cancelar esta cuenta»**: con el motivo y la contraseña, como cancelar la
  reserva; lo que el anticipo había pagado pasa a las otras cuentas.
- Finanzas → Flujo de caja: el anticipo de una reserva entra el día que se
  verifica, y al cobrar la cuenta solo entra lo que faltaba.

### Volver a la cocina, «No retirado» y el historial sin contacto (B6.6, 24-oct)

En la rama `fase/b6-pulido` (Publicación 2 del plan de cierre).

- «Más» → **«Volver a la cocina»**: un pedido entregado, listo o en camino
  vuelve a la cocina diciendo por qué (se cambió el estado por error, faltó
  entregar algo u otro motivo); queda en la bitácora.
- «Más» → **«No lo retiraron»**: un pedido para llevar ya pagado que nadie
  retiró se cierra como «No retirado» y cuenta como venta. El cliente lo ve
  así en su seguimiento.
- Gerencia → Órdenes ya no le da a Contabilidad el teléfono, la dirección ni
  la factura de los pedidos viejos: solo lo que muestra la lista. Abrir la
  tarjeta de un pedido viejo queda para el dueño.
- El enlace de seguimiento de un pedido vale 30 días.
- Los borradores que se borran (nóminas, asientos, ausencias, turnos…) dejan
  su foto para el dueño; la de RRHH se borra sola cuando vence su plazo.
- **Arreglos (F-46 y F-52):** un pedido entregado ya no vuelve a la cocina
  sin motivo, y borrar un borrador ya no lo pierde sin rastro.

### La captura de la transferencia, después (6.4, B6.1, 24-oct)

En la rama `fase/b6-pulido` (Publicación 2 del plan de cierre).

- El cliente confirma su pedido o su reserva por transferencia sin la
  captura y la sube después desde el seguimiento («Subir captura» o «Tomar
  foto»); «Mis pedidos» avisa cuál falta. Tiene 2 horas (24 si es una
  reserva); el dueño cambia los plazos en Configuración → Datos.
- Sin la captura la cocina no empieza el pedido: la tarjeta de Órdenes dice
  «Esperando la captura · vence el …». Si el plazo vence, el pedido (o la
  reserva) se anula solo y el stock vuelve.
- **Arreglo (F-40):** un pedido con la captura sin verificar solo se cancela
  sin cobrar diciendo que el pago no llegó; si llegó, se cobra y se devuelve.

### El panel en el celular (B6.4 y B6.5, 24-oct)

- Configuración y las pantallas que más se usan desde el celular (Órdenes,
  Caja, Inventario, Menú, el historial de Gerencia y Reservas) quedan
  probadas en seis anchos, de 320 a 1180 px.
- **Arreglos (F-90 y F-91):** el historial de Gerencia → Órdenes ya no se
  desliza de lado en el celular, y el plan de cuentas muestra el nombre de
  sus nueve cuentas del sistema que salían como claves.

### Las alergias en la cuenta, listas pero apagadas (6.5, B6.3, 24-oct)

- Con la opción encendida (Configuración → Datos; nace apagada hasta la
  política nueva), quien tiene cuenta guarda sus alergias en «Mi cuenta» con
  su autorización y el pedido las marca solas en cada plato. Las borra cuando
  quiera; si no pide en 24 meses, se borran solas.

### Los términos se aceptan una vez (6.6, B6.2, 24-oct)

- Quien pide sin cuenta acepta los términos una vez: la siguiente compra
  desde el mismo teléfono dice «Ya aceptaste los términos… el …» sin la
  casilla. Si los términos cambian, la casilla vuelve con el aviso y «Qué
  cambió».

### Avisos con el teléfono bloqueado, apagados (6.9, commit `0c3537f`, 21-oct)

- Si lo enciendes, «Avisarme cuando avance» en el seguimiento hace que el
  teléfono del cliente avise cada cambio del pedido aunque esté bloqueado.
  En iPhone, con la web agregada a la pantalla de inicio.
- Configuración → Avisos dice qué falta (las claves y el correo de
  privacidad), prepara las claves con un botón y tiene el interruptor.
- Queda apagado hasta que la política nueva lo cuente.

### IA: una semana sin publicaciones ya no dice «fallida» (F-03, commit `e32eec0`, 21-oct)

- Si en la semana no hay publicaciones registradas, la tarea del lunes no
  usa la IA y la semana queda «Sin publicaciones», no «fallida». El correo
  lo dice así.
- La semana del 19 de octubre quedó corregida.

### RRHH: los datos de quien salió se anonimizan, no se borran (8.2, commits `0da208a` y `1eb54d4`, 21-oct)

- Cada mes, la conservación quita los datos que identifican a la persona
  cuando vence su plazo, y deja los montos y las fechas (R6):
  - a los 3 años de la salida, lo de salud;
  - a los 5, la ficha («Persona anonimizada», que ya no se edita);
  - a los 7 de cada mes, salida o ejercicio, el nombre y la cédula de los
    roles, la liquidación y las utilidades.
- Un documento retenido por un juicio detiene todo lo de esa persona.
- Configuración → Datos muestra lo que se anonimizó en RRHH.

## 2026-10-15 a 2026-10-21 · en producción (hasta el PR #127)

### Tarjeta en línea: anular el mismo día y la factura (3b.3, PR #127, 21-oct)

- Al autorizar la devolución de un pedido pagado con tarjeta en línea, el
  sistema anula el cobro en PayPhone, si es por el total y del mismo día.
  Si no, el panel te dice que lo devuelvas por transferencia.
- La factura de una venta con tarjeta en línea dice si fue con tarjeta de
  crédito o de débito, como lo aprobó PayPhone.

### Tarjeta en línea con PayPhone: la web y el panel (3b.2, PR #127, 21-oct)

- **Apagada.** Con tus claves y el interruptor de Configuración → Pagos, el
  cliente elige «Tarjeta en línea» en domicilio o para llevar, paga en la
  página de PayPhone y vuelve a su pedido ya pagado.
- Si no termina de pagar, el seguimiento le deja intentarlo otra vez desde
  el mismo teléfono; a los 20 minutos sin pago, el pedido se anula solo.
- En **Configuración → Integraciones** está la tarjeta de PayPhone (token y
  Store ID, probados con PayPhone al guardarlos).

### Tarjeta en línea con PayPhone: la base (3b.1, PR #126, 21-oct)

- Todo lo que el cobro en línea necesita en la base y en el servidor,
  **apagado**: se enciende cuando estén tus claves de PayPhone, el dominio
  propio y la política nueva (9.3).
- A PayPhone solo van el monto y un número opaco del pedido, nunca el
  nombre ni la cédula. El pedido queda pagado solo cuando el servidor lo
  confirma con PayPhone.

### El seguimiento del pedido suena (6.7 y 6.8, PR #125, 21-oct)

- En la página de su pedido, el cliente toca **«Activar sonido»**: cada
  cambio de estado suena con su tono, una voz lo dice y, en Android, el
  teléfono vibra.
- En **Configuración → Avisos** eliges el tono de cada estado (de una lista
  de fábrica, o ninguno) y si la voz habla.
- **La guía de RRHH y Contabilidad** (6.10, `docs/dueno/guias/`): qué hace
  cada pantalla, en qué orden se usan, qué revisa cada rol y cómo practicar
  sin dejar basura.

### La web pública carga menos texto (8.2, H33, PR #124, 21-oct)

- Cada página de la web mandaba al teléfono también los textos del panel,
  unos 200 KB de los 300 KB del archivo de textos. Ahora solo los recibe el
  panel.

### Todo pedido tiene sucursal (8.2, PR #124, 21-oct)

- La base ya no acepta un pedido sin sucursal: si no llega, toma la
  principal. Termina el cambio que empezó G02 (las sucursales).

### Los alérgenos de un plato se guardan de una sola vez (8.2, F-54, PR #124, 21-oct)

- Antes se guardaban en dos pasos: si se cortaba la red entre los dos, el
  plato quedaba sin alérgenos en la carta. Ahora van en uno solo: si algo
  falla, quedan los de antes.
- La Bitácora muestra quién cambió los alérgenos de un plato, con el antes y
  el después.

### Quitar un plato de un pedido con factura con datos (P6b, PR #123, 21-oct)

- Antes se bloqueaba. Ahora, al autorizarse la devolución, queda una
  **solicitud de nota de crédito parcial** en Gerencia → Facturación, solo
  por lo quitado.
- Una factura admite varias notas de crédito, sin pasar su total. Si después
  se cancela el pedido, la nota de lo que queda completa la factura.

### Los gastos y las compras se anulan; competidores y consultas se archivan (R6b-2, PR #122, 21-oct)

- Un **gasto fijo** ya no se borra. Hay dos opciones:
  - «Ya no se paga» cierra su último día, y lo anterior queda en Finanzas.
  - «Fue un error» lo anula con su motivo y lo pasa a «Anulados».
- Una **compra** se anula con su motivo y queda tachada. Si había sumado al
  inventario, el stock vuelve, y ya no cuenta como costo (F-51).
- Las **cuentas de la competencia** y las **consultas guardadas** se
  archivan y se restauran. Las publicaciones de las cuentas se guardan.

### Los platos y los insumos se archivan, no se borran (R6b-1, PR #121, 21-oct)

- «Eliminar» pasa a **«Archivar»** en Menú e Inventario: lo archivado no se
  ve ni se vende, su historia se guarda y se restaura desde «Archivados».
- Un insumo que está en la receta de un plato vigente no se archiva; si
  vuelves a comprar uno archivado, regresa solo.

### Se puede volver a borrar un plato traducido (F-49, PR #120, 21-oct)

- Desde el 21-oct (PR #112) borrar un plato con sus traducciones fallaba: su
  foto no cabía en la bitácora. Ahora la foto completa queda aparte y la
  bitácora lleva una versión que cabe.

### La web pública, revisada en francés, italiano, alemán, portugués y chino (8.5, PR #120, 21-oct)

- Los ~500 textos públicos de cada idioma, revisados uno por uno: cambiaron
  1 757 de 2 535. Había errores graves, también en los alérgenos (F-48).

### Las pérdidas por plato, motivo y turno (P5b, PR #119, 21-oct)

- **Finanzas → Pérdidas:** lo que costaron los platos rehechos y las
  cortesías, lo devuelto al quitar platos y la merma de los pedidos
  anulados, por plato, motivo y turno, con CSV.
- **Errores por turno**, como información para RRHH (nunca un descuento).
- **Marketing → Platos:** los platos con más correcciones, solo totales; y
  Marketing ya no cuenta las cortesías ni los platos quitados como venta.

### La reserva descuenta su stock el día de la reserva (4.4, PR #118, 21-oct)

- Reservar ya no aparta ingredientes; se descuentan cuando la cocina empieza
  la reserva. Si algo no alcanza ese día, se descuenta lo que hay y queda
  anotado.
- Finanzas cuenta la venta de una reserva el día del evento.

### Quitar un plato con devolución (P6a, PR #117, 21-oct)

- **«Quitar un plato»** (en «Más» de un pedido cobrado): la caja lo pide y
  otra persona lo autoriza con su contraseña. Baja la cuenta y se devuelve
  el precio del plato; el pedido sigue.
- Antes de la cocina, por cualquier motivo; después, solo si la falla es
  del restaurante, y lo hecho es merma.
- Con factura a consumidor final, la factura no cambia y lo devuelto es
  pérdida en los libros (F-24). Con factura con datos, espera la nota de
  crédito parcial (P6b).

### Los montos de un pedido no se cambian a mano (F-47, PR #116, 21-oct)

- Por la API nadie cambia el subtotal, el total ni el envío de un pedido,
  tampoco el dueño. Los calcula la base.

### Corregir un plato y dar una cortesía (P5, PR #115, 21-oct)

- **«Corregir un plato»** (en «Más»): se rehace el mismo plato, con el motivo
  y la contraseña de quien autoriza. Lo que la cocina vuelve a usar va a
  «Cortesías y pérdidas de servicio»; la cuenta no cambia.
- **«Dar cortesía»**: un plato de la carta a $0 que no se factura; sus
  insumos van a la misma cuenta y Finanzas lo muestra aparte.
- Las líneas de un pedido ya no se cambian ni se borran por la API (F-45).

### La reserva se factura al consumirse y la política de devolución antes de cobrar (PR #114, 21-oct)

- **Una reserva ya no se factura al cobrar el anticipo.** Se factura una
  sola vez, por el total, cuando se entrega (R4 del dueño; legal con
  política escrita, según la investigación). Hasta entonces, en los libros
  el anticipo queda en «Anticipos de clientes».
- **La política de devolución se avisa antes de cobrar:** en la web, en el
  paso del pago (7 idiomas), y en la caja, dentro del cuadro de «Cobrar».

### La cuenta de pérdidas y los avisos de las tareas (PR #113, 21-oct)

- **La merma de un pedido anulado va a «Cortesías y pérdidas de servicio».**
  Es una cuenta nueva que el dueño elige en Contabilidad → Plan de cuentas.
  Antes iba al costo de ventas.
- **Si una tarea automática no puede con algo** (cancelar un pedido vencido,
  la conservación mensual), queda un aviso en Configuración →
  Automatizaciones.

### Los botones del pedido, revertir en dos pasos y nada se borra (P4c, PR #112, 21-oct)

- **La tarjeta del pedido, más simple.** A la vista, el siguiente paso de
  cocina y «Cobrar»; lo demás va en «Más»:
  - «Cancelar pedido» une cancelar, anular y devolver;
  - «Revertir pago»;
  - «Deshacer cancelación», durante 30 minutos.
- **Sin «Eliminar».** Un pedido no se borra: se cancela con su motivo.
- **Revertir un cobro va en dos pasos**, como la devolución.
- **Lo que se borre en el panel** (un gasto, un plato, un rol…) deja su foto
  en Auditoría.

### La devolución en dos pasos (P4b, PR #111, 20-oct)

- **Un pedido cobrado se devuelve en dos pasos:** la caja la pide y otra
  persona la autoriza con su contraseña. Quien pide no autoriza, salvo el
  dueño. Mientras tanto, el pedido queda en pausa.
- **Antes de la cocina se devuelve.** Después, solo si la falla es del
  restaurante o el pedido está duplicado (reglas R1 y R2 del dueño; ley del
  consumidor, art. 75).
- **El cierre de caja ya no se cruza** con una devolución que se autoriza a
  la vez.

### El panel en sus idiomas completos (PR #110, 20-oct)

- **El panel se ofrece en español e inglés.** En los otros 5 idiomas tenía
  unas 2.900 frases en inglés; la web pública sigue en los 7.
- **La tarjeta del pedido quedó traducida entera.**

### Revisión de cancelar, anular y los pedidos vencidos (PR #108, 20-oct)

- Un revisor encontró y cerramos 2 fallas altas, 3 medias y 6 bajas en lo
  publicado esa tarde (sin ventas reales en el sistema: no alcanzaron a pasar):
  - un pedido que la cocina empezó ya no se puede regresar a «Nueva» para
    cancelarlo sin autorización;
  - el stock de un pedido ya no se puede tocar «por detrás» (se podía
    devolver dos veces);
  - la conservación mensual ya no cancela pedidos cobrados que quedaron en
    la cocina;
  - la tarea de vencidos no cancela transferencias con comprobante, ni un
    pedido que se acaba de reactivar;
  - la merma de un anulado ya no le quita valor al inventario;
  - una devolución cuenta una sola vez en las alertas de caja.

### Pulido de la tarjeta del pedido y de Gerencia (PR #107, 20-oct)

- «Reactivar», «Eliminar» y los avisos de la tarjeta del pedido ya cambian
  con el idioma del panel (antes estaban fijos en español).
- El subtítulo de Gerencia nombra lo que hay hoy: la bitácora, las
  sucursales, los roles y el personal, la caja, los clientes, el historial
  de órdenes y la facturación electrónica.

### Configuración → Facturación para varias entidades legales (PR #106, 20-oct)

- Si el negocio tiene más de una entidad legal (como la de pruebas del SRI),
  un selector arriba elige cuál se configura: su emisor, su firma y los
  puntos de emisión de sus sucursales.
- «Pasar a producción» solo aparece en la entidad principal: la de pruebas
  nunca pasa a producción desde el panel.

### 4.2 · Anular a tiempo lo que no se paga (PR #105, 20-oct)

- **Un pedido nuevo que nadie pagó se cancela solo** cuando pasa el plazo de
  Configuración → Datos (las reservas cuentan desde su fecha), y devuelve su
  stock. Antes eso pasaba solo el día 1 de cada mes.
- Lo hace una tarea cada 15 minutos, «Pedidos sin pagar vencidos», que se
  puede pausar en Configuración → Automatizaciones.
- Queda el motivo «No llegó el pago» en el pedido, como al cancelar a mano.

### 3.5 (P4) · Cancelar con motivo y anular con autorización (PR #103, 20-oct)

- **«Cancelar»** solo aparece mientras la cocina no empezó; después,
  **«Anular con autorización»**. Las dos piden el motivo de una lista y la
  contraseña de quien autoriza, también al dueño. Al cliente no se le avisa.
- **Si estaba cobrado**, se devuelve el dinero completo y queda registrado:
  cuánto, cómo, quién lo pidió y quién lo autorizó. En efectivo, si el turno
  del cobro ya cerró, el dinero sale de un turno abierto.
- **Al anular**, lo que la cocina ya usó queda como merma en Inventario.
- Un pedido anulado o con el dinero devuelto no se reactiva: se crea otro.
- Nadie puede cancelar «por detrás» (sin motivo): la base lo rechaza.
- Permiso nuevo «Anular, corregir y dar cortesías»: solo el dueño, hasta que
  lo asigne en Gerencia → Roles.

### 3.2 · Gerencia → Facturación electrónica (PR #101, 20-oct)

- **Una pestaña nueva en Gerencia** junta toda la facturación: lo que salió
  al SRI, lo que falta y lo que hay que corregir, en seis grupos con su
  cuenta. El color dice qué tan urgente es: azul en curso, ámbar requiere
  atención y rojo urgente (una devuelta muestra hasta cuándo se corrige).
- **Cada factura** muestra sus intentos con el SRI y quién los despertó (el
  cobro, el reloj, una persona o un reintento).
- **«Confirmar envío al SRI»** manda ahora lo pendiente, de cinco en cinco, y
  muestra el avance. No es una aprobación: el SRI autoriza cada factura.
- **Ventas cobradas sin comprobante:** «Emitir comprobante» (con los datos
  del comprador si pasa del tope) o «Descartar» con el motivo.
- **Las notas de crédito** se revisan aquí y salen al SRI en el acto.
- **En Órdenes**, la tarjeta muestra la etiqueta de la factura («Factura
  001-001-000000003 · Autorizada» o «Sin comprobante») a todo el personal, y
  ya no ofrece «Facturar». Configuración → Facturación deja un enlace.
- La abren el dueño, «Ver facturas» o «Enviar al SRI»; la caja no.

### 3.3 y 3.4 · Cobrar con comprobante y revertir con motivo y contraseña (PR #99, 20-oct)

- **«Cobrar» abre un cuadro** donde se elige cómo pagó el cliente y el
  comprobante: consumidor final o factura con sus datos (vienen llenos si el
  pedido ya los tenía). Lo mismo pasa en «Nueva orden» al cobrar en caja.
- **Por encima del tope de consumidor final** (hoy 50 USD, el valor de
  Configuración → Facturación), con la facturación encendida, ya no se puede
  cobrar a consumidor final: el sistema pide la cédula o el RUC. En la web,
  el cliente tampoco puede elegir consumidor final por encima del tope.
- **El cuadro avisa** que una factura a consumidor final ya no se anula y, en
  una reserva, que se factura en el momento de cobrarla.
- **Al cobrar sale la factura**, y el aviso dice su número.
- **Revertir un pago deja rastro**, también cuando lo hace el dueño:
  - se elige un motivo de la lista (o «Otro motivo», con una nota);
  - quien autoriza escribe su correo y su contraseña, y el código de su app
    si la tiene;
  - el cajero no necesita salir de su sesión: la del dueño se usa solo para
    autorizar;
  - queda quién autorizó, por qué y cuándo, en el pedido y en la bitácora;
  - al cliente no se le avisa.
- **Por ahora solo el dueño autoriza.** El permiso nuevo «Revertir cobros y
  devolver dinero» está en Gerencia → Roles, para dárselo a un gerente
  cuando haga falta.
- **Un pedido con factura ya no se revierte**: la tarjeta dice el número de
  la factura. Para devolver el dinero se cancela el pedido (paso siguiente,
  con su nota de crédito).
- **Por dentro:** el cobro ya no se puede cambiar «por debajo» (ni siquiera
  con la cuenta del dueño); solo con estos botones, que pasan por la base.
- **Correcciones de la revisión (20-oct):**
  - el tope de 50 USD se mide con lo que suma la factura, también con el 10 %
    de servicio: una venta de 48 USD con servicio pide los datos al cobrar, y
    no queda «sin comprobante» después;
  - el cuadro «Cobrar» usa el tope de la sucursal del pedido y, si la factura
    pasa del tope por el servicio, dice cuánto suma;
  - 13 nueves (la identificación de consumidor final) ya no valen como RUC;
  - nadie, tampoco con la cuenta del dueño, puede crear pedidos ni cambiar su
    referencia «por debajo», y un pedido con factura nunca se revierte así;
  - la contraseña de quien autoriza no se guarda en el navegador de la caja,
    y el cuadro pide no guardarla;
  - la semilla de demostración crea con datos de factura de prueba los
    pedidos web que pasan del tope.

### 3.1 · Las facturas salen solas y en el acto al cobrar (PR #99, 20-oct)

- **Probado en producción con el ambiente de pruebas del SRI:** una venta
  cobrada se facturó, se firmó y quedó autorizada en 4 segundos.
- **Tandas de 5 facturas por llamada** (antes 10) y la firma preparada una
  sola vez por tanda: una Edge Function tiene 2 s de CPU, y dos tandas
  grandes a la vez se pasaban.
- **Cada venta cobrada se factura sola**, también a consumidor final (antes
  solo las que tenían datos de factura; las demás había que facturarlas a
  mano). La factura sale cuando se confirma el pago: al cobrar en caja, al
  verificar una transferencia o una reserva.
- **Se envía al SRI en el momento**, como pide la ley desde enero: la base
  avisa al sistema de facturación apenas se guarda el cobro. Si el cobro se
  deshace, no sale nada. El envío automático de cada minuto queda de respaldo
  (antes corría cada 5 minutos) y, si el SRI no responde, se reintenta como
  máximo cada 15 minutos (antes podía esperar hasta 6 horas).
- **Una factura no sale dos veces**, aunque el envío del cobro, el de
  respaldo y una persona coincidan: cada factura queda reservada mientras se
  envía, de una en una, y antes de firmarla se mira que siga por enviar. Una
  factura autorizada nunca vuelve a salir ni puede volver atrás por una
  respuesta que llegó tarde. Si el SRI se queda colgado, cada intento se corta
  a los 20 segundos y queda anotado para reintentarse.
- **Reactivar un pedido cobrado lo factura** (o lo deja otra vez como venta
  sin comprobante); antes quedaba cobrado y sin comprobante, sin que nadie lo
  viera. Un pedido que ya tiene factura muestra su número y su estado en
  Órdenes en lugar de «Facturar».
- **La semilla de demostración no puede usarse para esquivar la factura:** su
  marca sola ya no alcanza; solo se salta lo que la propia semilla cobra como
  dueño.
- **Si una venta no se puede facturar** (por ejemplo, pasa de USD 50 a
  consumidor final, o falta el RUC en Configuración → Facturación), el cobro
  sigue y la venta queda guardada como **«venta cobrada sin comprobante»**,
  con el motivo. Se verá en Gerencia → Facturación en el siguiente paso
  (fila 3.2); con los datos del comprador se emite y queda resuelta sola.
- **Permisos nuevos en Gerencia → Roles:** «Ver facturas electrónicas» y
  «Enviar al SRI y emitir notas de crédito». Por ahora solo los tiene el
  dueño; él decide a quién dárselos. **Quien cobra en caja nunca envía al
  SRI**: la base lo impide aunque tenga el permiso por otro rol, y no deja
  guardar un rol que junte cobrar con enviar facturas.
- **Al publicar se revisó** que la facturación está encendida en producción
  solo por la entidad de pruebas del SRI: las ventas del restaurante, que no
  tiene emisor, quedan como «venta cobrada sin comprobante» y no se envía
  nada. El dueño confirmó que el local no factura por otro lado.

### 2.4 · Traducción al guardar el plato (PR #98, 20-oct)

- **El plato se traduce solo al guardarlo en una computadora.** La
  descripción, el combo y el aviso pasan a los seis idiomas con el traductor
  gratuito del navegador; una tarjeta en la esquina dice qué plato y a qué
  idioma va («Traduciendo «Piña Lamb» al francés… (2 de 6)») y ofrece
  «Reintentar» si algo falla. No bloquea: se puede seguir trabajando.
- **Desde el celular, el plato queda «traducción pendiente»** (etiqueta en
  Menú) y se traduce solo la próxima vez que se abre el panel en una
  computadora. El celular no descarga los 680 MB de modelos.
- **Los nombres de los platos quedan en español.** Un nombre traducido
  («Black Sheep») se escribe a mano.
- **Los 24 campos de idiomas del editor quedan plegados** en «Ver o
  corregir traducciones», con lo que hizo el traductor en cada campo. Lo
  corregido a mano no se vuelve a traducir; vaciar un campo lo devuelve al
  traductor.
- **Guardar los ingredientes de un plato ya no borra sus traducciones.**
- Configuración → Idiomas («Traducir lo pendiente») y `npm run i18n:carta`
  siguen las mismas reglas.
- Tras la revisión adversaria: **lo que escribes en el editor no se pierde**
  si el plato termina de traducirse mientras lo tienes abierto (lo que no
  tocaste se actualiza y el editor lo avisa); si al guardar el plato había
  cambiado, el editor se queda abierto con lo nuevo y lo tuyo. Un plato que
  no se puede guardar ya no frena a los demás, y el aviso dice cuál y por
  qué. «Reintentar» reintenta también lo que el modelo no pudo. El aviso se
  puede cerrar mientras traduce. Una tableta o un celular en modo
  escritorio tampoco descargan los modelos, y con dos pestañas abiertas
  traduce una sola.

### Pestañas que no se esconden (fila 2.2, rama `fase/pestanas`)

### 2.1 · Celular y tableta (PR #97, 20-oct)

- **Las ventanas ya no mueven la página de atrás.** Al abrir el carrito, un
  plato, el pago, «Nueva orden», «Nuevo gasto», el menú del celular o
  cualquier otra ventana, la página de atrás se queda quieta, y al cerrarla
  vuelve exactamente a donde estabas. Si la ventana es más larga que la
  pantalla, se desplaza por dentro.
- **El botón para seguir siempre se ve.** En el carrito, «Continuar al pago»
  y el total quedan fijos abajo aunque la lista sea larga o se abran las
  notas de alergias (también en la computadora). En el pago, «Continuar al
  pago» y «Confirmar pedido» van fijos abajo con el total. En «Nueva orden»
  del panel, «Guardar (preparando)» y «Cobrar y guardar» ya no quedan fuera
  de la pantalla en el celular.
- **El aviso de bienvenida va abajo** y ya no tapa las tarjetas de «En
  restaurante», «Para llevar», «A domicilio» y «Reserva». La página deja
  espacio para el aviso y la barra «Abrir pedido»: el final de la página ya
  no queda debajo de ellos.
- **La barra «Abrir pedido» se aparta mientras escribes** (la dirección, las
  notas…), así no tapa el campo ni el mapa de entrega.
- **En el iPhone**, nada queda bajo la muesca ni la barra de inicio; los
  campos tienen letra de 16 px, así el teléfono ya no acerca la página al
  tocarlos; y los botones miden al menos 44 px para tocarlos con el dedo. En
  la computadora todo se ve igual que antes.
- **Las tablas del panel se deslizan de lado** cuando no caben, sin que la
  página entera se corra.
- **En una tableta vertical, el menú del panel es un cajón** que se abre con
  el botón de arriba: el contenido usa todo el ancho. Se maneja también con
  el teclado (Esc lo cierra y vuelves al botón), y cualquier enlace del cajón,
  también «Mi ficha» y el logo, lo cierra y abre la página nueva arriba.
- **Girar el teléfono o agrandar la ventana ya no congela la página.** Si el
  menú del celular, el carrito o el menú del panel estaban abiertos, se
  cierran solos y la página vuelve a desplazarse.
- **En la computadora, el carrito no queda debajo del aviso de bienvenida**
  y no desaparece de su lugar al abrir un plato o el pago.
- **El aviso de bienvenida también se aparta mientras escribes**, igual que
  la barra «Abrir pedido», y vuelve al terminar.
- **Las tablas del panel que caben ya no son una parada más del teclado**, y
  las que se deslizan se anuncian con su propio nombre.

### Pestañas que no se esconden (fila 2.2, PR #94, 20-oct)

- **Ninguna pestaña del panel queda escondida.** En Activos, Configuración,
  Contabilidad, Finanzas, Gastos, Gerencia, Marketing y RRHH, en la PC y la
  tableta las pestañas bajan a otra fila (como mucho 2 filas en una laptop y 3
  en una tableta) en vez de cortarse por la derecha sin aviso. En el celular,
  un selector con la lista completa.
- **Configuración, en cuatro grupos:** El negocio (Negocio, Operación,
  Envíos) · Cobros y facturas (Pagos, Facturación) · Clientes (Marketing,
  Datos y retención) · Sistema (Módulos, Seguridad, Idiomas, Integraciones,
  Automatizaciones). En el celular, los grupos se ven dentro del selector;
  en una tableta en vertical, donde los grupos no caben en 3 filas,
  Configuración también usa el selector.
- **Lo mismo para las subpestañas** de RRHH (Anual y salidas, Declaraciones),
  los periodos del Contraste de Finanzas y **los filtros de Órdenes**, que en
  el celular escondían la mitad.
- En el celular, el horario de Configuración → Negocio ya no hace que la
  página se desplace de lado: las horas bajan a su propia fila.

### Acceso · el botón espera a que cargue la página

- En un celular lento, tocar «Ingresar» (o «Crear cuenta», o el de la
  contraseña) antes de que la página terminara de cargar la recargaba y
  borraba lo escrito, sin avisar. Ahora el botón se habilita cuando la
  página está lista.

### Mapa por sectores (rama `fase/mapa-sectores`)

- **Marketing → Sectores ya no muestra un mapa mudo.** Si en las fechas
  elegidas no hay pedidos a domicilio con ubicación, la página dice por qué
  (no hubo domicilios, ninguno tiene la ubicación marcada, el mapa de
  entregas está apagado, los filtros dejan fuera todos los domicilios o
  ningún sector llega al mínimo para mostrar cifras) y cómo se llena el mapa.
  Con el mapa de entregas apagado enlaza a Configuración → Módulos.
- **Los filtros se ven sobre el mapa**, como etiquetas que se quitan con un
  toque, y «Quitar filtros» vuelve a empezar con las mismas fechas. La barra
  suma el filtro «Plato», que ahora se ve en todas las pestañas de Marketing
  que lo usan (y «Persona» y «Sector» en el Explorador): ningún filtro queda
  aplicado sin verse.
- **El mapa no se filtra por persona ni por sector:** mostraría dónde vive
  alguien. Si llegan desde otra pestaña, la página lo explica y ofrece
  quitarlos.
- **El mapa se acerca a los sectores que tienen cifras** en vez de mostrar
  todo el Distrito Metropolitano, donde el norte de la ciudad se veía
  diminuto.
- **Al tocar un sector, en el mapa o en la tabla, se abre su detalle:**
  pedidos, ventas, ticket promedio y el plato más pedido, siempre con los
  filtros de arriba; y, con el programa de clientes frecuentes encendido,
  cuántos de sus clientes del programa (los que dieron su consentimiento) son
  frecuentes u ocasionales. Al cerrarlo, el teclado vuelve a la fila de la
  tabla.
- **Más privacidad en todos los mapas y tablas por sector:** un sector
  muestra cifras solo con 3 pedidos de 3 clientes distintos (antes bastaban 3
  pedidos, aunque fueran de una sola persona), y los totales solo suman esos
  sectores. Lo mismo en la comparativa y en el Explorador.
- **Datos de demostración en el mapa:** los domicilios de la semilla ahora
  tienen su ubicación en barrios del norte de Quito, cerca del local
  (Carcelén, Ponceano, Comité del Pueblo, El Condado, Calderón, Cotocollao,
  Pomasqui y Kennedy), y `npm run demo:ubicaciones` se la pone a los que ya
  estaban sembrados (solo a los de demostración; `--deshacer` la quita).

### 2.5 · Automatizaciones y reautenticación fuerte (rama `fase/automatizaciones-2`)

- **Configuración → Automatizaciones** muestra todas las tareas que el
  sistema hace solo: qué hace cada una, cuándo corre en hora de Quito,
  cuándo es la próxima vez y cómo le fue la última (✓ o ✗). Están por grupo:
  las que pide la ley, las del negocio y las de marketing, más los dos
  respaldos nocturnos y el vigilante normativo, que viven fuera de la base y
  solo se muestran.
- Solo el dueño las pausa o les cambia la hora. Las legales (la
  conservación de datos personales, los plazos de borrado y el envío de
  facturas al SRI) no se pausan; el envío al SRI tampoco cambia de hora.
- **Cambiar una automatización o un valor legal pide un motivo, la
  contraseña y el código de la app autenticadora**, de hace menos de 5
  minutos, y queda en Gerencia → Bitácora con la hora de antes, la de ahora
  y el motivo. Lo mismo piden agregar o borrar una tarifa de IVA, cambiar
  la categoría de IVA de un plato, el régimen de una entidad legal o el
  catastro turístico, y aprobar o rechazar un valor legal en la consola de
  la plataforma. Lo exige la base de datos: una sesión robada o de solo
  contraseña no alcanza, y tampoco una app autenticadora que alguien
  registre con esa sesión: vale la app más vieja de la cuenta, y una app
  recién registrada espera 24 horas antes de servir para estos cambios.
- Si el código falla, el panel sigue como estaba (la verificación va
  aparte de la sesión del navegador), y Facturación no se apaga mientras
  haya facturas esperando ir al SRI.
- Si la cuenta llega a tener más de una app autenticadora (el panel registra
  una sola), todas las pantallas del panel lo avisan y en Configuración →
  Seguridad se ve cada una con su fecha y se quita la que sobra.

### Caja · el encargado vuelve a cobrar en efectivo

- Con la Caja encendida, el encargado no podía cobrar ni revertir un cobro
  en efectivo desde la tarjeta del pedido (el dueño sí). Ya puede, y el
  cobro entra solo a su turno abierto.

### 2.3 · Órdenes de hoy e historial (rama `fase/ordenes-historial`)

- **Órdenes es la pantalla del día:** muestra lo de hoy, lo de días
  anteriores que sigue abierto o sin pagar (con su fecha a la vista, «Del 14
  oct») y las reservas que vienen. «Ver más órdenes» sigue paginando de a 50.
- **El historial completo está en Gerencia → Órdenes,** con filtros por
  fechas, estado, tipo y nombre del cliente, de 50 en 50. La lista no
  muestra datos de contacto (el permiso sí deja ver el pedido completo al
  abrirlo). Lo abre el permiso nuevo «Ver el historial de órdenes», que
  tienen el dueño y Contabilidad; el encargado de caja y el empleado no. La
  base lo hace cumplir: sin ese permiso, el personal no puede leer los
  pedidos cerrados de días anteriores ni por la API.
- **Cada fila del historial abre su pedido** en Órdenes, con la tarjeta y
  sus acciones: el dueño puede pagar al motorizado los envíos de la semana,
  revertir un cobro de ayer, facturar, reactivar o eliminar. Las filas de
  «Últimas órdenes» del inicio también abren su pedido.
- Cobrar, entregar o cancelar un pedido abierto de ayer sigue funcionando.
  **El día de Órdenes cambia a las 06:00**, no a medianoche: el turno de la
  noche puede corregir después de las 00:00 lo que cerró antes.
- Las páginas de Órdenes y del historial ya no se saltan pedidos con la
  misma hora, y la última página nunca sale vacía.
- Quien ve a los clientes ya puede entrar a Gerencia (solo con el permiso de
  exportar, no: no tenía nada que ver allí).
- El botón «Ver más órdenes» y la pestaña Órdenes de Gerencia siguen
  traducidos en los siete idiomas.

### 1.8 · Topes de gasto de la IA (rama `fase/ia-topes`)

- Además del tope semanal (1 USD, hasta 1,50), la IA tiene un **tope
  mensual de 6 USD**, que el dueño ajusta en Configuración → Marketing (de 0
  a 6, con centavos). Ninguna llamada a la IA puede pasar ninguno de los dos:
  lo cuida la base, también cuando el lote del lunes y un botón corren a la
  vez. El mes es el calendario de Quito.
- Marketing → Contenido muestra «Gasto de la IA esta semana: X de Y · este
  mes: A de B» y, junto al estado de la semana, **por qué se detuvo la IA**
  en su última corrida: un tope (y cuál), el tiempo de la función, una
  respuesta que no sirvió, la falta de clave, una semana sin publicaciones o
  con datos personales en el tablero (sin mostrar el dato), o que la corrida
  se cortó a mitad de una llamada. La fecha y los montos salen en el idioma
  del panel.
- El correo de la semana dice también el gasto del mes.
- Cada reserva de gasto de la IA queda a nombre de la sesión que la abrió y
  solo esa la cierra: antes, una sesión del panel podía cerrar a costo 0 la
  reserva de la función del lunes, o la de `npm run ai:week` (que entra con
  la misma cuenta), y su costo real no contaba en el tope.
- Configuración → Marketing guarda los topes, el plazo, el margen y el correo
  aunque la base todavía no tenga el tope mensual: ese campo aparece cuando
  la base lo tiene.
- Configuración → Integraciones ya no dice que la clave de Claude sirve para
  traducir: la traducción automática usa el traductor gratuito.

### Fase 2 · Marketing con IA desde el panel publicado

- «Preparar la semana», «Escribir guion», «Pedir variante» y «Recolectar
  ahora» fallaban en la web publicada: el navegador no podía llamar a esas
  dos funciones del servidor. El lote automático de los lunes no estaba
  afectado.

### 1.7 · Tarjeta en el local y reservas que sí pasan

- La web ya no ofrece «Tarjeta (próximamente)»: la tarjeta se paga **en el
  local, con el datáfono**, al recibir el pedido en la mesa o al retirarlo.
- Cada tipo de pedido ofrece solo lo que el local puede cobrar: en la mesa,
  efectivo, transferencia o tarjeta; para llevar, transferencia o tarjeta;
  a domicilio y en reservas, transferencia con su comprobante. El dueño
  enciende o apaga en Configuración → Pagos la tarjeta en el local, el
  efectivo al retirar y el efectivo contra entrega. La base lo hace
  cumplir.
- **Las reservas desde la web ya funcionan:** pasan por el pago, se paga por
  transferencia subiendo el comprobante y llevan los platos del grupo para
  tenerlos listos a la hora. El número de personas llega hasta 50.
- **Antes de mostrar los datos para transferir**, la web revisa que la
  reserva sea con al menos una hora de anticipación y dentro de los próximos
  90 días, y que el teléfono tenga de 7 a 15 dígitos: nadie transfiere por
  una reserva que después no se puede crear. La fecha arranca vacía y el
  calendario solo ofrece las fechas que valen.
- El seguimiento y «Mis pedidos» muestran el pago de la reserva («Pago en
  verificación», «Pago confirmado»), y un pedido con tarjeta dice «Pagas en
  el local».
- Gerencia → Bitácora dice qué forma de pago de la web se encendió o apagó,
  aparte de los cambios de la cuenta bancaria.
- Los interruptores de Configuración → Pagos y → Módulos dicen con lector de
  pantalla qué controlan, y tocar «Personas» en la reserva ya no resta una.
- «Nueva orden» del panel se descarga al abrirla: Órdenes, la pantalla que
  la cocina usa todo el día, carga menos. Lo escrito se conserva al cerrar y
  volver a abrir.

### 1.9 · Revisión automática barata (rama `fase/ci-barata-3`)

- La revisión de GitHub ya no agota los minutos del mes: la rápida
  (tipos, lint, formato, unitarias y build, ~3 minutos) corre en cada PR; la
  pesada (Supabase local, suite del esquema y pruebas de punta a punta, ~16
  minutos) corre solo a pedido, con la etiqueta `ci-completa` en el PR o con
  «Run workflow». Un push a `main` no corre nada: `main` solo recibe PR que
  ya pasaron la rápida. Un cambio que solo toca documentación tampoco corre
  nada. Con caché del build de Next.
- `npm run ci:local` repite la revisión pesada en la laptop, contra el
  Supabase local, con un resumen por paso. Se niega a correr si la base no es
  la de la máquina.
- El respaldo nocturno y el vigilante vuelven a GitHub solos el 1-nov;
  mientras tanto, el respaldo corre cada noche en la laptop.

### Fase 2 · La IA semanal vuelve a funcionar

- **La preparación de la semana con IA ya no falla siempre:** el modelo
  nuevo (Claude Opus 5.5) rechazaba una opción que el sistema le mandaba.
  Ahora se le pide la respuesta de otra forma y el sistema la revisa antes de
  guardarla; si no viene bien, le pide una vez más.
- Si la IA no quiere responder, se le pregunta una vez a un modelo de
  respaldo, solo si alcanza el tope; si tampoco, o si la respuesta llega
  cortada, la nota del lote lo dice. Cada llamada, también las repetidas, se
  cuenta en el gasto de la semana, y antes de hacerla se mira lo peor que
  puede costar.
- **El tope semanal de la IA se cuida en la base de datos:** antes de cada
  llamada se aparta lo peor que puede costar, sumando todo lo que se prepara
  a la vez y todo lo gastado en la semana de verdad (un guion de una
  propuesta de la semana pasada también cuenta). Ese «peor caso» es una
  estimación que todavía falta medir con la cuenta real de la IA. En
  Configuración el tope va de 0 a 1,50 dólares y acepta centavos. Si se corta
  la conexión con la IA a mitad de una llamada, no se vuelve a pedir: se
  anota lo peor que pudo costar.
- Pedir una variante no gasta si después no alcanza para revisarla (también
  al reintentarla), y lo que aparta incluye su revisión; el aviso dice que
  fue por el tope. Si otra preparación gasta justo entre la variante y su
  revisión, la variante se descarta, sin pasar el tope.
- **Segunda revisión (20 hallazgos):** los costos con la parte guardada de
  la conversación (caché) ya no los rechaza la base, que perdía lo ya pagado;
  «Preparar otra vez» sobre una semana lista que falla (por el tope, el
  tiempo o la IA) ya no la borra: se conserva la anterior y el aviso dice
  por qué; no se empieza una llamada que no alcanza a terminar antes del
  corte de la función (contado desde que arrancó); las negativas que la IA
  no cobra ya no restan del tope; un guion que no sale dice por qué; y
  Marketing → Contenido muestra el gasto de la semana de verdad y el tope que
  aplica el sistema.
- **Segunda ronda de esa revisión (5 hallazgos más):** una propuesta con un
  texto más largo de lo que guarda el sistema (uno de los ejemplos que lee la
  IA tenía uno así) ya no hace fallar la preparación del lunes: el texto se
  recorta al guardarse. Si no se puede leer el gasto de la semana, Contenido
  carga igual, sin esa línea. Una variante que se corta a mitad ya no deja
  apartado toda la semana lo de su revisión (se libera a los 10 minutos). La
  línea del gasto se actualiza también cuando un pedido a la IA falla, y si
  un segundo intento no alcanza el tiempo, el aviso dice por qué falló el
  primero.
- La función tiene 150 segundos: si no alcanza el tiempo para la segunda
  ronda (reescribir las propuestas flojas), la semana se guarda con las que
  ya pasaron la revisión.

### Fase 2 · Órdenes, un poco más liviana

- El formulario de «Facturar» se descarga al tocar el botón y no al abrir
  Órdenes, la pantalla que la cocina usa todo el día.

### Fase 2 · Cerrar sesión siempre a la vista y el mapa con calles

- El menú del panel **se desplaza**: con todas las secciones, «Cerrar sesión»
  quedaba fuera de la pantalla del administrador. Además hay un botón
  «Salir» junto al tema y al idioma: en la barra de arriba del panel en el
  celular y en la web pública cuando hay sesión. Salir cierra solo el
  aparato donde se toca.
- **El mapa vuelve a dibujar las calles** (pedido a domicilio, pin del local
  y mapa de sectores): MapLibre no encontraba su archivo de trabajo una vez
  publicada la web y el recuadro quedaba vacío.

### G02b · Cajas y árbol

- Una caja que se creó mal **se borra desde su ventana**, siempre que nunca
  se haya usado (sin turnos, sin punto de emisión del SRI, sin asientos); si
  ya tiene historial, el mensaje lo dice y la salida es cambiarle el nombre o
  desactivarla. La caja web y la única caja activa de una sucursal abierta no
  se borran ni se desactivan.
- Cada caja tiene una ventana para **cambiar el nombre y activarla o
  desactivarla**; tocar la caja ya no la apaga sin querer.
- Gerencia → Bitácora **dice cuál**: el nombre de la caja, del nivel o de la
  sucursal, y «antes «X»», «en Matriz», «debajo de Y» o de dónde a dónde, en
  vez de un identificador.
- El árbol de la cadena es un **tablero de bloques**: cada nivel y cada
  sucursal se arrastra con el ratón o se mueve con «Mover» y un toque en el
  destino (también en el celular y con el teclado); crear y editar niveles y
  sucursales va en ventanas emergentes, y un nivel no puede quedar debajo de
  sí mismo.
- **Todo el panel pregunta antes** de borrar o cambiar algo importante, con
  el mismo cuadro: «No, volver» primero y el botón que confirma dice lo que
  va a hacer («Sí, eliminar», «Cerrar nómina», «Sí, mover»…).

## 2026-10-14 · G03b en producción

### G03b · Acceso en vivo

- Cuando el dueño da o quita un rol o un permiso temporal, el menú de esa
  persona **se actualiza al instante**, sin recargar: aparecen o desaparecen
  los módulos y, si estaba dentro de uno que ya no tiene, pasa al primero que
  sí abre. También cuando un rol o un permiso temporal vence por reloj.
- La seguridad no cambió: la base sigue decidiendo cada lectura y cada acción.

## 2026-10-13 · H24 en producción

### H24 · Fuentes oficiales sin scraping

- Cada lunes, antes del lote de la IA, el sistema **trae solo** los videos
  recientes de los canales de YouTube vigilados y las publicaciones públicas
  de las cuentas de Instagram de negocio vigiladas, por sus APIs oficiales,
  con las claves que el dueño carga en Integraciones. Marketing → Competencia
  muestra la última recolección por red y tiene «Recolectar ahora».
- Lo traído entra al mismo tablero que la captura asistida (la misma
  publicación se actualiza, no se duplica). TikTok sigue con la captura
  asistida.

## 2026-10-13 · H23b en producción

### H23b · La IA semanal se prepara sola

- Cada lunes a las 06:00 la semana de Marketing → Contenido **se prepara
  sola** (resumen, propuestas con evidencia y compras sugeridas) y, si hay un
  correo configurado, llega un aviso. El dueño puede adelantarla con un botón.
- Desde cada propuesta se pide el **guion** (si está aprobada) y una
  **variante**, con cupo semanal. La clave de la IA se carga en
  Integraciones; sin ella la semana queda marcada como fallida con el motivo.

## 2026-10-13 · H29 en producción

### H29 · Visor 3D con vista despiezada (piloto)

- Cuando un plato tiene modelo, **se ve en 3D** en el selector: se gira,
  «Ver qué lleva» separa las capas y quitar o agregar un ingrediente esconde
  o muestra su capa. Sin WebGL se queda la lista de ingredientes; con
  movimiento reducido la vista despiezada es estática.
- El dueño sube el modelo (un GLB con una malla por ingrediente, hasta
  1,5 MB) desde el editor del plato y escribe la clave de capa de cada
  ingrediente.

## 2026-10-13 · H28 en producción

### H28 · Personalización por ingredientes

- **Quitar, agregar o pedir extra** de los ingredientes de un plato desde la
  web, con el precio recalculado en el servidor y los alérgenos que quedan
  con los cambios. Cocina, el seguimiento del pedido y la factura muestran
  «sin Lechuga · + Huevo».
- En el editor del plato, el dueño define cada ingrediente (incluido, se
  quita, se agrega, precio extra, extras permitidos, insumo que consume y
  alérgenos). Se enciende con el módulo «Personalización».

## 2026-10-13 · H35 y H36 en producción

### H35 y H36 · Finanzas 2 y 3: resultados, platos, flujo, presupuesto, proyección y hogar

- **Resultados:** el estado de resultados de gestión por mes (ventas por
  canal, el IVA que incluye el precio con la misma regla que la factura,
  el costo de ventas real, el margen bruto, los gastos prorrateados, las
  mermas, los motorizados y el resultado operativo), con CSV.
- **Platos:** precio, costo de la receta al costo promedio, margen y lo que
  dejó cada plato; avisa los platos sin receta.
- **Flujo de caja:** entradas por fecha de cobro y forma de pago, salidas,
  saldo acumulado, por cobrar, por pagar a 30 días y el saldo proyectado.
- **Presupuesto:** el presupuesto del mes por rubro frente a lo real y el
  punto de equilibrio en dólares y en platos.
- **Proyección:** lo que va del mes más el patrón por día de la semana de
  las últimas 8 semanas, con su banda.
- **Hogar:** los gastos y compras personales del dueño mes a mes frente al
  resultado del restaurante.
- El documento de cálculo (`docs/38`) deja las fórmulas y un caso resuelto
  a mano para el anexo de la tesis.

## 2026-10-13 · G06 y H34 en producción

### H34 · Finanzas 1: movimientos de inventario y costo promedio

- **Cada cambio de stock es un movimiento con su costo** (compra, venta,
  ajuste, merma, devolución, apertura) y cada insumo lleva su costo promedio
  ponderado: así se sabe cuánto costó lo vendido y cuánto vale lo que hay.
- En Inventario, el lápiz de la cantidad guarda un ajuste (la cantidad real)
  o una merma (con motivo); cada insumo muestra su costo y su valor; la
  cabecera, el inventario valorado; y «Movimientos» lista el libro con
  filtros y CSV.
- Con el método perpetuo, los libros reciben el costo de ventas de cada día.

### G06 · Gerencia → Clientes y requerimientos de autoridad

- **La ficha de un cliente registrado** sale de sus propios pedidos (datos,
  consentimientos, montos, por sucursal, día y hora, los últimos pedidos);
  abrirla pide un motivo y deja huella. Los platos favoritos solo aparecen
  con el consentimiento de cliente frecuente.
- **Requerimientos de autoridad:** se registra el oficio (quién, número,
  fundamento, fecha, plazo, alcance, titulares y periodo), se aprueba o
  rechaza con el segundo factor, se exporta **solo lo pedido** (un archivo
  con su huella SHA-256, sin lo interno del negocio ni terceros) y se anota
  a quién se entregó, por dónde y con qué huella. El PDF del oficio queda en
  un bucket privado. Cada paso va a la bitácora (grupos Clientes y
  Autoridades) y cada entrega al registro de comunicaciones.

## 2026-10-13 · RRHH, nómina, contabilidad, activos fijos, vigilante y Marketing II–III en producción

### H20 · Marketing III: sectores y mapa coloreado

- **El mapa de Quito por sector:** cada parroquia se colorea por ingreso,
  pedidos o ticket promedio con los mismos filtros de Marketing (plato, día,
  hora, canal, persona); al tocarla se ven sus cifras, su hora pico, los
  minutos hasta la entrega y el costo del motorizado frente a la tarifa.
  Nunca hay puntos individuales: un sector con menos de 3 pedidos queda sin
  cifras.
- La comparativa por sector sale de agregados que se refrescan cada noche
  (o al momento) y se exporta a CSV; el Explorador cruza por «sector».

### H19 · Marketing II: clientes frecuentes

- **Quién pide qué, cada cuánto y qué día**, solo entre quienes dieron el
  consentimiento de cliente frecuente y solo con sus pedidos posteriores a
  darlo: pedidos, ingreso, ticket, frecuencia por mes, día y hora preferidos
  y sus platos; quién compra cada plato; quién viene casi siempre el mismo
  día. Al retirar el consentimiento la persona desaparece al instante.
- El Explorador cruza por «persona» y Configuración → Marketing fija cuántos
  pedidos hacen «frecuente» a alguien. El CSV nunca lleva la cédula.

### G15a y G15b · Activos fijos

- **Cada bien con su calendario:** mesas, cocinas, computadoras y vehículos
  con su depreciación de cada mes en libros y la que acepta el SRI (hasta el
  tope de su clase), el saldo de apertura de los bienes viejos y el cierre
  de cada mes en orden; lo cerrado no cambia.
- **Bajas, documentos y toma física:** vender o dar de baja un bien deja sus
  cifras congeladas; la factura, las fotos y la denuncia viven en un bucket
  privado; la toma anual se hace con el código QR de cada etiqueta.
- **Para el contador:** el cierre del ejercicio con el impuesto diferido, el
  movimiento por clase, la conciliación tributaria y la base del 1,5 por mil;
  y los asientos en borrador del libro diario (depreciación, baja, diferido).
- Los casos de libro (la cocina 56,25 / 47,50; el POS 33,33 / 33,00) son
  pruebas de la CI.

### G08 · Lo que encontró la revisión adversarial y su crítico

- **El resumen semanal y las fuentes semanales sí corren:** la corrida del
  lunes ya no se salta por la diaria.
- **Nada se da por leído sin leerse:** una edición o un PDF que no bajó se
  reintenta y, si sigue sin leerse, se avisa.
- **Cada caída de una fuente avisa** (antes, solo la primera de su vida).
- **El token del vigilante no puede callar avisos:** solo una versión
  aprobada cumple el «SBU del año siguiente», y el vigilante comprueba que
  cada aviso tenga su issue de verdad.
- **Menos falsos avisos y mejores valores:** el número de norma sale del
  encabezado, el valor del artículo (aunque esté en otra página), los
  montos se leen como en la norma y una tasa «en SBU» no es un SBU nuevo.
- **Cada restaurante ve lo que falta:** RRHH → Nómina muestra los valores
  legales que faltan, y cada copia de la plantilla abre sus propios avisos.

### G08 · Vigilante normativo

- **El sistema vigila la ley:** revisa cada día el Registro Oficial, el SRI,
  el Ministerio de Trabajo, el IESS y el INEC, y avisa al desarrollador con
  un issue de GitHub cuando algo cambia lo que calcula (qué, por qué, desde
  cuándo, a quién y con la evidencia).
- **También avisa lo que no llegó:** el SBU del año siguiente o un valor que
  la nómina necesita y se acaba.
- **Nunca aprueba solo:** la bandeja de la consola llena el borrador con la
  evidencia, pero el valor lo teclea y lo aprueba el desarrollador.

### G14a · Lo que encontró el crítico de la revisión

- **Los traslados de sucursal tienen fecha:** el calendario ya no borra lo
  que un RUC debe cuando alguien pasa a otro, y el traslado pide la salida
  en uno y la entrada en el otro.
- **El régimen rige por ejercicio:** al cambiarlo se dice desde cuándo, la
  primera configuración vale para todos los años y el dueño corrige la
  historia en Declaraciones → Ajustes.
- **Nuevo en el calendario:** pagar o consignar la liquidación (30 días
  desde la salida); la planilla del IESS avisa las novedades del mes.
- **Lo que el sistema retira vuelve** si otra vez corresponde.

### G16b · Contabilidad: los asientos automáticos

- **Los libros se escriben solos, en borrador:** las ventas cobradas (con el
  IVA por línea de la factura), la caja y sus cierres, las compras y los
  gastos fijos del restaurante, los motorizados, la nómina cerrada, las
  salidas y las utilidades pasan cada madrugada a borradores que otra
  persona aprueba. Un reembolso o un pedido borrado después de aprobar
  nace como asiento nuevo; lo aprobado no se toca.
- **Simular** muestra cómo quedaría un mes sin escribir nada; **clasificar**
  dice a qué cuenta va cada gasto, movimiento de caja o compra. Generar va
  por tandas de 150 orígenes (en producción cada consulta del panel se
  corta a los 8 s) y no vuelve a mirar lo aprobado que no cambió.
- **Estados financieros y conciliaciones:** resultados y situación
  financiera por sección, y los libros frente a lo que pasó (ventas, caja,
  IVA, nómina, motorizados y Finanzas), con el cierre del ejercicio.
- Los casos de libro (nómina 777,27 y 681,13; ventas 17,00, 3,10 y 12,50;
  caja −1,50; gastos de octubre) son pruebas de la CI.

### G16a · Contabilidad: el libro diario

- **Los libros del negocio:** plan de cuentas, asientos de partida doble,
  libro diario, mayor y balance de comprobación, por RUC y por sucursal.
- **Seguro para el contador:** un asiento manual lo aprueba otra persona (el
  dueño puede aprobar lo suyo), lo aprobado no se cambia (se corrige con
  otro asiento) y cada mes cierra en orden con su numeración.
- El plan de cuentas viene provisional: lo valida el contador. El módulo
  queda apagado hasta que el dueño lo encienda.

### G14b · Lo que encontró la revisión

- **El archivo que se sube es el de lo aprobado:** si la declaración se
  devuelve o se recalcula, hay que generarlo otra vez; lo presentado se
  descarga siempre igual.
- **Los datos de salud** del anexo y de Salarios en Línea solo los ve quien
  tiene el permiso de datos sensibles.
- **El anexo no sale corto ni duplicado:** pide lo de antes del sistema,
  guarda lo de otros empleadores de cada año y reparte bien a quien pasó a
  otro RUC del negocio.
- **Salarios en Línea** usa la jornada de cada periodo, pide el código
  sectorial (se pone en RRHH → Personal → Cargos) y no registra lo que el
  sistema no vio.
- **Los traslados** a otro RUC rigen el día 1 de un mes y no cambian meses
  ya cerrados.
- **En el panel:** el calendario lleva a cada declaración anual y el 107 se
  abre desde la fila del anexo.

### G14b · Anexo RDEP, formulario 107 y Salarios en Línea

- **Anexo RDEP del año** listo para subir al SRI: cada casilla sale de las
  nóminas cerradas, las liquidaciones, las utilidades y lo de antes del
  sistema, con las mismas reglas del impuesto a la renta de la nómina.
- **Formulario 107** de cada persona, del mismo anexo aprobado; cada
  persona ve e imprime el suyo en Mi ficha.
- **CSV de Salarios en Línea** para el décimo tercero, el décimo cuarto y
  las utilidades, con el formato del archivo de ejemplo del portal.
- **El archivo se genera con motivo** y queda su huella; presentado, ya no
  cambia.

### G14a · Calendario de obligaciones y declaraciones

- **RRHH → Declaraciones:** las fechas de lo que hay que presentar o pagar
  al SRI, al IESS y al Ministerio de Trabajo, por RUC, calculadas con las
  reglas de la ley (el noveno dígito, Galápagos, el RIMPE, los feriados).
  Empieza en la fecha que el negocio elige: no inventa lo de antes.
- **Lo de cada persona nace solo:** el aviso de entrada, el registro en el
  SUT, el aviso de salida, el acta de finiquito y el cambio de sueldo.
- **Marcar hecho** con la fecha, la referencia y el comprobante (privado,
  como los documentos del empleado).
- **El 103 y la planilla del IESS** salen de las nóminas cerradas, con
  doble control; lo presentado ya no cambia.
- **Avisos por correo** a 7, 3 y 1 días, sin datos personales (opcional).

### G13 · Liquidaciones, vacaciones y utilidades

- **RRHH → Anual y salidas:** registrar la salida de una persona con su
  liquidación según la causa (renuncia, mutuo acuerdo, despido intempestivo,
  despido ineficaz o de una persona con discapacidad), con la fórmula de
  cada rubro. Se puede simular antes («¿cuánto costaría?»).
- **Doble control:** RRHH revisa, contabilidad aprueba y marca pagada; quien
  revisa no aprueba. Si algo cambia después de calcular, hay que recalcular.
- **El acta:** la liquidación y el borrador del acta de finiquito para
  imprimir; la copia firmada y el comprobante de pago se suben a Documentos,
  con el plazo del Ministerio de Trabajo a la vista.
- **Vacaciones:** el saldo de cada persona por año de servicio (los días;
  el valor, solo para nómina), y cada persona ve el suyo en Mi ficha.
- **Utilidades por RUC y ejercicio,** con el salario digno. El año en curso
  se puede simular, pero solo se aprueba cuando termina.
- **Quien sale pierde el acceso al panel** al registrar su salida (lo
  recupera si la salida se cancela) y, con la salida pagada, puede volver a
  entrar.

### G12 · Nómina mensual

- **RRHH → Nómina:** el rol de pagos de cada mes, calculado con los valores
  legales vigentes y las horas de Horarios: horas extra, aporte al IESS,
  décimos (los acumulados se pagan antes de su fecha límite), fondos de
  reserva y retención del impuesto a la renta.
- **Doble control:** RRHH revisa y contabilidad aprueba; quien revisa no
  aprueba. Si algo cambia después de calcular, hay que recalcular. Una
  nómina cerrada ya no cambia y su mes queda bloqueado.
- **Avisa y frena a tiempo:** sueldos bajo el SBU (con un botón para
  subirlos), marcaciones en días de licencia, valores legales nuevos sin
  confirmar.
- **Roles de pago** para imprimir o guardar en PDF, con los rubros como los
  nombra la ley. Cada persona ve los suyos en Mi ficha.
- **Bonos, anticipos y descuentos** con su motivo; las multas y los
  faltantes de caja, solo con el reglamento interno aprobado y, juntos, hasta
  el tope de la ley.
- **Décimos acumulados:** se pagan aunque la persona pase a mensual, y quien
  sale los cobra en su liquidación.
- **Nadie registra lo de su propio pago:** la ficha, las horas, las
  novedades, los ajustes y la salida de alguien de RRHH los registra otra
  persona o el dueño.
- **Revisada a fondo:** tres rondas de revisión independiente sobre la
  nómina, las liquidaciones y lo que las sostiene; cada corrección tiene su
  prueba.
- **Sin una cédula registrada,** quien es de RRHH no cambia fichas: la base
  no podría saber cuál es la suya.

### G11 · Horarios, marcaciones y novedades

- **Marcar entrada y salida** desde Mi ficha, con la hora del servidor. Sin
  huella ni rostro.
- **RRHH → Horarios:** el mes de cada persona con sus horas separadas como
  pide la ley: ordinarias, nocturnas, suplementarias (también las de
  madrugada) y de descanso o feriado, nacional o del cantón de la sucursal.
  Un turno partido suma en el día, la semana tiene su tope legal (o las
  horas pactadas) y los adolescentes y la lactancia tienen su jornada corta.
- **Turnos y novedades** (vacaciones, permisos, licencias, enfermedad), con
  quién paga según el tipo y avisos cuando algo pasa los límites de la ley.
  Dos marcaciones de la misma persona no se cruzan.
- **Correcciones a mano** siempre con un motivo, que queda registrado.

### G10 · Documentos del empleado

- **RRHH → Documentos:** contratos, adendas, finiquitos, hojas de vida,
  títulos, certificados médicos (sin diagnóstico) y documentos de
  discapacidad, guardados en privado.
- **Se abren por un minuto,** con un motivo que queda registrado. Los de
  salud solo con el permiso de datos sensibles.
- **Al subirlos,** se revisa que el archivo sea lo que dice ser y se quitan
  los datos ocultos de las fotos. Quedan en revisión hasta que el dueño los
  libera.
- **Retención legal** cuando hay un reclamo o una inspección; lo vencido se
  borra solo.
- **Los permisos de RRHH valen para todo el negocio:** un rol asignado a una
  sola sucursal no abre los documentos.

### G09 · Ficha del empleado

- **RRHH → Personal:** la ficha de cada persona en tres niveles. El
  registro lo ve quien tiene permiso; el sueldo, solo nómina; la salud y la
  cuenta, solo RRHH, con motivo y huella.
- **La base valida la ley:** la cédula, el sueldo no menor que el básico por
  la jornada, las edades permitidas y las cargas familiares con las dos
  definiciones (utilidades y SRI).
- **La región de la sucursal** (Sierra, Amazonía, Costa o Galápagos) decide
  el calendario del décimo cuarto.
- **Acuerdo de confidencialidad** obligatorio para el personal.
- **Mi ficha:** cada persona ve lo suyo, lo descarga y pide correcciones.
- **Los permisos de RRHH y nómina valen para todo el negocio;** nadie da un
  permiso en un alcance mayor que el suyo, ni cambia su propia ficha.
- **El impuesto a la renta con otros empleadores** (lo ganado, su aporte al
  IESS y lo retenido, del formulario 107) y el año de esos datos.
- **El cantón de los feriados locales** de cada sucursal (Quito, para
  empezar).

### G07 · Parámetros legales con vigencia

- **Los valores de la ley viven en la base**, con desde cuándo rigen, su
  norma y su evidencia: el SBU, el IESS, los décimos, las vacaciones, las
  indemnizaciones, el impuesto a la renta, los feriados y los topes de
  depreciación. Cambiarlos no pide tocar el código.
- **Consola del desarrollador** (`/admin/plataforma`): el valor se teclea
  con la evidencia, se aprueba y avisa a cada negocio. Un valor mal escrito
  o provisional se corrige desde su mismo día.
- **Ningún valor de la ley queda escrito en el código:** también las
  jornadas, las edades, los feriados locales, la paternidad, las cuotas y
  los plazos.

### G05b · Alertas de caja

- **Anulaciones en efectivo** en Gerencia → Caja, con quién, cuánto y en qué
  caja: pedidos en efectivo cancelados, reembolsados, borrados o cambiados a
  otra forma de pago, y devoluciones en caja.
- **Alerta por empleado** con varias anulaciones o faltantes en pocos días.
  Se ajusta (3 en 7 días por defecto), y el dueño o contabilidad la revisan
  con una nota.
- **Conteo ciego más estricto:** el cajero ya no ve la diferencia al cerrar
  ni desde cuánto se revisa.

## 2026-10-13 · H25–H27 e Integraciones en producción

### Integraciones · claves en el panel

- **Configuración → Integraciones:** el dueño pega la clave de la IA y
  configura el correo de salida. La conexión se prueba al guardar y se ve
  «Conectada» o el motivo.
- **Correo de salida:** su propio Gmail (con una contraseña de aplicación) o
  un dominio propio en Resend. Las facturas salen por ahí.
- Las claves se guardan cifradas y nunca se vuelven a mostrar.
- Migración `20261012230000`.

### H27 (2.ª parte) · Notas de crédito

- **Cancelar o reembolsar un pedido facturado** deja una nota de crédito por
  revisar en Configuración → Facturación. El dueño corrige el motivo y la
  emite: se envía al SRI y le llega al cliente con su PDF.
- También se puede emitir desde cualquier factura autorizada.
- **A consumidor final no se puede** (regla del SRI desde 2026): la pantalla
  lo explica.
- La factura y su nota de crédito aparecen en Mis pedidos.
- Migración `20261012220000`.

### H27 (1.ª parte) · RIDE, correo y paso a producción

- **El RIDE** (la factura en PDF) se arma solo al autorizarse. El cliente
  recibe un correo con el XML y el PDF, y la factura aparece en Mis pedidos.
- **«Facturar» un pedido del local:** se agregan o confirman los datos del
  comprador, y la factura se prepara y se envía al SRI.
- **Conservación:** pasados 7 años, las facturas se borran solas, con sus
  archivos.
- **Paso a producción:** queda preparado con la lista de control del
  contador, pero todavía no está activo.
- Migración `20261012210000` y textos en los 7 idiomas.

### H26 · Facturación electrónica, envío al SRI

- **Firma y envío al SRI de pruebas:** cada factura se arma (XML 1.1.0), se
  firma con la firma del negocio, se envía y se consulta su autorización. El
  XML autorizado queda guardado.
- **Cola con reintentos:** si el SRI no responde, la factura vuelve a
  intentarse sola, con espera creciente; también hay «Reintentar».
- **Factura automática:** un pedido con datos de factura que queda cobrado
  se factura solo.
- **En el panel:** cada factura muestra su estado y el último mensaje del
  SRI.
- **Limpieza diaria:** los comprobantes de pago que ya no deben guardarse se
  borran solos cada día.
- Ambiente de pruebas y módulo apagado. Migración `20261012200000`.

### H25 · Facturación electrónica, primera parte

- **Configuración → Facturación:**
  - datos del emisor;
  - firma electrónica (.p12), que se carga desde el panel, se guarda cifrada y
    nunca se vuelve a mostrar;
  - establecimientos por sucursal y puntos de emisión por caja;
  - tarifas de IVA por fecha (los decretos del 8 % se cargan el mismo día);
  - el código SRI y la categoría de IVA de cada plato.
- **«Facturar» en un pedido cobrado:**
  - número sin huecos y clave de acceso de 49 dígitos;
  - copia congelada del comprador y los totales.
- **Conservación:**
  - las facturas se conservan 7 años en producción y sobreviven al borrado del
    pedido o de la cuenta (con aviso);
  - el titular las ve en la exportación de sus datos.
- Ambiente de pruebas y módulo apagado. Firmar y enviar al SRI llega en H26.
- Migración `20261012190000` y textos en los 7 idiomas.

## 2026-10-12 · DR22, plantilla y Gerencia G01–G05 en producción

### G05 · Turnos de caja

- **Gerencia → Caja:**
  - el encargado abre su turno con el fondo inicial;
  - registra entradas, salidas, retiros y devoluciones con motivo; las
    grandes las autoriza otra persona;
  - al cerrar cuenta el dinero sin ver cuánto debería haber.
- **Diferencias:** si pasan el umbral del dueño, la revisión es obligatoria.
  Los faltantes se registran, pero no se descuentan del sueldo.
- **Con turnos encendidos**, el personal no cobra en efectivo sin su turno
  abierto, y cada cobro queda en su turno.
- **Permisos temporales de caja** desde la misma pantalla.
- Apagado por defecto (Configuración → Módulos). Migración `20261012180000`
  y textos en los 7 idiomas.

### G04 · Cuentas del personal

- **Gerencia → Personal:** el dueño (o RRHH) da de alta a cada persona con su
  nombre, cédula, correo, rol y sucursal.
- **Contraseña temporal:** se ve una sola vez y no se guarda en ningún lado.
  Al primer ingreso, la persona elige la suya.
- **Restablecer, suspender, reactivar y dar de baja:** suspender o dar de
  baja corta el acceso al instante. Contabilidad puede restablecer la
  contraseña de los encargados de caja.
- Todo queda en la bitácora.
- La clave secreta de Supabase vive solo en una Edge Function
  (`staff-accounts`), nunca en la web.
- Migración `20261012170000` y textos en los 7 idiomas.

### G03 · Roles y permisos

- **El personal entra al panel** con su propia cuenta y ve solo lo que su
  rol permite. La base lo decide: si alguien entra por la URL o por la API,
  recibe «sin permiso».
- **Roles del sistema:** Encargado de caja (crea pedidos y cobra), Empleado
  (solo ve pedidos), RRHH y Contabilidad. Cada negocio crea los suyos en
  **Gerencia → Roles** y los asigna por sucursal, con fechas.
- **Permiso temporal de caja** con inicio, fin y motivo, que vence solo.
- **Cada pedido guarda quién lo cobró**, además de quién lo creó.
- Interruptor para exigir el segundo factor a todo el personal (apagado).
- Migraciones `20261012150000` y `20261012150100`, y textos en los 7
  idiomas.

### G02 · Sucursales y cajas

- **Gerencia → Sucursales:**
  - la entidad legal (el RUC, con régimen y contabilidad);
  - la Matriz con «Caja principal» y «Web»;
  - los permisos de funcionamiento (LUAE, turismo, bomberos…) con aviso 30
    días antes de vencer;
  - con el módulo encendido, el árbol de la cadena y más sucursales.
- **Cada pedido guarda su sucursal y su canal** (web, en el local, para
  llevar o a domicilio). Los pone la base; los pedidos viejos se rellenaron.
- **Módulos nuevos, apagados:** Sucursales, Turnos de caja, Personal y
  nómina, Declaraciones y Activos fijos.
- Migración `20261012140000` y textos en los 7 idiomas.

### G01 · Bitácora y login único

- **Bitácora de acciones sensibles** en Gerencia → Bitácora. Solo se agregan
  filas y se guardan 5 años. Ya registra cambios de rol, módulos,
  configuración, ficha del negocio, datos bancarios y anonimizaciones
  manuales.
- **Login único:** todos entran por `/login` y el servidor manda al personal
  al panel. `/admin/login` redirige ahí y el pie ya no muestra «Acceso
  administración».
- **Tema del celular:** la web sigue el modo claro u oscuro del sistema si
  nadie eligió uno.
- Migración `20261012120000` y textos en los 7 idiomas.
- **Docs:** `docs/02`, `docs/06`, `docs/10`, `docs/21`, `docs/30` y
  `supabase/README`.

### Plantilla (DR31) · el sistema para otro restaurante

- **`lib/brand.ts`:** la marca en un solo lugar (nombre, lema, dominios,
  token de Search Console y colores). La regla C13 y su prueba impiden
  escribirla suelta en el código.
- **`npm run plantilla:revisar`:** lista lo que una copia debe cambiar. La
  guía completa está en `docs/34`.
- **El nombre ya no se traduce.** Quedó «El Ojo del Amo» en francés,
  italiano, alemán, portugués y chino: la traducción automática lo había
  cambiado en 24 textos por idioma.
- **La «Super Parrillada Personal» de la portada** vuelve a mostrar su
  precio; una prueba vigila que las especialidades existan en la carta.
- **Docs:** `docs/00` (v1.28, C13), `docs/10`, `docs/21` y `docs/34`.

### DR22 · Tarifa de envío por distancia

- **El cálculo:** la tarifa sale de la distancia en línea recta entre el pin
  del local y el de la entrega, por los tramos que define el dueño (100 m
  gratis, 300 m $1, 400 m $2). `create_order` la suma al total.
- **Fuera del último tramo:** se acuerda por WhatsApp o no se entrega, según
  elija el dueño.
- **Lo que ve el cliente:** la tarifa en el mapa y el total con el envío
  antes de confirmar.
- **Lo que hace el dueño:**
  - edita los tramos en Configuración → Envíos;
  - pone el pin del local en el mapa de Configuración → Negocio;
  - puede fijar la tarifa a mano en un pedido del panel.
- **Finanzas:** muestra lo cobrado por envíos y el margen contra lo pagado a
  los motorizados.
- Migración `20261012100000` y textos en los 7 idiomas.
- **Docs:** `docs/02`, `docs/03`, `docs/10` y `docs/21` (DR22 decidida, DR31
  aclarada y R39–R42 anotados).

## 2026-10-12 · R38 en producción

PR #49 (`main` `16905d8`) y PR #50 (`b53f5a0`), sin migración. La primera
copia de producción falló porque allí no existe el historial de migraciones
de la CLI; el PR #50 lo hace opcional. Con él, la corrida manual sacó 67
tablas y 13 573 filas (1 815 pedidos), igual que la base en vivo. Se abrió
con la llave del dueño y se restauró en un Supabase local vacío: las 67
tablas idénticas, 4 tareas de pg_cron, 48 policies, 34 tablas con RLS y el
secreto de Vault legible. Luego se borró la copia abierta. Storage aún no
tiene archivos (0 objetos).

### R38 · Respaldo nocturno de la base

- **Copia cifrada cada noche** de la base de producción, a las 03:00 de Quito, guardada 30 días en GitHub
  Actions. Supabase gratis no guarda ninguna.
- **Qué lleva:** roles, esquema y datos, más las tareas de pg_cron, Vault y el historial de migraciones, que el
  volcado normal no trae.
- **Cifrado con age:** solo la llave privada del dueño, que no está en GitHub, puede abrirla.
- **Comandos:** `npm run respaldo:llave`, `respaldo:empaquetar` y `respaldo:abrir`. Este último deja listo
  `restaurar.sql` para cargarlo con psql en una base nueva.
- **Restauración ensayada en local:** 70 tablas y 36 813 filas idénticas.
- **Docs:** `docs/08` (procedimiento), `docs/10`, `docs/21` (R38), `docs/30` (A.8.13) y `docs/31` (R7).

## 2026-10-11 · H33 (4) en producción

PR #48 fusionado por fast-forward (`main` `6f90b26`), sin migración. En
producción, Órdenes mostraba «Activas 40» y «Sin pagar 9» con 340 y 44 en la
base; ahora muestra 340 y 44. Stock: «Total registros» de 200 a 645. Pedidos
de prueba creados y borrados; CSP sin violaciones. De paso, `verify:schema`
prueba el límite de seguimiento dentro de un mismo minuto.

### H33 (4) · Listas del panel en la base

- Órdenes filtra en la consulta y pagina de a 50 («Ver órdenes más
  antiguas»). Sus indicadores cuentan todos los pedidos: antes salían de los
  últimos 200.
- Gastos → Stock cuenta sus compras y suma el mes en la base.
- Realtime sin `order_items` y un solo refresco por cambio.
- Cabecera, indicadores y filtros de Órdenes traducidos (`admin.orders`).
- `ordenes.spec.ts` (paginación e indicadores contra la base). Dos pruebas
  buscan solo elementos visibles por la copia oculta del streaming que se
  vio dos veces (en observación, `docs/10`).
- Docs: `docs/00` (v1.27), `docs/10`, `docs/20` y `docs/21`.

## 2026-10-11 · H33 (3) en producción

PR #47 fusionado por fast-forward (`main` `56d735c`), sin migración. En Vercel,
un plato de prueba apareció en la carta pública al crearlo y desapareció al
ocultarlo, sin esperar la caché; se borró al terminar. Texto de cinco pantallas
igual al de antes; CSP sin violaciones; pedidos de prueba creados y borrados.

### H33 (3) · La carta en caché

- La carta pública se lee sin cookies y queda en la caché de Next (etiqueta
  `menu`, 60 s), sin traducir; cada visita la recibe en su idioma.
- Guardar, ocultar, borrar o traducir un plato en el panel vence la caché al
  instante (`refreshPublicMenu`, `updateTag`, solo con sesión de admin).
- Se quita el `revalidate = 60` de `/menu` y `/pedido`, que no hacía nada.
- e2e: idiomas sin mezclarse en `/menu` y el plato nuevo u oculto reflejado
  enseguida en la carta pública.
- Docs: `docs/00` (v1.26), `docs/01`, `docs/10` y `docs/21`.

## 2026-10-11 · H33 (2) en producción

PR #46 fusionado por fast-forward (`main` `f95125a`), sin migración. Lighthouse
en producción: accesibilidad 92 en `/`, `/menu` y `/pedido`, y 96 en
`/admin/ordenes`; lo que falta es lo visual de DR30. CSP sin violaciones y
pedidos de prueba creados y borrados.

### H33 (2) · Accesibilidad sin cambios visuales

- `aria-pressed` y `aria-current` en 19 componentes: filtros, categorías,
  tipo de pedido, mesa, opciones del plato, forma de pago, menús y paso del
  seguimiento.
- El selector de día de Órdenes con etiqueta y traducido; el logo del panel
  sin un `aria-label` distinto de lo que se ve; títulos del pie en orden; la
  marca de agua de la portada como decoración CSS.
- `accesibilidad.spec.ts` (axe-core, WCAG 2.1 A/AA, dos temas) en la CI. Lo
  visual (contraste del dorado, subrayados, tamaño de dos enlaces) espera
  DR30.
- Docs: `docs/00` (v1.25, E7), `docs/10`, `docs/20` y `docs/21`.

## 2026-10-11 · H33 (1) en producción

PR #45 fusionado por fast-forward (`main` `04df65b`), sin migración. En
producción `/admin/finanzas` carga 236 kB de JavaScript inicial (antes 505) y la
portada 244 (antes 381). Sin violaciones de CSP en quince pantallas; pedidos de
prueba creados y borrados; los 26 modales de Finanzas, con las mismas cifras.

### H33 (1) · Menos JavaScript al abrir cada página

- `/admin/finanzas` baja de 505 a 236 kB de JavaScript inicial (gzip) y la
  portada de 381 a 243. La e2e `rendimiento.spec.ts` fija los topes.
- `lib/errors.ts` y la página de error global leen una copia pequeña de los
  textos (`lib/i18n/client-messages.json`, `npm run i18n:cliente`) en lugar de
  `messages/es.json` y `en.json` enteros.
- Framer Motion con `LazyMotion` (`m.*`) y sus funciones aparte;
  `MotionConfig reducedMotion="user"` y alertas fijas con
  `prefers-reduced-motion`.
- Recharts y los modales de Finanzas con `next/dynamic`; el cliente de
  Supabase se descarga aparte (`loadBrowserClient`) y se precarga cuando el
  navegador queda libre.
- Docs: `docs/00` (v1.24, E7 🟡), `docs/01`, `docs/10`, `docs/20` y `docs/21`.

## 2026-10-11 · H32 en producción

PR #44 fusionado por fast-forward (`main` `8e9d492`), sin migración. En
producción la CSP obligatoria lleva un nonce por petición, todos los scripts
lo llevan (24/24 en la portada) y quince pantallas, públicas y del panel, no
provocan ninguna violación. Un pedido web y una orden del panel de prueba se
siguieron y se borraron. H32 queda completa. De paso, las fechas de H32 en
los docs pasan a 2026-10-11, la de sus commits.

### H32 (paso 2) · La CSP con nonces es la obligatoria

- En Vercel, la CSP obligatoria de `next.config.ts` reemplazaba la de la
  petición y Next se quedaba sin nonce (vercel/next.js#99360; lo mostró un
  diagnóstico temporal, PR #43). Por eso no hubo semana en modo informe (D26).
- `proxy.ts` pone la misma política con nonce en la petición y en la
  respuesta: `script-src 'self' 'nonce-…' 'strict-dynamic'`, sin
  `'unsafe-inline'`, con `report-uri` al colector. `next.config.ts` deja de
  mandar CSP a las páginas (solo a `/_next/static`).
- `csp.spec.ts` exige que todo `<script>` ejecutable lleve el nonce;
  `smoke.spec.ts` compara la política con `pageCsp`. Se borra el diagnóstico.
- Docs: `docs/00` (S9 ✅, v1.23), `docs/08`, `docs/09` (D26), `docs/10` y
  `docs/21`.

### H32 (paso 1) · CSP con nonces en modo informe

- **Arreglo tras el primer deploy:** en producción los scripts de Next salían
  sin nonce y cada visita mandaba informes, porque Vercel no le pasaba a Next
  la cabecera `content-security-policy-report-only` de la petición (en local
  sí). El proxy ahora le pasa la política en `content-security-policy` de la
  petición, la que Next lee primero; el navegador solo recibe la de modo
  informe.

- `proxy.ts` genera un nonce por petición y publica la CSP con
  `'nonce-…' 'strict-dynamic'` como `Content-Security-Policy-Report-Only`; la
  obligatoria no cambia. El layout pone el nonce en el script del tema.
- Colector `POST /api/csp-report` hacia los registros de Vercel (`scope: csp`),
  con límites de tamaño y cantidad (`docs/08`).
- `csp-nonce.test.ts` y la e2e `csp.spec.ts`: ninguna violación en cinco
  páginas públicas y cinco del panel.
- Corrección: el Realtime del Supabase local (`ws://`) ya no queda bloqueado por
  la CSP.
- Docs: `docs/00` (S9, v1.22), `docs/08`, `docs/10` y `docs/21`.

## 2026-10-11 · H31b (8) en producción

PR #40 fusionado por fast-forward (`main` `e071e4f`), sin migración. La
portada, la carta, el inicio del panel y Configuración → Seguridad en
producción, antes y después del deploy: idénticos. Un pedido de invitado de
prueba se siguió y se borró. H31b queda completa salvo `MenuItemForm` (H28) y
DR43.

### H31b (8) · Cierre: sin eslint-disable y JSDoc en lib/

- El QR del MFA usa `next/image` sin optimizar y los avisos de pedidos leen el
  traductor y la marca desde un ref: ya no queda ningún `eslint-disable` en
  `components/` ni `app/`.
- JSDoc en las 78 funciones exportadas de `lib/` que no lo tenían;
  `jsdoc-lib.test.ts` lo exige (regla T5 ✅, `docs/00` v1.21).
- H31b completa salvo `MenuItemForm` (H28) y quitar `BUSINESS`, que espera la
  decisión DR43 del dueño.
- Docs: `docs/00`, `docs/10` y `docs/21`.

## 2026-10-11 · H31b (7) en producción

PR #39 fusionado por fast-forward (`main` `2bf7be4`), sin migración. El texto y
los campos del inicio del panel, Órdenes y las cinco pantallas de Marketing en
producción, antes y después del deploy: idénticos. Un pedido de invitado y una
orden del panel de prueba se crearon, se vieron y se borraron.

### H31b (7) · Ninguna llamada a Supabase en componentes ni páginas

- Marketing lee por `lib/marketing.ts` (categorías, cuentas de la competencia y
  clientes frecuentes) y las consultas guardadas escriben por
  `lib/services/saved-queries.ts`.
- El inicio del panel lee por `lib/dashboard.ts`, Órdenes por
  `lib/admin-orders.ts`, y el layout y `revalidateBusiness` por
  `lib/panel-access.ts`.
- Ya no queda ninguna llamada `.from(`/`.rpc(` en `components/` ni en `app/`;
  `sin-supabase-en-pantalla.test.ts` lo exige (regla de la capa de servicios
  ✅, `docs/00` v1.20).
- Docs: `docs/00`, `docs/10` y `docs/21`.

## 2026-10-11 · H31b (6) en producción

PR #38 fusionado por fast-forward (`main` `eec45d5`), sin migración. El texto
y los campos de Gastos (Restaurante, Hogar y Stock) y de Menú en producción,
antes y después del deploy: idénticos.

### H31b (6) · Gastos y Menú sin Supabase en la pantalla

- Gastos (Restaurante, Hogar y Stock) lee y escribe por
  `lib/services/expenses.ts`; Restaurante y Hogar ahora avisan si la consulta
  falla.
- Panel → Menú lee por `loadAdminMenu` y guarda, oculta o borra platos por
  `lib/services/menu.ts`.
- e2e nueva `gastos-menu.spec.ts`, pasada antes y después.
- Quedan 15 llamadas a Supabase en 10 archivos.
- Docs: `docs/10` y `docs/21`.

## 2026-10-11 · H31b (5) en producción

PR #37 fusionado por fast-forward (`main` `ab27f8e`), sin migración. El texto
de Panel → Datos personales en producción, antes y después del deploy:
idéntico.

### H31b (5) · Datos personales y «Mi cuenta» sin Supabase en la pantalla

- Panel → Datos personales lee por `lib/personal-data.ts` y ahora avisa si una
  consulta falla (antes mostraba «0 / 0»); sus acciones van por
  `lib/services/retention.ts` (`servicios-datos.test.ts`).
- «Mi cuenta» escribe por `lib/services/account.ts` y «Mis pedidos» lee por
  `lib/my-account.ts`.
- `cuenta.spec.ts` suma la rectificación y la descarga de los datos.
- Quedan 28 llamadas a Supabase en 18 archivos.
- Docs: `docs/07`, `docs/10`, `docs/21`, `docs/23` y `docs/28`.

## 2026-10-11 · H31b (4) en producción

PR #36 fusionado por fast-forward (`main` `16b1930`), sin migración. El texto
y los valores de los campos de las nueve páginas de Configuración en
producción, antes y después del deploy: idénticos.

### H31b (4) · Configuración sin Supabase en la pantalla

- Las nueve páginas de Configuración leen por `lib/settings.ts` (y
  `loadDrivers` de `lib/dispatch.ts`); sus diez formularios escriben por
  `lib/services/settings.ts` y `lib/services/menu.ts`.
- `saveAppSettings` se detiene en el primer ajuste rechazado y
  `failureMessage` muestra el mensaje del servidor tal cual
  (`servicios-configuracion.test.ts`).
- Quedan 44 llamadas a Supabase en 22 archivos de `components/` y `app/`.
- Docs: `docs/00`, `docs/01`, `docs/10` y `docs/21`.

## 2026-10-11 · H31b (3) en producción

PR #35 fusionado por fast-forward (`main` `7210e15`), sin migración. En
producción, un pedido de invitado desde la web se vio en el seguimiento sin
errores de página y se borró.

### H31b (3) · El seguimiento en piezas

- `OrderTracker` 441 → 34 líneas: consulta y avisos en `useTrackedOrder`,
  pasos en `lib/tracking-steps-pure.ts` (con `seguimiento-pasos.test.ts`) y
  bloques en `components/public/tracking/`. Sale de las excepciones de 300.
- Sin sus tres avisos de ESLint (de 13 a 10 en el proyecto).
- e2e nueva `seguimiento.spec.ts`, pasada antes de partirlo y después.
- Docs: `docs/07`, `docs/10`, `docs/21`, `docs/23` y `docs/28`.

## 2026-10-11 · H31b (2) en producción

PR #34 fusionado por fast-forward (`main` `30dcf1b`), sin migración. El texto
de `/menu`, la portada y Menú del panel en producción, antes y después del
deploy: idéntico.

### H31b (2) · La carta en piezas

- `lib/menu-catalog.ts` 412 → 55 líneas (categorías); la carta de respaldo
  pasa a `lib/menu-fallback.ts` con sus datos en `lib/menu-fallback.json`.
  Sale de las excepciones de 300.
- Idéntica plato por plato a la anterior (comprobado con un volcado antes de
  moverla) y comprobada contra el seed por `menu-respaldo.test.ts`.
- Docs: `docs/01`, `docs/03`, `docs/07`, `docs/10`, `docs/21` y `README.md`.

## 2026-10-11 · H31b (1) en producción

PR #33 fusionado por fast-forward (`main` `fb2b3c9`), sin migración. El texto
de Inventario y de «Objetivos y recetas» en producción, antes y después del
deploy: idéntico salvo el espacio de «100 %», «70 %» y «30 %».

### H31b (1) · Inventario en piezas

- `ProductionPanel` 485 líneas e `InventoryRow` 335 partidos en
  `components/admin/inventory/` (el panel de producción usa la ventana
  accesible); salen de las excepciones de 300.
- Una sola regla de niveles de stock (`stockLevel` en `lib/inventory-pure.ts`,
  con `inventario.test.ts`): antes la página y cada tarjeta tenían su copia
  (regla C2 ✅).
- Sin llamadas a Supabase en la pantalla: lectura en `lib/inventory.ts` y
  escrituras en `lib/services/inventory.ts`. La página pide solo las columnas
  que usa.
- El alta y la alerta manual validan la cantidad (antes `Number("abc")`
  guardaba basura). La animación de «sin stock» pasa a `globals.css`.
- Textos en `admin.inventory` en los siete idiomas.
- e2e nueva `inventario.spec.ts` (alta, cantidad, alerta, receta y baja),
  escrita y pasada antes de partir y otra vez después.
- Docs: `docs/00` (C2), `docs/04`, `docs/07`, `docs/10`, `docs/21`, `docs/28` y
  `README.md`.

## 2026-10-11 · H31a (3 y 4/4) en producción

PR #32 fusionado por fast-forward (`main` `64f74e6`), migración
`20261011180000` aplicada antes del deploy. Los 26 modales de Finanzas,
abiertos en producción antes y después: los de un día y los rangos cortos dan
las mismas cifras; los de 90 días y un año dejaron de cortar en 500 filas y
ahora cuadran con su tarjeta (1 336 y 1 762 pedidos). Con esto H31a queda
completa.

### H31a (3 y 4/4) · Los modales de Finanzas sobre RPC

- Migración `20261011180000`: `finance_range_breakdown` y `finance_day_detail`,
  solo admin, con la misma definición que `daily_points`.
- Corrección: el desglose de un rango cortaba en 500 pedidos y en 90 días o un
  año mostraba ingresos de menos; ahora cuenta todos.
- `RangeBreakdownModal` 476 → 57 líneas y `DayDetailModal` 452 → 36, sobre la
  ventana accesible; cuentas en `lib/finance-modal-pure.ts` (con
  `finanzas-modales.test.ts`) y textos en `admin.finance.modal` en los siete
  idiomas. Salen de las excepciones de 300.
- El detalle del día ya no trae teléfono, dirección, factura ni alergias.
- Pruebas: §8i de `verify:schema`, matriz §4b, lista blanca S12 y la e2e
  `finanzas-modales.spec.ts` con 1001 pedidos sembrados. §8h filtra por la
  etiqueta de la corrida.
- Docs: `docs/00` (B9 ✅), `docs/02`, `docs/05`, `docs/10`, `docs/21` y
  `supabase/README.md`.

## 2026-10-11 · H31a (2/4) en producción

PR #31 fusionado por fast-forward (`main` `ea46e72`), sin migración. El texto
completo de Finanzas y del inicio del panel, leído en producción antes y
después del deploy: idéntico.

### H31a (2/4) · El resumen de Finanzas en piezas

- `finanzas/page.tsx` 651 → 70 líneas: las cuentas en
  `lib/finance-summary-pure.ts` (con `finanzas-resumen.test.ts`) y los bloques
  en `components/admin/finance/summary/`. Sale de las excepciones de 300.
- Textos en `admin.finance.summary`, en los siete idiomas (DR4).
- Corrección: el mes de la meta usa el calendario de Ecuador y no la zona del
  servidor. Umbrales con nombre y sin variables muertas.
- Docs: `docs/10`, `docs/21`.

## 2026-10-11 · H31a (1/4) en producción

PR #30 fusionado por fast-forward (`main` `d75f718`), sin migración. Las 245
cifras visibles de Finanzas y del inicio del panel se compararon en producción
antes y después del deploy: idénticas.

### H31a · Finanzas en piezas (primera pieza: `lib/finance`)

- Pruebas de caracterización de `lib/finance.ts` con una base simulada y el
  «hoy» fijo, escritas antes de tocar nada (`finanzas-lib.test.ts`).
- `lib/finance.ts` partido: las cuentas pasan a `lib/finance-periods-pure.ts`
  y `lib/finance-totals-pure.ts`; la comparación de períodos copiada tres
  veces queda en `comparePoints`. 621 → 217 líneas, fuera de las
  excepciones de 300. Sin cambios visibles ni migración.
- Docs: `docs/05`, `docs/10`, `docs/21`.

## 2026-10-11 · H23a en producción

PR #29 fusionado por fast-forward (`main` `f05f9ac`). La migración
`20261011160000` (dos RPC de admin) se aplicó antes del deploy; Marketing →
Contenido verificada con un navegador.

### H23a · Panel de contenido

- Marketing → Contenido: resumen de la semana, propuestas con evidencia y
  puntaje, aprobar, descartar con motivo o marcar publicada, guiones, compras
  sugeridas con su porqué, historial de 8 semanas y costo frente al tope.
  Textos en los siete idiomas.
- Migración `20261011160000`: `ai_decide_proposal` y `ai_mark_purchase`
  (admin).
- Pruebas: §8h, `contenido.test.ts`, e2e `contenido.spec.ts`; la matriz §4b
  y la lista blanca S12 suman las dos RPC.
- Queda para H23b: cron, correo, guiones al aprobar y «pedir variante».
- Docs: `docs/00` (1.17), `docs/02`, `docs/10`, `docs/16`, `docs/21`,
  `docs/23` (N88–N89), `supabase/README.md`.

## 2026-10-11 · H22 en main

PR #28 fusionado por fast-forward (`main` `ba924a0`). La migración
`20261011140000` (tres RPC de admin) se aplicó antes del deploy; ninguna
pantalla cambia. La corrida real espera la clave de la API del dueño.

### H22 · IA-C: el lote semanal (en código; falta la corrida real)

- `lib/ai/`: adaptador con el SDK oficial (`@anthropic-ai/sdk` 0.127.0) y
  proveedor simulado; topes semanal y por llamada; esquemas del resumen, del
  veredicto y del guion; B1 y B7 en código; crítico con la rúbrica y una
  ronda de reescritura; guiones; porqué de las compras con plantilla; payload
  sin datos personales.
- Migración `20261011140000`: `ai_log_run`, `ai_save_week` y
  `ai_save_script` (admin).
- `npm run ai:week` (con `--simulado`) y `npm run ai:eval` con tres casos
  sintéticos en `ai/eval/cases/`.
- Pruebas: `ia-lote.test.ts`, §8g de la suite, matriz §4b y lista blanca S12.
- Docs: `docs/00` (1.16), `docs/02`, `docs/08`, `docs/10`, `docs/16`,
  `docs/21`, `docs/23` (N84–N87), `ai/eval/README.md`, `supabase/README.md`.

## 2026-10-11 · H21 en producción

PR #27 fusionado por fast-forward (`main` `b6b0300`). La migración
`20261011120000` se aplicó antes del deploy (tablas nuevas y funciones de
lectura; no toca pedidos). Pantallas del panel verificadas con un navegador.

### H21 · IA-B: datos y números

- Migración `20261011120000`: `marketing_profile`, `competitors`,
  `competitor_posts`, `weekly_briefs`, `marketing_proposals`,
  `proposal_scripts`, `purchase_recommendations` y `ai_runs` con RLS de admin
  y `tenant_id`; `post_engagement`, `competitor_board_rows` e
  `inventory_coverage_rows` (internas), `mkt_competitor_board` y
  `mkt_inventory_coverage`; claves `ai_weekly_budget_usd`,
  `purchase_lead_days` y `purchase_safety_days`.
- Panel: Marketing → Competencia (cuentas, captura asistida con etiquetas
  sugeridas por reglas y tablero con outliers), Marketing → Compras
  (cobertura y compra sugerida) y Configuración → Marketing (IA y compras).
  Textos en los siete idiomas.
- Pruebas: cálculos exactos en la CI (`scripts/sql/verificar-ia-datos.sql`),
  §8f de la suite, matriz §4b y lista blanca S12, `ia-datos.test.ts`, e2e
  `competencia.spec.ts`; `rutas-panel.spec.ts` suma las dos pantallas.
- Docs: `docs/00` (1.15), `docs/02`, `docs/10`, `docs/16`, `docs/21`,
  `docs/23` (N80–N83), `supabase/README.md`.

## 2026-10-11 · H17 en producción

PR #26 fusionado por fast-forward (`main` `0f4387d`). Respaldo cifrado de los
pedidos antes; la migración `20261011100000` se aplicó antes del deploy
(expansión). `module_envios` sigue apagado; pedidos reales de prueba desde la
web y el panel, borrados.

### H17 · Envíos asistidos

- Migración `20261011100000`: `delivery_drivers` (alias y teléfono con su
  permiso), despacho en `order_delivery` (`driver_id`, `dispatched_at`,
  `delivered_at`, `driver_cost`, `driver_paid_at`), `save_delivery_driver`,
  `set_driver_active`, `dispatch_order`, `mark_driver_paid`,
  `delivery_costs`, `purge_inactive_drivers` + job
  `delivery-drivers-daily`, trigger `trg_orders_delivery_delivered`;
  `clear_delivery_on_anonymize`, `export_my_data` y `validate_app_setting`
  nuevas versiones. `create_order` no cambia (DR22 pendiente). Todo detrás de
  `module_envios` (apagado).
- Panel: `OrderCard.tsx` partido (sale de las excepciones de 300 líneas) con
  el panel de envío (Maps, Waze, WhatsApp ya escrito, motorizado y costo,
  pago al motorizado), Configuración → Envíos y la tarjeta «Envíos del mes»
  en Finanzas. `lib/whatsapp.ts` con el 593 para celulares locales. Textos
  en los siete idiomas.
- Pruebas: §8e de la suite, plazo de motorizados con fechas simuladas en la
  CI, matriz §4b y lista blanca S12, `envios.test.ts`, e2e `envios.spec.ts`;
  `rutas-panel.spec.ts` suma las pantallas de H12, H14, H16 y H17.
- Docs: `docs/00` (1.14), `docs/02`, `docs/03`, `docs/05`, `docs/10`,
  `docs/21`, `docs/23` (N76–N79), `supabase/README.md`.

## 2026-10-11 · H16 en producción

PR #25 fusionado por fast-forward (`main` `6ba1ca3`). Respaldo cifrado de los
pedidos antes; la migración `20261011080000` se aplicó antes del deploy
(expansión). `module_clientes` sigue apagado; pedidos reales de prueba desde
la web y el panel, borrados.

### H16 · Clientes frecuentes: registro y consentimiento

- Migración `20261011080000`: `customer_consents` (solo se agregan filas;
  guardián que deja fijar `withdrawn_at` una vez y desde la RPC),
  `loyalty_members` (cédula del programa como HMAC con la clave en Vault),
  `orders.loyalty_member_id`, plazo de 24 meses (job `loyalty-unlink-daily` y
  `anonymize_old_orders`), `set_my_consent`, `register_loyalty_member`,
  `find_loyalty_member`, `withdraw_member_consent`; `create_order`,
  `export_my_data`, `strip_auth_user_metadata` y `handle_new_user` nuevas
  versiones; claves `loyalty_consent_version`, `loyalty_window_months` y
  `mkt_k_min`. Todo detrás de `module_clientes` (apagado).
- Web: dos casillas opcionales sin marcar en el registro, Mi cuenta y el
  checkout con sesión. Panel: Marketing → Clientes (registro en el local,
  búsqueda y retiro), cliente frecuente en la orden del local y
  Configuración → Marketing. Textos en los siete idiomas.
- El registro se partió en `lib/auth/` y salió de las excepciones de 300
  líneas.
- Pruebas: §8d de la suite, guardián como postgres en la CI, matriz §4b y
  lista blanca S12, `clientes-frecuentes.test.ts`, e2e `clientes.spec.ts`.
- Docs: `docs/00` (1.13: cifrado de columnas y DR40 provisional), `docs/02`,
  `docs/10`, `docs/21`, `docs/23` (N72–N75), `supabase/README.md`.

## 2026-10-11 · H15b en producción

PR #24 fusionado por fast-forward (`main` `dd0682a`), sin migración.
`module_mapa` sigue apagado: el visitante no ve nada nuevo y MapLibre no se
descarga. Pedidos reales de prueba desde la web y el panel, borrados.

### H15b · Mapa en el checkout y en el panel

- `DeliveryMapPicker` (MapLibre 6.11.2 + OpenFreeMap, DR17): pin arrastrable,
  toque para mover, «Usar mi ubicación» (el GPS solo con un clic), zona
  dicha por `delivery_zone_for` y ubicación hacia `create_order`. En
  diferido y sin SSR; sin WebGL, el GPS sigue funcionando. Solo con
  `module_mapa` encendido (`useModuleEnabled`, consultado desde el navegador),
  en la web y en la orden del panel (gracias a H13b).
- CSP: OpenFreeMap en `img-src` y `connect-src` y `worker-src 'self' blob:`
  en las dos políticas. Textos `order.map_*` en los siete idiomas.
- Pruebas: e2e `mapa.spec.ts` (apagado no aparece; encendido, GPS simulado
  → zona Iñaquito → la orden guarda la entrega; sin descargar mosaicos),
  unitaria `mapa-entregas.test.ts`, `csp.test.ts` actualizada. Borrador de la
  política v1.1 en `docs/33`. Docs: `docs/10`, `docs/15`, `docs/21`,
  `docs/23` (N70, N71), `docs/README`.

## 2026-10-11 · H15a en producción

PR #23 fusionado por fast-forward (`main` `238e74b`). Respaldo cifrado de los
pedidos antes; las migraciones `20261011060000` y `20261011060100` se
aplicaron antes del deploy (expansión). `module_mapa` sigue apagado; pedidos
reales de prueba desde la web y el panel, borrados.

### H15a · Ubicación de entrega en la base

- Migración `20261011060000_h15a_ubicacion_de_entrega.sql`: PostGIS (esquema
  `extensions`), `delivery_zones`, `order_delivery` (coordenadas a 4
  decimales, origen, precisión, zona, celda de ~550 m y distancia al local),
  `delivery_location_info` (interna), `delivery_zone_for` (pública, detrás de
  `module_mapa`, 60/min por IP), `create_order` con `p_order.location`
  opcional validada antes de escribir (errores `invalid_location` y
  `out_of_coverage`), trigger que borra las coordenadas al anonimizar, job
  diario `delivery-coords-daily` y `export_my_data` con la entrega.
- Migración de datos `20261011060100` generada por `scripts/generar-zonas.mjs`
  desde `supabase/data/parroquias-quito.geojson`: las 65 parroquias del DMQ
  (OpenStreetMap, ODbL).
- Pruebas: `verify:schema` §8c (5 lugares conocidos, rechazos, redondeo,
  módulo apagado, permisos, 90 días), unitaria `ubicacion-entrega.test.ts`,
  job corrido como postgres en la CI. Lista blanca S12 y matriz §4b. Docs:
  `docs/02`, `docs/03`, `docs/10`, `docs/15`, `docs/21`, `docs/23` (N67–N69),
  `supabase/README`, `supabase/data/README`.

## 2026-10-11 · H14 (parte técnica) en producción

PR #22 fusionado por fast-forward (`main` `759c6f1`) con el permiso del dueño;
la migración `20261011040000` se aplicó justo después del deploy (cierra el
bucket: es endurecimiento). Interruptores apagados; no había comprobantes
guardados.

### H14 · Interruptores por módulo y comprobantes privados (parte técnica)

- Migración `20261011040000_h14_interruptores_y_comprobantes.sql`:
  `module_switches` por negocio (cinco módulos, nacen apagados; el admin solo
  lee; nadie escribe por REST), `set_module_switch` (admin, lista cerrada),
  `get_module_switches` (pública, solo booleanos) e `is_module_enabled`
  (interna). El bucket `payment-receipts` pasa a privado (D17 cerrada).
- Configuración → Módulos con un interruptor por módulo (claves
  `admin.config.modules.*` en los siete idiomas). `ReceiptLink.tsx`: el admin
  abre el comprobante con una URL firmada de 5 minutos (`signedReceiptUrl`);
  `OrderCard` solo cambia una línea.
- Borradores para el dueño y la revisión LOPDP: EIPD breve (`docs/31`) y
  política v2 (`docs/32`), sin publicar. Lista blanca S12, matriz §4b,
  `verify:schema` §8b, unitaria `modulos-y-comprobantes.test.ts` y e2e.

## 2026-10-11 · H13b en producción

PR #21 fusionado por fast-forward (`main` `875a249`) con el permiso del dueño;
sin migración. Tras el deploy, un pedido real desde la web y otro desde el
panel llegaron y se borraron.

### H13b · Pedido del panel con los mismos hooks

- `NewOrderModal.tsx` (636 líneas) queda en 127: reutiliza `useOrderDetails`
  (con opciones del panel: nace en efectivo, el efectivo vale para cualquier
  tipo, `reset`), las tarjetas de mesa, reserva y domicilio de la web, la
  línea del carrito de `pickerCartLine` (el recargo del combo sale de la
  base, antes era un 2 fijo) y `create_order` por `lib/services/orders.ts`.
  Lo propio del panel: `useAdminOrder` y los componentes `AdminOrderFields`,
  `AdminMenuList` y `AdminOrderLines`. Las reglas de carga de `create_order`
  pasan a `lib/order-payload-pure.ts`. Fuera de las excepciones; sin
  llamadas directas a Supabase; tope de avisos a 13.

## 2026-10-11 · H13a en producción

PR #20 fusionado por fast-forward (`main` `be4fbf5`) con el permiso del dueño;
sin migración. Tras el deploy, un pedido real de invitado en producción llegó
al seguimiento y se borró.

### H13a · Flujo de pedido público en piezas

- `OrderFlow.tsx` (992 líneas) queda en 170: `OrderTypeSelector`,
  `ReservationCard`, `TableCard`, `DeliveryCard`, `OrderMenu`, `CartPanel`
  y `MobileOrderBar` en `components/public/order/`; estado en el hook
  `useOrderDetails` y reglas puras con prueba en `lib/order-flow-pure.ts`.
  Sin `eslint-disable`; fuera de la lista de excepciones de 300 líneas; el
  tope de avisos de ESLint baja a 15. El cliente no ve ningún cambio.
- `CheckoutSheet.tsx` (824 líneas) queda en 210: `BillingStep`, `FormStep`,
  `PaymentStep`, `BankDetails`, `ReceiptUploader` y `Field` en
  `components/public/checkout/`; hooks `useCheckoutForm`, `useReceiptUpload`
  y `useOrderSubmit`; **todas** las llamadas a Supabase del flujo en
  `lib/services/orders.ts`; la carga de `create_order` y las reglas del
  formulario en `lib/order-flow-pure.ts` con pruebas. Sin `eslint-disable`;
  fuera de las excepciones; tope de avisos a 14.
- `ItemPicker.tsx` (334 líneas) queda en 130: `PickerOptions` y
  `PickerFooter` en `components/public/picker/`; los efectos (bloqueo del
  scroll, Escape, mayoría de edad por visita) en `lib/order-flow/use-picker.ts`;
  precio unitario y línea del carrito en `lib/order-flow-pure.ts` con
  pruebas. Los tres archivos de H13a salen de la lista de excepciones.

## 2026-10-11 · H12 en producción

PR #19 fusionado por fast-forward (`main` `24ac571`) con el permiso del dueño;
migración `20261011020000` aplicada antes del deploy (expand: tabla y
funciones, sin tocar filas). El explorador se verificó en producción con un
navegador real.

### H12 · Explorador de consultas sin IA

- Migración `20261011020000_h12_explorador_consultas.sql`: `mkt_explore`
  (lista blanca de 9 dimensiones y 4 métricas traducidas a SQL fijo,
  parámetros con `USING`, 3 × 4 como máximo, 500 filas y `truncated`),
  `mkt_explore_error` (interna) y `mkt_saved_queries` + `mkt_save_query`
  (solo admin; insertar solo por la RPC; nombre único; máximo 50).
- Marketing → Explorador: casillas de dimensiones y métricas dentro del
  formulario de filtros, tabla con CSV, gráfico de barras de la primera
  métrica y consultas guardadas (guardar, abrir, borrar). Lo que no está en
  la lista se descarta en el navegador y la base lo rechaza igual (B12).
- Pruebas: `explorer-pure.test.ts` (listas espejo con el SQL), `verify:schema`
  §9 (igualdad con H11, rechazos, guardado) y e2e. Lista blanca S12 y matriz
  §4b con las tres funciones. Docs: `docs/02`, `docs/10`, `docs/21`,
  `docs/23` (N63, N64), `supabase/README`.

## 2026-10-11 · R37 en producción

PR #18 fusionado por fast-forward (`main` `7928a6e`) con el permiso del dueño;
sin migración. Los datos de demostración ya estaban sembrados en producción
con el mismo script antes del merge.

### R37 · Datos de demostración

- `npm run demo:sembrar` / `npm run demo:borrar` (`scripts/sembrar-demo.mjs`,
  lógica pura en `lib/demo/`): unos cuatro meses de pedidos verosímiles del
  local y de la web con el horario real del negocio (almuerzo y cena, fines
  de semana y feriados, cancelaciones, pedidos abiertos y reservas futuras),
  compras semanales de insumos calculadas de lo que se vende, gastos fijos y
  recetas para los platos sin receta. Escribe por las mismas RPC que el panel
  y la web con la sesión del admin (RLS), pausa los límites con caducidad y
  los reactiva en un `finally` (B13), y todo lleva marca para borrarlo.
- `lib/validation.ts` importa `./types.ts` en vez del alias `@/`, para que
  Node cargue el módulo desde los scripts.
- Pruebas: `demo-plan.test.ts` y `demo-run.test.ts`. Docs: `supabase/README`,
  `docs/10`, `docs/21`, `docs/23`.

## 2026-10-10 · Arreglos de H10 en producción

PR #16 (`main` `7ca03ed`) y PR #17 (`main` `66e8787`) fusionados por
fast-forward con el permiso del dueño; sin migración (solo cabeceras y
archivos estáticos nuevos en el deploy). El botón se verificó con un
navegador real contra producción después del segundo deploy.

### Arreglos de H10 y red de seguridad del panel

- «Traducir lo pendiente» no hacía nada en producción: el worker de
  traducción nacía como módulo (el arranque de Turbopack usa
  `importScripts`) y, además, su script recibía la CSP pública (un worker no
  hereda la de la página), así que no podía descargar los modelos; y faltaba
  la variante `asyncify` del runtime ONNX, la que transformers.js elige
  dentro del worker. Worker clásico, regla de cabeceras para
  `turbopack-worker-*.js` y las cuatro variantes del runtime en
  `public/ort/`; la e2e crea el worker, hace una petición real a Hugging Face
  desde él y comprueba que las cuatro variantes se sirven.
- Segundo arreglo, visto al verificar el deploy anterior: en Vercel el
  arranque del worker no se sirve desde `/_next/static/chunks/` (la carpeta
  de `next start`, la única que cubría la regla) sino desde
  `/_next/static/immutable/chunks/` (el adaptador activa
  `supportsImmutableAssets`), así que seguía con la CSP pública. La regla
  cubre las dos carpetas y la e2e pide la cabecera en ambas (aplica aunque
  el archivo no exista, así que no depende del nombre del chunk).
- Textos cortos que el modelo degeneraba («Cantidad», «Gastos»): segundo
  intento como oración (`--retry`); plurales ICU y textos con etiquetas
  traducidos a mano en los cinco idiomas; ya no queda nada en español en
  `messages/pendientes/` salvo lo que se revisa como `auto`.
- `rutas-panel.spec.ts`: toda página del panel y de la web abre sin el error
  del panel ni 404 (el error de Datos y retención pasó la CI porque ninguna
  prueba abría esa página).
- Pedidos anotados: R36 (teléfono y tableta) y R37 (datos simulados).

## 2026-10-10 · H11b en producción

PR #15 fusionado por fast-forward (`main` `b2fea47`) con el permiso del dueño;
migración `20261011000000` aplicada antes del deploy (expand, sin respaldo:
no toca filas de pedidos).

### H11b · Marketing I: platos, días y horas

- Migración `20261011000000_h11b_marketing_rpc.sql`: `mkt_sales_by_item`,
  `mkt_sales_heatmap`, `mkt_weekday_patterns`, `mkt_item_affinity` y
  `mkt_prep_suggestion` (solo admin, `{ok,data}`, validan antes de castear,
  rango ≤ 400 días); `prep_window_weeks` y `prep_percentile` en
  `app_settings`.
- `/admin/marketing`: Resumen (sugerencia de preparación, hallazgos, top 5),
  Platos (ranking, CSV, pares) y Días y horas (mapa de calor); filtros en la
  URL. Configuración → Operación. Marketing en el menú lateral.
- Pruebas: `marketing-pure.test.ts`, `verify:schema` §9 (pedidos sembrados)
  y §4b, e2e `marketing.spec.ts`. Lista blanca S12 con las ocho funciones.
- Docs: `docs/02`, `docs/10`, `docs/21`, `docs/23` (N56–N60), `supabase/README`.

## 2026-10-10 · H11a y arreglo de Datos y retención en producción

PR #13 (arreglo) y PR #14 (H11a) fusionados por fast-forward (`main`
`1ac558a`) con el permiso del dueño; migración `20261010230000` aplicada
antes del deploy con respaldo cifrado de pedidos, borrado al terminar.

### H11a · Los pedidos del admin dejan de quedar a su nombre

- Migración `20261010230000_h11a_pedidos_del_admin.sql`: `orders.created_by`
  (solo cuando el pedido lo registra el admin), `create_order` con
  `customer_id = null` para el admin, `log_order_delete` sin el nombre del
  cliente y corrección idempotente del historial desde el actor del evento
  `creado`.
- Datos personales: los pedidos del panel ya no cuentan como «invitados».
- `verify:schema` §5/§6: pedido del admin sin `customer_id` y con
  `created_by`, ninguno a nombre del admin, «eliminado» sin nombre.
- Docs: `docs/02`, `docs/03`, `docs/10`, `docs/21`, `docs/23`, `supabase/README`.

### Arreglo · Configuración → Datos y retención

- La página lanzaba «RETENTION_KEYS is not iterable» en producción (error
  del panel): importaba una constante desde un módulo `"use client"`, que
  en el build llega como referencia de cliente. La constante y el tipo
  pasan a `lib/retention-pure.ts`. Prueba unitaria nueva
  (`frontera-cliente.test.ts`) que prohíbe importar valores con nombre de
  módulos cliente desde `app/`, y e2e que abre la página.

## 2026-10-10 · H10 en producción

PR #12 fusionado por fast-forward (`main` `681e7e0`) con el permiso del dueño;
sin migración. Los cinco idiomas nuevos quedan visibles para los visitantes
con sus textos marcados por revisar; el dueño traduce los platos desde
Configuración → Idiomas.

### H10 · Traducción automática y gratuita

- Siete idiomas en `i18n/config.ts` (`es`, `en`, `fr`, `it`, `de`, `pt`,
  `zh`) con nombre nativo y etiqueta BCP 47 (`<html lang>`,
  `Content-Language`, `Intl`, `og:locale`); la bolita de idioma los lista.
- `lib/translate/`: marcadores protegidos con fichas `[n]`, plural ICU sin
  traducir, oraciones, remate de puntos, detector de degeneración, pivote
  es→en→de, es→en→zh y es→en→pt (ficha `>>pt_BR<<` a mano), motor `@huggingface/transformers` sobre ONNX
  (Opus-MT de Helsinki-NLP, CC-BY-4.0), Web Worker y hook del panel.
- `messages/{fr,it,de,pt,zh}.json` generados por `npm run i18n:add`; todo lo
  automático anotado en `messages/pendientes/<idioma>.json` y verificado por
  `npm run i18n:check` (que además exige `LOCALES` = archivos).
- Panel: Configuración → Idiomas («Traducir lo pendiente» con progreso) y
  «Traducir lo que falta» en el editor de platos; script local
  `npm run i18n:carta -- <idioma>` que entra con contraseña y código TOTP.
- CSP propia del panel (`adminCsp`: `'wasm-unsafe-eval'`, Hugging Face,
  `worker-src`); la pública no cambia. Runtime ONNX copiado a `public/ort/`
  antes de `build` y `dev` (`scripts/copiar-ort.mjs`, ignorado por git).
- Privacidad y términos avisan «traducción automática; prevalece el
  español» fuera de `HUMAN_LOCALES`.
- Sin japonés: cuatro modelos probados y descartados (docs/20).
- Docs: `docs/20` (sección nueva), `docs/21` (DR15, H10 hecho), `docs/23`
  (R5 ✅, N48–N52), `docs/00` (v1.12), `docs/10`, `AI-USAGE.md`, `README`.

## 2026-10-10 · H09 en producción

PR #11 fusionado por fast-forward (`main` `d6adc8a`) con el permiso del dueño;
migración `20261010210000` aplicada antes del deploy (expand, no toca
pedidos). La exigencia de código nace apagada: el dueño la enciende cuando
registre su app.

### H09 · MFA del admin

- Migración `20261010210000_h09_mfa_admin.sql`: `admin_mfa_required` en
  `app_settings` (booleano, apagado) e `is_admin()` que exige `aal2` cuando
  está encendido: la base entera rechaza a un admin sin el código.
- Configuración → Seguridad: registrar la app autenticadora (QR o clave a
  mano), confirmar con el código, quitarla y encender la exigencia solo con
  una app verificada. Pantalla del código en el panel (`MfaChallenge`).
- `supabase/config.toml` habilita TOTP en local; la CI exporta el secreto
  JWT para que `verify:schema` §7f pruebe sesiones `aal1`/`aal2`; e2e
  `mfa.spec.ts` con un código TOTP calculado en la prueba.
- Docs: `docs/02`, `docs/06` (sección MFA), `docs/08` (recuperación),
  `docs/21` (DR14, DR15, R35), `docs/23` (N45–N47, R35), `docs/10`,
  `supabase/README`.

## 2026-10-10 · bloque 2c completo y bloque 3 a la mitad

En producción el 2026-10-10 (`main` `c020582`, PR #7 a #10 fusionados por
fast-forward con el permiso del dueño): migraciones `20261010190000` (H07,
expand) y `20261010200000` (H08, con respaldo previo de pedidos) aplicadas
antes del deploy; el job `retention-monthly` existe y está activo.

### H08 · Tareas automáticas con pg_cron

- Migración `20261010200000_h08_conservacion_programada.sql`: `pg_cron`,
  `retention_runs`, `run_scheduled_retention()` (la política de conservación
  sin sesión, revocada a todos), `anonymize_old_orders` que delega con
  origen manual, `get_retention_status()` y el job `retention-monthly`
  (día 1 de cada mes, 03:00 de Ecuador), reprogramado por nombre.
- Configuración → Datos muestra la última corrida, la cola de comprobantes y
  si el job existe. La CI corre el job como `postgres` antes de la suite.
- Pruebas: `verify:schema` §7b y §4b; `retencion.spec.ts` (e2e del botón
  «Borrar de Storage»). Docs: `docs/02`, `docs/09` (D20), `docs/12`,
  `docs/21` (DR13), `docs/23` (N42–N44), `docs/10`, `supabase/README`.

### H07 · Configuración: estructura, Negocio, Pagos y Datos

- Migración `20261010190000_h07_configuracion_del_negocio.sql`: `tenants` con
  una fila y `current_tenant_id()` (DR12), `business_profile`,
  `business_hours`, `get_public_business_profile()`,
  `update_business_profile(jsonb)`, `update_payment_settings(jsonb)`,
  `validate_app_setting` dentro de `set_app_setting`, plazos de conservación
  en `app_settings` y `anonymize_old_orders` que los lee sin argumentos.
- `/admin/configuracion`: Negocio (identidad, contacto, redes, coordenadas,
  horario por día y «confirmo para Google»), Pagos (DR11) y Datos y retención;
  siete subpaneles futuros dicen «Se activa en Hxx».
- La web lee los datos del negocio de la base (`lib/business.ts`, caché con
  etiqueta y respaldo en `lib/legal.ts`): pie de página, páginas legales,
  JSON-LD (con `geo` y horario solo si está confirmado), Hero y metadata.
- Pruebas: `verify:schema` §7e y matriz §4b, `business-pure` (unit),
  `configuracion.spec.ts` (e2e). Docs: `docs/02`, `docs/21` (DR10–DR12),
  `docs/23` (N38–N41, R6), `docs/00` v1.11, `supabase/README`.

### H06e · Auditoría 2, parte D: documentación veraz

- Los 24 hallazgos `docs-vs-codigo` de `docs/26` corregidos: `AGENTS.md`
  idéntico a `CLAUDE.md` (`tests/unit/agents-md.test.ts`); `docs/00` v1.10
  (C4, C6 y T9 ✅; C1, C2, C3, B8, S7, S9 y la capa de servicios con lo que el
  código hace hoy); `docs/01`, `docs/02`, `docs/03` (cinco eventos de
  `order_events`, efectivo en domicilio como preferencia de la web),
  `docs/06` y `supabase/README.md` (Confirm email se queda, DR21), `docs/08`
  (sin `.env.example`, `lib/env.ts` como contrato, migraciones sin duplicar),
  `docs/10`, `docs/20`, `docs/23`, `docs/README.md`, `README.md`,
  `next.config.ts` y este archivo (H01–H06 bajo su fecha y hash).

### H06d · Auditoría 2, parte C: rutas, errores y pantallas

- `lib/validation.ts`: `parseUuid`, `parseDateKey`, `parseDateRange`,
  `parseOrderType` (regla S11). `/pedido/<no-uuid>` responde la 404 de la
  casa; `/admin/<ruta rara>` la 404 del panel con su menú (DR38, catch-all
  `[...rest]`); `?desde`/`?hasta` y `?tipo=` validados; ids de `localStorage`
  saneados.
- Fallo ≠ vacío (C11): `lib/query-result.ts` + `LoadErrorAlert` en el panel y
  en «Mis pedidos»; `loadMenuResult` marca la carta de respaldo como degradada
  y el flujo no deja pedir con ids `local-…`; el seguimiento deja de consultar
  ante «no existe» o fallo y ofrece reintentar.
- Enlace de recuperación vencido: aviso y botón para pedir otro.
- `PanelErrorView` (claves `admin.errors.*`, sin `error.message`) para el
  panel y Finanzas; regla ESLint `no-console`; `logError` en finanzas y
  registro (C12).
- Formularios del panel: precio > 0, stock vacío o negativo rechazado, receta
  completa o nada (`lib/admin-forms-pure.ts`); comprobante nombrado por tipo
  MIME (`lib/receipts-pure.ts`).
- Portada con los precios reales de la carta (`lib/specialties-pure.ts`);
  fecha de gastos en hora de Ecuador; aviso de bienvenida arriba en el
  celular; el escáner i18n revisa las pantallas del panel ya traducidas.
- Tokens de estado `--ojo-ok/warn/danger/info` con contraste ≥ 4,5:1 en los
  dos temas y cero clases fijas de color en `app/` y `components/`
  (`tests/unit/theme-contrast.test.ts`); `--ojo-ember` oscuro aclarado.
- Pruebas nuevas: `entradas-externas`, `theme-contrast` (unit);
  `rutas.spec.ts` (e2e). Sin migraciones.

## 2026-10-10 · auditoría 2, partes A y B

En producción el 2026-10-10 (`main` `21d7dc5`): migraciones `20261010090000`,
`20261010160000` y `20261010150000` aplicadas con respaldo previo de pedidos
(regla 4); DR41 respondida: llega `cf-connecting-ip`.

### H06c · Auditoría 2, parte B: pruebas que faltaban

- `scripts/verificar-esquema.mjs`: matriz rol × función (§4b, cada función de
  `public` con anon, cliente y admin), `discard_receipt` completo (§3, §4),
  límite de 10 pedidos por hora y por teléfono (§5b), retención con facturas
  de 100 días y 8 años, `invalid_input` e idempotencia (§7b), derechos LOPDP
  columna por columna (§8) y registro real con metadatos (§8b, solo local).
- `scripts/funciones-publicas.json` (lista blanca de quién ejecuta qué, regla
  S12), `scripts/verificar-privilegios.mjs` (la compara con el catálogo en la
  CI) y `tests/unit/funciones-publicas.test.ts` (la compara con las
  migraciones y la matriz).
- Migración `20261010150000_h06c_privilegios_de_helpers.sql`: quita EXECUTE a
  anon y authenticated en `try_*` y `receipt_path`, y a anon en `is_receipt_url`
  y `app_storage_host` (solo privilegios, sin datos).
- Migración `20261010160000_h06c_minimizacion_metadatos_auth.sql`: la prueba
  nueva §8b descubrió que teléfono y cédula seguían en los metadatos de Auth
  (GoTrue los reescribía al confirmar el correo y pisaba la limpieza). Trigger
  BEFORE en `auth.users` que los quita siempre; `handle_new_user` los lee de la
  transacción; limpieza única de las cuentas previas.
- Pruebas nuevas: saneado del carrito desde `localStorage` (unit), HSTS y
  `Permissions-Policy` exactas en web y panel, código corto del pedido en el
  seguimiento, registro desde el formulario con «Mi cuenta» y barrera del
  panel para un cliente (`tests/e2e/cuenta.spec.ts`).
- `knip` corre en `npm run check` y en la CI; `test-results/` y
  `playwright-report/` fuera de git.
- `docs/00` v1.8 (S12 nueva, T8 ✅, S4/S8/§7/§8 veraces), `docs/23` (N4, N5,
  N7, N9, N13 corregidas; N23–N27 nuevas), `docs/02`, `docs/10`.

### H06b · Auditoría 2, parte A: script seguro, límites y espejo en SQL

- `scripts/verificar-esquema.mjs` ya no borra ni pisa datos fuera del
  Supabase local: guardia `--allow-remote`, borrados por id, restaura stock
  y receta en un `finally` (regla B13; `tests/unit/verificar-esquema-guard`).
- `client_ip()` usa la cabecera del proxy (`cf-connecting-ip`, `x-real-ip`,
  último valor de `x-forwarded-for`), tope global de 120 pedidos públicos por
  10 minutos y `request_ip_headers()` para el admin (DR41).
- Pedido idempotente con `client_ref` (DR42): un reintento de red no duplica
  el pedido ni el descuento de stock.
- Validaciones espejo en `create_order` (regla B12): teléfono normalizado de
  7 a 15 dígitos, dirección en domicilio, reserva a menos de 90 días, correo de
  factura, `billing_email` solo con factura, `consent_outdated` contra
  `app_settings.privacy_version`; `paid_at` por trigger; `set_recipe` rechaza
  ingredientes repetidos; `discard_receipt` solo objetos existentes.
- `anonymize_old_orders` cancela antes los pedidos abandonados (DR39).
- `track_orders_v2` y `lib/services/orders.ts`: el seguimiento distingue el
  límite de consultas de «no existe» y conserva lo ya mostrado.
- Migración `20261010090000_h06b_auditoria2_endurecimiento.sql`.

## 2026-10-09

Bloques 1 y 2 de `docs/21`, publicados en `main`: H01 y H02 (`89ea375`), H03 y
el arreglo del RUC (`9ec6c17`), H04 (`b808086`), H05 (`3092258`), H05b (`f3d6856`),
H06 (`a07812f`).

### H06 · Next 16

- Next 15.5.27 → 16.3.8: sin avisos altos ni críticos en producción (cierra
  las cuatro alertas de `postcss` y sus excepciones).
- `proxy.ts` reemplaza a `middleware.ts`; no corre sobre el sitemap, el
  robots, los íconos ni los prefetch, y envía `Content-Language`.
- La CSP vive en `lib/csp.ts`, idéntica a la anterior (prueba carácter por
  carácter).
- vitest 5 y knip 6; ESLint con la configuración plana de Next 16 y las
  reglas nuevas de react-hooks como aviso con tope (D25).
- Lighthouse de la portada: rendimiento de 44 a 75.

### H05b · Imágenes de platos e ingredientes

- «Cargar imagen» al crear o editar un plato y al crear un ingrediente: la
  foto se achica a WebP en el navegador (1600 px, 2 MB) y se sube al bucket
  `menu-images`; la anterior se borra al guardar.
- `inventory_items.image_url`; el formulario de inventario usa el `Dialog`
  base.
- `next/image` toma el host del Storage de `NEXT_PUBLIC_SUPABASE_URL`.
- Migración `20261009220000_imagenes_de_la_carta.sql`.

### H05 · Compras del hogar

- Casilla «Esto es del hogar» en Nueva compra: no suma al inventario ni a los
  gastos del restaurante; va a la meta personal (Gastos → Hogar).
- Borrar una compra devuelve el stock que sumó (`delete_purchase`, D24).
- La fecha de la compra se pide y se guarda en hora de Ecuador.
- `PurchaseForm` partido en piezas, con el `Dialog` base y textos en
  `admin.purchases`.
- Migración `20261009210000_compras_del_hogar.sql`.

### H04 · Red de pruebas y robustez

- E2e del flujo del dinero: pedido de invitado completo (para llevar,
  efectivo, consumidor final) y pedido desde el panel, contra el Supabase
  local de la CI.
- `lib/env.ts` valida las variables de Supabase con un mensaje claro.
- Páginas de error en el idioma del visitante (`app/error.tsx`,
  `app/global-error.tsx`) y carga del panel; registro de errores sin datos
  personales (`lib/log.ts`).
- Prueba T7: cada código de error de las RPC tiene su mensaje.
- `Dialog` base accesible (foco atrapado, Esc, retorno del foco), ya usado en
  el formulario de gastos.
- ESLint `max-lines: 300` con lista de excepciones que solo puede achicarse.
- `NewOrderModal` ya no muestra mensajes técnicos (C6).

### H03 · Bolita de idioma, tema en el panel y listas legibles

- Idioma con una bolita (globo sin texto) que abre la lista de idiomas, en la
  web, en el panel y en el login del panel, junto al botón claro/oscuro.
- Menú lateral y login del panel en español e inglés (`admin.*`, DR4).
- Las listas desplegables se leen en modo oscuro (fondo y texto del tema).
- Aviso de términos y privacidad al entrar, pedido del dueño; sugiere el
  idioma del navegador sin cambiar lo que recibe Google.

### Arreglo · RUC por formato (D23)

- El SRI no publica algoritmo para el RUC de sociedades ni extranjeros: se
  valida por formato (migración `20261009200000`); el checkout avisa sin
  bloquear si un RUC no pasa la verificación habitual.

### H02 · SEO

- `/sitemap.xml` y `/robots.txt` (antes respondían 404).
- Metadata por página: títulos y descripciones únicos, canonical, Open Graph
  y Twitter con imagen de 1200×630; `noindex` en la cuenta, la autenticación y
  el seguimiento; `X-Robots-Tag` en el panel.
- `metadataBase` con el dominio real (`lib/site.ts`, `NEXT_PUBLIC_SITE_URL`).
- El servidor ya no elige el idioma por `Accept-Language` (D22): Google
  recibe siempre español en la misma URL.
- Título y descripción siempre en el `<head>` (`htmlLimitedBots`), también
  para Googlebot.
- Ficha `Restaurant` en JSON-LD solo con datos verificados, 404 en español e
  ícono de 180 px.
- Informe de 7 partes en `docs/24-seo.md`.

### H01 · Puesta a punto

- CI con mínimo privilegio (`permissions: contents: read`) y límites de tiempo.
- Actions al día: `checkout`, `setup-node` y `upload-artifact` en v7;
  `supabase/setup-cli` en v3 con la CLI fijada en 2.120.0.
- `supabase/config.toml` versionado: la CI ya no lo regenera en cada corrida.
- La CI falla si `lib/database.types.ts` no coincide con las migraciones.
- Auditoría de dependencias de producción (`npm run audit:deps`) con
  excepciones fechadas: el `postcss` interno de Next 15 vence el 2026-11-30 y
  se cierra en H06.
- La firma electrónica (`.p12`/`.pfx`) y su clave quedan fuera del repositorio
  (`.gitignore` y escáner de secretos).
- Hoja de ruta `docs/21`, este registro y la matriz de trazabilidad
  (`docs/23`).

- **Fase 4 · LOPDP** (`04b4230`, `cf9949f`, `bec728c`): consentimiento
  versionado, alergias como dato de salud, derechos del titular, conservación
  (90 días / 7 años), cédula y RUC por algoritmo, textos veraces y quitar a
  `anon` la ejecución de funciones internas (D21).
- **Fase 2b · Idiomas** (`1502469`, `a9e413c`): web pública en español e
  inglés y traducciones de la carta.
- **Fase 3 · Calidad** (`0426835`, `07c634f`, `8d77918`): ESLint, Prettier,
  Husky, Vitest, Playwright, tipos generados y CI contra un Supabase local.

## 2026-10-08

- **Fase 2 · Cableado** (`9eab6c1`): el panel usa las RPC y la carta lleva
  alérgenos.
- **Fase 1 · Seguridad** (`f8ce9e7`): cabeceras, límites de intentos en
  Postgres, datos bancarios fuera del código y contraseñas de 10 caracteres.
- Verificación de Google Search Console por etiqueta HTML (`053063e`).
- Auditoría capstone, plan de remediación y diseño de los módulos de
  plataforma (`docs/11` a `docs/19`).

## 2026-10-07 y anteriores

- Esquema consolidado en `supabase/` con migraciones, estándares del proyecto
  y documentación en `docs/`.
- Pedidos transaccionales con precios del servidor, panel de finanzas, tema
  claro/oscuro, pedidos de invitados con seguimiento en vivo y checkout con
  factura o consumidor final (agosto y septiembre de 2026).
