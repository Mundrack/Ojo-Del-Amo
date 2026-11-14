# Limpieza del código muerto (E8a, lote 3, 4-nov)

Lo que se borró o se movió del repositorio en el lote 3 (frentes x1, x2 y
x3, ramas `lote3/x1`, `lote3/x2` y `lote3/x3`), y lo que se archivó fuera de
él. La regla la fija D107 (`docs/09`), con la respuesta del dueño a la
pregunta 57: lo que solo usan las pruebas sale de `lib/`. **Nada se borra
sin dejar rastro:** cada eliminación va en su commit, con el porqué, en
`CHANGELOG.md` y aquí, con el lugar donde queda la copia. Nunca se borran
bitácoras ni evidencia.

Cómo se recupera algo borrado del repositorio: `git show <commit>:<ruta>`
con el último commit que lo cambió (la columna «Copia»); cualquier commit
anterior al borrado también lo tiene.

## Del repositorio, frente x1 (código)

| Qué | Dónde estaba | Por qué | Copia | Commit |
| --- | --- | --- | --- | --- |
| El generador de la semilla R37: `plan.ts` (263 líneas), `orders.ts` (299), `baskets.ts` (248), `calendar.ts` (152), `expenses.ts` (87), `people.ts` (249) y `payments.ts` (45); 1 343 líneas | `lib/demo/` | Solo se importaban entre ellos y desde su prueba. Su ejecutor (`npm run demo:sembrar`) se retiró el 28-oct con F-18 y los datos de prueba los siembra B5 (`npm run demo:operacion`). `people.ts` generaba cédulas sintéticas válidas (F-20). D107.1 | git: `plan.ts`, `orders.ts` y `expenses.ts` en `72438fc9`; `baskets.ts` en `9515457d`; `calendar.ts` en `e071e4f1`; `people.ts` en `9ac7a68f`; `payments.ts` en `5c219cb0` | `0b1cdcb4` |
| Su prueba, `demo-plan.test.ts` (338 líneas) | `tests/unit/` | Probaba solo el generador borrado. D107.1 | git: `5c219cb0` | `0b1cdcb4` |
| `ingredientPrice`, `roundToPack`, `PACK_BY_UNIT`, `DEFAULT_PACK` y `DEFAULT_PRICE` | `lib/demo/recipes.ts` | Solo los usaba `plan.ts`. B5 usa `DEMO_RECIPES` e `INGREDIENT_PRICES`, que se quedan. D107.1 | git: `lib/demo/recipes.ts` en `68c0a3bd` | `0b1cdcb4` |
| `Rng.int`, `Rng.chance` y `Rng.poisson` | `lib/demo/rng.ts` | Solo los usaban los archivos borrados; `locations.ts` usa `next`, `pick` y `weighted`, que se quedan. D107.1 | git: `lib/demo/rng.ts` en `68c0a3bd` | `0b1cdcb4` |
| `20261027590000_anticipo_revision.sql` (1 479 líneas), `b115r_migracion.py` (873) y `vigente.py` (20) | `supabase/borradores/` | El `.sql` es idéntico byte a byte a `supabase/migrations/20261027590000_anticipo_revision.sql`, ya aplicada (`cmp` sin diferencias; sha256 `f52428c4…9d81` en los dos). Los dos `.py` son el armador de esa migración del 25-oct (revisión de B11.5) y su ayudante: eran los únicos `.py` del repositorio y nada fuera de `docs/` los usa | git: los tres en `5f9adc35` | `9483f7bf` |
| `detailsError`, `cartCountOf` y `adminDetailsError`, con `DetailsError`, `AdminDetailsError` y `peopleInRange` | `lib/order-flow-pure.ts` | Los validadores del checkout de antes del pedido guiado (F-356): la app valida con `stepError` (`guided-order-pure.ts`) y `panelStepError` (`panel-order-pure.ts`). Eran una segunda copia de una regla de negocio (C2) que solo usaban sus pruebas. Sus casos que la app aplica y no tenían prueba pasaron a `validaciones-vivas-del-pedido.test.ts`. D107.1 | git: `68c0a3bd` | `96066567` |
| `checkoutFormError` y `CheckoutFormError` | `lib/order-payload-pure.ts` | Lo mismo (F-356); `CheckoutForm` y `EMPTY_CHECKOUT_FORM` se quedan. D107.1 | git: `68c0a3bd` | `96066567` |
| `toExplorerParams` | `lib/explorer-pure.ts` | Solo la usaba su prueba; la dirección del Explorador la arma el formulario GET de los filtros (`FiltersBar`, con las casillas `dims` y `metrics` de `ExplorerPicker`), y la de una consulta guardada, `savedQueryParams` (`SavedQueries`). D107.1 | git: `68c0a3bd` | `96066567` |
| `daysBetween` (la de dos `Date`) | `lib/utils.ts` | Solo la usaba su prueba; Marketing usa la suya, de `lib/marketing-pure.ts`. D107.1 | git: `68c0a3bd` | `96066567` |
| `MODULE_PHASES` | `lib/modules-pure.ts` | La pantalla dejó de pintarla con la revisión visual del 3-nov (D113); solo la leía su prueba. La fase de cada módulo sigue en `docs/21`. D107.1 | git: `68c0a3bd` | `96066567` |
| Los tipos `OrderEvent`, `PendingReason` y `ProfileList` | `lib/types.ts`, `i18n/pending.ts` y `lib/marketing-profile-pure.ts` | Nadie los usaba, ni en su archivo. D107.1 | git: `68c0a3bd` | `96066567` |
| `DEFAULT_ERROR_MESSAGE` | `lib/errors.ts` | Solo la usaba su prueba, que ahora compara con `es.errors.default` de `messages/es.json`, el mismo texto. D107.1 | git: `68c0a3bd` | `96066567` |
| `isValidBusinessHour` | `lib/business-pure.ts` | Una línea sobre `invalidHourPart`, que es la regla viva; `business-pure.test.ts` la redefine como ayudante y se borra la prueba que comparaba las dos («es la misma regla»), que quedaba tautológica. D107.3 | git: `68c0a3bd` | `96066567` |
| Las reexportaciones sin uso: `AUDIT_ACTIONS` (de `audit-pure`), `protect`, `restore`, `sameMarkers` y `TranslationRoute` (de `lib/translate/index.ts`), `formatMonthName` (de `lib/utils.ts`) y `PeriodComparison` (de `lib/finance.ts`) | esos archivos | Las pruebas importan del módulo de origen, que no cambia. D107.5 | git: `68c0a3bd` | `96066567` |
| `CsvButton.tsx` de Finanzas (27 líneas) y el de Marketing (41) | `components/admin/finance/advanced/` y `components/admin/marketing/` | Tres copias de la misma descarga de CSV con estilos distintos (C2): la de Inventario estaba dentro de `MovementsCsvButton`. Las reemplaza `components/admin/CsvButton.tsx`; el texto es `admin.marketing.csv`, el único traducido a los 7 idiomas. D107 | git: el de Finanzas en `ff8945d4`, el de Marketing en `17d581e7` | `a3ece6df` |

## Movido a `tests/` (gemelos y valores esperados, D107.2 y D107.3)

Reglas que manda la base o un archivo, escritas otra vez para comprobarlas.
La app no las usa; sus aserciones no cambian. Copia de lo que había en
`lib/`: git `68c0a3bd`. Commit del movimiento: `2a280e03`.

| Qué | Dónde estaba | Dónde quedó | Por qué |
| --- | --- | --- | --- |
| `accessKeyCheckDigit`, `isValidAccessKey`, `invoiceAmounts` e `InvoiceLineInput` | `lib/sri-pure.ts` | `tests/unit/oraculos-sri.ts` | Gemelos de `sri_access_key_check_digit` y de los montos de `prepare_invoice`: la base arma la clave y los montos |
| `dignifiedWage`, `iessContribution` y `personalExpenseCap` | `lib/legal-watch-validate-pure.ts` | `tests/unit/oraculos-vigilante.ts` | Cuentas del aviso que el vigilante no hace (usa `compareValue` y `expectedBasicFraction`, que se quedan) |
| `decodeRoToken` | `lib/legal-watch-sources-pure.ts` | `tests/unit/oraculos-vigilante.ts` | Solo la usaba su prueba |
| `normalizeNorm` | `lib/legal-watch-pure.ts` | `tests/unit/oraculos-vigilante.ts`, como ayudante | Una línea sobre `findNorms` y `normalizeText`, que siguen vivas (D107.3) |
| `quoteForDistance` | `lib/delivery-fee-pure.ts` | `tests/unit/oraculos-pedido.ts` | Gemelo de la tarifa de `create_order`; usa `tiersError`, que sigue viva |
| `cedulaCheckDigit` | `lib/validation.ts` | `tests/unit/oraculos-pedido.ts`, escrito de nuevo | Arma cédulas de prueba; escrito aparte de `isValidCedula` para que la prueba no use la misma suma que valida |
| `belowQuery` y `BELOW_GAP_REM` | `lib/breakpoints-pure.ts` | `tests/unit/celular-tableta.test.ts` | Gemelo de los cortes de `globals.css`; solo esa prueba lo usa |
| `EMPTY_HISTORY_FILTERS` | `lib/order-history-pure.ts` | `tests/unit/ordenes-historial.test.ts` | Un valor esperado; solo esa prueba lo usa |

**Se movió, no se borró:**

- `DEMO_CLIENT_REF_PREFIX` pasó de `lib/demo/plan.ts` a `lib/demo/rng.ts`,
  con su comentario de F-18. Lo usan `limpieza-final.test.ts` y
  `sembrador-operacion.test.ts` para comprobar que nada vuelve a reconocer
  esa marca (D107.7).
- `invoiceFileUrl` pasó de `lib/services/sri.ts` a
  `lib/services/invoice-files.ts`, y `getModuleSwitches` de
  `lib/services/modules.ts` a `lib/services/module-switches.ts`, para que la
  web pública no cargue la reautenticación fuerte del panel (W6; commit
  `9f4e95ce`).
- Las copias de `DAY_MS` (diecisiete) se juntaron en `lib/time-pure.ts`
  (commit `50139c4e`).

**No se tocó:** cinco migraciones ya aplicadas citan `lib/demo/plan.ts` en
sus comentarios (`20261015110000_mapa_sectores.sql`,
`20261016010000_sri_envio_inmediato.sql`,
`20261016020000_cobro_con_comprobante_y_r35.sql`,
`20261016049800_reserva_se_factura_al_consumir.sql` y
`20261027360000_facturacion_apagada_en_produccion.sql`). Una migración
aplicada no se reescribe; la cita se lee con esta tabla.

## Del repositorio, frente x2 (la capa de servicios, D108)

| Qué | Dónde estaba | Por qué | Copia | Commit |
| --- | --- | --- | --- | --- |
| La función privada `call()` (con su `fn as` y su `as never`) | `lib/services/accounting.ts`, `assets.ts`, `asset-documents.ts`, `compliance.ts`, `customers.ts`, `legal-params.ts` y `roles.ts` | Siete copias del mismo ayudante que apagaban los tipos generados (F-357); las llamadas pasan a `callRpc` de `lib/services/rpc.ts`, tipada contra `lib/database.types.ts`. D108 | git: `68c0a3bd` | `e72d37f5` |
| La interfaz `ServiceResult` | `lib/services/content.ts`, `delivery.ts`, `inventory.ts`, `loyalty.ts` y `settings.ts` | Cinco copias; queda una sola en `lib/services/rpc.ts`, que `settings.ts` reexporta. D108 | git: `68c0a3bd` | `e72d37f5` |
| `failureMessage` | `lib/services/settings.ts` | Se movió tal cual a `lib/services/rpc.ts`; `settings.ts` la reexporta, así que sus importadores no cambian. D108 | git: `68c0a3bd` | `e72d37f5` |

## Del repositorio, frente x3 (textos y documentación)

| Qué | Dónde estaba | Por qué | Copia | Commit |
| --- | --- | --- | --- | --- |
| La clave `admin.orders.invoice_prepare` («Facturar», «Invoice», «Rechnung», «Facturer», «Fattura», «Faturar» y «开票») | `messages/es.json:3988` y la misma línea de `en`, `de`, `fr`, `it`, `pt` y `zh` | Ningún componente la usa desde que `19e62d91` (3.2, 20-oct) retiró `components/admin/order-card/OrderInvoiceDialog.tsx`, el único que la pintaba (`{t("invoice_prepare")}`); `grep` sin resultados en `app`, `components`, `lib`, `scripts` y `tests` el 4-nov, y no estaba en `messages/pendientes/`. Lo vio la revisión E8a (F-363). Otras diez claves de `admin.orders` (`invoice_prepared`, `invoice_title`, `invoice_close`, `invoice_type`, `invoice_with_data`, `invoice_name`, `invoice_email`, `invoice_address`, `invoice_submit` e `invoice_queued`) no aparecen en ningún archivo de `app`, `components` ni `lib` (grep del 4-nov): quedan como hallazgo, porque no estaban en la lista de este frente | git: `7c34564f` (la rama `lote3/x3` antes de quitarla) | `67bce8a1` |

## Fuera del repositorio (`herramientas-claude/archivo/2026-10-30/`)

Movido el 4-nov, no borrado. El `README.md` de esa carpeta dice qué era
cada cosa, de dónde salió y cómo se recupera (volver a moverlo a
`herramientas-claude/` con el mismo nombre). Qué se borra de verdad lo
decide el dueño (pregunta del PDF).

| Qué | Dónde estaba | Dónde quedó | Por qué |
| --- | --- | --- | --- |
| 58 `.log` del 15 al 27-oct (`ci-local-*`, `check-*`, `e2e-*`, `esquema-*`, `p2-vitest`, `p2-check-final`, `p3`, `p4` y `p42-check`, `entidades`, `pulido` y `revision-check`) | raíz de `herramientas-claude/` | `logs/` | Salidas de corridas viejas que llenaban la raíz. Son evidencia: 25 archivos de `docs/historial/pruebas/` y dos informes del 29-oct los citan con la ruta de antes; el nombre no cambia |
| Las suites armadas y los mutantes del 15-oct: `p2-*.sql` (18, con los 8 mutantes), `r-*.sql` (5), `r1-conta.sql`, `s-*.sql` (6), `p1fix/`, `priv-prod/`, `p2-textos.json`, `pestanas-textos.json`, `msg-*.txt` (3) y `revision-*.json` (4) | raíz de `herramientas-claude/` | `volcados-y-mutantes-15-oct/` | Del 15-oct, de revisiones ya cerradas |
| `docs10-completo.md`, `plan-de-cierre-2026-10-23.md` y `bloque3-diseno.md` | raíz de `herramientas-claude/` | `duplicados/` | Copias viejas: `docs/10` del 15-oct (en git, blob `42ee63bb`, commit `f2529198`), el plan de cierre de 133 KB (el del repositorio pesa 212 KB) y el diseño que reemplaza `docs/39` |
| `Doc1.docx` | raíz del repositorio (git lo ignora) | `duplicados/` | Igual byte a byte al del escritorio (sha256 `a4940b49…cfda`); el del escritorio no se tocó |
| `aplicar-uno.js`, `consultar-prod.js` y `adaptar-priv-prod.py` | raíz de `herramientas-claude/` | `produccion/` | Herramientas del 15-oct contra producción. `aplicar-uno.js` tenía la exposición de F-237 sin arreglar; lo reemplaza `aplicar-lote.mjs` |

**Se quedan en la raíz** hasta la pregunta del PDF: `npm-proxy.log` (el
servicio sigue vivo), `functions-serve.log` (28-oct), `pesado.lock`, los
borradores `p1-bb79.sql` y `tr-func.sql`, `mapa-110000-a-prod.sql` (lo que
fue a producción: evidencia), los ayudantes del 15-oct (`p2-*.mjs`,
`p2-*.js`, `p1-prueba.mjs`, `login-*.py`, `pr-*.md`, `p2-commit.txt`,
`p2-docs*.md`, `textos-panel.py`, `e2e-local-full.sh`, `verify-local.sh`),
`pendientes-pr/`, los `*-textos.json` del 20-oct, `textos-tr-revision.json`
y `sembrar-local-pedido.sql`. `p2-mutantes.mjs` leía `p2-sql-reaut.sql`,
que ahora está en el archivo: para volver a correrlo hay que devolverlo a
la raíz.
