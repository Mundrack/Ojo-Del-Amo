# 37 · Activos fijos: registro, depreciación, bajas e impuesto diferido (G15)

> Estado: **G15a y G15b hechos** (2026-10-13). G15a es el registro de los
> bienes, el calendario de depreciación (contable y deducible) y el cierre
> de cada mes. G15b son las bajas, los documentos del bien, el cierre del
> ejercicio con el impuesto diferido, los reportes para el contador, la
> toma física con código QR y los asientos en borrador del libro diario
> (`docs/36`). Pedido: R29 de `docs/25` §5.8. Base legal verificada en
> `docs/25` §5.8 y `docs/investigacion/gerencia/activos-fijos.md`.

## 1. Qué es y qué no es

- **Es** el registro de mesas, cocinas, computadoras y demás bienes de cada
  sucursal, con lo que manda su depreciación (costo con instalación y
  transporte, valor residual, revalúo, vida útil en meses y la fecha en que
  quedó disponible para uso) y su depreciación de cada mes en dos columnas:
  la contable (NIIF para PYMES, sección 17) y la deducible (hasta el tope del
  SRI).
- **Calcula como un negocio obligado a llevar contabilidad** aunque este no
  lo esté (decisión del dueño, «contabilidad completa para todos»); el dato
  `keeps_books` del RUC solo cambia lo que se declara.
- **No es** un inventario de insumos (`docs/04`) ni decide qué se capitaliza:
  el umbral lo fija la política contable del negocio y el sistema solo avisa
  cuando un bien queda por debajo.
- **No reemplaza al contador:** las convenciones (el primer mes que se
  deprecia, la tarifa del impuesto diferido, qué pasa con el diferido de un
  bien vendido antes de tiempo) quedan como preguntas en `docs/25` §8.
- Es un módulo vendible: `module_activos`, apagado por defecto.

## 2. Las piezas

| Pieza | Qué guarda | Quién la cambia |
| --- | --- | --- |
| `asset_settings` | El primer mes que deprecia el sistema (lo anterior es saldo de apertura), la tarifa del impuesto diferido y el umbral de capitalización | `assets.manage`; el primer mes no cambia con un mes cerrado |
| `asset_categories` | Las categorías del negocio, cada una ligada a una clase fiscal de la ley (manda el tope) y con una vida útil sugerida | `assets.manage` (R30: se crean nuevas; la clase no cambia si ya tiene bienes) |
| `fixed_assets` | Cada bien: código `AF-0001`, sucursal y RUC, categoría, responsable, factura (con su clave de acceso), costo, residual, revalúo, vida útil, disponible para uso, componentes (`parent_asset_id`), estado | `assets.manage`; lo que cambia el cálculo se congela al cerrar su primer mes |
| `asset_events` | La historia de cada bien (registrado, cambiado, dado de baja, visto o faltante en la toma, documentos) | Solo se agregan filas (regla 20) |
| `depreciation_periods` y `asset_depreciation_lines` | Los meses cerrados de cada RUC y, por bien y mes del calendario, lo contable, lo deducible y las diferencias permanente y temporaria | `assets.close`; inmutables (B14) |
| `asset_disposals` | La baja: tipo, fecha, precio, a qué cuenta entra el dinero, denuncia, y las cifras congeladas (valor en libros, fiscal, resultado contable y fiscal, temporaria revertida) | `assets.manage`; no se deshace |
| `asset_documents` | La ficha de cada archivo (factura, foto, garantía, acta de baja, denuncia) en el bucket privado `asset-documents` | `assets.manage` sube y descarta; el dueño libera; `assets.view` abre con motivo |
| `asset_year_closes` y `deferred_tax_ledger` | El cierre del ejercicio por RUC: la diferencia temporaria que nació y la que se revirtió, por bien, con su impuesto a la tarifa del negocio | `assets.close`; inmutables |
| `asset_counts` y `asset_count_items` | La toma física anual (una abierta a la vez) y lo visto, con su estado | `assets.manage`; cerrada, no cambia |

Los parámetros legales viven en G07 (`docs/02`): `dep_cap_buildings_pct` 5 %,
`dep_cap_machinery_pct` 10 % (instalaciones, maquinaria, equipos y muebles),
`dep_cap_vehicles_pct` 20 %, `dep_cap_it_pct` 33 % (cómputo y software),
`dep_vehicle_value_cap` (USD 35 000) y `asset_record_retention_years` (7).
G15a agrega las versiones de los topes anteriores a 2026 (mismas tasas,
provisionales) para los bienes viejos.

## 3. El calendario de un bien (`asset_schedule`)

Una sola función, determinista, sirve al cierre del mes, al saldo de
apertura, al detalle del bien y a las pruebas:

1. **Contable:** línea recta sobre `costo − residual`, al centavo, desde el
   primer mes (el mismo si quedó disponible el día 1; si no, el siguiente:
   convención mensual, pregunta 51); el último mes absorbe el redondeo.
2. **Deducible:** lo contable sin la parte del revalúo, hasta el tope del SRI
   (`tope anual × (costo − revalúo) / 12`) y sin pasar de la base deducible.
3. **Diferencias:** la **permanente** se pierde (el revalúo; un vehículo con
   avalúo sobre el tope, que no deduce nada; los bienes disponibles antes de
   2023, sin impuesto diferido). El tope del vehículo es el de la LRTI
   art. 10 num. 18, sustituido por la Ley s/n, R.O. 461-S, 20-XII-2023: con
   el avalúo a la fecha de adquisición sobre USD 35 000 «no aplicará ninguno
   de los deducibles» (D92). Bajo el tope, un vehículo deduce como los demás
   bienes de su fecha, también si es de antes de 2023. Las excepciones del
   numeral (blindados, 100 % eléctricos o de 0 emisiones para transporte
   público, comercial y de cuenta propia, exonerados o con rebaja del
   impuesto a la propiedad, y quien solo alquila vehículos) no se modelan:
   las decide el contador (§8). La **temporaria** es el exceso sobre el tope
   y se recupera después de la vida contable, repartida en los meses que le
   faltan a la vida fiscal (`12 × 100 / tope`), el último absorbe.
4. Un terreno no tiene calendario.

**Casos de libro** (`docs/25` §5.8), que son pruebas automáticas:

| Bien | Contable al mes | Deducible al mes | Después de la vida contable |
| --- | --- | --- | --- |
| Cocina de 5 700 con residual 300 a 8 años (tope 10 %) | 56,25 | 47,50 (8,75 temporaria) | 24 meses de 35,00 (420 por año) hasta deducir los 5 400 |
| POS de 1 200 a 36 meses (tope 33 %) | 33,33 (33,45 el último) | 33,00 | 12,00 en el mes 37 |
| Camioneta de 40 000 con avalúo 40 000 | 600,00 | 0,00 (permanente) | nada |
| Camioneta de 2022 de 20 000 con residual 2 000 y avalúo 20 000, a 60 meses (tope 20 %, D92) | 300,00 | 300,00 | nada |
| Camioneta de 2022 de 40 000 con avalúo 40 000 (sobre el tope) | 600,00 | 0,00 (permanente) | nada |
| Licuadora de 2022 (1 200 a 36 meses, tope 10 %) | 33,33 | 10,00 (23,33 permanente) | nada |

## 4. El flujo

1. El dueño o contabilidad pone el **primer mes del sistema** (Ajustes).
   Todo lo del calendario anterior a ese mes es **saldo de apertura**: el
   sistema lo calcula (`asset_balances`) y lo muestra; en los libros va en
   el asiento de apertura de G16a (el contador decide la cifra).
2. Se registran los bienes (Bienes → Nuevo bien), con la vista previa de cómo
   se depreciarán. Un bien de menos del umbral avisa que va a gasto.
3. Cada mes terminado se **cierra** (Resumen o Depreciación): en orden, sin
   saltos, para todos los RUC del negocio. Cada bien aporta los meses de su
   calendario que todavía no están en ningún mes cerrado: uno, o varios si
   se registró tarde (**se pone al día**; las líneas llevan su mes del
   calendario). Un mes cerrado no se repite ni se recalcula.
4. Con `module_contabilidad` encendido, la corrida diaria del libro diario
   (`docs/36` §5) toma cada mes cerrado como origen `depreciation_period`:
   un borrador «Depreciación de MM/AAAA» con el gasto por sucursal contra la
   depreciación acumulada, fechado el último día del mes, con el aviso de
   cuánto no es deducible.
5. Una **baja** (venta, desecho, donación, robo o siniestro) pide los meses
   anteriores cerrados (el bien deprecia hasta el mes anterior), congela las
   cifras y no se deshace. La fecha va desde el primer mes abierto: una baja
   de un mes que la depreciación ya cerró, o de antes del primer mes del
   sistema (saldo de apertura), se rechaza con ese mes en el mensaje, y lo
   de un mes cerrado se corrige con un asiento del contador (D91, F-321).
   En los libros: el dinero a la cuenta elegida (o a
   «Cobros por identificar»), la acumulada contra el costo y la pérdida o
   ganancia a su cuenta, el día de la baja (`asset_event` `disposal:<bien>`).
6. Al terminar el año, con la depreciación cerrada hasta diciembre
   (`asset_year_ready`; el primer ejercicio empieza en el primer mes del
   sistema y puede tener menos de doce meses), el **cierre del
   ejercicio** calcula por bien la diferencia temporaria que nació y la que
   se revirtió (recuperación y bajas) y su impuesto a la tarifa del negocio;
   en los libros, el activo por impuesto diferido contra su ingreso y el
   gasto del diferido revertido, al 31 de diciembre (`deferred:<cierre>`).
7. Los **reportes** del ejercicio: el movimiento por clase fiscal (costo y
   depreciación al inicio, altas, bajas, cargo del año, cierre y neto), la
   conciliación tributaria (contable, deducible, permanente, temporaria), las
   bajas, el cierre con su libro y la base para el 1,5 por mil de Quito
   (activos fijos netos y, con libros aprobados, activo total y pasivo
   corriente; la base la confirma el contador). Cuántos meses van cerrados
   se cuenta contra los del ejercicio desde el primer mes del sistema
   (`months_expected`). En el ejercicio en que empieza el sistema, la
   depreciación inicial es la del día antes de su primer mes (`opening_at`:
   el saldo de apertura, también el de un bien que entró antes ese mismo
   año, cuyo costo va en «Altas», y el de uno que se dio de baja antes de
   ese día, que también sale en «Bajas») y una nota lo dice; la conciliación
   tributaria cuenta solo las líneas de los meses del sistema (lote 4,
   migración `20261103123000`).
8. La **toma física** anual: una abierta a la vez; cada bien se marca visto
   por su código, desde el QR de su etiqueta (abre
   `/admin/activos/toma-fisica?codigo=AF-0001`) o desde la lista; al cerrar,
   lo que no se vio queda como «faltante» en su historia.

## 5. Invariantes

1. Lo cerrado no cambia: eventos, meses y sus líneas, bajas, cierres del
   ejercicio y su libro, lo visto en una toma (triggers `assets_immutable`,
   también para `postgres`; B14).
2. Los meses cierran en orden y sin saltos desde el primer mes del sistema;
   un mes que no terminó no cierra.
3. Lo que manda el cálculo de un bien (costo, residual, revalúo, vida útil,
   disponible para uso, categoría, RUC, avalúo) se congela al cerrar su
   primer mes; un bien dado de baja solo cambia sus notas.
4. Sumas exactas: la contable de la vida útil es `costo − residual`; la
   deducible total es la base sin el revalúo (salvo lo permanente); la
   temporaria neta es cero al terminar la recuperación.
5. Los documentos nunca salen por la API: solo la Edge Function
   `asset-documents`, después de que la base diga que sí; abrir deja huella
   con motivo; se conservan 7 años después de terminar la deducción (o de la
   baja) y los borra `receipt-cleanup`.
6. La seguridad vive en Postgres: `asset_guard` (permiso para todo el
   negocio, módulo encendido), RLS de lectura con `assets.view`, escritura
   solo por RPC.

## 6. Permisos y pantallas

| Permiso | Abre |
| --- | --- |
| `assets.view` | Las seis pestañas (Resumen, Bienes, Depreciación, Reportes, Toma física, Ajustes), abrir documentos con motivo |
| `assets.manage` | Registrar y cambiar bienes, categorías y ajustes, dar de baja, subir y descartar documentos, la toma física |
| `assets.close` | Cerrar meses y ejercicios |

El rol del sistema Contabilidad trae los tres; el dueño, todo. Los bienes no
son datos personales: no piden el acuerdo de confidencialidad.

## 7. Pruebas

- `scripts/sql/verificar-activos.sql` (en la CI): §1 el calendario de los
  casos de libro, el saldo de apertura, el cierre en orden, el bien puesto al
  día, lo congelado, el vehículo sobre el avalúo, el bien de 2022, el revalúo,
  el terreno, las categorías, las validaciones, la lista, el resumen y la RLS;
  §2 la baja (meses previos, cifras, sin deshacer), los documentos de punta a
  punta, el cierre del ejercicio (105,99 de temporaria; 26,50 y 0,25 de
  impuesto), los reportes, la toma física y los tres asientos en borrador
  (94,58 de depreciación; la venta del POS; el diferido).
- `scripts/sql/verificar-sembrador-activos.sql` (B5, en la CI): los siete
  bienes del sembrador cierran tres meses en orden; la apertura de cada uno
  es su calendario anterior; la freidora registrada con el primer mes cerrado
  se pone al día; la baja del POS congela sus cifras; el terreno, la
  licuadora de 2022 y la camioneta sobre el tope; la depreciación de cada mes
  y la baja en los libros.
- `verify:schema` §4b: la matriz de cada función nueva por rol.
- `tests/unit/activos.test.ts`: la vista previa (los mismos casos), el primer
  mes, los meses en texto, las pestañas.
- `tests/e2e/activos.spec.ts`: el dueño registra el POS, ve la vista previa y
  el calendario, cierra el mes pasado y ve sus líneas; `rutas-panel.spec.ts`
  abre todas las pantallas.

## 8. Lo que decide el contador (`docs/25` §8)

Las preguntas 14 a 16 (umbral de capitalización, adecuaciones en local
arrendado, diferido de un bien vendido antes de tiempo) y las nuevas 51 a 54:
la convención del primer mes, la tarifa del impuesto diferido de una persona
natural, la base del 1,5 por mil y la cifra de apertura de la depreciación
acumulada.

Dos nuevas del 3-nov (D92):
- Si algún vehículo del negocio cae en una excepción del tope de la LRTI
  art. 10 num. 18 (blindado, 100 % eléctrico o de 0 emisiones para
  transporte público, comercial o de cuenta propia, exonerado o con rebaja
  del impuesto a la propiedad, o un negocio que solo alquila vehículos): el
  sistema no lo puede marcar y le pone deducible 0 si su avalúo pasa de
  35 000.
- La cifra de apertura de un vehículo sobre el tope adquirido antes de 2024,
  cuando la ley decía «no aplicará esta deducibilidad sobre el exceso»
  (codificación al 20-VI-2023): el calendario usa la regla vigente.

## 9. Pendientes

- DR37 (antivirus): mientras tanto el dueño libera cada documento a mano.
- Un cambio de estimación (vida útil, residual) o un revalúo después de
  cerrar un mes se registra con el contador (asiento manual); el sistema no
  lo recalcula hacia atrás.
- El multi-tenant (H37) debe llamar `asset_seed_categories` y
  `asset_seed_accounts` al crear un negocio.
