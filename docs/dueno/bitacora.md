# Bitácora de El Ojo del Amo

Registro de lo que pedimos, decidimos y hicimos, día por día. La entrada más nueva va arriba. Cada entrada enlaza los documentos de ese día. Hasta el 15-oct estaban en el escritorio; desde entonces viven en el proyecto, en `docs/dueno/` (índice en `docs/dueno/README.md`).

## 4 de noviembre de 2026 (miércoles)

### Mañana (06:50–10:40) · Mientras ibas al dentista: stock por sucursal, flujos revisados y las corridas en verde

- **Tu pregunta del SRI**: cada punto de emisión lleva su propio secuencial
  (001-002-000008908 = establecimiento, punto, número). El SRI no da el
  siguiente número: lo lleva quien emite. El restaurante usa su propio punto
  y en Configuración → Facturación se le pone el número siguiente al último
  que emitió; las lechugas siguen con el suyo.
- **Cerré los programas que no se usaban** (WhatsApp, WPS, Spotify, Phone
  Link, Copilot) y quedó la tarjeta en línea apagada (la del local se puede
  activar cuando guardes tu cuenta bancaria: la base lo exige).
- **Corrida completa del código final** (07:24): **todo en verde**, 12 de
  12 pasos y 389 pruebas de pantalla en Chromium y WebKit.
- **Lote 6** (solo Opus, cada frente con su revisor, su ejecutor y un
  verificador que intentó refutarlo), integrado y aplicado a tu base (255
  migraciones, respaldo antes):
  - **stock por sucursal** (D117): cada sucursal con su stock, traslados
    entre sucursales, compras y ajustes por sucursal; con una sola sucursal
    todo da igual que antes y tu stock pasó a Matriz;
  - **órdenes y caja** (D118): con Envíos encendido, un domicilio solo sale
    «En camino» por el despacho; un retiro mayor que la caja pide
    autorización y quien autoriza ve que la caja queda bajo cero;
  - **Finanzas** (D119): se armó un escenario conocido, se calculó cada cifra
    a mano y se comparó con cada pantalla; lo que no cuadraba se arregló;
  - **contabilidad e inventario** (D120): solo la compra que sumó al stock
    entra al inventario de los libros;
  - **pruebas de pantalla**: 22 debilidades corregidas o con prueba nueva.
- **Un susto, ya resuelto**: a las 07:41 un agente escribió por error en tu
  base (un ensayo que debía deshacerse se guardó: cambió el régimen, el
  método de inventario, el cantón y apagó la Caja). Lo avisó él mismo; a las
  07:50 la restauré desde el respaldo de las 06:47 y quedó igual que antes.
- **Corrida final con el lote 6** (10:35): pasaron las pruebas SQL, el esquema, la
  carga, el build y 395 de 397 pruebas de pantalla. Las 2 que fallaron eran del
  celular en Safari: en /pedido la página volvía sola arriba al cargar (F-483) y
  el filtro de sucursal de Gerencia → Órdenes ensanchaba la pantalla de 320 px
  (F-484, el mismo tope también en «Cuándo vendo»). Las dos quedaron arregladas
  en el código; se confirman en la próxima corrida completa.

### Madrugada (00:30–06:30) · Todo integrado, tu local limpio con el recetario y las dos corridas completas

- **Tu pedido de anoche** («COMIENZA»): limpiar la data local, cargar el
  recetario con sus fotos y 3D, stock para que pruebes tú, un solo
  administrador, revisar las sucursales, confirmar la nómina con la ley y el
  código limpio, sin usar Fable.
- **Integrados y aplicados a tu base**, cada uno con respaldo antes y
  `npm run check` en verde (2 517 pruebas al final):
  - **lote 2a**: «Cuándo vendo» en Finanzas; en Marketing, lo que se manda
    a la IA y lo que vuelve, la red, el formato y los hashtags, el perfil de
    marca, las fichas de la competencia y el video subido; Gastos,
    Inventario y Activos;
  - **lote 2b**: la mesa sin cobrar pasa al turno siguiente, el domicilio
    despachado no vuelve a la cocina, el orden de la cocina en la base,
    corregir un cobro con factura como manda el SRI, la segunda revisión de
    toda la contabilidad, e índices y rangos de la base;
  - **lote 4 (pulido)**: 102 problemas de la revisión visual de todas las
    pantallas: números y fechas en español, la bitácora legible, una sola
    proyección en Finanzas y el celular;
  - **lote 5**: la nómina confirmada con la ley por dos investigaciones
    separadas (solo se cambió lo que las dos confirman con fuente oficial:
    por ejemplo, faltaba el feriado del 30 de abril, en enero no se retiene
    el impuesto a la renta y quien sale recibe su formulario 107 en 30
    días); lo dudoso quedó como preguntas para el contador (sección H de
    `preguntas.md`); y las sucursales revisadas de punta a punta;
  - **lote 3**: el código muerto borrado, una sola puerta tipada para hablar
    con la base y la documentación al día.
- **Tu base local, limpia**: se vació toda la operación de prueba (pedidos,
  facturas de prueba, nómina, contabilidad, personal y marketing). Quedaron
  tu empresa, el SRI, tu firma, el local, las zonas, la configuración y tus
  11 módulos encendidos.
  - **La carta**: los 35 platos de tu recetario, tus 24 bebidas y la
    Parrillada de pollo (60), con las 7 fotos y los 3 modelos 3D en su plato.
  - **Stock de prueba** en los 41 insumos, sin costo.
  - **Un solo administrador**: el tuyo, con tu app autenticadora. La
    contraseña nueva está en tu escritorio (`credenciales-admin-local.txt`).
  - Informe de la carga y lo que hay que confirmar:
    `herramientas-claude/recetario-2026-11-04/carga/informe-carga.md`.
- **Primera corrida completa** (base nueva, 05:00): pasaron 383 de 389
  pruebas de pantalla. Fallaron una suite SQL, la revisión del esquema y 5
  pruebas de pantalla: casi todas eran pruebas nuevas mal planteadas, más un
  error del script del esquema que apagaba la tarjeta durante las pruebas
  (F-450). Todo se corrigió y volvió a pasar.
- **Segunda corrida completa** (05:30, código final): pasaron todas las
  pruebas SQL, la revisión del esquema (2 879 comprobaciones), los
  privilegios y la prueba de carga. El build y las pruebas de pantalla no
  llegaron a correr: la PC se quedó sin memoria y se cortó la corrida. Quedan
  por correr cuando me lo pidas (unos 40 minutos, con la app apagada). Tu
  base se restauró igual que antes y la app se volvió a armar con el código
  final.

**Lo que te toca revisar o decidir**

1. **Configuración → Facturación**: la dirección del emisor y la del
   establecimiento dicen «VERIF bd3863» (resto de una prueba) y salen en cada
   factura; la razón social dice «Persona Natural»; revisa el nombre
   comercial; «agente de retención» dice 12345678 y «contribuyente especial»
   tiene el número del RUC.
2. **Configuración → Pagos**: guarda tu cuenta bancaria; sin ella la web no
   ofrece transferencia (y domicilio y reservas quedan apagados).
3. **Datos personales**: el correo de privacidad quedó vacío (era uno de
   prueba): pon el real.
4. **El recetario**: las cantidades aproximadas (los 7 nuggets, el reparto
   de la Super Parrillada, el mix, las salsas, 1 pan, 1 jugo, 1 gaseosa),
   los insumos por pesar, las descripciones que vienen de la carta anterior,
   las fotos (recreadas con IA) y los alérgenos.
5. **Sucursales (D116)**: antes de abrir una segunda sucursal de verdad, el
   stock y las recetas por sucursal o compartidos.
6. **Nómina**: las preguntas de la sección H de `preguntas.md` para el
   contador y el abogado (lo más urgente: cómo se paga lo trabajado el
   20-nov, antes de cerrar noviembre).
7. **Formatos (D109)**: confirma el signo de los negativos («-$15,00») y
   que la compra sugerida de lo que se cuenta por piezas sea entera.

## 3 de noviembre de 2026 (martes)

### Tarde (15:05) · El lote 1 en tu base, el mapa de sectores con datos y los lotes 2a y 2b en marcha

- **El 30-oct a las 10:00 se acabaron mis horas de uso** de la semana: los
  dos lotes quedaron a medias, con su trabajo guardado en sus copias. Hoy se
  retomó todo desde donde estaba.
- **Mediodía**: abrí la app local para que la muestres. Te expliqué los
  módulos Seguridad (el código de la app autenticadora y cuándo se pide) y
  Datos personales (qué guarda, cuánto tiempo y cuándo lo borra).
- **Con tu permiso para decidir sin preguntarte**:
  - encendí los 6 módulos que faltaban (los 11 quedan encendidos);
  - la sucursal Matriz toma los feriados de Quito;
  - apliqué la conservación del 1-nov, que no corrió porque la base estaba
    apagada: 146 pedidos con más de 90 días quedaron sin datos de contacto.
  - Hice un respaldo antes de cada paso.
- **Lote 1 terminado e integrado** (los 9 frentes: orden y plato por error,
  conservación, nómina según la ley, contabilidad según la norma, Finanzas e
  Inicio, Órdenes, SRI completo, seguridad y web pública):
  - `npm run check` pasa en verde (1 892 pruebas);
  - sus 16 migraciones se aplicaron a tu base a las 14:49, con el respaldo
    `2026-11-03-1448` antes (ahora tiene 217);
  - la app local se volvió a armar con todo eso.
- **Marketing → Sectores ya muestra el mapa.** Salía vacío porque los 334
  domicilios de prueba no tenían sector, y además todos tenían el mismo
  teléfono de prueba: el mapa los contaba como una sola persona y su regla
  de privacidad (3 pedidos de 3 clientes distintos) ocultaba todo. A cada
  domicilio le di un sector real de Quito a la distancia que ya tenía desde
  tu sucursal, y a cada cliente de prueba su propio número falso. Resultado
  en los últimos 100 días: 15 sectores con cifras y 2 ocultos por privacidad.
  Respaldo `2026-11-03-1458` antes. El lote 2b enseña al sembrador a hacer lo
  mismo.
- **En marcha**:
  - **lote 2a**: mapa de calor «Cuándo vendo» en Finanzas; Marketing con lo
    que se manda a la IA y lo que vuelve, red y hashtags, perfil de marca,
    competencia y video; Gastos, Inventario y Activos;
  - **lote 2b**: mesa al cambio de turno, domicilio que no vuelve a la cocina,
    orden de la cocina en la base, restos de pruebas, textos de
    Configuración, nómina en pantalla, corregir un cobro con factura según el
    SRI, una segunda revisión de toda la contabilidad, e índices y rangos de
    la base;
  - **el registro de fallas al día**, con las 9 filas nuevas de Datos
    personales.

| Etapa | Avance |
| --- | ---: |
| Lote 1 (9 frentes) | 100 % (aplicado; falta la corrida completa) |
| Mapa de Marketing → Sectores con datos | 100 % |
| Lote 2a (4 frentes) | 30 % (planes listos; en ejecución) |
| Lote 2b (8 frentes) | 5 % (en planificación) |
| Limpieza de código muerto y documentación (lote 3) | 0 % |
| Dos corridas completas | 0 % (van al final de los lotes) |
| **Total** | **≈ 74 %** |

## 30 de octubre de 2026 (viernes)

### Mañana (09:30) · Actualización con porcentaje

- **Anoche** la laptop se apagó (sin cargador) a mitad del lote 1: terminaron
  la auditoría del registro de fallas y los nueve planes de Fable; los nueve
  ejecutores quedaron a medias, con su trabajo guardado en sus copias. Tu base
  quedó intacta (201 migraciones, sin tu firma).
- **Esta mañana**, con tu autorización completa: lote 1 retomado; ramas viejas
  borradas (140, todas publicadas en GitHub o guardadas en etiquetas).
- **Un error mío (09:23), ya resuelto:** al retirar dos copias de trabajo
  terminadas, se vació la carpeta de dependencias (`node_modules`) del
  proyecto. No se perdió código ni datos: se reinstaló con las mismas
  versiones en 41 s y `npm run check` volvió a dar lo mismo (1 615 pruebas en
  verde). Quedó la lección escrita para que no se repita.

| Etapa | Avance |
| --- | ---: |
| Ramas, revisión completa, parámetros oficiales, plan de arreglos | 100 % |
| Arreglos obligatorios (11) y rol general CSV | 100 % (falta la corrida completa) |
| «Producción posible» | 100 % (falta la corrida completa) |
| Documentación (118 de 134 errores) | 60 % |
| Seguridad | 40 % |
| Términos y condiciones (borrador) | 90 % |
| Lote 1 (9 frentes, ~51 fallas) | 10 % (planes listos; en ejecución) |
| Lote 2 (mapa de calor, Marketing, el resto de las fallas, limpieza) | 0 % |
| Corridas completas del día (2) y cierre | 0 % |
| **Total del plan maestro** | **≈ 66 %** |

De las 114 fallas de la revisión: 22 ya arregladas y aplicadas a tu base
(esperan la corrida completa para cerrarse), unas 51 en el lote 1 y unas 41
para el lote 2.

- **SRI, comprobado en tu base:** tus pruebas sí fueron al ambiente de pruebas
  del SRI (celcer.sri.gob.ec; no hay app, son servicios web): 22-oct, 8
  autorizadas; 25-oct, 9; 28-oct, 33 autorizadas, 3 rechazadas (error 96, se
  revisan), 2 pendientes y 4 correos enviados. Las ~1 200 facturas de julio a
  octubre son del sembrador. La prueba final real necesita tu firma: la subes
  tú al final, emitimos 1 o 2 y se vuelve a quitar.
- **Los 90 días** son de los datos de contacto de cada pedido (desde que se
  entrega o se cancela), no de la cuenta: las cuentas no se borran por
  inactividad; los datos de factura se guardan 7 años; las alergias guardadas
  y la fidelidad, 24 meses sin pedidos.
- **No duplicar (pregunta 14, F-285):** los sueldos salen solo de la nómina de
  RRHH y Contabilidad y Finanzas leen ese dato; se quita el gasto de prueba
  «PRUEBA · Sueldos del personal» (2 100 al mes) de tu base y del sembrador.
- **Espacio:** 66 GB libres; el juego no hace falta desinstalarlo por ahora.

## 29 de octubre de 2026 (jueves)

### Noche (22:00) · Reporte de las 10:00, 15:00 y 20:00 (atrasado: la laptop se suspendió)

**Lo primero, sin maquillar:** a las **08:36 la laptop entró en suspensión**
(espera moderna de Windows; Kernel-Power 506) y no volvió hasta las **21:55**.
El programa que la mantenía despierta pedía solo «sistema activo», y en esta
laptop eso no basta: al apagarse la pantalla, se suspende igual. Los dos
agentes que estaban trabajando se colgaron y los reportes de las 10:00, 15:00 y
20:00 no salieron a su hora. **Se perdieron ~13 horas.** Ya lo corregí: ahora
también pide la pantalla encendida y lo renueva cada minuto. Por favor, deja la
tapa abierta y el cargador puesto esta noche.

**1. Avance por etapa del plan maestro**

| Etapa | Avance | Estado |
| --- | ---: | --- |
| E0 Preparación | 100 % | Hecha |
| E1 Las ramas en una sola | 100 % | `integracion/2026-10-29` + respaldos |
| E2 Primera corrida completa sobre base nueva | 100 % | 11 de 12 pasos; la falla (F-252) arreglada; tu base restaurada |
| E3 Revisión de Órdenes | 100 % | F-253 a F-276 |
| E4a Contabilidad y nómina | 100 % | F-277 a F-301; casos de nómina iguales al centavo |
| E4b Parámetros oficiales 2026 | 100 % | 20 de 23 con el texto oficial |
| E5 El resto de los módulos | 100 % | F-302 a F-364 |
| E5b Plan de arreglos | 100 % | A1–A9, B1–B9 |
| E6a Arreglos obligatorios | 100 % | 11 arreglos, 9 migraciones aplicadas a tu base |
| E7a Rol general CSV y «Producción posible» | 50 % | El rol general, hecho; «Producción posible», 0 % (su agente se colgó) |
| E10 Términos y condiciones | 90 % | Borrador verificado; espera tus decisiones y al abogado |
| E9 Seguridad | 40 % | Puertas automáticas de privilegios hechas; falta el escáner y la guardia del build |
| E8a Documentación y limpieza | 25 % | 134 errores listados; 58 archivos corregidos **sin verificar todavía** |
| E7b Mapa de calor «Cuándo vendo» | 0 % | Pendiente |
| E7c Marketing | 0 % | Pendiente (30-oct) |
| E11 Segunda corrida completa | 0 % | 30-oct, 03:30 |
| E12 Cierre | 0 % | 30-oct, 22:00 |
| **Total (por horas del plan)** | **≈ 59 %** | 36,8 de 62 horas |

**2. Lo terminado desde que empezó la orden maestra** (commits locales, sin
push): plan y rama única (`65433ef`); F-251 y F-252 (`3995d7f`); revisiones
E3/E4a (`02d5494`) y E5 (`b3a5763`); plan de arreglos (`daa75d8`, `2aa5a93`);
A1+A2 (`eaf9895`), A3+A4 (`00595d8f`), A6+A7 (`563bc1a7`), B1+B2
(`d0d3342a`), B3–B5 (`cfad123d`) y el rol general (`864c8c57`); borrador de los
términos (`3a69a7b0`); lista de errores de documentación (`34d5f4d1`).

**3. Lo probado**

| Prueba | Resultado |
| --- | --- |
| Corrida completa sobre base nueva (madrugada) | 11 de 12 pasos: 371 e2e, 2 749 del esquema, 100 pedidos a la vez; la suite SQL 92 de 93 por F-252 (arreglada y ensayada) |
| Tu base: respaldo y restauración | Restaurada con las mismas filas (158 tablas) |
| Cada arreglo | Ensayo en tu base dentro de una transacción que se deshace, «mutación» (la prueba nueva falla sin el arreglo) y `npm run check` en verde (de 1 529 a 1 604 pruebas) |
| Migraciones aplicadas a tu base | 9, cada una con respaldo antes (04:47, 05:11, 05:31, 06:07, 06:37, 07:00, 07:21, 07:32, 08:17); hoy tiene 200 |
| Lo que **no** se pudo correr todavía | Las e2e y la suite del esquema con los arreglos, y la prueba del código de la app (`mfa.spec`): van en la corrida de la madrugada |
| Incidente | ~06:00, una prueba activó por milisegundos la tarea «Pedidos sin pagar vencidos» fuera de la transacción: no corrió, no anuló nada (comprobado) |

**4. Lo que sigue, en orden (esta noche, hasta el congelamiento de las 03:00)**

1. «Producción posible» en Inventario (se relanza ya).
2. Verificar y guardar las correcciones de documentación.
3. Mapa de calor «Cuándo vendo» en Finanzas, si alcanza.
4. 02:55 congelamiento → **03:30 segunda corrida completa** sobre base nueva y
   tu base restaurada.
5. 30-oct: Marketing, los arreglos E6b, la limpieza y el cierre; reportes a las
   10:00 (porcentajes), 12:00, 16:00, 18:00, 20:00 y 22:00.

**5. Lo que necesita tu respuesta** (todo está en el PDF «Preguntas y dudas»
del escritorio, con la opción que recomiendo):

- **Urgente por fecha:** la suspensión de jornada del **20 de noviembre** (D.E.
  507) no existe para la nómina (F-294): tu contador decide cómo se paga.
- **Para los términos:** razón social y RUC responsables, correos de privacidad y
  reclamos (TC-1, TC-2) y el texto de cancelaciones.
- **De negocio:** cómo deshacer una orden registrada por error (F-253) o un plato
  agregado por error (F-254); qué hacer con un pedido cobrado que nadie cierra
  (F-273).
- **De tu base:** ¿terminaste tus pruebas del SRI? ¿Borro las 5 ramas viejas?
  ¿Quieres una corrida completa extra el 30-oct por la tarde?


### Madrugada (00:30–02:20) · La orden maestra: plan, rama única y primera corrida completa

- **Lo pediste (28-oct, 23:30):** la orden maestra. Juntar las ramas en local,
  revisar módulo por módulo (sobre todo Órdenes y Contabilidad), nóminas contra
  lo oficial, buenas prácticas, seguridad, limpieza, pruebas completas,
  términos, PDF de decisiones y de preguntas, y reportes a tus horas.
- **El plan:** lo armó Fable con cinco exploraciones de solo lectura y una
  revisión crítica; está en `docs/dueno/planes/plan-maestro-2026-10-29.md`,
  con un anexo de lo que se verificó al empezar.
- **Las ramas en una:** `integracion/2026-10-29` lleva todo lo que no está en
  producción. Las cinco ramas viejas del 15-oct no se fusionan: son copias de
  lo ya publicado (comprobado commit por commit). Antes de mover nada, 11
  etiquetas de respaldo y una copia completa del repositorio.
- **Primera corrida completa sobre una base nueva:** respaldé tu base dos
  veces, apliqué la séptima migración («Agregar platos»), la base se rehízo de
  cero y pasaron 11 de 12 pasos: las 371 pruebas de punta a punta y las 2 749
  del esquema. Falló una suite SQL y destapó una falla real (F-252: con
  Personalización apagada, «Agotado» no contaba un ingrediente que se puede
  quitar; en tu base no pasaba porque la tienes encendida). Ya está arreglada
  y ensayada en las dos bases.
- **Tu base:** restaurada a las 02:16 con las mismas filas (158 tablas), tus
  cuentas y tus módulos; tu ventana de funciones con el SRI de pruebas y la app
  local (`localhost:3000`) volvieron a las 02:17.
- **Otra falla, de la herramienta (F-251):** dos respaldos tomados en el mismo
  minuto se pisaban. Arreglada.
- **Sigue:** la revisión de Órdenes con tres revisores Opus y la verificación
  adversaria con Fable; después Contabilidad y nómina.

### Madrugada (02:20–04:30) · La revisión módulo por módulo

- **Cómo se hizo:** para cada módulo, revisores Opus con una lente (dinero y
  stock; estados; permisos y datos; contabilidad; nómina; el Excel; facturación
  y finanzas; inventario y gerencia; web y configuración; lo transversal) y,
  por cada uno, un agente Fable que intentó refutar cada hallazgo con el código
  y con pruebas sobre tu base que siempre se deshacen.
- **Resultado:** 114 fallas anotadas en el registro (F-251 a F-364), cada una
  con su evidencia y su prioridad. Los informes están en
  `docs/dueno/informes/revision-2026-10-29/`.
- **La nómina:** los once casos de prueba hechos a mano coinciden al centavo con
  el sistema. Lo que falta o difiere de la norma (las suspensiones de jornada
  del 20-nov, la enfermedad que paga el empleador por omisión, la rebaja por
  enfermedad catastrófica) está anotado y preguntado.
- **El plan de arreglos:** Fable lo armó verificando cada diseño contra el
  código; ya empezaron los primeros arreglos (seguridad de los pedidos), en una
  copia aparte del repositorio para no mover lo que se estaba revisando.
- **Tus PDF:** «Decisiones y cambios» y «Preguntas y dudas» en el escritorio,
  actualizados a las 03:30.

### Mañana (04:20–06:15) · Los primeros arreglos, aplicados a tu base

- **A2:** por un acceso directo a la base, a un pedido solo se le cambia el
  estado (nadie, ni tu sesión, mueve el turno de caja, la sucursal, el cliente o
  el consentimiento); la web sin sesión ya no lee pedidos.
- **A3:** la cabecera de Órdenes muestra «Ventas de hoy» (la cifra de Finanzas)
  y «Cobrado hoy» (lo que entró, con el 10 %), solo a quien ve Finanzas.
- **A4:** una reserva descuenta sus insumos en la cocina aunque la receta se
  haya cargado después de reservar.
- **A6:** los CSV que descargas no pueden traer fórmulas escondidas.
- **A7:** al pasar un plato con alergias entre cuentas de una reserva, el
  permiso de salud pasa con él.
- **En tu base:** cada migración se ensayó antes con todas sus pruebas en una
  transacción que se deshace y se aplicó con un respaldo antes (04:47, 05:11,
  05:31, 06:07). Tu base tiene 195 migraciones.
- **Un incidente sin efecto:** a las ~06:00, una prueba del ejecutor activó por
  milisegundos la tarea «Pedidos sin pagar vencidos» fuera de la transacción.
  No corrió ninguna vez, no se anuló ningún pedido y quedó pausada como estaba
  (comprobado).

## 28 de octubre de 2026 (miércoles)

### Noche · Agregar platos a una orden sin cobrar (F-246 a F-250)

- **Lo pediste:** que una orden guardada «sin cobrar» (una mesa que sigue
  pidiendo) acepte más platos y se cobre una sola vez al final.
- **La orden cobrada al crearla (F-246):** ahora también va a la cocina
  («Preparando») y la marcas «Entregado» al servirla; antes nacía entregada.
- **Agregar platos (F-247):** en la tarjeta de una orden sin cobrar, en la
  mesa o para llevar mientras está en la cocina: **«Más» → «Agregar
  platos»**, con la misma carta de «Nueva orden» («Agotado» y «Solo quedan
  N»). Lo nuevo va a la cocina con la marca «Agregado» y, si la mesa ya
  estaba servida, vuelve a «Preparando». Una orden ya cobrada no admite más:
  lo nuevo va en otra orden. Está en «Más» y no a la vista por tu regla de
  botones del 20-oct (en la tarjeta, solo el paso de cocina y «Cobrar»); si
  lo quieres a la vista, se anota como decisión tuya y se cambia.
- **Lo que encontró la revisión:** las alergias que se marcan en un plato
  agregado se borran con el permiso de salud, como las demás (F-248); si
  alguien agrega platos mientras otra persona tiene «Cobrar» abierto, el
  cobro no pasa y avisa el total nuevo (F-249); y una prueba de los platos
  agotados se cortaba antes de terminar (F-250). Si se corta la conexión al
  agregar, la pantalla avisa «No sabemos si se agregaron los platos» y se
  actualiza sola: mira el total antes de volver a agregar.
- **En tu base local:** con tu «Sí, ahora», a las 22:41 respaldé tu base
  (y comprobé que el respaldo se lee entero), apliqué las seis migraciones
  de la tarde y recompilé la app: la cédula, el «Agotado» y la orden cobrada
  que va a la cocina ya se ven. La séptima migración (`20261028021000`,
  «Agregar platos») se ensayó el 29-oct a las 00:20 sobre tu base en una
  transacción que se deshizo, con las cinco pruebas de la base del día: todo
  en verde y tu base quedó igual. Se aplica con el ciclo completo de pruebas
  de la orden maestra.
- **Sin publicar:** todo sigue en la rama `fase/cierre-post-sri`, en local.

### Tarde (15:20–16:30) · Lo que encontraste en Órdenes y tus tres preguntas

- **Lo pediste:** que al escribir la cédula de un cliente que ya vino se llenen
  solos sus datos; que un plato sin stock diga «Agotado» al elegirlo y no al
  cobrar; qué es el código de la carta en Configuración → Facturación; por qué
  no se enciende la tarjeta en línea; y por qué llegó un solo correo a Mailpit.
- **La cédula (F-245):** en «Cobrar», con «Factura con datos», una cédula o un
  RUC completos traen el nombre, el correo y la dirección de la última venta
  cobrada con factura de esa persona, y solo llenan lo que no escribiste a mano.
  Lo decide la base: solo quien cobra, solo la identificación exacta, nunca
  datos anonimizados ni de otro negocio, 60 consultas cada 10 minutos por
  persona y cada consulta en la bitácora con la cédula enmascarada.
- **El plato agotado (F-244):** en «Nueva orden», un plato que no alcanza con el stock
  de hoy sale «Agotado» en la carta y no se abre; una variante agotada queda
  apagada, y al llegar a lo que queda dice «Solo quedan N» y no deja agregar
  más. Si lo que falta se puede quitar (por ejemplo «sin cebolla»), el plato
  no se bloquea. En una reserva no hay tope, porque su stock se descuenta el día que la
  cocina la empieza. La base sigue decidiendo al guardar. La web pública tiene
  el mismo hueco y queda anotado para después.
- **El código de la carta** es el código SRI de cada plato: el código de
  producto de cada línea de la factura. Lo eliges tú (hasta 25 letras o
  números); si queda vacío, la factura usa uno interno largo. No cambia los
  impuestos: lo que importa ahí es la categoría de IVA.
- **La tarjeta en línea** está programada (PayPhone, bloque 3b) y apagada. La
  base no la enciende sin las claves de PayPhone en Integraciones; faltan tu
  cuenta de comercio, el dominio propio y la política nueva (paso 9.3).
- **Un solo correo en Mailpit es lo correcto:** de las últimas 15 facturas, 14
  eran a consumidor final, sin correo; la que tenía RUC y correo llegó. En
  producción el correo sale cuando configures el correo de salida en
  Integraciones (tu correo por SMTP o un dominio en Resend); mientras tanto la
  factura queda anotada «sin proveedor».
- **Commits locales, sin publicar:** todo queda en la rama `fase/cierre-post-sri`.
  Falta aplicar las migraciones nuevas y pasar el `ci:local` sobre base nueva,
  con tu permiso.

### Mañana y mediodía (10:14–15:30) · Pruebas del SRI en local y arreglos del plan

- **Tus pruebas del SRI:** con el análisis HTTPS de Avast apagado, Docker llega
  al SRI de pruebas: celcer autorizó 33 facturas tuyas, de la 001-002-000001161
  a la 001-002-000001193, todas en el ambiente de pruebas.
- **Gerencia → Facturación** muestra ahora cuándo autorizó el SRI cada factura
  y con qué número, el primer rechazo y su plazo, y en cada nota de crédito por
  revisar cuándo se canceló, cuándo se emitió la factura y sus intentos;
  «Entendido» es un botón a la vista.
- **Arreglos del plan, en commits locales:** F-233 (restaurar el respaldo
  local), F-85 (la captura vale al crear el pedido), F-80 (las pruebas borran
  sus turnos de caja), F-18 (la base ya no exime la semilla de demostración),
  F-238 y F-242 (toda cuenta nace con su perfil), F-235 (Vault al restaurar) y
  documentos (`e9158e9`, `c649a4c`, `70b1503`, `72438fc`).
- **Lo tuyo:** responder el texto de cancelaciones para los términos; volver a
  encender el análisis HTTPS de Avast con las excepciones; y, cuando termines
  las pruebas del SRI, el permiso para la corrida completa (respaldo, base
  nueva, `ci:local` y volver tu base).

## 27 de octubre de 2026 (martes)

### Noche (17:40–00:00) · Todo publicado en main y producción vacía

- **Lo pediste:** subir a `main` todo lo que estaba en local, vaciar
  producción dejando la empresa (RUC y tipo de contribuyente), tu cuenta, el
  local y la configuración, y dejar tu base local para las pruebas del SRI.
  Confirmaste el vaciado con LIMPIAR.
- **Los datos de la empresa** quedaron en tu escritorio:
  `El Ojo del Amo - Datos de la empresa (27-oct-2026).txt`.
- **La revisión final (`ci:local` sobre una base nueva) salió primero en
  rojo.** Con tu regla («no cambiamos la prueba para que pase el código»),
  cada falla se miró contra el código. Salieron cuatro defectos reales,
  arreglados: «Agrégale» vacío en una base nueva (F-229), el sembrador de datos
  de prueba (F-230 y F-231) y el panel que pasaba su tope de JavaScript
  (F-232; Órdenes bajó de 269 a 261 kB sin tocar el tope, y en Safari el foco
  vuelve a «Abrir menú»). Las demás eran pruebas atrasadas respecto de
  decisiones ya tomadas (F-227), cada una corregida citando su decisión.
- **Avast** intercepta el HTTPS de Docker y las funciones del servidor no
  arrancaban en la laptop (F-228): queda un intermediario de npm mientras
  agregas en Avast las excepciones para `registry.npmjs.org` y `jsr.io`.
- **La revisión final quedó toda en verde:** 12 de 12 pasos y 370 e2e en
  Chromium y WebKit. La memoria cortó una corrida; la repetimos con tu OK.
- **Producción:** respaldo antes, las 81 migraciones en una sola transacción,
  las 17 funciones desplegadas y el PR #129 en `main` (`cde65b4`); la salud
  responde con esa versión.
- **El vaciado:** 104 tablas y 14 236 filas de prueba, la cuenta de prueba del
  personal y los 21 archivos. Quedan tu cuenta, las dos entidades legales con
  el emisor, el establecimiento, los puntos de emisión y la firma, los dos
  locales y la configuración. La web queda sin carta hasta que cargues la
  real.
- **Tu base local** volvió como estaba (158 tablas con las mismas filas), con
  las funciones servidas para tus pruebas del SRI.
- **Lo tuyo ahora:** las pruebas del SRI en local; las excepciones de Avast; y,
  antes de aprobar una nómina de 2026, confirmar en el panel el aviso de la
  tabla del IR.

### Tarde (13:30–15:15) · La arquitectura desde la base, dos fallas bajas y la tesis armada

- **La arquitectura de la tesis sale de la base real** (`docs/46`): el modelo
  C4 del contexto al código, siete diagramas de datos generados del catálogo,
  los estados del pedido y del cobro y tres secuencias.
- **Al compararla con el SQL salieron dos fallas bajas.** F-225: diez puntos
  de la documentación ya no decían lo que hace el SQL (corregidos). F-226:
  doce funciones de disparador que anon podía ejecutar; era inofensivo, pero
  va contra la regla. La migración `20261027640000` lo quita y la suite SQL
  dio 88 de 88. Sin publicar.
- **La tesis completa, armada en Word (prueba v4):** 229 páginas, 62 tablas,
  39 figuras y las 33 citas con su referencia, en
  `herramientas-claude/tesis/final/salida/tesis-v4-prueba.pdf`. Las figuras
  se rehicieron para que la letra impresa no baje de 8 puntos, y el diagrama
  de casos de uso ya no tiene líneas cruzadas.
- **Repaso del texto:** ninguna oración de los capítulos 6 a 9 pasa de 35
  palabras, y no hay afirmaciones que no se puedan sostener (certificación
  ISO, Scrum, pruebas con usuarios).
- **Lo que es tuyo:** leer un capítulo al día, firmar el acta del 22-oct y
  responder el §6 del plan (fechas, ventas reales, SUS y publicaciones). El
  día de medición (E12) se vuelve a medir todo y se llenan las ocho cifras
  que faltan.

### Tarde (12:15–13:30) · La tesis: el plan, los documentos al día y los primeros capítulos

- **El plan de la tesis** (lo hizo Fable) está en
  `docs/dueno/planes/plan-tesis-2026-10-27.md`, con 20 preguntas para ti
  (§6). Mientras respondes, uso las respuestas que recomienda; solo las
  fechas, las ventas reales, el SUS y las publicaciones las tienes que decir
  tú.
- **Los documentos que la tesis cita, al día (E1):** la matriz de
  trazabilidad ya no tiene estados viejos y suma 27 filas (N139 a N165); el
  modelo de calidad se volvió a medir hoy (152 de 152 tablas protegidas, 182
  migraciones, 1 382 pruebas unitarias, 371 de punta a punta y cobertura del
  66,3 %); nace `docs/dueno/actas/`, con el acta de tu revisión del 22-oct
  esperando tu firma.
- **La suite SQL completa** (87 archivos) encontró una prueba que seguía con
  la regla vieja del 10 % de servicio (F-224). Se arregló la prueba, no el
  código: 87 de 87. Lección 17: después de cambiar una regla, la suite
  completa.
- **Escritos en borrador** (en `herramientas-claude/tesis/final/`): el
  capítulo 6, las secciones 7.2 a 7.5, las conclusiones, el trabajo futuro,
  el resumen, las referencias (29, todas verificadas), los anexos (12, salen
  solos de los documentos del repositorio) y los capítulos 1 a 5 con las
  cifras al día. La 7.1 espera las figuras de arquitectura.
- **Las figuras** las están haciendo dos agentes: la arquitectura (C4 nivel 3,
  el modelo de datos desde la base real, los estados del pedido y dos
  secuencias) y el proceso (casos de uso por módulo, el Gantt, los commits
  por día, la pirámide de pruebas, el flujo de la CI y los defectos por
  iteración).
- **Una prueba del ensamblado a Word salió bien:** 24 secciones de la
  plantilla, 30 tablas con su rótulo; faltan las figuras nuevas.

### Mediodía (11:15–12:15) · Finanzas, la nómina y tus tres decisiones

- **Finanzas, sin que tuvieras que decidir nada:**
  - la meta del mes ya no se infla cuando la renta cae el día 5;
  - el punto de equilibrio en platos usa el precio sin IVA (en el caso de
    prueba, 53 platos y no 46) y cuenta las pérdidas;
  - la proyección ya no suma el 10 % de servicio;
  - una reserva cuenta el día de la reserva en todas las pantallas.
- **Nómina:**
  - la tabla del impuesto a la renta 2026 es la oficial del SRI (una base de
    50 000 paga 5 821,25, no 5 822,50);
  - una jornada parcial es de hasta 36 horas;
  - el manual de Contabilidad explica qué pagos anota el contador.
- **Tus decisiones:**
  - la meta dice «30 % sobre tus costos (te queda el 23 %)»;
  - los sueldos viven solo en RRHH: Finanzas suma la nómina, la depreciación
    y, aparte, los anticipos retenidos, y Gastos avisa si cargas un sueldo;
  - los gastos van por rubro, con su próximo pago y «Lo que toca pagar este
    mes».
- **La segunda revisión independiente de los anticipos** encontró 5 cosas,
  ya cerradas. Lo principal: un anticipo devuelto ya no se puede volver a
  usar, y las reservas cerradas con saldo las ve también quien cobra.
- **Esperan al contador o al abogado:** F-200 a F-205 y F-215. Las preguntas
  están en el informe del 25-oct, §6.
- Todo está en tu base local, sin publicar. **Sigue la tesis**: primero la
  planifico con Fable.

### Mañana (10:15–11:15) · Los avisos de seguridad de octubre y el arreglo de los anticipos

- **Los avisos que contaste en las noticias eran reales y nos alcanzaban:**
  - **Next.js** (14-oct): la web pública seguía en 16.3.8, con un aviso
    crítico (mitigado) y uno que podía tumbar el servidor.
  - **Node.js** (21-oct): 10 fallas, una de ejecución remota.
  - **Java** (21-oct) y **Python** (23-oct): confiaban en una autoridad de
    certificados comprometida (eMudhra).
  - **node-forge**, con la que se firman las facturas, sacó hoy su arreglo.
  Fuentes: nextjs.org, nodejs.org, python.org y los avisos de Oracle y
  GitHub.
- **Con tu permiso, publiqué solo el arreglo de seguridad** (PR #128). La web
  pública ya tiene Next.js 16.4.3, node-forge 1.4.2 y zod 4.6.7, y `npm audit`
  queda sin avisos (antes: 1 crítico y 2 altos). Probé inicio, menú, pedido y
  privacidad en solo lectura.
- **En tu PC:** Node.js 22.23.4 y Python 3.13.17 con pip y certificados
  nuevos. El instalador de Python no pudo cambiar su librería estándar; no
  afecta a la app y queda anotado (F-218).
- **Jenkins:** rearmado con Node 22.23.4 y sin confiar en eMudhra. Su Java
  nuevo llega cuando la imagen oficial lo publique.
- **El arreglo de los anticipos de reserva (F-187 a F-198) está cerrado:**
  - la devolución y lo retenido ya llegan a la contabilidad;
  - por transferencia sale del banco;
  - si una parte del grupo pagó y otra no llegó, se devuelve o se retiene
    solo lo de quien faltó;
  - quien pidió una devolución puede retirarla, y se ve cómo se pagó el
    anticipo;
  - el flujo de caja muestra la devolución el día que sale.

  La prueba nueva falla sin el arreglo y pasa con él, junto con las de
  reservas, finanzas y contabilidad, y las 9 pruebas de punta a punta de
  reservas. Está en tu base local, sin publicar.

## 25 de octubre de 2026 (domingo)

### Tarde (17:35–18:30) · La revisión a detalle y el cierre ordenado

- **La revisión independiente de las devoluciones de anticipos** encontró
  una falla grave mía: la devolución y lo retenido nunca llegaban a los
  libros. Encontró además 11 menores; una de ellas, que en una reserva usada
  a medias (Ana pagó, Luis no llegó) el saldo no se podía cerrar. Son F-187 a
  F-198. Su arreglo está escrito pero **sin probar**: lo dejé aparte
  (`supabase/borradores/`) para que nadie lo aplique por error. Es lo primero
  del martes.
- **La revisión a detalle que pediste** está en
  `docs/dueno/informes/revision-2026-10-25/`.
  - **La nómina:** el rol, los décimos, los fondos, la liquidación y las
    utilidades dan al centavo lo que dice la ley. Hay 6 cosas por arreglar:
    la tabla del IR 2026 con 5 valores mal copiados; las vacaciones gozadas,
    que no pagan 1/24; las cargas sin fechas; un hijo que cumple 22 a mitad
    de año; el IR de las utilidades; y las protecciones por embarazo y por
    discapacidad. Además faltan campos en las cargas y en la ficha.
  - **Finanzas:** la «meta saludable · 30 % margen» en verdad deja 23 %; un
    gasto con día de pago infla la meta al inicio del mes; los platos del
    punto de equilibrio salen de menos con IVA; y Finanzas no ve la nómina
    de RRHH.
  - **Te toca decidir** dónde viven los sueldos (recomiendo solo en RRHH),
    cómo quieres la meta y si quieres categorías en los gastos.
- **El plan completo, con todas sus tablas** (lo que hago yo, lo que haces
  tú, lo que necesito de ti, qué depende de qué y las revisiones), está en
  `docs/dueno/planes/estado-y-plan-2026-10-25.md` y en PDF en tu escritorio.
  En el escritorio también está el .txt para retomar el martes.
- Todo está en tu base local, sin publicar.

### Tarde (15:40–17:35) · La auditoría final terminó y el código del plan también

- **Las 8 partes de la auditoría final están hechas.** Las dos últimas
  (datos personales y funciones; web e infraestructura) dejaron 13 hallazgos
  más, todos cerrados (F-174 a F-186). Por ejemplo:
  - Las capturas de pago se suben a un lugar reservado y con tope: nadie
    puede llenar el almacenamiento con archivos basura.
  - A los 5 años de la salida de alguien del personal también se retira su
    cuenta del panel.
  - Las reservas salen en «Mis datos» y se borran con «Eliminar mi cuenta».
  - Un cliente frecuente que se retira, o que no vuelve, se borra.
  - Los topes de intentos ya no guardan el teléfono ni la IP en claro.
  - Abrir la ficha de un cliente pide un motivo y buscar deja huella.
  - Los scripts que escriben en la base no corren contra producción sin
    permiso.

  Informes: `docs/historial/auditoria-final-4-7-datos-y-funciones.md` y
  `docs/historial/auditoria-final-5-8-web-e-infraestructura.md`.
- **Devolver el anticipo de una reserva va en dos pasos** (B11.5, F-162).
  - Una persona pide la devolución con el motivo y la forma: efectivo o
    transferencia.
  - Otra, con permiso, la autoriza con su contraseña.
  - Con tu regla provisional, la devolución es completa hasta 48 horas
    antes. Después, o si el cliente no llega («No llegó»), el anticipo se
    queda y en los libros entra como ingreso.
  - Cada mañana el sistema anota lo cobrado de reservas de días pasados que
    no se entregó, para facturarlo, y vence los pedidos de devolución de más
    de 3 días.
  - Quedan dos preguntas: la 55 para el contador y la 56 para el abogado
    (`docs/25`).
- **La herramienta de la limpieza final está lista** (B10.3). La probé con
  datos inventados. Borra solo lo marcado:
  - los 9 pedidos de prueba a domicilio y su motorizado;
  - la semilla de demostración;
  - los nombres traducidos de los platos que no se traducen;
  - después de tus pruebas del SRI, las ventas de prueba.

  Se corre después de esas pruebas, con respaldo, un ensayo y la palabra
  LIMPIAR escrita por ti.
- **La lista para revisar los paneles de tus cuentas** (Supabase, Vercel,
  GitHub y las demás; B11.6): `docs/dueno/guias/revisar-paneles-de-cuentas.md`.
- **Hay un borrador de la evaluación de impacto de los datos del personal**
  (EIPD, `docs/47`). Antes de cargar datos reales del personal lo revisan tú,
  el contador y la persona experta en LOPDP.
- **Lo que queda del plan espera a alguien:** tus pruebas del SRI, los
  textos legales del abogado, las llaves de PayPhone, la clave de la IA y
  tu permiso para publicar.
- **Empezó la revisión a detalle que pediste:** la nómina tipo por tipo
  (fórmulas, de dónde salen los datos y los campos), después Contabilidad y
  Finanzas.
- Todo está en tu base local, sin publicar.

### Tarde (12:10–15:40) · La auditoría final: permisos, SRI y el 10 % de servicio

- **Con tus respuestas quedó hecho:** los retiros de caja se suman por turno
  (F-137), Doble y Triple llevan cada uno su receta (F-133) y la anulación
  de un pago con tarjeta la reintenta el servidor (F-140).
- **Permisos del panel (parte 6 de la auditoría):** 10 hallazgos y 3 más,
  cerrados (F-150 a F-160). Por ejemplo: el hogar es solo tuyo, cada área ve
  su bitácora, supervisar la caja es otro permiso y un permiso de una
  sucursal no abre las otras. Informe: `docs/historial/auditoria-final-6-panel.md`.
- **Facturación (parte 3):** 11 hallazgos; 9 cerrados (F-161 a F-171).
  Apagar Facturación en producción, pasar a producción, quitar la firma o
  cambiar el RUC piden tu contraseña y el código de tu app; una factura
  rechazada en producción tiene «Emitir de nuevo»; el correo de una factura
  de prueba dice que no vale. F-162 va con el cierre de reservas y F-172 se
  comprueba con tus pruebas del SRI. Informe:
  `docs/historial/auditoria-final-3-sri.md`.
- **El 10 % de servicio (F-136):** si lo enciendes en Configuración →
  Facturación, se suma solo en mesa y en reservas, sobre el precio sin IVA.
  La web lo avisa antes de pedir, la tarjeta lo muestra como «Servicio», la
  factura lo lleva como propina y en los libros queda «por distribuir al
  personal» (no es venta). Hoy está en 0: nada cambia hasta que lo
  enciendas, y antes conviene confirmarlo con el contador.
- **Al probarlo encontré y arreglé dos fallas mías:** aprobar «quitar un
  plato» lo daba por vencido, y el servicio se podía cambiar a mano por la
  API.
- Todo está en tu base local, sin publicar.

### Mañana (07:40–12:10) · «Termina todo lo del plan»: las primeras piezas

- **Tus respuestas de hoy quedaron en el plan (§10).**
  - La verificación final sobre una base nueva espera tus pruebas del SRI.
  - La clave para cifrar las cédulas va en el respaldo nocturno.
  - La personalización desde la receta queda como trabajo futuro.
  - Un cobro marcado entregado por error no se devuelve: se prepara y se entrega.
  - El 10 % de servicio, si lo enciendes, va solo en mesa.
  - Los retiros de caja se suman por turno.
  - Doble y Triple llevan cada uno su receta.
- **Un pedido cobrado y entregado ya no ofrece «Cancelar pedido»** (F-93),
  aunque vuelva a la cocina: la base igual lo rechazaba.
- **Si la base no responde, la web muestra solo el nombre y el WhatsApp**
  (DR43). Antes mostraba una copia de la dirección, el horario y los
  teléfonos que se podía quedar vieja sin que nadie lo notara.
- **Una prueba vigila los textos legales** (B11.1). Cuando cambies la
  política, falla si siguen las 4 frases que hoy son falsas («el envío no
  está incluido», «la tarjeta todavía no está disponible», «las reservas se
  confirman por WhatsApp» y «no usamos tus datos para publicidad») o si
  falta un tema nuevo: el anticipo, PayPhone, los avisos, el borrador, los
  7 años de las facturas o Canadá.

### Mañana (06:47–07:35) · B10.1: el manual del dueño

- **El manual está en `docs/dueno/manual/`:** una página por pantalla del
  panel (16, más el índice), cada una con su captura, lo que ves, lo que
  haces y qué hacer si sale un aviso. Los avisos son los que da la base,
  palabra por palabra.
- **Las capturas son de tu base local, con los datos de prueba.** Revisé
  cada una antes de guardarla: rehíce la de Órdenes, que mostraba una de tus
  reservas de prueba con nombre y teléfono, y no hice las de Negocio ni
  Pagos (tu RUC y tu cuenta). Caja, Contabilidad, Activos fijos y RRHH salen
  apagados; las rehacemos cuando los enciendas.
- **Corregí la guía de RRHH:** decía que tú podías revisar y aprobar la
  misma nómina, y la base no lo deja (F-148).
- **Arreglé algo de tu privacidad que salió al revisar el manual:** Finanzas
  → Hogar (lo que gasta tu casa cada mes) se abría para quien ve Finanzas,
  como Contabilidad. Decidiste el 23-oct que el hogar es solo tuyo; ahora la
  base lo cumple también ahí y la pestaña no se les muestra (F-149). Llega
  a producción con la próxima publicación; hasta entonces, si alguien tiene
  el rol Contabilidad en producción, puede verlo (lo revisas en Gerencia →
  Personal).
- **Te toca:** usar la app una semana solo con el manual y anotar lo que no
  se entienda; después, el cuestionario SUS (10 preguntas) contigo y con 2 o
  3 personas del personal.

### Mañana (06:40–06:46) · B10.2: el importador de recetas

- **Para cargar las recetas de los 59 platos de una vez:** llenas una hoja
  (plato, insumo, cantidad y, si quieres, el objetivo) y se importa con un
  comando. Antes de guardar, revisa todo y dice qué línea corregir; si hay una
  sola mala, no guarda nada. Te puedo sacar el archivo con lo que hay hoy para
  que no empieces de cero. La guía está en `docs/dueno/guias/recetas.md`.
- **Te toca:** las recetas reales y contar lo que hay en la cocina antes de
  encender el control de stock.

### Mañana (06:20–06:45) · B9.5: los documentos de la tesis

- **Los requisitos de tu anteproyecto quedaron atados a todo lo hecho:** cada
  una de las 176 cosas que pediste o que se construyeron tiene su requisito
  (RF o RNF) y su prueba, y una prueba automática avisa si alguna queda
  suelta. Agregué los actores (los mismos de tu Figura 8) y un glosario.
- **34 casos de prueba numerados** (CP-01 a CP-34), para mostrar al jurado
  qué se prueba, cómo y dónde.
- **El modelo de calidad completo:** las 40 partes de la norma ISO 25010, cada
  una con su medición de hoy, o con lo que falta para medirla (por ejemplo, la
  disponibilidad, que necesita el monitor externo, y el SUS con tu personal).
- **Las fallas pendientes, ordenadas por prioridad:** una sola es urgente
  (F-78, el arreglo de Next.js, que espera tu permiso para publicarse).
- **La declaración de uso de IA, al día:** dice qué IA usa la app (Claude para
  marketing y traducción, Gemini para imágenes) y que la tesis también se
  trabaja con IA, con tus decisiones y tu revisión.

### Madrugada (05:00–06:20) · B9.4: el motor del iPhone en las pruebas y la prueba de carga

- **Las pruebas ahora corren también en el motor de tu iPhone (WebKit, el de
  Safari),** con la pantalla de un iPhone 13: la portada y lo básico, el
  pedido guiado en cuatro anchos y el celular y la tableta, web y panel.
  Antes solo corrían en el motor de Chrome.
- **Encontró cinco cosas.** Una sí te toca como usuario: al cerrar una
  ventana en Safari (el menú del panel, un formulario), el cursor no volvía
  al botón que la abrió. Con el lector de pantalla del iPhone saltaba al
  principio de la página. Ya vuelve. Otra es visual y de prevención: las
  barras de desplazamiento con el estilo de la marca ahora solo salen con
  ratón; en el celular quedan las del sistema, que flotan. Las otras tres
  eran de cómo corren las pruebas en la laptop, no de la app.
- **La prueba de carga ya existe:** simula 100 pedidos de la web a la vez
  (50 personas, dos pedidos cada una) y antes 20 pedidos de a uno para medir
  cuánto tarda un pedido sin carga (el objetivo: menos de 1 segundo). Borra
  todo lo que crea. Corre en la revisión final sobre una base nueva, nunca
  sobre tu base con los datos de prueba.
- **Lighthouse (la nota de Google):** la portada, la carta y el pedido sacan
  100 en accesibilidad, buenas prácticas y SEO, medido en la laptop con el
  perfil de celular. Para llegar al 100 en el pedido cambié una cosa invisible
  en el pie (el orden de los títulos para el lector de pantalla). La de
  producción la mido cuando me des permiso.
- **Un permiso de más en la base (F-121), cerrado:** la API tenía permisos
  para vaciar tablas enteras que nunca usaba. No se podían aprovechar, pero ya
  no los tiene, y una prueba avisa si vuelven.

### Madrugada (02:45–05:00) · B9.4: el foco y los avisos de los formularios del panel

- **Los formularios del panel avisan en el campo que falla:** antes, si
  faltaba el nombre de un insumo o un teléfono no servía, solo salía un aviso
  flotante que se iba solo. Ahora el campo queda marcado, el mensaje queda
  debajo y el cursor salta ahí, como en el pedido guiado de la web. Son once
  formularios: Nuevo item, el mínimo y la cantidad del inventario, Nuevo
  gasto, Nueva compra, Negocio, Pagos, el tope de la traducción, el envío al
  motorizado, el oficio de una autoridad y el editor de platos (nombre,
  precio, variantes e ingredientes). Con el lector de pantalla se oye qué
  campo está mal y por qué.
- **La contraseña temporal del personal ya no deja escapar el foco** del
  cuadro, y Esc no lo cierra por accidente (se ve una sola vez). El editor de
  platos usa ahora la misma ventana que el resto del panel.
- **Un arreglo de paso en Gastos:** si escribías un día de pago y después
  cambiabas el gasto a «único», el día oculto seguía validándose y podía
  frenarte sin que lo vieras. Ya no.
- **Probado:** las revisiones de siempre, la de accesibilidad en los dos
  temas (también con el aviso a la vista) y las pruebas de inventario,
  compras, gastos y menú, configuración, celular y teclado, todas en verde.
  La del alta de personal corre en la base nueva de la corrida final (crea
  una cuenta).

### Madrugada (00:45–02:45) · B9.1: deuda de seguridad, bloqueos y permisos

- **El precio de un plato y de cada variante tiene que ser mayor que 0,**
  ahora también en la base (F-125: una variante con el precio como texto
  rompía el pedido).
- **La devolución que nadie decide vence sola a las 72 horas,** como
  respondiste (F-35). El historial de las tareas automáticas se purga cada
  domingo (crecía medio millón de filas al año).
- **Ajustes sensibles con contraseña, código de la app y motivo (S15):** los
  plazos de conservación, subir un tope de la IA (bajarlo no), el tope de
  consumidor final, el recargo de servicio y mover una sucursal de entidad.
- **Un pedido o una cuenta de otro negocio no existe para quien llama (F-37).**
  Hoy hay un solo negocio; importa para la plantilla que se vende a otros. En
  el camino apareció un hueco: agregar platos a la cuenta de otro negocio
  reabría su reserva cerrada. Ya no.
- **Dos personas a la vez ya no se traban:** cancelar, anular y devolver toman
  la reserva en el mismo orden que «Cobrar» (F-69), y la tarea que cancela
  los pedidos vencidos ya no choca con un pedido nuevo de un cliente (F-16a).
  Antes, en esos cruces, Postgres cortaba una de las dos operaciones. Dos
  pruebas nuevas lo hacen a propósito con dos sesiones.
- **Contabilidad ya ve Finanzas y el inventario** (DR34, primera parte, con
  tu tabla confirmada). El inventario lo ve sin poder cambiarlo. Tus compras
  del hogar solo aparecen en Finanzas, no en el inventario. Inicio, Datos
  personales y Configuración siguen siendo solo tuyos.
- **Segunda parte:** si creas un rol propio con «Editar el menú» o
  «Registrar gastos», ahora sí abre esas pantallas (la Carta y Gastos). Tu
  hogar (gastos y compras personales) sigue siendo solo tuyo: quien registra
  gastos ve solo los del local. Marketing también sigue siendo solo tuyo
  aunque exista «Ver marketing» (gasta la IA y analiza a tus clientes).
- **Dónde quedó:** rama `fase/b9-cierre` (último commit `dd37eb7`), todo en
  local; nada se subió a GitHub.
- **Sigue:** la revisión de la documentación (B9.2) y la auditoría por partes
  (B9.3).
- **La revisión del dinero (auditoría final, parte 2):** otro revisor
  independiente buscó por dónde se podía perder o descuadrar dinero y
  encontró doce cosas. La más seria: quien tenía la caja podía registrar un
  pedido como «ya devuelto» o «ya cobrado» sin decir cómo se pagó, y la caja
  no lo esperaba. Ya no. También: la forma de pago de un pedido cobrado ya no
  se cambia (si se registró mal, se revierte el cobro y se cobra de nuevo),
  el anticipo de una reserva ya no pide de más si una cuenta se cobró en el
  local, y una reserva para otro día ya no traba el cierre del turno. Cinco
  quedaron para más adelante, cada una con su lugar en el plan; una te toca:
  **no subas el recargo de servicio de la factura** hasta que el pedido lo
  sume (hoy está en 0 y así debe quedar).
- **Los cinco ajustes visuales que aprobaste (DR30) ya están, en local:** el
  dorado del tema claro un poco más oscuro, los textos de apoyo un poco más
  legibles, los enlaces dentro de un texto con un subrayado dorado fino,
  «Privacidad» y «Términos» del pie más fáciles de tocar, y el título de la
  portada visible desde el primer instante (los adornos siguen animados).
  Subí además los grises más suaves que quedaban, que no se leían bien ni en
  el tema oscuro. Con eso la web y el panel pasan la revisión de
  accesibilidad (WCAG 2.2 AA) en los dos temas, sin excepciones. Míralos
  cuando abras la app en local.
- **Cifrar las cédulas (DR40) quedó diseñado, no hecho:** toca la factura que
  lee el SRI, así que va después de tus pruebas del SRI. Antes necesito una
  respuesta tuya (Q-B9.2b): sin la clave, las cédulas cifradas no se
  recuperan. ¿Está bien que su copia viaje en el respaldo nocturno, protegida
  con tu llave del respaldo? ¿Quieres además una copia impresa?
- **Espera tu respuesta:** lo mismo de la madrugada (tus pruebas del SRI,
  F-78, Q-B6.10 y B7.7), más: Q-B9.2b, revocar el token del bot de Telegram
  y los datos de DR43 (razón social, RUC, correo de privacidad y año de
  apertura).

### Madrugada (00:00–01:30) · Las imágenes con IA y la limpieza de archivos

- **B8.6 · Imágenes con IA:** en una propuesta aprobada, «Pedir imagen» por
  cada escena del guion. Google la genera a partir de **la foto real del
  plato** (la que está en la carta) y del prompt, con reglas fijas que nadie
  puede quitar. Cada imagen trae la casilla «El plato se ve igual al real» y
  «Descartar» con motivo; para marcar la propuesta publicada hacen falta las
  dos cosas y la etiqueta «Hecho con IA», que la base agrega al final del
  texto. Gasta del tope semanal de las imágenes (0,50 USD), aparte de Claude.
  Sin tu clave de Google, en local sale una imagen de prueba.
- **B8.7 · El video por la API queda para después del piloto,** como
  respondiste (13a). Además, la documentación de Google no deja claro cómo
  esperar un video largo, y sin la clave no se puede medir. Configuración → IA
  lo dice junto al modo del video. Por ahora, el video se hace con «Copiar
  prompt».
- **B8.8 · La limpieza diaria borra las imágenes vencidas** (las descartadas a
  los 7 días, las demás a los 90; la fila queda). Al sumarlas encontré una
  falla vieja (F-124): la limpieza no se despertaba por los documentos de los
  activos ni por los oficios de autoridad. En tu base local había 4 oficios
  esperando. Ya está arreglada.
- **Guía nueva:** `docs/dueno/guias/marketing-con-ia.md` (las claves y los
  topes, la semana, los guiones y las imágenes).
- **Dónde quedó:** rama `fase/b8-ia` (commits `61bdf65` y `22bf3be`), todo en
  local; nada se subió a GitHub.
- **Espera tu respuesta:** (1) ¿terminaste tus pruebas del SRI desde tu PC?
  La corrida final de pruebas sobre una base nueva borra y restaura la base
  local, con tu firma (Q-B3.3). (2) Permiso para publicar el arreglo de
  seguridad de Next.js (F-78). (3) ¿Se devuelve un cobro marcado «entregado»
  por error? (Q-B6.10). (4) Tu clave de la IA y permiso de producción para
  traducir el panel (B7.7).

## 24 de octubre de 2026 (sábado)

### Noche (21:30–23:45) · La IA de marketing: historial, edición, prompts y Configuración → IA

- **B8.2 · Nada se borra:** al rehacer la semana, lo que no decidiste queda en
  el historial; lo que la rúbrica rechazó se guarda con su motivo, y cada
  propuesta guarda de qué paso y de qué llamada salió.
- **B8.3 · El panel de Contenido:** «Editar» la propuesta y su guion, «Ver
  versiones» (qué escribió la IA y qué cambiaste tú), «Marcar enviada»,
  «Copiar prompt» y, plegadas, las rechazadas y las reemplazadas.
- **B8.4 · El guion trae tres prompts de imagen y uno de video,** con las
  reglas fijas que agrega el código.
- **B8.5 · Configuración → IA:** las claves de Anthropic y de Google (salieron
  de Integraciones), los topes de cada uno (las imágenes y el video aparte de
  Claude) y el gasto en seis montos con los últimos frenos.
- **Jenkins para DevOps:** quedó en el repositorio (`ci/jenkins/`, commit
  `60ccd7b`), solo lee el repositorio y no despliega.

### Mañana (08:00–10:00) · Jenkins para la materia de DevOps

- Montamos Jenkins en Docker en la laptop para las dos actividades de DevOps;
  cinco corridas con la evidencia en el escritorio («Evidencias Jenkins - El
  Ojo del Amo (24-oct-2026)»). El token del bot de Telegram quedó a la vista
  en el chat: **revócalo** en @BotFather.

### Madrugada (00:00–06:30) · La traducción terminada (salvo la corrida real) y empieza la IA de marketing

- **El panel entero sin textos fijos (B7.6):** 191 textos que estaban en
  español dentro del código pasaron a los archivos de idiomas; con el panel
  en inglés ya no queda nada en español. Los otros cinco idiomas se completan
  solos (`npm run i18n:completar`) y quedan marcados para revisarlos.
- **Los 12 alérgenos, probados en los 7 idiomas** en la carta, desde el
  editor del plato.
- **Los errores del panel salen en el idioma de la página** (F-107).
- **Las pruebas automáticas ya no dependen de tu carta sembrada** (F-105).
  Una lección mía: corrí la suite completa sobre tu base sembrada y dejó
  restos; los limpié y quedó la regla de no volver a hacerlo (F-106).
- **Dos revisiones adversarias de la traducción** (el código y la base):
  ninguna falla alta; seis medias y varias bajas, todas arregladas (F-108 a
  F-120). Las que te tocan a ti: los scripts de traducción cerraban tu sesión
  en todos tus equipos (F-110), y un plato escrito en un idioma que la carta
  no maneja (japonés, ruso) perdía lo que escribiste (F-114).
- **B8.1 · Gemini (Google) para imágenes y video:** antes de programar leí la
  documentación oficial y cambió casi todo lo que el plan suponía. Imagen y
  Veo ya no existen; ahora son `gemini-nano-banana-2.1` (≈ 0,034 USD por
  imagen) y `gemini-omni-1.1-flash` (≈ 0,80 USD por un video de 8 s). Para tu
  cuenta de Google: prepago sin recarga automática (es el tope duro) y el tope
  del proyecto en 7 USD. Detalle en `docs/16` §8.
- **Dónde quedó:** rama `fase/b8-ia` (commit `705fb89`), todo en local; nada
  se subió a GitHub. Sigue B8.2, el historial de propuestas de la IA.
- **Espera tu respuesta:** (1) ¿terminaste tus pruebas del SRI desde tu PC?
  (para la corrida final de pruebas, Q-B3.3); (2) permiso para publicar el
  arreglo de seguridad de Next.js (F-78); (3) ¿se devuelve un cobro marcado
  «entregado» por error? (Q-B6.10); (4) para traducir el panel a los cinco
  idiomas, tu clave de la IA y permiso de producción (B7.7, ≈ 0,20 USD).
- **Para retomar:** «El Ojo del Amo - Para retomar (24 de octubre de
  2026).txt», en el escritorio.

## 23 de octubre de 2026 (viernes)

### Tarde y noche (14:00–22:30) · El pulido completo (B6) y la traducción en el servidor (B7)

- **B6 · El pulido, completo** (rama `fase/b6-pulido`, sin publicar): la
  captura de la transferencia se puede subir después, con plazo, y sin ella
  el pedido no pasa a la cocina; los términos se aceptan una sola vez,
  también sin cuenta; las alergias guardadas en la cuenta, listas pero
  apagadas; el panel probado en el celular en seis anchos; volver a la cocina
  con motivo y «No retirado»; en las reservas, cambiar la fecha, juntar y
  cancelar cuentas, y el flujo de caja con anticipos. La revisión encontró
  una falla alta (F-100: el stock de una reserva al mezclar cuentas), ya
  arreglada.
- **B7 · La carta se traduce sola en el servidor** (rama
  `fase/b7-traduccion`, sin publicar): la cola nace apagada, con su propio
  tope de 0,50 USD al mes y el modelo barato (Haiku). Si escribes un plato en
  otro idioma, queda en español y lo tuyo como traducción. Las opciones de
  cada plato y el «nombre común» también se traducen. En Configuración →
  Idiomas, la tarjeta «Traducción en el servidor» la enciende y muestra la
  cola y el gasto.

### Mediodía (11:30–12:45) · B3.2, el arreglo de Next.js, B4 y B5

- **Las traducciones del pedido guiado (B3.2):** los 141 textos nuevos
  estaban sin revisar en los 5 idiomas, con errores graves («La carta» como
  «La lettre», las alergias mal dichas). Revisé los 705 y quedó un revisor
  automático (F-76).
- **Next.js 16.4.3 (F-78):** producción usa una versión con avisos de
  seguridad publicados el 22-oct. El arreglo está listo y probado en su rama;
  **espera tu permiso para publicarlo** (es producción).
- **B4 · La evidencia para la tesis:** cada corrida de pruebas queda guardada
  en el proyecto, se mide la cobertura, la app tiene `/api/health` para medir
  la disponibilidad, y están la estrategia de pruebas, el modelo de calidad y
  los requisitos con la numeración del anteproyecto (`docs/43` a `docs/45`).
- **B5 · Los datos de prueba por módulo (lo que pediste):** el sembrador
  llena tu base local con tres meses de operación con fechas reales, del
  ticket a los activos fijos, y se borra dejando todo como estaba. Para
  recorrerlo: `docs/dueno/guias/recorrido-con-datos-de-prueba.md`.
- **Encontró una falla real (F-79):** en Contabilidad, ningún mes con el
  movimiento de un mes de verdad se podía cerrar (el cierre revisaba solo 150
  cosas por vez y un mes tiene unas 500). Ya está arreglada; en producción la
  contabilidad todavía no se usaba, así que no afectó a nadie.
- **Tu base local ya tiene los tres meses sembrados** (del 24-jul al 22-oct).
  Para verlos, enciende en Configuración → Módulos: Caja, Envíos,
  Contabilidad y Activos fijos. Antes la respaldé
  (`herramientas-claude/respaldos-local/2026-10-23-1232`).
- **Limpié restos de pruebas automáticas (F-80):** 7 turnos de caja y un
  pedido «Prueba e2e» del 22-oct descuadraban la Caja de octubre en los
  libros. Tus pedidos de prueba de reservas siguen ahí.
- **Nada está en producción.**

### Mañana (09:40–11:30) · Empezó el plan de cierre: B2 y B1

- **El plan de cierre** (lo pediste anoche y hoy dijiste «síguelo con todo»):
  `docs/dueno/planes/plan-cierre-2026-10-23.md`. Son 12 bloques; calculo
  unas 3 semanas de mi trabajo, más tus revisiones antes de cada una de
  las 6 publicaciones y lo que tarden el contador y el abogado. Tomé como
  respuestas las recomendadas de su §10; si alguna no te cuadra, me dices
  antes de publicar. Producción sigue igual: solo a limpio y con tu permiso.
- **Pregunta abierta:** ¿ya terminaste tus pruebas de facturas del SRI desde
  tu PC? Hasta que me digas, tu firma sigue en la copia local y la corrida
  completa de pruebas espera (la firma se borra antes, como acordamos).
- **B2 · Las pruebas automáticas entran con `pruebas@local.test`.** Tu cuenta
  (`admin@local.test`, con tu app autenticadora) ya no se usa ni se toca, y
  las tres pruebas que registran o quitan apps se saltan con ella.
- **B1 · El 3D de los platos servidos.** Cargué en tu base local, por el
  panel, el Corte de Brazo y Pierna, el Seco de Chivo y la Parrillada de
  pollo. Lo que agregas con «Agrégale» (arroz, chorizo, papas…) ahora
  aparece en el plato; antes caía en el centro (F-74 y F-75). Al subir un
  modelo, el panel avisa si le faltan partes o pesa mucho.
- **Para GPT, si haces otra tanda:** en el corte y en la parrillada, la
  «ranura 2» está encima de las papas, así que lo agregado las tapa. Es del
  modelo, no de la app.
- **Para liberar memoria** cerré WhatsApp, Vincular al teléfono, las
  utilidades HP/Omen, Widgets, WPS, Duet y ExpressVPN (tu regla del 14-oct).
  ChatGPT y tus otras ventanas no las toqué.
- **Nada está en producción.** Todo sigue en la rama `fase/pedido-guiado`.

## 22 de octubre de 2026 (jueves)

### Mediodía (11:30–13:30) · Lo que pediste al revisar

- **Dividir la cuenta al llegar.** En la reserva del panel ahora se puede:
  - **«Agregar cuenta»**, hasta 20;
  - **cambiarle el nombre a una cuenta** con el lápiz;
  - **pasar un plato o algunas porciones a otra cuenta** con el botón ⇄.

  Lo que el anticipo ya pagó va con el plato. Ninguna cuenta se queda sin
  platos, y las dos cuentas tienen que estar en la misma etapa de la cocina.
- **Las reservas en Órdenes** tienen borde dorado y titilan recién a su hora.
- **A domicilio, el local más cercano.** Cada local tiene su punto en el
  mapa (Gerencia → Sucursales). El domicilio de la web lo lleva el local
  abierto más cercano, la tarifa se mide desde él y el mapa dice qué local
  lo lleva. Para retirar, comer en el local o reservar, la web ya preguntaba
  el local cuando hay dos o más.
- **El régimen:** cambiarlo pide tu clave y el código de una app
  autenticadora registrada hace más de 24 horas. Lo puse directo en tu base
  local. Tu app se queda; mañana desde las 11:37 puedes probarlo.
- **Las pruebas automáticas** ahora entran con otro dueño de prueba
  (`pruebas@local.test`, sin app). Además, ya dejan todo como estaba: la
  foto del rack (F-72) y los módulos que encendiste (F-73).
- **Nada está en producción.** Todo queda en la rama `fase/pedido-guiado`.

### Mañana (10:30–11:30) · Empezaste a revisar el pedido guiado en tu PC

- **La app local se había cerrado sola:** la PC se quedó sin memoria y Claude
  Code cerró el servidor. La volví a abrir en `http://localhost:3000`.
- **El comprobante no se subía** («El comprobante no tiene una dirección
  válida»). Era solo de la copia local: la base esperaba la dirección de las
  fotos de producción. Lo ajusté solo en tu PC y ya funcionó (F-71 en
  `docs/41`). Producción no cambia.
- **La barra de estado de Claude Code:** muestra la rama, el contexto, la
  hora, los tokens y el modelo en todas tus sesiones, y se actualiza cada 10
  minutos.
- **Facturas con el SRI de pruebas desde tu PC:** elegiste probarlas así. Tu
  PC ahora puede mandar al ambiente de pruebas del SRI, nunca al de
  producción. Los correos siguen cayendo en un buzón que solo existe en tu
  PC. Tú escribes tus datos de emisor y subes tu firma en el panel local; al
  terminar, borramos la firma de la copia local.

### Madrugada (04:00) · Todo el pedido guiado terminado y revisado en local (A, B y C)

- **La revisión completa (`ci:local`) pasó:** las 36 pruebas de la base,
  las 2372 verificaciones del esquema y 230 de 231 pruebas en el navegador.
  La que faltaba (la pantalla de Órdenes pesaba 1 kB de más) ya está
  arreglada y probada.
- **Nada está en producción.** Todo queda guardado en la rama
  `fase/pedido-guiado` para publicarlo «a limpio» cuando tú digas.
- **Para verlo:** la app quedó abierta en `http://localhost:3000` (con el
  mapa y la personalización encendidos).
  - **La web:** entra a `/pedido`, elige «Reserva», separa las cuentas y
    paga la mitad (sube cualquier imagen como comprobante).
  - **El panel:** entra con el dueño de prueba, ve a Órdenes y mira la
    pestaña «Reservas» titilar. Abre la reserva, verifica la transferencia,
    agrega platos y cobra una cuenta. Prueba también «Nueva orden» con una
    reserva por teléfono.
- **El 3D de GPT:** la primera tanda se ve tosca (el pan de arriba salió
  roto y las piezas, planas). No la puse en la web. Las vistas previas están
  en `WORK SPACE\OjoDelAmo\modelos-3d\primera-tanda` (`vista_previa_kit.png`
  y `vista_previa_hamburguesa.png`). Mientras tanto, la pantalla del plato
  usa la hamburguesa en capas 2D. Decide tú: pedirle a GPT una segunda
  tanda (te escribo qué corregir) o dejar el 2D.

### Madrugada (03:30) · «Nueva orden» guiada (C) y la revisión de las reservas (B-4)

- **«Nueva orden» del panel ahora va por pasos, como la web:** el tipo, los
  datos (nombre; teléfono opcional; la mesa, la dirección con el mapa o el
  día de la reserva), las cuentas (en una reserva), la carta con el buscador
  de siempre y la pantalla grande del plato (opciones, ingredientes,
  «Agrégale» y alergias), el pedido y el cobro.
  - Una orden se guarda sin cobrar (va a la cocina) o se cobra en el momento.
  - **La reserva por teléfono:** con sus cuentas, el anticipo (todo, la mitad
    o todavía nada), si ya pagó y cómo. Al guardarla se abre su detalle en
    «Reservas».
- **Una revisión aparte (otro «revisor» que busca fallas a propósito)
  encontró 13 detalles en las reservas, ya corregidos.** Los más
  importantes:
  - las alergias del grupo se perdían si la primera cuenta no tenía platos:
    ahora van en la comanda de cada cuenta;
  - cancelar una cuenta antes de verificar la transferencia dejaba dinero
    sin dueño: ahora esa cuenta se resuelve desde la reserva;
  - cancelar una reserva ya no rechaza sola una transferencia: primero
    alguien la verifica o la rechaza mirando el banco;
  - si el anticipo pagó toda la cuenta, la factura dice transferencia (no
    lo que se marcó al cobrar);
  - pasado el plazo legal, los datos personales de las reservas también se
    borran (LOPDP).
- **Probado:** las pruebas de la base (36 grupos), las de la web y del
  panel en el navegador, y celular, tableta y PC.
- **Sigue:** una corrida completa de todas las pruebas juntas y dejarte la
  app abierta en local para que la veas.

### Madrugada (02:45) · Las reservas en el panel (B-3)

- **En Órdenes hay una pestaña nueva, «Reservas»:** titila (y dice
  cuántas) mientras haya una reserva que nadie del personal abrió. En el
  celular titila el selector de pestañas.
- **La lista** va de la reserva más próxima a la más lejana; la nueva dice
  «Nueva». Al abrirla deja de titilar para todos.
- **Al abrir una reserva se ve:**
  - cada cuenta con sus platos, el total, lo que ya pagó el anticipo y lo
    que falta cobrar;
  - «Abrir la cuenta» lleva a la tarjeta de siempre para cobrarla (el
    cuadro «Cobrar» dice cuánto pagó el anticipo y cuánto falta);
  - «Agregar platos» para lo que pidan en el local (con la opción del
    plato, por ejemplo papas fritas o cocinadas);
  - «Pagos de la reserva»: verificar o rechazar (con el motivo) la
    transferencia, ver su comprobante y registrar lo que paguen en el
    local;
  - «Cancelar la reserva», con el motivo y tu contraseña, como cancelar un
    pedido. Si ya hay anticipo verificado, primero se devuelve.
- **Un ajuste en la base:** cada cuenta nace sin forma de pago; se elige al
  cobrarla en el local (antes salía «Verificar pago» en vez de «Cobrar»).
- **Probado en el navegador** de punta a punta y en celular chico, iPhone,
  tableta y PC: nada se sale de su recuadro.
- **Sigue:** la revisión completa de B y la parte C («Nueva orden» del
  panel con el pedido guiado y la reserva por teléfono).

### Madrugada (02:25) · Las reservas por cuentas en la web (B-2)

- **En `/pedido`, la reserva ahora pregunta «¿Cómo pagarán al final?»:**
  una sola cuenta o cuentas separadas (de 2 a 8, cada una con su nombre; la
  primera ya trae el nombre de quien reserva).
- **En la carta aparece «Pidiendo para»:** se toca el nombre de una cuenta
  y lo que se agrega va a esa cuenta. «Tu pedido» muestra los platos de cada
  cuenta con su subtotal (y «Todavía sin platos» si una está vacía).
- **El paso «¿Cuánto pagas hoy?»:** todo o la mitad, por transferencia. Al
  confirmar se ve lo que se paga hoy y lo que queda para el local.
- **Con cuentas separadas no se piden datos de factura en la web:** cada
  cuenta da los suyos al pagar en el local.
- **El seguimiento de cada cuenta** dice de quién es, cuántas cuentas tiene
  la reserva, cómo va el anticipo (en verificación, verificado o rechazado),
  lo que ya se pagó y lo que falta.
- **Idiomas:** los textos nuevos están en los 7 idiomas, revisados a mano
  (la traducción automática había dejado frases raras).
- **Probado en el navegador:** una reserva de tres cuentas (una vacía) con
  la mitad de anticipo entra completa y la base guarda todo bien.
- **Sigue:** el panel (la pestaña «Reservas» que titila, los pagos de la
  reserva y cobrar cada cuenta).

### Madrugada (01:55) · Las reservas por cuentas: la base, lista y probada (B-1)

- **Cada cuenta de una reserva es un pedido propio:** la cocina, el cobro,
  la factura y la caja funcionan como siempre para cada una (de 1 a 8
  cuentas, cada una con su nombre).
- **El anticipo («Pagos de la reserva»):** la web paga todo o la mitad por
  transferencia con su comprobante; en el local se puede registrar lo
  pagado (todo, la mitad o nada, y cómo). Cuando se verifica, lo pagado
  queda repartido en los platos pedidos al reservar.
- **Al cobrar una cuenta** se cobra solo lo que falta. La caja, la
  contabilidad y la factura saben que una parte ya entró con el anticipo:
  la factura sale con dos formas de pago (la del anticipo y la de ahora).
- **Reglas de cuidado:**
  - no se cobra una cuenta mientras haya una transferencia por verificar
    (así nadie paga dos veces);
  - una cuenta con anticipo no se cancela ni se devuelve suelta: se resuelve
    desde la reserva;
  - la reserva se cierra sola cuando todas las cuentas pagaron.
- **La reserva de la web sin ningún pago** se cancela sola 24 horas antes
  (provisional, como propuse). Si tiene un comprobante por verificar, no se
  toca.
- **Probado:** 7 grupos de pruebas nuevos y las 36 pruebas de la base, en
  verde.
- **Sigue:** la web (los pasos «Cuentas» y «Anticipo») y el panel (la
  pestaña «Reservas» que titila).

### Madrugada (01:35) · El pedido guiado ya está en /pedido y pasó todas las pruebas (A-4)

- **El pedido guiado reemplazó al de antes:** `http://localhost:3000/pedido`
  ya es el paso a paso. Se quitó el flujo viejo.
- **La revisión completa (`ci:local`):** 215 pruebas automáticas en verde y
  4 en rojo, que ya están arregladas:
  - la página de pedir pesaba un poco más de lo permitido: ahora cada paso
    se carga cuando llegas a él y pesa lo mismo que antes;
  - en Configuración → Operación había dos botones «Guardar cambios»: el de
    las reservas ahora dice «Guardar reservas»;
  - dos pruebas de los avisos con el teléfono bloqueado (6.9) estaban mal
    armadas; ahora pasan.
- **Encontré y arreglé un detalle que también estaba en la web de hoy:** si
  todavía no aceptabas el aviso de bienvenida, ese aviso tapaba el botón
  «Agregar al pedido» del plato en tableta y PC.
- **Sigue la parte B:** las reservas por cuentas, con el anticipo («Pagos
  de la reserva»).

### Madrugada (00:15) · La base y el panel del pedido guiado, listos en local (A-2 y A-3)

- **La web ya manda todo bien a la base:**
  - lo de «Agrégale» queda unido a su plato: en la cocina sale
    «+ 2 × Aguacate» debajo de la hamburguesa;
  - las alergias quedan en cada plato y la cocina las ve resaltadas;
  - si hay más de un local, la persona elige dónde (con uno solo, no
    pregunta);
  - las mesas salen del local (Matriz: 9).
- **Los especiales para reservas:**
  - la parrillada de pollo ya está en la carta: papas cocinadas o fritas,
    $4,50, con el título «Papas»;
  - sale primero solo en reservas desde 20 personas; en la carta normal no
    aparece;
  - el 20 se cambia en Configuración → Operación → «Reservas».
- **En el panel:**
  - Menú: en cada categoría, «Sale en Agrégale» y «Solo para reservas
    grandes»; en el plato, «Título de las opciones» y «También en la carta
    normal»;
  - Gerencia → Sucursales: «Mesas» y «Recibe pedidos de la web» (la
    principal, siempre);
  - de paso arreglé el editor del plato, que mostraba todo alineado a la
    derecha.
- **En la carta**, cuando las opciones cuestan lo mismo ya no dice «desde».
- **Probado:**
  - los 6 grupos de pruebas de la base;
  - las 1.126 pruebas unitarias;
  - el recorrido en teléfono chico, iPhone, tableta y PC: un pedido en la
    mesa con aguacate y alergia, y una reserva de 20 con la parrillada.

  Todo llega bien a la base y nada se sale de su recuadro. Los pedidos y
  comprobantes de prueba se borraron.
- **Sigue (A-4):** pasar el pedido guiado a `/pedido` y rehacer las pruebas
  automáticas que lo recorren.

## 21 de octubre de 2026 (miércoles)

### Noche (23:30) · El pedido guiado ya funciona en local (pieza A-1)

- **Dónde verlo:** con la app local abierta, entra a
  `http://localhost:3000/pedido-guiado`. Mientras lo terminamos vive en esa
  dirección; `/pedido` sigue con el flujo de siempre hasta que lo cambie (A-4).
- **Qué tiene:**
  - los 4 caminos paso a paso;
  - la carta como quiosco;
  - el plato en grande, con las capas que se separan;
  - los ingredientes con − y +;
  - «Agrégale» y las alergias por plato con su permiso;
  - el repaso;
  - el pago;
  - el comprobante (más de 50 USD pide tus datos);
  - la confirmación;
  - el pedido no se pierde si recargas.
- **Probado** con un navegador automático en teléfono pequeño, iPhone,
  tableta y PC: ningún texto se sale de su recuadro y el pedido llega al
  seguimiento. Los pedidos de prueba se borraron.
- **De paso, en todo el sitio:** en tableta (768 px) el menú de arriba no
  cabía y el botón «Ordenar» se cortaba. Ahora hasta 1024 px se usa el menú
  de tres rayas.
- **Tus fotos** ya están en la carta local (5 platos).
- **El kit 3D de GPT** (primera tanda) cumple la ficha: las 19 piezas con su
  nombre exacto, tamaño real y origen en la base, y pesa 513 KB. No trae
  texturas, solo colores. Lo guardé en `WORK SPACE\OjoDelAmo\modelos-3d` y
  lo conecto al visor nuevo después de la parte A.
- **Sigue (parte A-2):** la base aprende «Agrégale» unido al plato, las
  alergias por plato, mesas por sucursal, elegir el local y los especiales
  para reservas.

### Tarde (16:12) · Avisos con el teléfono bloqueado, listos y apagados (6.9)

- **Qué hace:** si lo enciendes, el teléfono del cliente avisa cada cambio
  del pedido aunque esté bloqueado. En iPhone, con la web agregada a la
  pantalla de inicio.
- **Cómo se enciende:** Configuración → Avisos (correo de privacidad,
  «Preparar los avisos» y el interruptor). La guía nueva lo explica:
  `docs/dueno/guias/avisos-con-el-telefono-bloqueado.md`.
- **Está apagado** hasta que la política nueva lo cuente.
- **Sin servicios de pago ni librerías nuevas:** el cifrado sigue el
  estándar y lo probé contra su ejemplo oficial, byte a byte.

### Tarde (15:41) · La semana sin publicaciones ya no dice «fallida» (F-03)

- **Lo que viste el lunes 19:** la tarea semanal de IA quedó «fallida»
  aunque no hubo error. Esa semana no había publicaciones registradas, así
  que la IA no se usó y no se gastó nada.
- **Ahora:** esa semana queda **«Sin publicaciones»**, el correo lo dice así
  y Marketing → Contenido no lo muestra como un freno.
- La semana del 19 quedó corregida.

### Tarde (15:14) · Los datos de quien salió se anonimizan, no se borran (8.2)

- **Nada se borra** (R6): cada mes, al vencer cada plazo, se quitan los
  datos que identifican a la persona y quedan los montos y las fechas.
  - A los 3 años de la salida, lo de salud.
  - A los 5, la ficha: queda «Persona anonimizada» y ya no se edita.
  - A los 7, el nombre y la cédula de los roles, la liquidación y las
    utilidades.
- **Un juicio lo detiene:** si un documento de la persona está retenido,
  no se toca nada suyo.
- **Dónde verlo:** Configuración → Datos dice cuánto se anonimizó en RRHH.
  La guía de RRHH lo explica en el punto 2.4.

### Tarde (14:38) · La tarjeta en línea, completa y apagada (3b.3)

- **Devolver un pago con tarjeta en línea** va por la devolución en dos
  pasos, como cualquier otra (R3).
  - Al autorizarla, el sistema anula el cobro en PayPhone y el dinero vuelve
    a la tarjeta del cliente.
  - PayPhone solo anula **el total y el mismo día** (hasta las 23:59). Si es
    una parte, o de otro día, el panel te dice que lo devuelvas por
    transferencia.
- **La factura** dice si el cliente pagó con tarjeta de crédito o de débito.
- **El bloque 3b quedó completo y apagado.** Para prenderlo faltan tus
  claves de PayPhone, el dominio propio y la política nueva.

### Tarde (14:30) · La tarjeta en línea, segunda parte (3b.2)

- **La primera parte (la base y el servidor) ya está en producción** (PR #126).
- **Ahora, la pantalla:** con tus claves y el interruptor prendido, el
  cliente ve «Tarjeta en línea» al pagar un domicilio o un para llevar.
  1. Confirma el pedido y la web lo lleva a la página de PayPhone.
  2. Paga ahí (nunca escribe su tarjeta en nuestra web).
  3. Vuelve a su pedido, que ya dice «Pago confirmado».
- **Si cierra PayPhone sin pagar,** su pedido muestra «Pagar con tarjeta»
  para intentarlo otra vez desde el mismo teléfono. A los 20 minutos sin
  pago, se anula solo.
- **En el panel:**
  - Configuración → Integraciones: la tarjeta de PayPhone (token y Store ID).
  - Configuración → Pagos: el interruptor «Tarjeta en línea (PayPhone)».
  - La tarjeta del pedido dice «en línea (PayPhone)».
- **Sigue apagada:** para prenderla faltan tus claves de PayPhone, el
  dominio propio y la política nueva. Queda la tercera parte (3b.3): anular
  el cobro el mismo día desde la devolución en dos pasos, y la factura.

### Tarde (13:55) · La tarjeta en línea, primera parte (3b.1)

- **El seguimiento suena** (6.7 y 6.8) y **tu guía de RRHH y Contabilidad**
  (6.10) ya están en producción (PR #125).
- **La tarjeta en línea con PayPhone, apagada:** quedó hecha la parte de la
  base y del servidor.
  - El cliente paga en la página de PayPhone. A PayPhone solo van el monto y
    un número del pedido que no dice nada (ni nombre ni cédula).
  - El pedido queda «pagado» solo cuando el sistema lo confirma con
    PayPhone. Si el monto no cuadra o el pedido se canceló mientras pagaba,
    el pago se anula solo.
  - Un pedido con tarjeta en línea que no se paga en 20 minutos se anula
    solo.
- **Lo probé con un PayPhone simulado,** de punta a punta: tus claves, el
  interruptor, el pedido, el pago y el seguimiento.
- **Para encenderla** faltan tus claves de PayPhone, el dominio propio (DR2)
  y la política nueva (9.1 y 9.2). Siguen la pantalla de pago de la web y el
  interruptor del panel (3b.2).

### Tarde (13:31) · El seguimiento del pedido suena (6.7 y 6.8)

- **Cómo lo pruebas:**
  1. Haz un pedido de prueba y abre su página de seguimiento en tu iPhone.
  2. Toca **«Activar sonido»**: suena un tono de prueba.
  3. Cambia el estado del pedido desde Órdenes, en la PC: el teléfono toca
     el tono de ese estado y una voz lo dice.
- **El navegador solo deja sonar después de un toque.** Si el cliente vuelve
  a la página, el primer toque en cualquier parte reactiva el sonido.
- **En Configuración → Avisos** eliges el tono de cada estado (Campana,
  Doble toque, Subida, Fiesta, Bajada, Suave o Sin sonido), lo pruebas con
  «Probar» y decides si la voz habla.
- **Con la pantalla bloqueada no suena:** eso es la fila 6.9 (notificaciones
  de la web instalada), que se enciende con la política nueva.

### Tarde (13:01) · Deuda técnica, primera parte (8.2)

- **Gastos y compras anulados (#122) y la nota de crédito parcial (#123) ya
  están en producción.**
- **Los alérgenos de un plato, de una sola vez (F-54).**
  - Antes, al guardar un plato, sus alérgenos se borraban y se volvían a
    escribir en dos pasos. Si se cortaba la red justo en medio, el plato
    quedaba **sin alérgenos** en la carta: un riesgo para un cliente
    alérgico.
  - Ahora van en un solo paso: si algo falla, quedan los de antes.
  - En **Gerencia → Auditoría** ves quién los cambió, con el antes y el
    después (por ejemplo, «Gluten, Huevo → Gluten»).
- **Todo pedido tiene sucursal:** si un pedido llega sin ella, la base pone
  la principal. Termina lo que empezó G02.
- **La web pública carga menos:** cada página mandaba al teléfono también
  los textos del panel (unos 200 KB). Ahora solo los recibe el panel.
- En las pantallas no cambia nada.

### Mañana (07:30) · Quitar un plato de un pedido con factura con datos (P6b)

- **Gastos y compras anulados, y competidores y consultas archivados, ya
  están en producción** (PR #122).
- **Antes:** si el pedido tenía factura con los datos del cliente, «Quitar un
  plato» se bloqueaba.
- **Ahora:**
  - Cuando se autoriza la devolución, en **Gerencia → Facturación →
    Notas por revisar** aparece la nota de crédito **solo por ese plato**,
    con su monto.
  - La emites con un toque y sale al SRI en el acto, como las demás.
- **Una factura admite varias notas,** sin pasar nunca su total. Si después
  cancelas el pedido, la nota de lo que queda completa la factura.
- **A consumidor final no cambia nada:** el SRI no permite notas desde 2026,
  y lo devuelto sigue como pérdida.
- **Solo las facturas de antes de hoy** siguen bloqueadas para quitar un
  plato. Ahí se cancela el pedido con su devolución, como antes.

### Mañana (06:30) · Gastos y compras se anulan; competidores y consultas se archivan (tu R6)

- **Platos e insumos archivados ya están en producción** (PR #121).
- **Gastos fijos:** el botón de la basura ahora pregunta qué pasó.
  - **«Ya no se paga»:** eliges el último día. Lo anterior sigue en
    Finanzas, y el costo mensual estimado ya no lo suma.
  - **«Fue un error»:** escribes el motivo y el gasto sale de Finanzas.
    Queda en «Anulados», al final de la página.
- **Compras:** «Anular», con su motivo.
  - La compra queda tachada en la lista.
  - Si había sumado al inventario, el stock vuelve.
- **Arreglé de paso un error (F-51).** Al borrar una compra, el stock que
  volvía se contaba como un costo del mes. Ahora no cuenta.
- **Competencia y consultas guardadas:** se archivan y se restauran. Las
  publicaciones de una cuenta archivada se guardan.
- **Con esto, tu R6 queda cumplida en todo lo que nombraste.**
  - Siguen borrándose, con sus reglas, algunos borradores (nóminas,
    asientos) y configuraciones que nunca se usaron (una caja, un rol).
  - Te dejo la pregunta en «Lo que necesito de ti».

### Madrugada (05:30) · Platos e insumos se archivan (tu R6)

- **La web en los 5 idiomas y el arreglo del borrado ya están en
  producción** (PR #120).
- **Tu R6, en Menú e Inventario:** el botón de la basura ahora es
  **«Archivar»**. Lo archivado no se ve ni se vende, pero su receta, sus
  ventas y su historial se guardan, y lo restauras desde «Archivados» al
  final de la página.
- **Por qué importa:** borrar un insumo borraba también todos sus
  movimientos y cambiaba el costo de los meses pasados en Finanzas.
- Un insumo que está en la receta de un plato vigente no se archiva (el
  sistema dice en cuál). Si vuelves a comprar uno archivado, regresa solo.
- **Falta lo mismo en:** gastos (anular con motivo), compras, competidores y
  consultas guardadas.

### Madrugada (04:30) · La web en los otros 5 idiomas, revisada (8.5)

- **Un error mío de anoche, ya corregido (F-49):** con el registro de «lo que
  se borra» (PR #112), borrar un plato con todas sus traducciones fallaba,
  porque su foto no cabía en la bitácora. Ahora la foto completa se guarda
  aparte y la bitácora lleva un resumen. Lo encontré antes de que lo usaras.
- **Las pérdidas por plato ya están en producción** (PR #119).
- **Tu fila 8.5:** revisé uno por uno los textos de la web pública en
  francés, italiano, alemán, portugués y chino (unos 500 por idioma).
  Cambiaron 1 757 de 2 535.
- **Había errores graves, algunos peligrosos:** en los alérgenos, «mostaza»
  salía como «guisantes» (alemán y portugués) o «judías verdes» (chino), y
  «apio» como «cítricos» (francés). Un cliente alérgico podía confiarse. Ya
  están bien.
- Otros que daban vergüenza: «Cervezas» como «bayas», tu barrio Carcelén
  como «cárcel», «Mesa 5» como «Funcionarios 5», «Cancelado» como «Murió».
- Las páginas legales siguen diciendo que son una traducción y que vale el
  español: las revisé como traductor, no como abogado.

### Madrugada (03:50) · Las pérdidas, por plato y por turno (P5b)

- **La reserva el día de la reserva ya está en producción** (PR #118).
- **Finanzas → Pérdidas** (pestaña nueva): cuánto costaron los platos
  rehechos y las cortesías, cuánto se devolvió al quitar platos y la merma de
  los pedidos anulados, por plato, por motivo y por turno (mañana, tarde y
  noche). Lo pediste el 15-oct para Finanzas, RRHH y Marketing.
- **Por turno es solo información:** la pantalla lo dice claro, nunca se
  descuenta del sueldo. Por persona no se puede todavía: el sistema no anota
  quién cocinó cada plato (sería una pieza aparte, si la quieres).
- **Marketing → Platos:** los platos que más se rehacen o se quitan, como
  señal de calidad, solo con totales.
- **Lo que dejé para después de tu idea de 6.1:** el precio especial de las
  reservas grandes (4.1) y el anticipo del 50 % (4.3), porque cambian la
  pantalla de pedir de la web que vas a rediseñar.

### Madrugada (03:40) · La reserva, el día de la reserva (4.4)

- **«Quitar un plato» ya está en producción** (PR #117).
- **Tu fila 4.4:** reservar ya no aparta los ingredientes semanas antes. Se
  descuentan cuando la cocina empieza la reserva, con los platos de ese día.
  Si ese día falta algo, se descuenta lo que hay, la cocina sigue y el
  pedido lo anota para que corrijas el inventario.
- **En Finanzas**, la venta de una reserva cuenta el día del evento, no el
  día en que se hizo. Con lo de anoche (la factura al consumir), la reserva
  queda toda en su día: stock, factura, contabilidad y Finanzas.

### Madrugada (02:45) · Quitar un plato con devolución

- **Los montos protegidos ya están en producción** (PR #116, 02:40): humo 3
  de 3.
- **«Quitar un plato»** (en «Más» de un pedido cobrado), en dos pasos como
  tus reglas:
  1. la caja elige el plato, cuántos y el motivo;
  2. otra persona lo autoriza con su contraseña.
  Baja la cuenta, se devuelve el precio y el pedido sigue. Si quitan todos
  los platos, el sistema pide usar «Cancelar pedido».
- **Tus reglas R1 y R2:** antes de que la cocina empiece, se puede por
  cualquier motivo (también «el cliente lo pidió»); después, solo si la
  falla es nuestra, y lo que ya se preparó va a pérdidas.
- **Con factura:** a consumidor final, la factura no cambia y lo devuelto
  queda como pérdida (así lo pide la ley desde enero). Con factura con datos
  del cliente, todavía no se puede: falta la nota de crédito parcial (P6b),
  que se hará antes de facturar de verdad.

### Madrugada (02:20) · Los montos de un pedido, protegidos

- **«Corregir un plato» y «Dar cortesía» ya están en producción** (PR #115,
  02:15): 11 de 11 pasos de verificación y humo 9 de 9.
- **Un hueco cerrado (F-47):** tu cuenta todavía podía cambiar el total de
  un pedido por fuera de las pantallas (ninguna pantalla lo hacía, pero la
  base lo permitía), incluso de uno facturado. Ahora nadie puede: los montos
  los calcula el sistema.

### Madrugada (01:50) · Corregir un plato y dar una cortesía

- **La reserva que se factura al consumirse ya está en producción** (PR
  #114, 01:45): 11 de 11 pasos de verificación (las 210 pruebas de pantalla
  al primer intento) y humo 6 de 6.
- **«Corregir un plato»** (en «Más» de la tarjeta): si un plato salió mal, se
  rehace el mismo y queda anotado cuál fue y por qué. La cuenta no cambia; lo
  que la cocina vuelve a usar va a «Cortesías y pérdidas de servicio» y el
  pedido vuelve a preparación con «Rehacer: 1».
- **«Dar cortesía»**: eliges un plato de la carta y va a $0 en la cuenta, sin
  factura. Sus insumos van a la misma cuenta de pérdidas y Finanzas muestra
  las cortesías aparte. Se da desde que la cocina empieza; ya servido, solo
  en el local.
- Las dos piden el motivo y la contraseña de quien autoriza, como cancelar.
- **Una cosa para decidir (F-46):** hoy alguien con permiso de cocina puede
  regresar un pedido «Entregado» a «En preparación» sin motivo (sirve si
  tocaron «Entregado» por error). ¿Lo bloqueamos?

### Madrugada (01:15) · La reserva se factura al consumirse y el aviso antes de cobrar

- **La cuenta de pérdidas y los avisos de las tareas ya están en
  producción** (PR #113, 01:12): 11 de 11 pasos de verificación, respaldo
  antes y humo 6 de 6.
- **Tu R4:** una reserva ya no se factura cuando se cobra el anticipo.
  Se factura una sola vez, por el total, cuando se entrega. Si el cliente
  cancela antes, no hay factura que anular. Según la investigación es legal
  si la política queda escrita y se aplica siempre: **falta que tu contador
  lo confirme**.
- **En la contabilidad**, el dinero de la reserva queda como «Anticipos de
  clientes» (una deuda con el cliente) hasta que se entrega; ese día pasa a
  venta, junto con la factura.
- **Tu R1, avisada antes de cobrar** (la ley del consumidor lo pide):
  - en la web, el paso del pago dice que si cancelan antes de que la cocina
    empiece se devuelve el dinero, y después no (salvo error nuestro);
  - en la caja, el cuadro de «Cobrar» se lo recuerda a la cajera.

  El texto lo revisa tu abogado con los términos nuevos.

### Madrugada (00:40) · La cuenta de las pérdidas y los avisos de las tareas

- **Los botones nuevos ya están en producción** (PR #112, 00:36): pasaron
  los 11 pasos de la verificación, con respaldo antes y humo 6 de 6.
- **Tu R5:** las pérdidas de un pedido (lo que la cocina usó en un pedido
  anulado; más adelante, los platos rehechos) van a la cuenta **«Cortesías y
  pérdidas de servicio»** (5.3.05). La puedes cambiar por otra en
  **Contabilidad → Plan de cuentas**, en las cuentas por función.
- **Avisos:** si una tarea automática no puede con algo (por ejemplo, cancelar
  un pedido vencido), ahora queda escrito en **Configuración →
  Automatizaciones**, para que alguien lo vea. Antes solo quedaba en un
  registro técnico que nadie leía.

### Madrugada (00:30) · Tu «integra todo»: los botones nuevos y nada se borra

- **La devolución en dos pasos ya está en producción** (PR #111, 00:00).
  Pasó toda la verificación (11 de 11 pasos, 210 pruebas de pantalla), con
  respaldo antes y humo 5 de 5.
- **La tarjeta del pedido**, como te propuse (PR #112):
  - a la vista solo queda el siguiente paso de cocina y «Cobrar»;
  - lo demás va en **«Más»**: «Cancelar pedido» (un solo botón para
    cancelar, anular o devolver), «Revertir pago» y «Deshacer cancelación»,
    que vale 30 minutos.
- **Ya no existe «Eliminar» para los pedidos:** ni tú ni nadie los borra; se
  cancelan con su motivo.
- **«Revertir pago» va en dos pasos**, como la devolución: la caja pide y
  otra persona autoriza.
- **Lo que se borre en el panel** (un gasto, un plato, un insumo, un rol…)
  deja su foto completa en Auditoría: quién, cuándo y cómo era.

## 20 de octubre de 2026 (martes)

### Noche (23:00) · La devolución en dos pasos, como la pediste

- **Cómo funciona ahora** (PR #111):
  1. En un pedido cobrado, «Cancelar» abre **«Devolver el dinero»**. La caja
     elige el motivo y toca **«Pedir devolución»**.
  2. El pedido queda **en pausa**: la tarjeta dice «DEVOLUCIÓN PEDIDA» y la
     cocina no puede avanzarlo.
  3. **Otra persona la autoriza** (un gerente o tú) con su correo y su
     contraseña, en ese mismo equipo o después desde el suyo, con «Revisar
     devolución». También la puede **rechazar**, con una nota.
  4. **Quien pidió no puede autorizar la suya.** Tú sí puedes, porque eres el
     dueño, y queda anotado.
- **Tus reglas, ya en la base:**
  - antes de la cocina se devuelve;
  - después, si el cliente se arrepiente, **no** se devuelve;
  - solo se devuelve si la falla es nuestra o el pedido está duplicado. Así
    lo exige la ley del consumidor.
- **Queda anotado quién pidió, quién autorizó, cuánto, cómo y de qué caja
  salió.** El efectivo sale de la caja de quien pidió, a su nombre, porque es
  quien entrega el dinero.
- **Arreglos de paso:** el cierre de caja ya no se cruza con una devolución
  que se autoriza en el mismo momento (F-16c).
- **La revisó un revisor con lupa** antes de publicar. No encontró nada
  grave en lo nuevo, pero sí cerró caminos laterales:
  - la caja ya no puede registrar a mano una «devolución» de efectivo;
  - la alerta de anulaciones queda a nombre de quien pidió;
  - si cambia el total, la devolución vence;
  - quien pidió puede retirarla.
  
  Están en el registro de fallas (F-29 a F-41).
- **Una decisión para ti (F-30):** «Revertir pago» también saca dinero.
  ¿Lo hacemos en dos pasos, como la devolución, cuando el cobro fue en
  efectivo?
- **Lo que falta** (en el plan):
  - los botones nuevos (esperan tu OK);
  - la cuenta de pérdidas;
  - «nada se borra»;
  - avisar la política de no devolución antes de cobrar (con el abogado).

### Noche (22:30) · Lo que dijo la investigación

- **Consumidor final:** desde el 1-ene-2026 esa factura **no se anula ni
  admite nota de crédito**. Si se devuelve el dinero, la venta y el IVA
  quedan declarados y es una pérdida que no se resta del impuesto.
- **Tu regla del anticipo (R4) es legal**, con condiciones: es un servicio en
  el local, la política «se factura al prestar el servicio» queda escrita y
  se aplica siempre, y se emite una sola factura por el total al consumir.
- **«No se devuelve si la cocina empezó» vale** si cancela el cliente y se le
  avisó antes de cobrar. Si la falla es nuestra, hay que devolver.
- **Para el contador:** 11 preguntas, entre ellas si las cortesías necesitan
  comprobante con IVA. El informe completo está en
  `docs/investigacion/sri/devoluciones-y-anticipos.md`.

### Noche (22:15) · Los idiomas del panel, corregidos

- **Publicado** (PR #110): el panel se ofrece **solo en español e inglés**,
  que son los idiomas que tiene completos. Si eliges italiano o chino en la
  web, la web cambia, pero el panel se ve en español. En Configuración →
  Idiomas hay una nota que lo explica.
- **La tarjeta del pedido quedó traducida entera.** Antes, en inglés, seguía
  diciendo «PREPARANDO», «Alergia» o «Mesa».
- **Las facturas que desaparecían:** el 12-oct los textos de facturas existían
  en los 7 idiomas, así que la causa no fueron textos faltantes. Esa lista ya
  no existe. La nueva (Gerencia → Facturación) tiene una prueba automática que
  la abre con cada uno de los 7 idiomas, y la venta aparece siempre.
- **Lo que falta (8.1):** traducir el panel a los otros 5 idiomas, si algún
  día lo necesitas, y unas 50 líneas de texto fijo en pantallas viejas.

### Noche (21:30) · Tus decisiones sobre devoluciones, anticipo, pérdidas y borrado

- **Lo que decidiste** (queda también en `docs/39` §5 y en
  `docs/dueno/negocio/flujo-del-pedido-y-botones.md` §5):
  - **R1:** si ya pagó y la cocina empezó, no se devuelve el dinero («ya se usa»).
  - **R2:** si ya pagó y la cocina no empezó, sí se devuelve («no se ha hecho nada aún»).
  - **R3:** toda devolución va en **dos pasos** (la caja pide y el gerente autoriza), siempre con un responsable directo: quién pidió, quién autorizó y qué cosa.
  - **R4:** el **anticipo** de una reserva no se factura; la factura sale cuando la cuenta de la reserva está terminada.
  - **R5:** las **pérdidas** van a la cuenta del restaurante que elijas en la configuración.
  - **R6:** **nada se borra**: solo deja de mostrarse y siempre queda el registro.
  - **R7:** no se toca lo que tiene comprobante.
  - Las mermas, como están.
- **Lo que pediste:**
  - Discutir el flujo de los botones del pedido: por qué tantos, por qué no menos y qué flujo sería mejor. La respuesta y mi propuesta (botón principal + «Más», un solo «Cancelar pedido», sin «Eliminar») están en `docs/dueno/negocio/flujo-del-pedido-y-botones.md`. **Espera tu OK.**
  - Investigar bien las devoluciones a consumidor final. Va en curso, con fuentes oficiales, junto con el anticipo (R4) y la ley del consumidor. Queda en `docs/investigacion/sri/`.
  - Corregir los idiomas. Las facturas que desaparecían en italiano o chino estaban en una pantalla que ya no existe; la nueva se va a probar en los 7 idiomas. El panel tiene unas 2.900 frases que en esos idiomas salen en inglés: por ahora el panel ofrecerá solo español e inglés.
  - Registrar las fallas para las auditorías. Empezó `docs/41-registro-de-fallas.md`, con 24 filas.
- **Una corrección mía:** te dije que todas las fallas bajas de la revisión quedaron cerradas. **No es exacto:** siguen abiertas 2 bajas (F-16b y F-16c del registro). Van con la devolución en dos pasos.

### Noche (21:00) · Revisión con lupa de cancelar y anular

- Le pedí a un revisor automático que buscara fallas en lo que toca dinero (cancelar, anular y los pedidos vencidos). Las probó en una base de pruebas, **con empleados de permisos limitados**: mis pruebas solo usaban al dueño y por eso no las vi.
- Encontró **2 fallas altas, 3 medias y 6 bajas**. Hoy no hay ventas reales en el sistema, así que **ninguna alcanzó a pasar**. Las cerré todas menos una, que es decisión tuya:
  - **Altas:** un empleado, armando la petición a mano, podía regresar un pedido de la cocina a «Nueva» y cancelarlo sin autorización; y podía hacer que el stock volviera dos veces. **Cerradas.**
  - **Medias:** la conservación mensual cancelaba pedidos ya cobrados que quedaban olvidados en la cocina; la tarea de vencidos podía cancelar una transferencia con comprobante; y la devolución en efectivo quedaba a nombre de otra persona. **Cerradas.**
- **Publicado** (PR #108), con todas las pruebas en verde y respaldo antes.
- **Dos decisiones para ti:**
  1. Si el turno de caja del cobro ya cerró, ¿de qué caja sale el efectivo de la devolución? Hoy sale del turno de quien la pide. Que salga siempre de la caja correcta pide dos pasos: la caja pide y el gerente autoriza.
  2. ¿Quien tiene «Revertir cobros y devolver dinero» puede autorizar su propia devolución aunque sea grande? Hoy sí: el permiso cuenta como aprobación.

### Noche (20:00) · Facturación: eliges qué entidad configuras

- **Publicado** (PR #106): en **Configuración → Facturación** ahora hay un selector arriba con tus entidades legales: **el restaurante (la principal)** y **la entidad de pruebas del SRI** con tu RUC.
  - Al elegir una, ves y editas su emisor, el estado de su firma y los puntos de emisión de sus sucursales.
  - **«Pasar a producción» solo aparece en la principal.** Así la entidad de pruebas nunca pasa a producción por error.
- Antes, la de pruebas solo se podía configurar con mis scripts; ahora la ves tú en el panel.

### Noche (19:30) · Los pedidos sin pagar se anulan a tiempo (4.2), en producción

- **Publicado** (PR #105): un pedido nuevo que nadie pagó **se cancela solo** cuando pasa el plazo que pusiste en **Configuración → Datos** (hoy, 3 días; las reservas cuentan desde su fecha) y **devuelve su stock**. Antes eso pasaba solo el día 1 de cada mes y, mientras tanto, el stock quedaba apartado.
- Lo revisa una tarea **cada 15 minutos**, «Pedidos sin pagar vencidos». La ves en **Configuración → Automatizaciones** y la puedes pausar.
- Queda el motivo **«No llegó el pago»**, como cuando se cancela a mano.
- Cuando hagamos el anticipo de las reservas (4.3) y el comprobante después (6.4), sus plazos (en horas) van a usar esta misma tarea.
- **Una pregunta para ti (8.3):** el 12-oct dijiste que «las facturas no cargaron al cambiar de idioma». No lo pude reproducir, y esa lista de facturas ya no existe (ahora está en Gerencia → Facturación). Si te vuelve a pasar, dime en qué pantalla y a qué idioma cambiaste.

### Noche (19:00) · Cancelar y anular pedidos, en producción

- **Publicado** (PR #103), como lo pediste para toda acción sensible: **queda quién lo hizo, con su contraseña y un motivo de la lista. Vale para todos, también para ti.**
- **«Cancelar»** solo aparece mientras la cocina no empezó el pedido. **Después** aparece **«Anular con autorización»**, y lo que la cocina ya usó queda como **merma** en Inventario.
- **Si el pedido estaba cobrado**, se devuelve el dinero completo y queda registrado: cuánto, cómo, quién lo pidió y quién lo autorizó.
  - En efectivo: si el turno de caja del cobro sigue abierto, el dinero sale del mismo cajón. Si ya cerró, sale de un turno abierto y queda como «devolución» en esa caja.
  - Si tiene factura, la nota de crédito queda por revisar en Gerencia → Facturación (a consumidor final no se puede anular: queda como pérdida).
- **Un pedido anulado o con el dinero devuelto ya no se reactiva:** se crea uno nuevo.
- **Nadie puede cancelar «por detrás»** sin motivo: la base lo rechaza.
- **Permiso nuevo:** «Anular, corregir y dar cortesías». Solo lo tienes tú hasta que se lo des a alguien en Gerencia → Roles.
- **Probado:** todas las pruebas automáticas en verde (207 de 207 en pantalla) y, en producción, con dos pedidos de prueba sin cobrar en la sucursal de pruebas, que borré al terminar.
- **Queda para la siguiente pieza (P6):** cuando una factura a consumidor final se devuelve, la contabilidad debe dejar la venta y el IVA como se declararon y la devolución como gasto. Hoy no hay facturas reales, así que no afecta todavía; está anotado.

### Tarde (18:00) · Gerencia → Facturación, en producción

- **Publicado** (PR #101): en **Gerencia** hay una pestaña nueva, **«Facturación»**, con todo junto:
  - lo que salió al SRI, lo que falta y lo que hay que corregir, en seis grupos con su cuenta;
  - el color dice qué tan urgente es: azul en curso, ámbar requiere atención y rojo urgente. Una factura devuelta muestra hasta cuándo hay que corregirla (24 horas);
  - cada factura muestra sus intentos con el SRI y quién los hizo (el cobro, el reloj automático o una persona).
- **«Confirmar envío al SRI»:** manda ahora lo que falte, de cinco en cinco, y muestra el avance. **No es una aprobación:** el SRI autoriza cada factura, y el sistema las manda solo cada minuto aunque no toques el botón.
- **Ventas sin comprobante:** si una venta cobrada no se pudo facturar, sale en rojo con el motivo. Puedes **emitir** su factura (con los datos del cliente si pasa de 50 USD) o **descartarla** escribiendo por qué (por ejemplo, si la facturaste a mano).
- **En Órdenes**, cada pedido muestra su etiqueta: «Factura 001-001-… · Autorizada» o «Sin comprobante». La ve todo el personal, sin los datos del cliente. El botón «Facturar» ya no está: todo eso vive en Gerencia.
- **Quién la ve:** tú, quien tenga «Ver facturas» y quien tenga «Enviar al SRI». La caja no.
- **Probado:** todas las pruebas automáticas en verde (206 de 206 en pantalla) y, en producción, tus 3 facturas de prueba se ven en su grupo (2 autorizadas y 1 devuelta, la del error de la firma).
- **Ordené la documentación:** el archivo de estado del proyecto pasó de casi 4.000 líneas a menos de 200. Lo viejo quedó guardado en `docs/historial/`. Así cada sesión gasta menos tokens al empezar.

### Tarde (16:50) · Facturación automática y cobro con huella, en producción

- **Publicado** (PR #99): **cada venta cobrada se factura sola y sale al SRI en el acto.** Si el SRI no responde, el sistema reintenta solo: un reloj pasa cada minuto.
- **La prueba real:** cobré otro café de prueba en la sucursal de pruebas. En **4 segundos** quedó firmado, recibido y **AUTORIZADO** por el SRI (factura 001-001-000000003), sin tocar nada.
- **«Cobrar» ahora pregunta el comprobante:** consumidor final o factura con datos. Por encima de 50 USD exige cédula o RUC, como pide la ley.
- **Revertir un cobro deja huella:** quién fue, un motivo de la lista y la contraseña. Vale para todos, también para ti. Un cobro con factura ya no se revierte: la base lo impide.
- **Lo que encontré al probar todo junto:** cuando llegaban muchas facturas a la vez, el servidor se quedaba sin tiempo de cálculo (tiene 2 segundos por llamada). Medí cuánto cuesta cada factura y ahora van de 5 en 5, con la firma preparada una sola vez. Quedó probado.
- **Antes de publicar** hice un respaldo de la base. Las pruebas automáticas pasaron: 2163 de la base y 204 de 205 en pantalla (la que falló una vez es de la IA y pasó al repetirla).
- **Un detalle para que sepas:** la facturación quedó encendida por las pruebas. Como el restaurante todavía no tiene sus datos de emisor, una venta del restaurante quedaría como «venta cobrada sin comprobante», sin enviar nada al SRI. Hoy no hay ventas reales en el sistema, solo pruebas.

### Mañana · Volvimos

- **El 17-oct decidiste no usar el crédito de la nube.** Seguimos en la laptop con el plan normal, como antes.
- **Respaldo de las noches:** salió bien el 15, el 16 y hoy, pero **falló el 17 y el 18 sin escribir ningún error**. El 19 no corrió, seguramente porque la laptop estuvo apagada. Esos días Docker estaba apagado al encender la laptop: el respaldo se quedó esperando y Windows lo cortó a la hora.
  - **Arreglado:** ahora cada paso tiene su tiempo máximo y escribe en qué etapa va. Si algo queda a medias, lo borra. Además, avisa qué días faltan y reintenta a las 12:00 y a las 20:00.
  - **Probado:** un respaldo de prueba completo salió bien en 5 minutos, cifrado. Después lo borré.
  - **Ojo:** mientras dependa de la laptop, un día con la laptop apagada es un día sin respaldo. Los minutos de GitHub vuelven el 1-nov.
- **Gastar menos tokens:** el comando `npm run sql:vigente` muestra cómo está hoy cada función de la base, sin leer los 3,3 MB de cambios. Partir `docs/10` queda para después de publicar las cinco ramas, para que no choquen.
- **Tu auditoría SEO del 17-oct** (la que hiciste con Codex) quedó guardada en el proyecto y en el índice.
- **Lo que sigue hoy:** publicar 2.2 (pestañas), luego 2.1 (celular y tableta), 2.4 (traducir al guardar) y el SRI (P1 y P2). Lo que cambia la base te lo pregunto antes de publicarlo.
- **Confirmado:** el pedido guiado en pasos sigue en el plan (bloque 6, fila 6.1).

### Tarde · Facturación del SRI con tu RUC, en pruebas

- El SRI aprobó tu RUC para emitir **en pruebas, solo facturas** (17-oct). En pruebas no hay impuestos ni multas.
- Creé en el sistema una **entidad de pruebas** con tu RUC: RIMPE Negocio Popular, sin contabilidad. Tiene su propia sucursal y su caja, que la web pública no muestra. **La entidad del restaurante no se tocó.**
- **Tu firma quedó cargada.** La escribiste tú en una ventana aparte, sin pasar por el chat. Vale hasta septiembre de 2027.
- La **primera factura de prueba** (un café de $1,50) llegó al SRI, pero volvió **«firma inválida»**. Tu firma trae varios certificados y la librería que firma tomaba el primero, que no es el de firmar.
  - **Arreglado:** ahora el sistema elige el certificado correcto. Tiene pruebas automáticas que reproducen el error.
- **Publicado el arreglo** (PR #95), y la segunda factura de prueba, **001-001-000000002, quedó AUTORIZADA por el SRI** (13:10). Es la primera factura electrónica real del sistema, en pruebas. Se ve en SRI en Línea → Facturación electrónica → Pruebas → Consultas → Comprobantes emitidos.
- **Fotos nuevas:** la portada ya no muestra la cordera bebé. Ahora sale una parrilla con brasas, y al compartir el enlace (WhatsApp, redes) se ve un costillar servido.
  - Son fotos de uso libre de Wikimedia Commons. Piden nombrar al autor, así que el pie de la web lleva una línea de créditos.
  - Cuando tengas fotos reales de tus platos o del local, las cambiamos y quitamos los créditos.

### Tarde · Celular y tableta (2.1), en producción

- **Publicado** (PR #97). La web y el panel se probaron en **4 tamaños de teléfono** (de 320 a 430 px), en 2 de tableta y en la PC.
- **Lo que se arregló hoy, al probarla:**
  - Inventario y Menú ya no se deslizan de lado en el celular.
  - En los teléfonos más angostos, la barra de arriba del panel ya no se sale.
  - Al abrir otra página desde el menú, la página nueva abre arriba. Antes el título quedaba tapado por la barra.
  - En los teléfonos bajos, el aviso de bienvenida ya no tapa «A domicilio» ni «Reserva».
  - «Descubre» ya no se encima con las cifras de la portada.
  - Los créditos de las fotos se leen bien, también en el tema oscuro.
- **Te toca:** mirarla en tu iPhone. Prueba el pedido, el carrito, el pago con el teclado abierto, «Nueva orden» y el menú del panel.

### Tarde · El plato se traduce solo al guardar (2.4), en producción

- **Publicado** (PR #98), con su respaldo previo de la base.
- En el editor del plato **ya no están los 24 campos de idiomas**. Escribes en español y, al guardar desde la PC, el plato se traduce solo. Lo puedes revisar en «Ver o corregir traducciones».
- Si guardas desde el celular, se traduce la próxima vez que abras el panel en la PC.
- **Te toca:** en tu PC, crea un plato de prueba con descripción y mira que diga «Traduciendo…». La primera vez descarga el traductor, unos 680 MB; tarda un poco. Después borra el plato de prueba.

## 15 de octubre de 2026 (miércoles)

### Noche (21:30) · Tus respuestas antes de apagar

- **Celular:** tiene que verse bien en cualquier teléfono, no en un modelo. Lo pruebo en 4 anchos de teléfono y en tableta, con medidas relativas, como sugeriste.
- **App autenticadora:** la activas después.
- **Reserva cancelada o el cliente no llega:** te escribe por WhatsApp y lo resuelven a mano: le devuelves el dinero o le cambias la fecha. El sistema solo registra lo que hagan.
- **Anticipo:** prefieres facturar cuando se pague el total. Se lo pregunto a tu contador, porque la ley puede pedir facturar el anticipo al cobrarlo. Mientras tanto no cambia nada: hoy la reserva paga el total.
- **Huella:** es el registro de quién hizo cada cosa, con su contraseña y el motivo. Así quedó diseñado.
- **Traducciones malas y limpieza:** se limpian al final, junto con el resto de los datos y el código. Al final hacemos una auditoría completa, por partes.

### Noche (20:45) · Pausa hasta el martes 20-oct

Pausamos porque tu plan se quedó sin tokens hasta el martes. Todo quedó guardado: el trabajo está subido a GitHub en 5 ramas, como respaldo, y el estado completo quedó en `docs/10`, en la sección «Pausa del 15-oct».

**Publicado hoy en la tarde:**
- **El mapa por sectores:** avisa cuando no hay datos, muestra los filtros a la vista y abre el detalle de cada sector.
- **El inicio de sesión espera a que cargue la página:** antes, en un celular lento se borraba lo que escribías.

**Listo y probado en parte, sin publicar** (falta la prueba completa en la laptop, de una rama a la vez):
- **2.2 Pestañas que no se esconden (esta ya pasó la prueba completa: 2080 pruebas de la base y 129 de punta a punta; lista para publicar):** en PC bajan a otra fila; en el celular aparece una lista para elegir. Configuración queda en 4 grupos: El negocio, Cobros y facturas, Clientes y Sistema.
- **2.1 Celular y tableta:**
  - las ventanas dejan el fondo quieto;
  - el botón de seguir queda siempre a la vista;
  - se respeta la zona del iPhone;
  - botones de 44 px y letra de 16 px en los campos;
  - las tablas se deslizan de lado;
  - el aviso y la barra ya no tapan;
  - el menú del panel se abre como cajón en tableta.
- **2.4 Traducir al guardar:**
  - los campos de idioma quedan plegados;
  - al guardar en la PC el plato se traduce solo; desde el celular se traduce después, en la PC;
  - los nombres quedan en español;
  - guardar los ingredientes ya no borra sus traducciones.
- **SRI, pieza 1:** toda venta cobrada se factura sola, también a consumidor final, y sale al SRI al instante. Lo que no se pueda facturar queda como «Venta cobrada sin comprobante». Quien cobra en caja no puede enviar al SRI.
- **SRI, pieza 2:**
  - «Cobrar» pregunta si es consumidor final o con datos; sobre 50 USD pide cédula o RUC.
  - «Revertir pago» pide motivo y contraseña, también la tuya, y no deja revertir si ya hay factura.
  - Su revisión dejó 2 arreglos medios y 10 menores por hacer.

**Tus respuestas de hoy** (quedan en `docs/39` §5):
- El local carga hoy las facturas a mano, así que el sistema factura todo.
- La reserva se factura al cobrarla.
- Todos, tú también, dejan su rastro con contraseña y motivo.
- Las devoluciones y las cortesías van como un gasto aceptado.
- Solo tú autorizas, hasta que des el rol a alguien.
- «Corregir plato» rehace el mismo plato y registra cuál salió mal, para Finanzas, RRHH (como dato, sin descuento del sueldo) y Marketing.

**Te toca:**
1. Decirme el modelo de tu iPhone, la tableta y las 3 a 5 pantallas que más usas en el celular.
2. Activar la app autenticadora.
3. Decidir qué pasa con el anticipo de una reserva si se cancela o el cliente no llega.
4. Darme el pin del local y los precios de envío.
5. Confirmar si «huella» es tu contraseña o la huella del dedo / Face ID.
6. Decirme si borro los nombres mal traducidos en producción.
7. Para la prueba real del SRI: pedir el ambiente de pruebas en SRI en Línea, revisar que tu firma esté vigente y confirmar con el contador el RUC y el régimen.

**Nuevo:**
- Los documentos del proyecto se mudaron del escritorio a `docs/dueno/`. La llave del respaldo se queda en el escritorio, porque es un secreto y no va al proyecto.
- Hay una guía para gastar menos tokens en `docs/40-optimizar-tokens.md`.

### Tarde · Publicado: Automatizaciones (fila 2.5)

- **Configuración → Automatizaciones:** las 14 tareas automáticas agrupadas en legales, del negocio y de marketing, con qué hacen, cuándo corren (hora de Quito) y cómo les fue la última vez. También aparecen las 3 de fuera (respaldo de GitHub, vigilante y respaldo de tu laptop).
- **Solo tú las pausas o les cambias la hora.** Las legales no se pausan y el envío al SRI no cambia de hora.
- **Para cambiar una tarea, el IVA, el régimen, la categoría de impuesto de un plato o un valor legal,** la base pide tu contraseña, el código de tu app autenticadora de hace menos de 5 minutos y un motivo, y lo deja en la bitácora. Solo vale tu app más vieja, registrada hace más de 24 horas: una segunda app agregada desde una sesión robada no sirve, y el panel avisa si aparece.
- **Tu tarea: activa hoy tu app autenticadora** en Configuración → Seguridad. Desde 24 horas después podrás hacer esos cambios; hasta entonces la base no los deja.
- Respaldo previo y revisión completa en tu laptop: 2055 pruebas de la base y 118 de punta a punta, más dos revisiones de seguridad (16 fallas encontradas y corregidas antes de publicar).
- **En curso:** 9 pedidos a domicilio de prueba por el flujo real («PRUEBA Claude»), para comprobar el flujo y llenar el mapa de Sectores.

### Mediodía · Precios por módulo, Órdenes del día y la Caja

- **Tu pregunta de precios:** investigué los precios oficiales de hoy en Ecuador y Latinoamérica (Restaurant.pe, Fudo, OlaClick, Contífico, Supay y otros). Propuesta: Esencial 59, Profesional 89 y Completo 129 USD al mes (más IVA), sucursal extra 30 e implementación de 150 a 300. El detalle, con fuentes y margen, está en «Precios por modulo (15 de octubre de 2026).md».
- **Publicado: Órdenes solo del día (fila 2.3).** Órdenes muestra lo de hoy, lo pendiente de días anteriores con su fecha y las reservas que vienen; el día cambia a las 06:00 para que el turno de la noche pueda corregir. Gerencia → Órdenes trae el historial completo con filtros, y cada pedido viejo se abre con todas sus acciones. Un permiso nuevo, «Ver el historial de órdenes», lo exige la base: lo tienen tú y Contabilidad.
- **Publicado: arreglo de la Caja.** Con la Caja encendida, el encargado no podía cobrar en efectivo desde el pedido (tú sí). Ya puede, y el cobro entra solo a su turno.
- **Te toca decidir (2.3):** si el enlace de seguimiento deja de mostrar pedidos de más de 30 días, y si Contabilidad debe dejar de ver el contacto de los clientes en el historial.
- **En curso:** Automatizaciones, ya corregida, con su revisión completa antes de publicar.

### Mañana (08:10) · Publicado: los topes de la IA

- **Tope mensual de 6 USD**, además del semanal de 1 USD (máximo 1,50). La base frena cualquier llamada que no quepa en uno de los dos. El mes se cuenta desde el día 1 a las 00:00 de Quito.
- **En Marketing → Contenido** se lee «Gasto de la IA esta semana: $0,00 de $1,00 · este mes: $0,00 de $6,00», y si la IA se frena, el motivo. El tope mensual se cambia en Configuración → Marketing.
- Cada reserva de gasto queda atada a la sesión que la abrió, y la ayuda de la clave de Claude ya no dice que sirve para traducir.
- Respaldo previo (`2026-10-15-antes-ia-topes`) y revisión completa en tu laptop: 2018 pruebas de la base y 110 de punta a punta.
- **En curso:** Automatizaciones (fila 2.5). Una revisión encontró una falla seria antes de publicarla: con una sesión robada se podía registrar otra app autenticadora y pasar la confirmación. Se está corrigiendo, para que solo valga tu app, registrada hace más de 24 horas.

### Mañana (06:15) · Publicado: la IA, la revisión barata de GitHub y la tarjeta en el local con reservas

- **Respaldo previo** en tu laptop (`respaldos-ojodelamo\2026-10-15-antes-ia-y-pagos`) y después, en orden:
  1. **La IA del lunes:** la llamada a Claude Opus 5.5 vuelve a funcionar. La base frena el gasto antes de cada llamada y cuenta la semana real de Quito, con un tope de 1 USD (máximo 1,50). Si Claude se niega, se intenta una vez con un modelo anterior, también dentro de tu tope. Dos revisiones encontraron 33 fallas antes de publicar y todas se corrigieron. La primera corrida real es el **lunes 19 a las 06:00**.
  2. **La revisión barata de GitHub:** desde el 1-nov cada cambio gasta unos 3 minutos, y la revisión completa se pide con la etiqueta `ci-completa`. En tu laptop, `npm run ci:local` hace la revisión completa.
  3. **Tarjeta en el local y reservas:** la tarjeta se ofrece solo en la mesa y para llevar, con el datáfono. Domicilio va por transferencia y la reserva, solo por transferencia con comprobante. **Las reservas por la web vuelven a pasar.** En Configuración → Pagos hay tres interruptores: tarjeta en el local, efectivo al retirar y efectivo contra entrega.
  4. **Un arreglo que encontré al probar en vivo:** «Preparar la semana», el guion, la variante y «Recolectar ahora» fallaban desde el panel publicado (el navegador no podía llamar a esas funciones del servidor). Ya funcionan. El lote automático del lunes nunca estuvo afectado.
- **Antes de publicar**, toda la revisión completa corrió en tu laptop: 2000 pruebas de la base y 109 de punta a punta, todas en verde.
- **Comprobado en la web publicada:** cada tipo de pedido ofrece las formas de pago correctas, ya no aparece «Próximamente», la reserva muestra el texto nuevo y Configuración → Pagos tiene los interruptores.
- **Para ti:** los términos publicados todavía dicen que en la reserva pedir platos es opcional y no hablan del pago. Hay que corregirlos en la política nueva (fila 9.1); mientras nadie use el sistema no pasa nada.

### Madrugada (03:10) · El respaldo nocturno ya funciona

- La primera corrida de las 03:00 falló al primer paso: un aviso que Docker escribe siempre se tomaba como error. Lo arreglé y la volví a lanzar: **respaldo listo y cifrado con tu llave** (166 tablas, 14 445 filas) en `C:\Users\mateo\respaldos-ojodelamo\nocturno\2026-10-15`. Desde mañana corre solo a las 03:00 y guarda 30 días.

### Madrugada (03:00) · Publicado: G02b, cerrar sesión y el mapa

- **En producción** (con respaldo previo en tu laptop, `respaldos-ojodelamo6-10-15-antes-g02b`): las cajas que se borran si nunca se usaron, la bitácora con nombres, el árbol de la cadena con bloques que se mueven, la confirmación antes de borrar o editar algo importante en todo el panel, «Cerrar sesión» siempre a la vista (y «Salir» junto al tema y al idioma) y **el mapa a domicilio con calles**.
- **Comprobado en la web publicada:** el mapa dibuja las calles sin errores, «Cerrar sesión» se ve en una laptop sin desplazar y Gerencia → Sucursales abre con el árbol nuevo.
- **Reglas nuevas que verás:** la única caja activa de una sucursal abierta no se puede desactivar ni borrar; abrir o reabrir una sucursal pide una caja activa; los niveles hermanos del árbol salen por nombre.
- **Pruebas:** antes de publicar corrieron todas en tu laptop: 639 unitarias, 1972 de la base y 106 de punta a punta. Tres pruebas viejas que nadie había visto (la revisión de GitHub no corre desde el 13-oct) quedaron al día, y Órdenes carga un poco más liviana.
- **La IA todavía no:** una revisión encontró 3 fallas serias antes de publicarla (por ejemplo, la base rechazaba montos con muchos decimales y el gasto ya pagado no se anotaba). Se están corrigiendo; se publica antes del lunes.

### Madrugada (02:30) · La IA arreglada y tres ramas probándose juntas

- **IA (fila 1.4), lista en su rama:** la llamada a Claude Opus 5.5 vuelve a funcionar. Además, el tope semanal ya se cuida en la base de datos: antes de cada llamada se aparta lo máximo que podría costar, y dos corridas a la vez ya no pasan juntas el tope. Se cuenta la semana real de Quito, y el tope semanal no puede pasar de 1,50 USD. Revisé los precios en la página oficial de Anthropic. Si Claude se niega a un paso, el sistema lo repite una vez con un modelo anterior, pasando por tu tope.
- **Probándose juntas** G02b (cajas y árbol), «cerrar sesión y mapa» y la IA: 639 pruebas unitarias y 1972 de la base en verde; ahora corren las pruebas de punta a punta. Si pasan, publico con respaldo antes del lunes.
- **En paralelo, ya escritas y en revisión:** la revisión barata de GitHub (fila 1.9) y la tarjeta en el local con reservas que sí pasan (fila 1.7: la reserva por la web ahora pasa por el pago con transferencia y comprobante; la tarjeta se ofrece solo en la mesa y para llevar; en Configuración → Pagos, tres interruptores).

### Madrugada (01:30) · Oveja Negra en 3D, SRI al cancelar y plan actualizado

- **Oveja Negra en 3D, en producción:** tu archivo traía todas las capas en el piso (todas a la misma altura). Las apilé en orden de abajo hacia arriba, sin tocar su forma, y la subí al plato. Ya se ve en la web, armada y con «Ver qué lleva», también en el celular. Saqué la piña y el huevo por ahora: el visor de hoy deja un hueco al esconder una capa; vuelven como opcionales con el visor 2. En tu escritorio: «oveja_negra (apilada).glb» y «Oveja Negra en 3D - captura de la web.png».
- **Tu pregunta «¿cómo funciona cancelar con el SRI?»:** antes de cobrar no hay factura, así que cancelar no toca al SRI. Al cobrar, la factura sale al instante. Con cédula o RUC se anula en línea hasta el día 7 del mes siguiente; a consumidor final ya no se puede anular ni corregir (devolver es pérdida). Eso respalda tu regla: lo cobrado que ya está en cocina no se cancela.
- **Cancelar y corregir pedidos (lo diseñé, como pediste):** se decide por si la cocina ya empezó, no por el pago. Antes de preparar se cancela con motivo y el stock vuelve. En preparación solo «Anular con autorización» (gerente, contraseña y motivo; va a merma). Si el error es nuestro, «Corregir plato» (plato, motivo y tu contraseña; el malo a merma, el correcto vuelve a cocina). Además «Agregar cortesía» a 0 USD y «Quitar plato con devolución». Todo lo exige la base de datos y queda en la bitácora.
- **Tarjeta en línea:** como ya abriste PayPhone, sube al bloque 3b y sirve también para domicilio y para llevar. La reserva sigue por transferencia. Tus pasos: crear las claves (token y storeId) y pegarlas tú en Integraciones, registrar la web y pedir la «notificación externa».
- **Automatizaciones:** entra al plan como fila 2.5 (contraseña, código de tu app autenticadora y motivo para cambiar una automatización o un valor legal como el IVA).
- **Diseño:** proporcional en todos los tamaños; lo decido yo, cuidando la calidad.
- **Plan actualizado:** «Plan de la fase 2 (14 de octubre de 2026).md» trae la sección 0 con estas novedades, y las secciones 3.7 (SRI al cancelar) y 3.8 (cancelar y corregir). Ahora son unas 78 sesiones en 10 bloques.

### Madrugada · Tus respuestas (primera parte) y arranque del bloque 1

- **Autorización total** para trabajar toda la noche: pruebas, descargas y publicar con respaldo. Único límite: nada que te cobre dinero.
- **Tarjeta:** el local tiene datáfono, así que va «tarjeta en el local» para mesa y para llevar. El cobro en línea con PayPhone se construye seguro y queda listo para encender cuando abras tu cuenta.
- **Clientes frecuentes:** se queda encendido; nadie usa el sistema todavía. Me avisas antes de usarlo en el local, para publicar antes la política nueva.
- **IA de imágenes y video:** recomendación «Claude piensa, Google ejecuta»: Claude escribe el guion y el prompt con todo el contexto del negocio y Google solo genera la imagen o el video con la foto real del plato.
- **Respaldos:** que nunca se acaben. Revisión de GitHub rápida en cada cambio y la pesada a pedido; además, una copia cifrada cada noche en tu laptop.
- **Nuevo pedido:** «Configuración → Automatizaciones» con las 16 tareas automáticas; cambiarlas, o cambiar un valor legal como el IVA, pedirá tu contraseña, tu código de la app autenticadora y un motivo, y quedará en la bitácora.
- **SRI:** automático, pero solo cuando se confirma el pago.
- **Cancelaciones:** propuesta de cancelar con motivo solo antes de confirmar el pago; después, solo gerencia y con devolución registrada; stock como merma si ya estaba en preparación; «Rehacer» si el error es nuestro. Es legal para comida preparada (art. 45 de la Ley de Defensa del Consumidor), pero si el error es nuestro el cliente puede pedir reposición o devolución (arts. 20, 43 y 71).
- **Hecho (en su rama, falta probar con Docker):** cerrar sesión siempre a la vista en el panel (el menú se desplaza) y un botón «Salir» junto al tema y al idioma; el mapa vuelve a dibujar las calles (el arreglo cubre también el pin del local y el mapa de sectores).
- **Respaldo nocturno en tu laptop:** tarea programada todas las noches a las 03:00 (o al encender la laptop si estuvo apagada). Saca una copia cifrada de la base de producción, solo leyendo, y guarda los últimos 30 días en `C:\Users\mateo\respaldos-ojodelamo\nocturno`. Si Docker está apagado, lo enciende.
- **Empiezo el bloque 1:** cerrar y publicar G02b, arreglar la IA antes del lunes con tus topes, cerrar sesión visible, el mapa, la tarjeta en el local con las reservas funcionando, el respaldo en tu laptop y la revisión barata de GitHub.

## 14 de octubre de 2026 (martes)

### Noche (22:47) · Investigación terminada y plan entregado

- **Entregado en tu escritorio:** «Plan de la fase 2 (14 de octubre de 2026).md» (9 bloques, unas 71 a 78 sesiones, con las respuestas a tus preguntas y lo que falta decidir) y «Prompt para los modelos 3D.md» (corregido según tu boceto, con un prompt corto para los otros 14 platos y otro para las capas en 2D).
- **SRI (lo más importante):** desde el 1 de enero de 2026 cada factura se envía al SRI en el momento en que se genera, sin margen (resoluciones NAC-DGERCGC25-00000014 y 00000017). La multa es por factura: 4.820 USD (sociedad u obligado a contabilidad) o 2.410 USD (persona natural no obligada). Por eso el botón «Confirmar envío al SRI» en Gerencia no puede ser una aprobación previa: el envío es automático e inmediato y el botón manda lo pendiente. Además, hoy las ventas a consumidor final no se facturan solas.
- **Tarjeta en línea:** sí se puede, con PayPhone (5 % + IVA, sin mensualidad); Stripe no trabaja en Ecuador. Primero se quita «Tarjeta (próximamente)» y queda el datáfono en el local.
- **IA de imágenes y video:** OpenAI cerró su API de video (Sora) el 24-sep-2026 y Google retira Veo 3.1 el 22-oct-2026. Propuesta: Google (imágenes a 0,034 USD; video a unos 0,10 USD por segundo), con topes propios, la comida siempre la real y la etiqueta de IA al publicar.
- **Términos una sola vez:** sí, recordados en la cuenta o en el teléfono; nunca una casilla ya marcada; la política se informa, no se acepta.
- **Tres cosas que no esperan:** «Clientes frecuentes» está encendido sin la política nueva; no hay respaldo nocturno desde que GitHub se bloqueó; y el lote de la IA del lunes 19 a las 06:00 falla si antes no se arregla la llamada al modelo.

### Noche

- **Tu boceto del personalizador** («oveja_negra_personalizador (1).html»): hamburguesa en capas a la izquierda; a la derecha cada ingrediente con − y +, incluidos los dos panes por separado; los extras aparecen físicamente (una tercera carne es una capa más); botón «Separar ingredientes»; precio que se actualiza; «Restablecer» y «Agregar al pedido». Lo tomo como guía de la pantalla del plato, no como diseño exacto.
- **Documentos movidos a tu escritorio real**: tu escritorio es `C:\Users\mateo\Desktop`, pero hasta hoy yo los dejaba en `OneDrive\Desktop`, que no ves. Copié aquí el informe del 13 y del 14, las decisiones pendientes, el checklist de datos, la mini planificación, la maqueta de DR30 y el grafo del código. Desde ahora todo va directo aquí.
- **Módulos**: los once están encendidos en producción desde las 18:54 (los encendiste tú).
- **Mapa a domicilio, diagnosticado**: el recuadro «Marca tu ubicación» aparece pero vacío. La librería del mapa no encuentra sus archivos de trabajo una vez publicada y el navegador intenta cargar la propia página en su lugar. El arreglo es pequeño y va primero en la fase 2.
- **En la misma captura del iPhone**: el aviso de bienvenida tapa las tarjetas del tipo de pedido y la barra «0 items · Abrir pedido» tapa el pie del mapa. Entra en el flujo por pasos.
- **Tus respuestas y pedidos para la fase 2** (pulir y corregir):
  1. Reservas con platos. Platos con precio especial para reservas grandes (ejemplo: de 8 a 5,50 USD desde unas 30 personas), que salen primero en el flujo de reserva. Anticipo por transferencia de al menos el 50 %.
  2. Transferencia: el comprobante es obligatorio; el personal lo verifica y pasa el pedido a «preparando».
  3. «Lista» solo para retirar.
  4. Alergias por pedido y también recordadas en la cuenta del cliente.
  5. Notificaciones en iPhone: hacer lo necesario para que llegue al menos una notificación por cambio de estado.
  6. Órdenes: en Órdenes solo las del día; todas las órdenes con filtros en Gerencia.
  7. Funcionar bien en todos los tamaños y sistemas (tu celular es iPhone).
  8. Tope de la IA: 1 USD por semana (máximo 1,50) y 6 USD al mes, configurables en Configuración.
  9. Configuración ordenada para pantallas pequeñas.
  10. Personalización de todo, desde la receta.
  11. Prompt para pedirle a GPT los modelos 3D de cada plato.
  12. Quitar los campos de idiomas del editor del plato; traducción automática sin IA de pago.
  13. El flujo por pasos también en la computadora, con la lista del pedido en su propio recuadro con desplazamiento y el botón de seguir siempre visible.
  14. Nuevo: botón de cerrar sesión para el administrador (los otros roles sí lo ven); IA de marketing que devuelva imágenes y videos con personas generadas; términos y condiciones pedidos una sola vez y recordados; quitar «Tarjeta» de la web si no es viable el cobro en línea (tarjeta solo al retirar o en el local, nunca en reserva); en Gerencia un apartado con todas las facturas y el botón «Confirmar envío al SRI», y saber el plazo legal para enviarlas.
- **En curso**: investigación de fondo (plazo del SRI, cobro con tarjeta en Ecuador, IA de imágenes y video, términos una vez, prompt 3D, reservas con anticipo, arreglos del panel). Con eso armo el plan de la fase 2.

### Tarde

- Pediste planificar antes de programar: «por ahora no hagas nada, yo te digo comienza».
- **Flujo de pedido por pasos** (dictado completo): tipo de pedido, datos según el tipo, carta con 3D, plato con «personalizar o agregar», alergias con aviso por plato, pago y comprobante sin perder el pedido, avisos con sonido por estado, Órdenes del día más historial, y cerrar sesión visible.
- **Envíos asistidos**: se quedan como están (el restaurante llama al motorizado).
- **Clientes frecuentes**: va sí o sí y entra en los términos.
- **GitHub**: se agotaron los 2 000 minutos gratis; no se paga nada; se espera al primero del mes y se optimiza la CI.
- **Entregado**: «Mini planificacion (14 de octubre de 2026).md», con 14 preguntas.

### Mañana

- Cerré las aplicaciones que no hacían falta (Opera, WhatsApp, WPS, utilidades de HP) para liberar memoria: de 3,1 GB a 6,6 GB libres.
- **La PC no la apagué yo**: Windows Update la reinició a las 02:54 y a las 02:58 para instalar la actualización de seguridad de octubre.
- **G03b publicado**: el menú se actualiza solo al dar o quitar roles. Respaldo local, migración aplicada y verificada en producción, despliegue en verde.
- **G02b programado** (borrar cajas con bitácora, árbol de bloques movibles, confirmación en todo el panel): pasó las pruebas y una revisión con 17 correcciones; está en la rama `fase/g02b-cajas-y-arbol` (commit `39b08e5`), sin publicar.
- **Entregado**: «Informe del 14 de octubre de 2026.md», «Decisiones pendientes (14 de octubre de 2026).md» (25 puntos) y «Datos del negocio - checklist.md».
- **Tus datos**: cargaste tu clave de Claude en Integraciones y «Probar conexión» funcionó; el RUC ya está en la base de producción.

## 13 de octubre de 2026 (lunes)

- RRHH, contabilidad, activos fijos, Marketing II y III, finanzas avanzadas, personalización, visor 3D, la IA semanal y las fuentes oficiales quedaron en producción.
- Por la noche probaste Gerencia y dejaste la lista de pulido: roles en vivo, alertas de caja, borrar cajas, sucursales y árbol.
- **Entregado**: «El Ojo del Amo - Informe del 13 de octubre de 2026.md» y la maqueta «El Ojo del Amo - Ajustes visuales (DR30).html».
