# 43 · Estrategia de pruebas

**Estado:** base del 23-oct-2026 (B4.6 del plan de cierre), completada el
25-oct (B9.5) con los casos de prueba numerados (§9) y el informe por
iteración (§7). Las cifras de cada nivel, con su fecha, viven en la tabla de
mediciones de `docs/44` (al día el 27-oct). **Marco de referencia:** ISO/IEC/IEEE 29119-2
(procesos), 29119-3 (documentación) y 29119-4 (técnicas) y el glosario ISTQB,
adoptados en la documentación de la tesis; las prácticas que agrupan existían
antes de nombrarlas. No se afirma conformidad.

## 1. Política

- Toda tarea nace con su prueba en el nivel que toca; si no hay prueba
  posible, se declara «hecho, sin prueba nueva» con el motivo (`docs/00` §12).
- Una rama que toca SQL, policies o Edge Functions no se fusiona sin
  `ci:local` o la CI pesada en verde (B10 de `docs/00`).
- Una prueba que pasa al reintento no es «inestable» sin leer su contexto
  (F-28 de `docs/41`).
- Las pruebas dejan la base como estaba (F-72, F-73), no dependen de lo que
  la base ya tenga (con meses sembrados también pasan, F-81) y nunca usan ni
  tocan la cuenta del dueño en su base local (B2, N112 de `docs/23`).
- Toda falla encontrada va a `docs/41` con cómo se encontró; las filas no se
  borran.
- Lo que mueve dinero pasa una revisión adversaria antes de mostrarse.

## 2. Estrategia

**Niveles.** La pirámide está invertida a propósito: la lógica de dinero,
stock y permisos vive en Postgres (D1 de `docs/09`), así que el peso está en
las pruebas de la base y no en las unitarias.

| Nivel | Herramienta | Qué cubre | Dónde |
| --- | --- | --- | --- |
| Unitario | Vitest | Lo puro: `lib/` y `scripts/*-pure.mjs` | `tests/unit/` (la cobertura de `lib/` tiene umbral desde B9.4) |
| Integración SQL | psql como `postgres`, cada bloque en una transacción que se deshace | Reglas de dinero, stock, permisos por rol, contabilidad, RRHH, SRI | `scripts/sql/` (las suites de `suite.json`; cinco siembran un rango corto con el sembrador de B5) |
| Integración por la API | `npm run verify:schema` | La base como la ve PostgREST: rol por función (§4b), invariantes, concurrencia | `scripts/verificar-esquema.mjs` (2 372 verificaciones el 22-oct, sobre base nueva) |
| Privilegios | `npm run verify:privileges` | La lista blanca de EXECUTE contra el catálogo | `scripts/funciones-publicas.json` |
| Extremo a extremo | Playwright (Chromium; celular y tableta emulados; desde T3, WebKit con la pantalla de un iPhone 13 en `smoke`, `pedido-guiado` y `celular-tableta`) | Pantallas y flujos completos, en 7 idiomas donde aplica | `tests/e2e/` (las de Chromium y las 108 de WebKit) |
| Carga | `scripts/carga/create-order.mjs` (`fetch` de Node) | `create_order` por la API pública: 20 pedidos de a uno (p95 ≤ 1 s, T5) y 100 a la vez (T4) | paso `carga` de `ci:local` |

**Tipos.** Funcional; seguridad (RLS, privilegios, CSP, segundo factor);
accesibilidad (axe-core, WCAG 2.2 AA, dos temas); rendimiento (JavaScript
inicial por página); idiomas (`i18n:check`, `i18n:revisar`); regresión (cada
falla de `docs/41` con su prueba).

**Técnicas (29119-4)** con ejemplos del repositorio:

- *Partición de equivalencia y valores límite:* los topes de la IA (0 a 1,50
  por semana, 0 a 6 al mes; `verificar-ia-semanal.sql`), el precio de un plato
  (mayor que cero), la fecha de una reserva (60 minutos a 90 días).
- *Tablas de decisión:* los permisos por rol y por función (matriz §4b de
  `verify:schema`; `pg_temp.mk_staff` en las suites).
- *Transición de estados:* el pedido (nueva → preparando → entregado; el
  pago aparte) y la factura (pendiente → enviada → autorizada o devuelta).
- *Concurrencia y carga:* 20 pedidos contra 10 unidades de stock (`verify:schema` §6);
  100 pedidos de la web a la vez, cada uno con su IP y su teléfono
  (`scripts/carga/create-order.mjs`);
  el candado del tope de la IA con dos sesiones (`verificar-candado-ia.mjs`) y
  el orden de los bloqueos en las cuentas de una reserva
  (`verificar-bloqueo-reservas.mjs`, F-69) y en los insumos de la tarea de
  vencidos (`verificar-bloqueo-stock.mjs`, F-16a).
- *Comparación con un oráculo:* la regla que manda la base, escrita otra vez
  y aparte para comprobarla, vive en `tests/unit/oraculos-sri.ts` (el dígito
  de la clave de acceso y los montos de la factura, gemelos de
  `sri_access_key_check_digit` y `prepare_invoice`),
  `tests/unit/oraculos-vigilante.ts` (las cuentas del vigilante legal) y
  `tests/unit/oraculos-pedido.ts` (la tarifa por distancia de `create_order`
  y el dígito de la cédula); la app no los usa (D107.2). La CSP servida se
  compara con `lib/csp.ts` (CP-25).
- *Revisión adversaria:* lo que mueve dinero (P4, 6.1 B; F-58 a F-70).

**Criterios de entrada y de salida.**

- Entrada a la integración: `npm run check` en verde.
- Salida de un bloque: `check` + `build` + su prueba propia + `ci:local --guardar`
  si tocó SQL, policies o Edge Functions + documentación en el mismo commit.
- Salida de una publicación: la revisión del dueño en local (con su acta), su
  permiso y los humos de solo lectura en producción.

## 3. Qué no se prueba y por qué

| Qué | Por qué | Cuándo |
| --- | --- | --- |
| El SRI en producción | Solo el ambiente de pruebas (1); producción espera el RUC y la firma del restaurante | 9.4 (B11) |
| Cobros reales con PayPhone | Falta el sandbox y las claves del dueño | 9.3 (B11) |
| Firefox | Decisión de alcance (`docs/07`, «Navegadores»): Chromium entero y WebKit en tres specs | — |
| La corrida de 100 pedidos sobre la base del dueño | Crea y borra unos 120 pedidos: solo corre sobre una base nueva (F-106) | `ci:local` final (B3.3) |
| Lighthouse en la CI | Sin minutos de GitHub Actions hasta el 1-nov; se mide en local con `scripts/medir-lighthouse.mjs`, con fecha | Cuando haya minutos |

## 4. Qué no se versiona y por qué

- `../herramientas-claude/` (fuera del repositorio): los humos que leen
  producción con ids reales, las conexiones directas, la entidad de pruebas
  del SRI (con datos personales del autor) y los respaldos (los cifrados de
  producción y los de la base local). Los humos de solo lectura sin datos
  propios pasan a `scripts/humo/` (B3.9).
- `.env.local`, la firma `.p12` y la llave del respaldo: secretos.

## 5. Entorno de pruebas

- Supabase local en Docker (`docs/08`), con las Edge Functions en modo
  simulado (SRI, PayPhone, avisos push). El SRI de pruebas de verdad solo se
  usa desde la PC del autor, a propósito (`docs/22` §3.4).
- Cuentas: `pruebas@local.test` (admin de las e2e) y un cliente nuevo por
  corrida; la del dueño (`admin@local.test`) no se toca.
- Una base que dura: cada prueba se aísla de lo que ya haya (`docs/08`).
- Las e2e esperan un estado, no un tiempo: que React tome la página
  (`settle` en `tests/e2e/helpers.ts`), un texto o una respuesta de la base.
  Desde el lote 6 quedan tres esperas a propósito: `accesibilidad.spec.ts`
  espera 3,5 s después de `settle` porque las entradas de Framer Motion no
  dejan ninguna marca al terminar y axe mediría el contraste a media
  opacidad (con `prefers-reduced-motion` la opacidad igual se anima);
  `csp.spec.ts` espera, después de `settle`, a que no quede ningún pedido de
  red, para que los trozos de JavaScript diferidos ya hayan cargado (y
  violado la CSP, si fuera el caso); y `traducir-al-guardar.spec.ts` hace lo
  mismo antes de comprobar que *no* aparece el aviso del traductor ni un Web
  Worker: la traducción pendiente arranca en un `requestIdleCallback` después
  de hidratar y, si arrancara, lo primero que haría es bajar su módulo, así
  que no hay un estado que esperar.
- La base local del dueño se respalda antes de un `db reset`
  (`scripts/respaldar-local.mjs`).

## 6. Datos de prueba

- Marcas para borrarlos (`PRUEBA`, `client_ref` de prueba) y borrado por id
  al terminar; los módulos vuelven a como estaban (`moduleIsOn`, F-73).
- Datos con fechas variadas por módulo: el sembrador de B5
  (`npm run demo:operacion`, `docs/08`): semanas o meses de operación con
  fechas reales, de los tickets a los activos fijos, reproducibles por
  semilla (la misma semilla da los mismos datos: `verificar-sembrador-tickets.sql`
  §9) y que se borran dejando la base como estaba (§10). Las seis suites
  `verificar-sembrador-*.sql` siembran su propio rango corto con el mismo
  generador y comprueban cada módulo contra sus reglas (la del mapa,
  `verificar-sembrador-mapa.sql`, siembra los últimos cien días para cruzar el
  plazo de las coordenadas: sector y celda de la función de la app, la
  privacidad, un teléfono por cliente y el mapa con k personas; D96); la
  siembra de tres meses se corre aparte, en la base del dueño, para su
  recorrido.
- Los datos de prueba siguen las reglas del negocio (D96): sin sueldos como
  gasto (salen solo de RRHH), cada domicilio con su sector y sus coordenadas
  solo dentro del plazo, y un teléfono de prueba por cliente de fantasía.
- Sin datos personales reales: consumidor final o RUC de prueba, nombres de
  fantasía y teléfonos `0900002NNN` (prefijo sin asignar, F-20).
- Lo que las pruebas automáticas dejaron en la base local del dueño se borra
  con `scripts/limpiar-restos-de-pruebas.mjs` (`docs/08`): por patrones
  exactos y por el camino de la app (un asiento aprobado se revierte, no se
  borra), con respaldo antes; nunca una cuenta de dueño, y lo de la IA
  simulada, que también puede ser del dueño, solo con
  `--incluir-ia-simulada`.

## 7. Registro de ejecución e informes

- **Registro de cada corrida:** `docs/historial/pruebas/`
  (`npm run ci:local -- --guardar`), desde el 15-oct.
- **Informe por iteración:** uno por bloque del plan, en
  `docs/historial/pruebas/informe-<bloque>.md`, con esta forma: objetivo; qué
  se probó (los CP de §9 y lo nuevo); resultados por nivel, con su número y su
  fecha; lo que no se pudo correr y por qué; las fallas abiertas a partir de
  la iteración (`docs/41`); y la decisión de publicar. El primero es el de B9
  (`informe-b9.md`).

## 8. Cómo se mide

- `node scripts/medir-calidad.mjs --db`: las cifras del modelo de calidad
  con su fecha (`docs/44`).
- `npm run test:coverage`: la cobertura de `lib/` con su umbral (un punto por debajo de lo medido; lo corre `npm run check` y la CI).
- `tests/e2e/rendimiento.spec.ts`: el JavaScript inicial por página.
- `scripts/carga/create-order.mjs` (paso `carga` de `ci:local`): el p95 de un
  pedido de a uno y la latencia y los errores con 100 a la vez.
- `node scripts/medir-lighthouse.mjs`: Lighthouse en la app local (portada,
  carta y pedido), con el resumen en `docs/historial/pruebas/`; el
  rendimiento de la laptop no se compara con el de producción.
- `/api/health` con un monitor externo: la disponibilidad (cuando el dueño cree
  la cuenta, Q-B4.2).

## 9. Casos de prueba numerados (CP-NN)

Los casos que sostienen cada requisito del anteproyecto (`docs/45`), con la
técnica de 29119-4 que usan, el nivel y dónde corren. Cada uno cita su prueba
real; la fila N o R de `docs/23` dice además el código que cumple el
requisito. No son todos los casos: son los que se muestran al jurado.

| CP | Requisito | Qué se prueba | Técnica | Nivel | Dónde | Resultado esperado |
| --- | --- | --- | --- | --- | --- | --- |
| CP-01 | RF-01, RNF-01 | Un precio manipulado (0,01 USD por un rack de cordero) | Partición de equivalencia | API | `verify:schema` §5 | La base cobra el precio real (N1) |
| CP-02 | RF-01, RF-05 | 20 pedidos a la vez contra 10 unidades de stock | Concurrencia | API | `verify:schema` §6 | 10 aceptados, 10 «agotado» y el stock en 0, nunca negativo (N2) |
| CP-03 | RF-01 | El mismo pedido enviado dos veces (`client_ref`) | Transición de estados (idempotencia) | API | `verify:schema` §5 | Devuelve el mismo pedido y no descuenta dos veces (N17) |
| CP-04 | RF-01, RNF-01 | Los topes de intentos por IP, por teléfono y global | Análisis de valores límite | API | `verify:schema` §5b y §5c | `rate_limited` al pasar el tope; inventar cabeceras no lo evita (N5, N18) |
| CP-05 | RF-01 | Confirmar por transferencia sin la captura y subirla después | Transición de estados | SQL y e2e | `verificar-comprobante-despues.sql` §1, §2, §6 y §7; `pagos.spec.ts` | El pedido nace con su plazo y la captura llega desde el seguimiento (N115) |
| CP-06 | RF-01, RF-02 | Sin la captura la cocina no empieza y al vencer el plazo se anula | Transición de estados | SQL | `verificar-comprobante-despues.sql` §3 y §4 | «Preparando» se rechaza; la tarea lo cancela y devuelve el stock (N116) |
| CP-07 | RF-01, RNF-08 | Los términos se aceptan una vez por teléfono | Tabla de decisión | Unitaria y e2e | `legal-consent-pure.test.ts`, `pedido-guiado.spec.ts` | La segunda compra dice «Ya aceptaste…»; si cambia la versión, vuelve la casilla (N118) |
| CP-08 | RF-01, RNF-08 | Las alergias de la cuenta, con autorización, en cada plato | Partición de equivalencia | SQL y e2e | `verificar-alergias-cuenta.sql` §1–§5, `alergias-cuenta.spec.ts` | Se marcan solas y se borran cuando el cliente quiere (N119) |
| CP-09 | RF-01, RNF-04 | El pedido guiado en cuatro anchos, en Chromium y en WebKit | Partición de equivalencia (anchos de pantalla) | e2e | `pedido-guiado.spec.ts` | Ningún texto se sale y la página no se desliza de lado |
| CP-10 | RF-02 | Volver a la cocina solo con un motivo de la lista | Tabla de decisión | SQL y e2e | `verificar-decisiones-del-flujo.sql` §1–§2, `cancelar.spec.ts` | Sin motivo se rechaza; el motivo queda en el evento y en la bitácora (N121) |
| CP-11 | RF-02, RF-05 | Cancelar, reactivar y borrar un pedido | Transición de estados | API | `verify:schema` §7 | El stock vuelve exacto (N6) |
| CP-12 | RF-02 | Anular con autorización desde la preparación | Transición de estados | e2e | `cancelar.spec.ts` | Pide el motivo y la contraseña de quien autoriza (P4) |
| CP-13 | RF-02, RNF-01 | El panel sin sesión y con la sesión de un cliente | Partición de equivalencia (roles) | e2e y API | `smoke.spec.ts`, `cuenta.spec.ts`, `verify:schema` §4 | Sin sesión, al login; un cliente, a la portada (N9) |
| CP-14 | RF-03 | Cédula y RUC con un dígito verificador malo | Análisis de valores límite | Unitaria y API | `validation-y-errores.test.ts`, `verify:schema` §5 | Se rechazan antes de emitir (N8) |
| CP-15 | RF-03 | Repetir el cobro de una orden, y el número de la factura | Transición de estados (idempotencia) y comparación con el punto de emisión | SQL y e2e | `verificar-sri.sql`, `cobro.spec.ts`, `facturacion-secuencial.spec.ts` | Una sola factura por orden, con su secuencial sin huecos; la factura lleva el establecimiento, el punto y el «siguiente secuencial» de su caja, y una caja con 8909 en Configuración → Facturación factura …-000008909 y queda en 8910 (lote 6; las e2e, escritas: falta la corrida de E11) |
| CP-16 | RF-04 | Una reserva sin platos o con 0, 51 o «muchas» personas | Análisis de valores límite | API, unitaria y e2e | `verify:schema` §5d, `validaciones-vivas-del-pedido.test.ts`, `pagos.spec.ts` | `empty_cart` e `invalid_input`; de 1 a 50 sí (N91) |
| CP-17 | RF-04 | Cambiar la fecha de una reserva con sus cuentas | Transición de estados | SQL y e2e | `verificar-reservas.sql` §10, `reservas-panel.spec.ts` | Solo mientras la cocina no empezó, dentro de 90 días (N125) |
| CP-18 | RF-04 | Cancelar una cuenta de una reserva | Tabla de decisión | SQL y e2e | `verificar-reservas.sql` §11, `reservas-panel.spec.ts` | Su parte del anticipo pasa a las otras cuentas o se devuelve (N126) |
| CP-19 | RF-04, RNF-02 | Dos sesiones a la vez sobre las cuentas de una reserva | Concurrencia | Dos sesiones | `verificar-bloqueo-reservas.mjs` | No se traban: una espera a la otra y la reserva queda cerrada (F-69) |
| CP-20 | RF-05 | Los formularios del panel con datos que no sirven | Análisis de valores límite | Unitaria y e2e | `entradas-externas.test.ts`, `accesibilidad.spec.ts` | Precio mayor que 0 y cantidades de 0 o más; el campo queda marcado y con el foco (N33) |
| CP-21 | RF-06 | Cerrar un mes con la operación sembrada | Basada en escenarios | SQL | `verificar-sembrador-contabilidad.sql` §7 | El mes cierra con más de 150 orígenes (N114) |
| CP-22 | RF-06 | La nómina completa | Tablas de decisión y valores límite | SQL y e2e | `verificar-rrhh.sql` §4a–§4j, `rrhh.spec.ts` | Los cálculos de la base cuadran (R26), en la SQL; la e2e (lote 6, escrita: falta la corrida de E11) comprueba que una ficha de 600 gana 600 con un aporte personal de 56,70 y neto = ingresos − descuentos, que la tabla y el rol impreso dicen lo de la base, y que la salida registrada da el neto de la simulación |
| CP-23 | RNF-01 | Quién ejecuta cada función de `public` | Tabla de decisión (rol × función) | API y catálogo | `verify:schema` §4b, `verificar-privilegios.mjs` | El catálogo es igual a la lista blanca y a las migraciones (N4) |
| CP-24 | RNF-01 | La API sin escritura directa ni TRUNCATE | Revisión del catálogo | Catálogo y API | `verify:schema` §2, `verificar-privilegios.mjs` | 0 diferencias (N3, F-121) |
| CP-25 | RNF-01 | La CSP con nonce y las cabeceras de seguridad | Comparación con un oráculo (`lib/csp.ts`) | e2e | `smoke.spec.ts` | La CSP servida es la de `lib/csp.ts` (N10) |
| CP-26 | RNF-02 | Toda página abre sin «error de nuestro lado» ni 404 | Basada en escenarios | e2e | `rutas.spec.ts`, `rutas-panel.spec.ts` | Cada ruta abre (N62); desde el lote 6 el panel se mira después de hidratar (F-122), con su título de nivel 1 y sin errores de JavaScript sin atrapar |
| CP-27 | RNF-03 | 100 pedidos de la web a la vez y 20 de a uno | Carga | API | `scripts/carga/create-order.mjs` | 0 errores; p95 de a uno de 1 s como mucho |
| CP-28 | RNF-04 | WCAG 2.2 AA en 18 pantallas y dos temas, también con el aviso de un campo | Revisión automática (axe-core) | e2e | `accesibilidad.spec.ts` | 0 violaciones |
| CP-29 | RNF-04 | El foco de las ventanas con el teclado y en Safari | Basada en escenarios | e2e | `teclado.spec.ts`, `celular-tableta.spec.ts` (WebKit) | El foco entra, Tab no sale, Esc cierra y el foco vuelve (N129, F-144) |
| CP-30 | RNF-05 | Siete idiomas sin textos fijos y la traducción en el servidor | Revisión estática y transición de estados | Unitaria y SQL | `npm run i18n:check`, `verificar-cola-traduccion.sql` §2–§6 | Ninguna clave falta; lo que cambia en la carta se encola y se traduce (N11, N131) |
| CP-31 | RNF-06 | Tipos, lint, formato, código muerto y cobertura | Revisión estática | `npm run check` | `package.json` | Falla si algo baja (N27) |
| CP-32 | RNF-07 | Los datos del negocio viven en la base | Partición de equivalencia (anon, cliente, dueño) | API | `verify:schema` §7e | anon lee la RPC sin columnas internas; un cliente, `forbidden` (N38) |
| CP-33 | RNF-08 | Acceso, portabilidad y supresión, columna por columna | Comparación con listas versionadas | API | `verify:schema` §8 | Cada dato personal se exporta o se anula (N23) |
| CP-34 | RNF-08 | Contacto a los 90 días y facturas a los 7 años | Análisis de valores límite (fechas) | API | `verify:schema` §7b | Se borra o se anonimiza en su plazo, y repetir no cambia nada (N7) |
| CP-35 | RF-06 | El impuesto a la renta de 2026 con la tabla oficial del SRI | Análisis de valores límite (tramos de la tabla) | SQL | `verificar-nomina-revision.sql` §1 | 50 000 → 5 821,25 y 120 000 → 28 288,28; con la tabla anterior daba 5 822,50 (F-199) |
| CP-36 | RF-01, RNF-02 | El alta de un plato con alérgenos cuando falla la segunda llamada | Transición de estados (con un cliente de Supabase de mentira) | Unitaria y e2e | `plato-nuevo-con-alergenos.test.ts`, `gastos-menu.spec.ts` | Nace oculto y se muestra con sus alérgenos guardados; si fallan, queda oculto y vuelve su id para reintentar sobre él, sin crear otro (D59, F-319) |
| CP-37 | RF-06 | El rol general para el contador y las provisiones de la nómina contra su pasivo, también el mes del pago de un décimo acumulado, unas vacaciones gozadas y una salida | Comparación con un oráculo (la regla del gasto del mes escrita otra vez), tabla de decisión (quién, motivo, estado) y mutantes | SQL, unitaria y e2e | `verificar-rol-general.sql` §1–§5, `verificar-contabilidad.sql` §2, `rol-general-csv.test.ts`, `provisiones-de-nomina.test.ts`, `rrhh.spec.ts` | Noviembre: 441,83 pagados y 40,13 de gasto del D13 (lo pagado − lo provisionado), y el costo cuadra; 15 días de vacaciones salen de la provisión (costo 440,13); con los pagos y una salida, 2.1.09, 2.1.10 y 2.1.11 vuelven a cero; las 55 columnas cumplen sus cuatro controles; sin permiso de nómina, sin motivo o con la nómina vieja, no se baja; cada descarga queda en la bitácora (D54, D68; F-278, F-279, F-298) |
| CP-38 | RF-05 | La producción posible con insumos compartidos, un insumo que se acaba, variantes, combo, IVA y permisos | Comparación con el caso de libro resuelto a mano (`docs/38` §8), invariantes (nunca pasa del stock ni de «si solo») y mutantes | SQL, unitaria y e2e | `verificar-produccion-posible.sql` §1–§7, `produccion-posible.test.ts`; `inventario.spec.ts` siembra un plato con una receta de prueba (2 de un insumo con 10) y su fila dice 5 «si solo» (las cifras con insumos compartidos, variantes, combo e IVA las prueban la SQL y la unitaria) | En la SQL y la unitaria, el caso de la prueba vieja da 1 Rack y 2 Hamburguesas, 15,00 (la suma de máximos daba 25); acabado un insumo, los demás platos siguen; el dueño y `finance.view` ven la misma cifra; Compras completa el mínimo efectivo (D48, F-307, F-322) |
| CP-39 | RF-06 | El mapa de calor de ventas: la celda por la hora de Quito, la reserva a la hora reservada, la invariante con daily_points, los filtros, el eje del horario y quién lo lee | Comparación con un caso resuelto a mano (`docs/38` §9), invariante (Σ celdas = Σ daily_points), partición de equivalencia de los filtros y mutantes | SQL, unitaria y e2e | `verificar-finanzas-calor.sql` §1–§4, `finanzas-calor.test.ts`, `finanzas-calendario.test.ts`, `finanzas-calor.spec.ts` | Martes 12 h = 40,00 en 2 pedidos (sin el 10 %); viernes 23 h = 11,50 aunque en UTC sea sábado y esté fuera del horario; la reserva solo en julio; Σ celdas = daily_points; sin finance.view, forbidden; 18 mutantes mueren (D49) |
| CP-40 | RF-05, RNF-01 | La fecha y la unidad de una compra | Análisis de valores límite (hoy, mañana, el primer día del mes, 7 y 8 días atrás) y partición de equivalencia (insumo elegido, por nombre, sin sumar, del hogar) | SQL y unitaria | `verificar-gastos-y-compras.sql` §1–§2, `compras-reglas.test.ts` | Nunca futura; hacia atrás hasta el mes en curso o 7 días, lo más antiguo; la semilla con su bandera; ligada a un insumo, en su unidad (`invalid_unit`, sin tocar el stock) (D89; F-317, F-318) |
| CP-41 | RF-05 | Un ajuste que baja el stock y un insumo que se archiva | Tabla de decisión (ajuste o merma, sube o baja, con o sin motivo) y transición de estados (activo, archivado) | SQL, unitaria y e2e | `verificar-inventario.sql` §4, `compras-reglas.test.ts`, `inventario.spec.ts` | Bajar lleva motivo de 3 a 300; se archiva solo en 0; archivado, no entra en una receta ni se ajusta, y el valor no lo cuenta (D90; F-326, F-327) |
| CP-42 | RF-05, RF-06 | El último día de un gasto y la fecha de una baja contra los meses cerrados | Análisis de valores límite (el fin del último mes cerrado, el primer mes abierto, el inicio de los libros y del sistema) | SQL | `verificar-gastos-y-compras.sql` §3, `verificar-activos.sql` §2 | Un gasto del local no mueve días de un mes cerrado y una baja va desde el primer mes abierto; lo de antes, con un asiento del contador (D91; F-321, F-324) |
| CP-43 | RNF-08 | La huella del precio, la visibilidad, el objetivo y las variantes de un plato, de la receta, de la compra, del alta de un gasto y de los permisos de un rol | Partición de equivalencia (dueño, Contabilidad, quien ve el inventario; local y hogar; API y sesión directa) y mutantes | SQL y unitaria | `verificar-bitacora-por-area.sql` §7–§8, `gastos-inventario-sql.test.ts`, `bitacora-huella-dinero.test.ts` | Una fila por campo con el antes y el después; Contabilidad no ve el hogar ni la carta; un rol guarda lo agregado y lo quitado; nada se frena por el tamaño (F-323) |
| CP-44 | RF-06 | El tope del avalúo de un vehículo de antes de 2023 | Análisis de valores límite (bajo y sobre USD 35 000) | SQL | `verificar-activos.sql` §1 | Bajo el tope deduce como los demás bienes de antes de 2023 (300,00 al mes en el caso); sobre el tope, nada (LRTI art. 10 num. 18; D92; F-320) |
| CP-45 | RF-05, RF-06 | La tabla de la nómina y el rol impreso enseñan lo que trae el rol general (el total de ingresos y las horas de cada rubro), y los CSV de Finanzas e Inventario llevan la coma decimal que un Excel en español toma como número | Comparación con un oráculo (los roles de libro N-2, N-1 y J y el formato de Contabilidad), revisión del código del componente y mutantes | Unitaria y e2e | `nomina-pantalla.test.ts`, `csv-coma-decimal.test.ts`, `rrhh.spec.ts` | En la unitaria, total de ingresos − descuentos = neto (602,49 − 45,55 = 556,94); la e2e compara cada columna de la tabla con el rol de la base y los totales en centavos; «Horas suplementarias · 10 h» solo en los cuatro rubros de horas; los montos con dos decimales y la coma («-751,40»), y las cantidades y los costos unitarios con los decimales de la base («-0,125», «2,3333»); ninguna cifra con punto (D99; F-299, F-300, F-301) |
| CP-46 | RF-06 | Finanzas con cifras: los Resultados de un mes, la proyección al cierre y los ingresos de hoy | Comparación con la base (la RPC de cada pantalla) y con lo sembrado | e2e | `finanzas-cifras.spec.ts` | Mayo de 2023 suma exactamente los dos pedidos y el gasto sembrados (+42,50 de ventas, +40,00 de gastos, +2,50 de resultado) y la tabla dice lo de `finance_pnl`; anulado el gasto, sale; con dos ventas sembradas (una de hoy con envío, que lleva IVA, y una de hace 6 días, el día de la semana de mañana) la proyección del Resumen es la de Proyección y la de `finance_projection` sin IVA, mayor que cero y distinta de la cifra con IVA y de la lineal (D111, F-398); los ingresos de hoy del Resumen y del Diario son los de `daily_points` (lote 6; escrita: falta la corrida de E11) |
| CP-47 | RF-05 | El stock de punta a punta: una venta con receta, su cancelación y una compra al stock | Transición de estados | e2e | `inventario-venta.spec.ts`, `compras-stock.spec.ts` | La venta deja 8 de 10 y su movimiento con el pedido; cancelada desde la tarjeta, vuelve a 10; la compra de 3 kg sube a 3 y suma 7,50 en el día; anulada, vuelve a 0 (lote 6; escritas: falta la corrida de E11) |
| CP-48 | RF-05, RNF-07 | El stock de cada sucursal con dos sucursales: vender, comprar, ajustar y trasladar (D117) | Transición de estados y partición de equivalencia (sucursal y entidad legal) | SQL y e2e | `verificar-stock-por-sucursal.sql`, `inventario-sucursales.spec.ts` | Cada sucursal descuenta y suma su propio stock; la venta en una sucursal sin stock da «agotado» aunque otra tenga; el traslado conserva el total, pide la misma entidad y deja sus dos movimientos «traslado»; el costo de ventas del día va por sucursal y por entidad (lote 6; la e2e, escrita: falta la corrida de E11) |
| CP-49 | RF-02, RNF-01 | Con Envíos encendido, quién pasa un domicilio a «En camino», y una salida de caja mayor que lo esperado (D118) | Tabla de decisión (rol, módulo y estado) | SQL y e2e | `verificar-envio-por-el-despacho.sql`, `verificar-caja-retiros.sql`, `envios.spec.ts` | El encargado de caja no lo pasa ni con el botón ni por la API, y el domicilio no nace así por `create_order`; el dueño lo despacha; una salida o un retiro que deja lo esperado bajo 0 lo autoriza otra persona, que lo ve al autorizar (lote 6; la e2e, escrita: falta la corrida de E11) |
| CP-50 | RF-06 | La compra que sumó al stock y la que no, en los libros con el inventario perpetuo y en una sucursal de otra entidad (D120 y D121) | Tabla de decisión (método, insumo, sumó o no, sucursal) | SQL y unitaria | `verificar-contabilidad.sql` §18 y §19, `compra-sin-stock-sql.test.ts` | Solo la que sumó va a Inventario; la otra, al costo de alimentos, como en Finanzas; las dos en su sucursal y en su entidad; con todo aprobado, el inventario de los libros es la suma de los movimientos (lote 6; falta la corrida de E11) |
