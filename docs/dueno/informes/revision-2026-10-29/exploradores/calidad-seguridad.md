# Explorador «calidad-seguridad» (plan maestro, 29-oct madrugada)

> Informe de solo lectura de un agente Fable/Opus del flujo de planificación. Lo que dice se verifica antes de darlo por hecho (plan, §14.6).


# Explorador «calidad-seguridad»: informe de solo lectura (29-oct-2026)

Las rutas son relativas a `C:\Users\mateo\WORK SPACE\OjoDelAmo\Ojo-Del-Amo`, salvo que diga otra cosa. No modifiqué nada en el repositorio, ni en la base, ni en git. No leí `supabase/functions` del árbol de trabajo: todo lo que cito de ahí sale de `git show HEAD:…`. Mis scripts de solo lectura (Python `-I`) están en `C:\Users\mateo\AppData\Local\Temp\claude\C--Users-mateo-WORK-SPACE-OjoDelAmo-Ojo-Del-Amo\25efdbcb-21cb-43f0-8933-24c22f0736a9\scratchpad\calidad\scripts\` (`rpc_ok.py`, `client_server.py`, `exports_only_tests.py`, `sql_security.py`, `magic.py`, `lib_texts.py`, `legal_texts.py`, `pdfmeta.py`, `ruc_docs.py`) y se pueden volver a correr. Ninguna salida contiene datos personales.

## 0. Lo más importante

1. **Las reglas duras se cumplen.** Hay 0 `any`, 0 `@ts-ignore` y 0 `process.env.X!`. Tampoco hay `console` fuera de `lib/log.ts` y `lib/site.ts`, ni componentes de cliente que importen módulos de servidor (0 de 432). Ninguna pantalla llama `.from(`/`.rpc(` directamente. Ningún archivo de app/, components/ o lib/ pasa de 300 líneas, salvo `lib/database.types.ts`, que es generado. No hay TODO ni código comentado.
2. **`docs/00` está desfasado en varios puntos.** C1 sigue en 🟡 aunque la lista de excepciones está vacía. §2 dice que la única API es `/api/csp-report`, pero también existe `/api/health`. S10 habla de Next 16.3.8 y hoy es 16.4.3. S13 dice «sin correr todavía». D1 sigue diciendo que los datos del responsable van en `lib/legal.ts`. Además, los cambios del 27 y 28-oct no tienen fila en el historial.
3. **La deuda de arquitectura más clara es la capa de servicios.** Tiene mucho código repetido: `ServiceResult` definido 5 veces, el ayudante `call()` copiado en 13 servicios y 23 `as never` que apagan los tipos generados de los argumentos de las RPC.
4. **Hay código muerto que knip no ve,** porque `knip.json` toma las pruebas como punto de entrada. Son 1 343 líneas de `lib/demo/` que quedaron tras retirar la semilla R37 (commit `72438fc`) y unos 20 exports que solo usan las pruebas.
5. **Seguridad estática en verde.** Las 152 tablas de `public` tienen RLS. Las ≈730 funciones `SECURITY DEFINER` fijan `search_path` en su versión vigente. Las 3 vistas están revocadas. Los buckets sensibles son privados y la CSP lleva nonce. **Falta una puerta automática que falle si una tabla nace sin RLS:** solo la mide `scripts/medir-calidad.mjs`.
6. **Filas abiertas de seguridad en `docs/41`:** F-242 (alta, en la rama, sin `ci:local`), F-243 (alta, la llave de age en el Escritorio), F-234 (174 `.sql` sin cifrar en `C:\Users\mateo\respaldos-ojodelamo`), F-237 (`aplicar-uno.js`), F-239, F-241, F-18 y F-238.
7. **Los términos y la política (versión `2026-10-09`) contradicen el sistema actual:** el envío, las reservas con anticipo, las devoluciones, el 10 % de servicio, la factura y la lista de proveedores. La propia web dice «Anticipo retenido según la política de reservas», pero esa política no está publicada en ninguna parte.
8. **Riesgo operativo:** `npm run build` a secas en esta carpeta toma `.env.local` (producción) y mete en el JavaScript del navegador la URL y la clave pública de producción. `app-local.mjs servir-build` sirve cualquier `.next` sin comprobarlo. Para la app local del dueño, el build se hace con `npm run ci:local -- --solo build`.
9. **El `ci:local` completo dura 33–41 min en la laptop, no 12–16.** Las e2e solas toman 30–37 min (370 pruebas). El dato es de `docs/historial/pruebas/2026-10-27-fase-b9-cierre-4/6/7.md`.
10. **Los PDF del dueño se hacen así:** Markdown → `md2html.py` → HTML → `render.cjs` (el Chromium de Playwright del repo). Las herramientas solo existen en el scratchpad de la sesión (§6).

---

## 1. `docs/00`: cada regla y su estado real hoy

| Regla | Qué dice `docs/00` | Qué encontré (verificado) |
| --- | --- | --- |
| **C1** ≤300 líneas | 🟡 (`docs/00:190`) | **En la práctica ✅.** `scripts/excepciones-max-lines.json` tiene `"files": []`. De los 996 archivos de app/, components/ y lib/, solo `lib/database.types.ts` (6 577 líneas, ignorado por ESLint) pasa de 300. Hay 26 archivos entre 285 y 300: `lib/types.ts`, `lib/order-tracking.ts` y `lib/admin-orders-pure.ts` tienen exactamente 300. Fuera de la regla: `scripts/verificar-esquema.mjs` (15 411 líneas) y `supabase/functions/sri-invoices/index.ts` (813, en HEAD). |
| **C2** sin duplicación | ✅ | Hay duplicación de infraestructura (§1.1). Además, `lib/sri-pure.ts:73` `invoiceAmounts` es un «gemelo de `prepare_invoice`» que solo usan las pruebas. |
| **C3** sin números mágicos | 🟡 | Se confirma el 🟡. `components/admin/config/billing/IssuerForm.tsx:31,141` tiene el tope de 50 de consumidor final. `app/admin/(panel)/configuracion/datos/page.tsx:29-32` tiene 90/7/7 copiados de los valores por omisión del SQL. `lib/finance-pure.ts:23` usa `amt * (30 / 7)` y `/12`. `app/admin/(panel)/finanzas/comparativo/page.tsx:72` usa `86400000`, `lib/finance-advanced-pure.ts:175` usa `86_400_000`, y `DAY_MS`/`MS_PER_DAY` se redefinen en 6 módulos. La heurística da unos 496 literales, la mayoría de dibujo o animación (`LambHead.tsx`, `BurgerLayers.tsx`, `Hero.tsx`). |
| **C4** tipado estricto | ✅ | 0 `any`, 0 `@ts-*` y 0 `env!`. Pero hay **23 `as never`** y **15 `fn as "<nombre>"`** que desactivan los tipos generados en los argumentos de las RPC (p. ej. `lib/services/cash.ts`, `authorize.ts`, `strong-auth.ts`), y 26 `as unknown as`. El tsconfig está en `strict`, sin `noUncheckedIndexedAccess`. Los 60 scripts `.mjs` no pasan por tsc. |
| **C5** revisar `error` y `ok` | ✅ | Se cumple en lo que revisé. `failureMessage` (`lib/services/settings.ts:25`) revisa los dos y se usa 62 veces. Leí en el código PurchaseForm, `use-order-card` y `billing-lookup`: están bien. Hay 7 copias en línea de esa misma lógica (p. ej. `PurchaseForm.tsx:112`, `ModuleSwitches.tsx:53`, `SavedQueries.tsx:49,61`). No es exhaustivo: 92 llamadas `.rpc(` devuelven `{result,error}` a quien las llama. |
| **C6/C7** sin mensajes técnicos | ✅ | Ningún `error.message` de Postgres en la interfaz. Los `.message` que se muestran son los del servidor. |
| **C8** comentarios vigentes | 🟡 | Ejemplo: `lib/menu-catalog.ts:4-5` dice «el panel aún sin traducir», pero B7.6 ya lo tradujo. |
| **C9** sin código muerto | ✅ (la celda se contradice: «Falta que corra en CI… ✅ corre en CI», `docs/00:198`) | knip pasó sin hallazgos el 27-oct (`herramientas-claude\check-5.log`), pero no detecta el código que solo usan las pruebas (§3.1). `knip.json` declara `$schema` de knip@5 con knip 6.39.0 instalado, y su `project` no incluye `i18n/`. |
| **C10–C13** | ✅ | Pre-commit: `npx lint-staged` y `npm run typecheck` (`.husky/pre-commit`). 0 `console`. 0 literales de la marca fuera de `lib/brand.ts`. |
| ESLint | `--max-warnings=5` | **El tope está lleno: hay 5 avisos** de react-hooks (`app/admin/(panel)/plataforma/page.tsx:46`, `components/ThemeToggle.tsx:27`, `components/admin/PurchaseForm.tsx:54`, `components/public/GuestOrdersView.tsx:38`, `components/public/WelcomeNotice.tsx:65`). Uno nuevo rompe `lint`. Hay 5 `eslint-disable-next-line` en components (`AssetCountPanel.tsx:56`, `AssetLabels.tsx:67`, `ZoneMap.tsx:95`, `MediaTile.tsx:57`, `DishViewerFrame.tsx:55`), aunque la versión 1.21 del historial decía «sin eslint-disable en components/ ni app/». |
| **F1/F2** | ✅ | 0 clases de color fijas de Tailwind. Los hex solo están en `components/public/guided/BurgerLayers.tsx`: son colores de comida y esa excepción no está escrita. `window.confirm` solo aparece en `AccountPanel.tsx:85` (documentado) y en el respaldo de `lib/use-confirm.ts`. |
| **§1** lenguajes | «No hay Python» | Hay 2 `.py` versionados en `supabase/borradores/`. La tabla tampoco nombra JS (60 `.mjs`), Groovy (14, `ci/jenkins`) ni PowerShell. |
| **§2** arquitectura | «La única ruta de API es /api/csp-report» | **Desfasado:** existe `app/api/health/route.ts` (B4.3), que consulta la base con la clave anon. También existe un cuarto cliente, el aislado para reautenticar (`lib/services/isolated-auth.ts`). |
| **§3** nombres | ✅ | Hay 5 `.tsx` en kebab-case que son módulos o hooks (`use-strong-settings`, `lazy-modals`, `lazy`, `field-error`, `lazy-steps`). Es aceptable. |
| **S10** | «Next 16.3.8» (`docs/00:221`) | Es 16.4.3 desde el PR #128. `scripts/auditar-dependencias.mjs` no tiene excepciones (`EXCEPTIONS = {}`). |
| **S13** | «§8o … sin correr todavía» (`docs/00:224`) | Desfasado: ya pasó en `ci:local`. |
| **D1** | «faltan razón social, RUC y correo en `lib/legal.ts`» (`docs/00:248`) | **Desfasado** desde DR43: esos datos salen de la base y `lib/legal.ts` solo tiene el nombre y el WhatsApp. `docs/10:630-632` («Bloqueantes» nº 4) repite lo mismo. |
| **D7** | Basta subir `PRIVACY_VERSION` | Está incompleto: también cuenta `app_settings.privacy_version`, que `create_order` compara (`20261010090000…:38,274`), y la clave `legal.changelog.<vAAAA_MM_DD>` (`lib/legal-consent-pure.ts:79`), que hoy no existe en `messages`. |
| **B1–B14** | B3 🟡, B10 🟡 | Ver §4. GitHub Actions no tiene minutos hasta el 1-nov: la única revisión pesada es `ci:local`. |
| **T** | ✅ | El encabezado dice «1.60 · 2026-10-25», pero `d6ca1a3` (27-oct, B3) y `72438fc` (28-oct, S16) cambiaron `docs/00` sin fila en el historial, y la tabla del historial está desordenada (1.41 → 1.52 → 1.60 → 1.59…). `docs/10` dice «menos de 300 líneas» y tiene unas 725. Las secciones de `verify:schema` repiten etiqueta (8b, 8r, 8u, 8w y 9, dos veces cada una), así que citar «§8w» es ambiguo (T8). |
| **G1–G6** | ✅ | 28 de los últimos 30 commits llevan `Co-Authored-By`. `AGENTS.md` es igual a `CLAUDE.md`. |

### 1.1 Duplicación en la capa de servicios (lo que conviene arreglar con criterio de arquitectura)

- `ServiceResult` está definido 5 veces: `lib/services/content.ts:12`, `delivery.ts:11`, `inventory.ts:17`, `loyalty.ts:17` y `settings.ts:19`.
- Un `call(fn,args)` privado casi idéntico está copiado en 13 servicios (accounting, annual, asset-documents, assets, branches, cash, compliance, customers, legal-params, roles, rrhh, rrhh-documents, sri). A eso se suman `asResult` (`reservation-panel.ts:15`), `strongRpc` (`strong-auth.ts:157`) y `authorizedRpc` (`authorize.ts:100`).
- **Propuesta:** un solo `lib/services/rpc.ts` con `callRpc<F extends keyof Functions>` tipado contra `lib/database.types.ts` (sin `as never`), más `ServiceResult` y `failureMessage`. Que `failureMessage` salga de `settings.ts`, porque hoy medio panel importa «settings» para revisar errores.

## 2. Las herramientas y su configuración real

| Herramienta | Configuración verificada | Duración y peso |
| --- | --- | --- |
| `npm run check` | `typecheck && lint && format:check && test:coverage && scan:secrets && i18n:check && dead-code` (`package.json`) | Las unitarias tardaron 11,7 s el 27-oct: 160 archivos, 1 455 pruebas y 2 saltadas. Cobertura de `lib/`: 66,3 / 67,8 / 65,4 / 67,1 % con umbrales 65/66/64/65 (`vitest.config.ts`). tsc y ESLint no tienen duración medida. |
| ESLint 9 | `eslint.config.mjs`: next core-web-vitals + typescript, `no-explicit-any` y `no-unused-vars` como error, `no-console` en app, components y lib, `max-lines` de 300. Las reglas de react-hooks 7 quedan como aviso. **Sin reglas que lean los tipos** (`no-floating-promises`, `no-misused-promises`). | Tope de 5 avisos, ya lleno. |
| tsconfig | `strict`, `skipLibCheck`, `allowJs`. Solo incluye `**/*.ts(x)`, así que los `.mjs` no se revisan. Excluye `supabase/functions` y `.claude`. | — |
| Prettier | `printWidth` 90, LF. Ignora `docs/**/*.md`, `ai/**/*.md` y `supabase/**/*.sql` (`.prettierignore`). | — |
| Husky / lint-staged | eslint --fix y prettier en el código; prettier en json, css, yml y md; escaneo de secretos en todo. **Además, tsc completo en cada commit.** | Pesado si hay muchos commits seguidos. |
| knip | `knip.json`: entradas = páginas, scripts y **tests**; ignora `database.types`. El plugin de Next cubre `proxy.ts` y `route.ts`. | Sin hallazgos el 27-oct. |
| i18n | `scripts/verificar-i18n.mjs` revisa `app/(public)`, `components/public`, `app/admin`, `components/admin`, `components/platform`, `components/seo` y otros sueltos. El 27-oct: 7 idiomas, 6 060 claves y unas 4 150 por revisar en de, fr, it, pt y zh. **No detecta claves sin uso.** | — |
| CI (`.github/workflows/ci.yml`) | `check` en cada PR. `schema` solo a pedido (etiqueta `ci-completa` o «Run workflow»). `permissions: contents: read`, actions v7, CLI fijada en 2.120.0. **Sin minutos hasta el 1-nov** (`docs/10`, trampa 7). | Rápida 2,5–3,2 min; pesada 12–16 min en GitHub (`docs/08:201-204`). |
| `respaldo.yml` y `vigilante.yml` | Respaldo nocturno cifrado con age, en el environment `produccion`. Vigilante G08 con issues. | ~3 min por noche. Hoy no corren por falta de minutos. |
| `npm run ci:local` | 13 pasos (`scripts/ci-local-pure.mjs:84-125`): funciones, tipos, usuarios, límites, privilegios, conservación, SQL (93 suites en `scripts/sql/suite.json`, árbol de trabajo), candado, vigilante (opcional), esquema, carga, build y e2e. Se niega si no es local y bloquea las variables de producción. | **Real en la laptop el 27-oct:** 32 min 42 s a 40 min 40 s. SQL 43 s, verify:schema ~1 min (2 731 comprobaciones), carga 1,3 s, build 23 s, **e2e 30–37 min (370)**. |
| `verify:schema` | 50 secciones (`scripts/verificar-esquema.mjs`, función `section(`). Ver §4.8. | ~1 min. |
| `verify:privileges` | EXECUTE de anon y authenticated contra `scripts/funciones-publicas.json`. Revisa vistas con escritura y TRUNCATE, REFERENCES, TRIGGER y MAINTAIN. **No revisa RLS.** | <1 s. |
| `scan:secrets` | Busca claves `sb_secret_`, JWT, URLs de Postgres con contraseña, claves PEM, variables de contraseña, `sk-ant-`, archivos `.p12`/`.pfx` y cédulas junto a «cédula». **No busca:** `AGE-SECRET-KEY-` (la llave de los respaldos, F-243), `AIza` (Google), `ghp_`/`github_pat_`, `re_` (Resend) ni RUC. | — |
| Jenkins (`ci/jenkins/`) | Solo para la materia de DevOps. La memoria del proyecto dice que falta revocar el token del bot (`herramientas-claude\jenkins\secretos`, no lo abrí). | — |

## 3. Código muerto y basura: candidatos, caso por caso

### 3.1 Código (en el repositorio)
- **`lib/demo/plan.ts`, `orders.ts`, `baskets.ts`, `calendar.ts`, `expenses.ts`, `people.ts` y `payments.ts`** (1 343 líneas): ya no los usa nadie en producción desde que `72438fc` (28-oct) borró `sembrar-demo.mjs`, `lib/demo/run.ts` y `order-payload.ts`. Solo los alcanzan `tests/unit/demo-plan.test.ts` y el `DEMO_CLIENT_REF_PREFIX` de `limpieza-final.test.ts` y `sembrador-operacion.test.ts`. `people.ts` genera cédulas sintéticas válidas, que fue el motivo de F-20. **Se quedan:** `lib/demo/recipes.ts` (lo usa `scripts/sembrar-operacion.mjs`), `locations.ts` (`verificar-esquema.mjs:52`) y `rng.ts`.
- **Exports que solo usan las pruebas y nadie más** (comprobado también contra `git grep HEAD -- supabase/functions` y `scripts`):
  - `lib/order-flow-pure.ts` (`detailsError`, `cartCountOf`, `adminDetailsError`) y `lib/order-payload-pure.ts` (`checkoutFormError`): restos del checkout viejo.
  - `lib/cart-store.ts` (`getCart`), `lib/delivery-fee-pure.ts` (`quoteForDistance`), `lib/business-pure.ts` (`isValidBusinessHour`), `lib/breakpoints-pure.ts` (`belowQuery`), `lib/explorer-pure.ts` (`toExplorerParams`) y `lib/order-history-pure.ts` (`EMPTY_HISTORY_FILTERS`).
  - `lib/sri-pure.ts` (`isValidAccessKey`, `invoiceAmounts`) y `lib/legal-watch-*` (`normalizeNorm`, `detectOnPage`, `decodeRoToken`, `dignifiedWage`, `iessContribution`, `personalExpenseCap`).
  - `lib/types.ts`: `OrderEvent` no lo usa nadie.
  - Los de `lib/ai/*` **no** son muertos: los usan las copias de las Edge Functions.
  - Comprobación sugerida: `knip --production` (no lo corrí).
- **`supabase/borradores/`:** `20261027590000_anticipo_revision.sql` es **idéntico, byte a byte,** a la migración ya aplicada. Los otros dos archivos son sus generadores en Python. Se puede borrar: queda en el historial de git.
- **`scripts/vigilante-fixture.mjs`:** no lo cita nadie, pero genera los PDF de `tests/fixtures/vigilante/`. Se queda; falta documentarlo.
- **Claves de `messages` sin uso:** nadie las detecta (5 203 de las 6 042 son `admin.*`). Es candidato a un script nuevo.

### 3.2 Archivos sueltos en la raíz (todos ignorados por git)
- **Del dueño, se quedan o se mueven con su visto bueno:** `Anteproyecto*.docx` (2), `Formato Documento CapstoneFebrero2026.docx`, `FormatoPresentacionAnteproyect.pptx`, `Rubrica_Primera_Presentacion_Anteproyectos_202710.xlsx`, `Guía comprobantes electrónicos - Internet.pdf` y `solicitudAprobada.pdf` (los dos PDF los excluye `.git/info/exclude`).
- **`Doc1.docx`** es **idéntico** (sha256) a `C:\Users\mateo\Desktop\Doc1.docx`. Es un duplicado; hay que preguntarle.
- **Salidas que se regeneran solas:** `coverage/`, `playwright-report/`, `test-results/`, `tsconfig.tsbuildinfo` (731 KB) y `graphify-out/` (desde el 21-oct, viejo). También quedan `.claude/worktrees/docs-respuestas` (vacía; no es un worktree registrado) y `supabase/snippets/` (vacía).

### 3.3 Documentos viejos o duplicados (se corrigen, no se borran)
- `docs/README.md`, «Estado en una línea», está desfasado: dice «10 000 líneas» (hoy son ~105 k de TS y ~111 k de SQL), que la CI corre en cada PR y que Gerencia espera el «ahora sí».
- `README.md` de la raíz (15-oct): su árbol nombra `ItemPicker.tsx` y `OrderFlow.tsx`, que ya no existen.
- `CHANGELOG.md` (24-oct): bajo «Sin publicar» lista lo que ya publicaron los PR #128 y #129, y no tiene nada del 25 al 28-oct.
- `docs/30` §6.1 (proveedores, fecha 09-oct): faltan Anthropic, Google (Gemini), PayPhone, el correo (DR25), OpenFreeMap, Hugging Face y los servicios de push.
- `docs/00`: los desfases de §1.
- `docs/10`: «Bloqueantes» nº 4 y el largo.
- Dos documentos comparten el número 25.
- `docs/dueno/planes/plan-cierre-2026-10-23.md:542` todavía dice «`lib/legal.ts:22-34` con razón social…», lo que contradice DR43.
- `docs/32` dice que la v2 se publica con `module_clientes` encendido, pero `docs/10:534` dice que los clientes frecuentes ya están «encendidos mientras nadie lo use».

### 3.4 Ramas (aviso para el paso 1 del pedido: juntar las ramas)
- Hay 142 ramas locales; 124 ya están fusionadas en `main`. El **`main` local está 173 commits atrás de `origin/main`** (4f1f2ca contra f78f0cd).
- `fase/cierre-post-sri` está 9 commits adelante de `origin/main`, más el trabajo de F-247 sin commit.
- **No hay que juntar** `fase/automatizaciones`, `fase/ci-barata`, `fase/ci-barata-2`, `fase/pagos-y-reservas` ni `fase/pagos-y-reservas-2`. Son versiones de antes de un rebase: según `git cherry` sus commits no están upstream, pero esas funciones ya están en `origin/main` con otras migraciones. Por ejemplo, `79db831` trae `20261015070000_automatizaciones.sql`, mientras `origin/main` tiene `20261015100000_automatizaciones.sql`. Juntarlas duplicaría migraciones.

### 3.5 `C:\Users\mateo\WORK SPACE\OjoDelAmo\herramientas-claude` (573 MB, fuera del repositorio)
- **Se quedan (bitácora, evidencia o uso actual):** `humo-prod-*.mjs`, que cita `docs/10`; `respaldos-local\` (el último, `2026-10-28-2240`); `logs\`, `ventanas\`, `app-local.mjs`, `npm-proxy.mjs`, `avast-root.pem` y `functions-*.env` (los usan los servicios locales); `sri-pruebas\` (datos personales del autor: se va en S13, no al repositorio); `tesis\` (518 MB); `capturas\`; `aplicar-lote.mjs` (arreglado en F-237); `vaciado-prod.mjs` y `limpieza-prod.mjs` (evidencia del 27-oct; conviene guardarlos aparte para que nadie los vuelva a correr).
- **Temporales, candidatos a archivar o borrar con su visto bueno:**
  - 60 `.log` en la raíz (7,9 MB): `ci-local-*`, `check-*`, `e2e-*` y `esquema-*`, del 15 al 27-oct. Los resúmenes ya están en `docs/historial/pruebas/`; mejor archivarlos en una carpeta con fecha.
  - Los volcados y mutantes del 15-oct: `p2-*.sql`, `r-*.sql`, `s-*.sql`, `p2-mutante-*.sql` (8 × ~165 KB), `p1fix\`, `priv-prod\`, `pendientes-pr\`, `*-textos.json`, `msg-*.txt` y `revision-*.json`.
  - Duplicados viejos: `docs10-completo.md` (ya está `docs/historial/10-estado-hasta-2026-10-20.md`), `plan-de-cierre-2026-10-23.md` (versión vieja de 133 KB; la del repositorio pesa 212 KB) y `bloque3-diseno.md` (lo reemplaza `docs/39`).
  - `aplicar-uno.js`: F-237 dice que tiene la misma exposición; arreglarlo o borrarlo. `consultar-prod.js` consulta producción: quitarlo si ya no hace falta.
  - Los `node_modules` de `tesis\diagramas` (379 MB, unos 12 500 archivos), cuando las figuras queden finales.

## 4. Postura de seguridad

1. **RLS (lectura estática de las 190 migraciones):** las 152 tablas creadas en `public` tienen `enable row level security`, varias activadas en bucles `foreach … execute format(…%I enable row level security…)`. **No hay una puerta automática** en la CI ni en `ci:local`. S2 cita una consulta a `pg_tables` como verificación, pero solo la mide `scripts/medir-calidad.mjs:183`. **Propuesta:** sumarla a `scripts/verificar-privilegios.mjs`, que es barato y solo lee el catálogo.
2. **`SECURITY DEFINER`:** ≈730 definiciones vigentes, todas con `set search_path` (lectura estática; la autoridad es `verify:privileges`). La lista blanca (árbol de trabajo) tiene 764 funciones: anon ejecuta 19, authenticated 362 y 402 son internas. Las migraciones nuevas de la rama hacen bien sus `revoke` y `grant`: `20261028010000` a `021000` (p. ej. `ensure_my_profile` solo para authenticated, `staff_account_complete` solo para service_role). Solo se otorgan por omisión los permisos de **tablas**; ninguna migración otorga por omisión EXECUTE sobre funciones (`20261027200000:39`). Cada función nueva depende de su `revoke` explícito y de `ci:local`, que la rama todavía no corrió.
3. **Vistas:** las 3 (`order_history`, `order_items_sold` y `zone_daily_stats`) están revocadas.
4. **Edge Functions** (de `HEAD`):
   - 20 carpetas: 17 desplegadas y 3 simuladas que responden 404 si el host no es `kong` (`sri-simulado/index.ts:13-18,39`).
   - 12 tienen `verify_jwt = false` en `supabase/config.toml:423-521`. Todas validan por dentro: con el token de Vault (`jobs_token_ok`, solo service_role, ≥32 caracteres), con `x-watch-token`, o con `authorize()` de `_shared/edge-admin.ts:73`, que pide el token o `is_admin`.
   - Las de archivos llaman a `*_finalize_authorize`; `staff-accounts` y `sri-certificate`, a `*_authorize` con el JWT de quien llama.
   - CORS `*` con el token en la cabecera (`_shared/cors.ts`): aceptable y documentado.
   - `sri-invoices/index.ts` (813 líneas) conviene partirla.
5. **CSP y cabeceras:** nonce por petición, `'strict-dynamic'` y sin `'unsafe-inline'` en `script-src`. Además `frame-ancestors 'none'`, `object-src 'none'`, `base-uri` y `form-action` en `'self'`, y `report-uri` (`lib/csp.ts`, `proxy.ts`). `'wasm-unsafe-eval'` va en la web (Draco) y en el panel (ONNX). HSTS con preload, `X-Frame-Options: DENY`, `nosniff`, Referrer-Policy, Permissions-Policy y `poweredByHeader: false` (`next.config.ts:61-71,85`). `/api/csp-report` tiene un límite en memoria (20 por minuto por IP y 200 en total; `route.ts:14-19`).
6. **Límites (S8):** los de `create_order` y `track_orders_v2`; `discard_receipt` (20 por minuto); `billing_buyer_lookup` (60 cada 10 min por persona, nuevo en la rama); los de Auth (`config.toml:204-219`). El de 40 por hora por IP no se ejercita (riesgo aceptado).
7. **Storage:** son privados `payment-receipts` (privado desde `20261011040000:116`), `invoices`, `employee-documents`, `compliance-receipts`, `authority-requests`, `asset-documents`, `legal-evidence` y `marketing-media`. Son públicos a propósito `menu-images` y `menu-models`.
8. **Qué revisa `verify:schema`:** lectura anon; escrituras bloqueadas; bucket de comprobantes; la matriz rol × función (§4b, con tres tokens); `create_order` con precios, límites, formas de pago y la captura después; stock con 20 pedidos a la vez; cancelar; LOPDP columna por columna; aal2 del admin; interruptores; ubicación; tarifa; clientes frecuentes; IA; bitácora; sucursales; roles y permisos; cuentas del personal; caja; facturación; reautenticación (§8u y §8u2); integraciones (Vault); vigilante; historial de órdenes; registro real. **No revisa:** RLS en cada tabla ni el contenido de la CSP (eso lo cubren las e2e `csp.spec.ts` y `rutas.spec.ts`).
9. **Filas abiertas de `docs/41:289-337`:**

   | Fila | Prioridad | Estado |
   | --- | --- | --- |
   | F-242 (alta) | P1 | El arreglo está en `20261028016000`; falta `ci:local`. |
   | F-243 (alta) | P1 | La llave de age sigue en el Escritorio; la tiene que mover el dueño. |
   | F-234 | P1 | Hay 174 `.sql` sin cifrar en `C:\Users\mateo\respaldos-ojodelamo` (conté nombres, no los abrí); la limpieza espera su permiso. |
   | F-237 | P1 | Falta `aplicar-uno.js`. |
   | F-18 | P1 | En la rama. |
   | F-238, F-239, F-241 | P2 | Abiertas. |
   | F-235 | P2 | Mitigada. |
   | F-236 | P2 | Abierta. |
   | F-240 | P2 | Mitigada. |
10. **Riesgos de operación que no están en `docs/41`:**
    - El build a secas con `.env.local` de producción, y `servir-build` sin comprobar `.next/ci-local.json` (`herramientas-claude\app-local.mjs:137-141`).
    - El escáner no cubre `AGE-SECRET-KEY-` ni las otras claves de §2.
    - `password_requirements = ""` en local (`config.toml:192`). Producción se revisa con `docs/dueno/guias/revisar-paneles-de-cuentas.md`, que el dueño todavía no recorrió (B11.6).
    - Las RUC con forma real que aparecen en `docs/` son todas la RUC sintética de las pruebas (comprobado sin imprimirlas).

## 5. Términos y política de privacidad

- **Dónde viven:**
  - Los textos están en `messages/es.json` (`legal.terms` en la línea 1036 y `legal.privacy`), en `en.json` y en las 5 traducciones automáticas, con el aviso «prevalece el español».
  - Las páginas son `app/(public)/terminos/page.tsx` y `privacidad/page.tsx`, que usan `components/public/LegalDocument.tsx`.
  - El responsable sale de la base (`getBusiness()`: razón social o nombre, RUC, dirección, teléfonos, WhatsApp y `privacyEmail`); lo que falta se omite (DR43).
  - Los plazos `{days}`/`{years}` salen de la base.
- **El mecanismo de versión:**
  - `lib/legal.ts:24` (`PRIVACY_VERSION = "2026-10-09"`) y `app_settings.privacy_version`, que `create_order` usa para rechazar un consentimiento viejo.
  - `profiles.consent_version` y `orders.consent_version`.
  - `WelcomeNotice` (localStorage) y `ConsentBlock` con `legal.changelog.<vAAAA_MM_DD>` («Qué cambió»; hoy no existe ninguna).
  - `tests/unit/legal-textos.test.ts` ya está listo: cuando suba la versión exige que desaparezcan las 4 frases falsas y que estén los 8 temas.
  - La guía de lo que debe decir la versión nueva está en `docs/dueno/planes/plan-cierre-2026-10-23.md` §7.4 (línea 745), B11.1 y B11.2 (líneas 541-542). Las respuestas del dueño están en las líneas 920-924.
- **Dónde no coinciden con lo que hace el sistema:**

  | Tema | Qué dicen los términos o la política | Qué hace el sistema |
  | --- | --- | --- |
  | Envío | «no está incluido… se acuerda por WhatsApp» | DR22: `create_order` suma la tarifa por distancia cuando hay tramos configurados. |
  | Reservas | «se confirman por WhatsApp» | Anticipo (todo o la mitad) por transferencia con captura y plazo, cuentas por persona y especiales desde 20 personas. **Devolución solo si faltan más de 48 h** (`reservation_refund_hours`); después, o si el cliente no llega, se retiene, salvo culpa del restaurante (`reservation_refund_policy`, `20261027590000:170`). La web muestra «Anticipo retenido según la política de reservas» (`tracking…advance.retenido`, `ReservationAccountBox.tsx:44`), pero **esa política no está publicada**. |
  | Cancelar | §4: «contáctanos… si pagaste por transferencia y la cancelación es nuestra, te devolvemos» | En el paso de pago, la web dice otra cosa: «Si cancelas antes de que la cocina empiece… te devolvemos el dinero; después no, salvo error nuestro» (`checkout.refund_policy_note`, `StepPayment.tsx:37`). Además, P4 (solo «nueva» se cancela; desde la preparación hay que anular con autorización y devolución completa), F-93 (entregado y cobrado no se devuelve) y «No retirado». |
  | Pago | Efectivo o transferencia; «tarjeta aún no» | También existe la tarjeta en el local (`card_on_site`). La captura se puede subir después, con plazo de 2 h (24 h si es reserva); sin ella la cocina no empieza y el pedido se anula solo. Faltan el **10 % de servicio** en el local (`guided.review.service_note`, F-136) y el tope de consumidor final. |
  | Factura | «la emite el restaurante por sus canales; la web solo recoge» | Factura electrónica al cobrar, ya construida. Será falso apenas se configure el emisor del restaurante (correo con el RIDE, 7 años). F-245 (rama) reutiliza los datos de una factura anterior por cédula: es una finalidad nueva y hay que nombrarla. |
  | Privacidad §3 | Solo Supabase y Vercel | Faltan: los motorizados (reciben dirección, referencia y ubicación por WhatsApp, `lib/dispatch-pure.ts:47`), el correo (DR25), PayPhone, Anthropic y Google (IA, sin datos personales según el diseño), OpenFreeMap, Hugging Face (solo el panel) y los servicios de push. |
  | Clientes frecuentes y mapa | No los menciona | `module_clientes` está «encendido» según `docs/10:534`, sin la v2 (`docs/32`). El mapa y los motorizados esperan la v1.1 (`docs/33`). No pude ver su estado en producción. |
  | Alergias | Plazo `{days}` desde la base | `DishAllergies.tsx:99` y `StepReview.tsx:143` usan la constante de 90 días, no el valor de Configuración → Datos. |
  | F-246 | — | No toca los términos públicos: es solo del panel. |
- **Lo que espera al dueño:**
  - El correo de privacidad y cuál de las dos entidades legales es la responsable (razón social y RUC, en Configuración → Negocio).
  - La política de anticipos de 48 h y la de «no llegó»: la propuesta es para el abogado (Q-B11.3; preguntas 55 y 56 de `docs/25`).
  - El texto único de devoluciones: usar el del pago (R1).
  - El 10 % de servicio: su base legal (contador o abogado).
  - Si los motorizados son personal propio o terceros.
  - Apagar los clientes frecuentes o publicar la v2.
  - El dominio (DR2), antes de PayPhone.
  - La aprobación del abogado (Q-B11.1: el borrador lo redacta él con GPT).
  - Los textos de factura electrónica y tarjeta se ajustan el día que se enciendan.

## 6. Cómo se hicieron los PDF del dueño (para reutilizarlo)

- El PDF del Escritorio `El Ojo del Amo - Estado y plan completo (27 de octubre de 2026).pdf` tiene en sus metadatos Producer «Skia/PDF m156» y Creator «Chromium», con fecha 27-oct 17:16 UTC.
- Sale de `docs/dueno/planes/estado-y-plan-2026-10-27.md` así:
  1. **`…\scratchpad\pdf\md2html.py`**: `python md2html.py salida.html doc.md [anexo.md …]`. Arma una página A4 con la paleta café y dorado. Soporta títulos, listas, tablas, citas, negrita y código; no soporta enlaces, cursiva ni imágenes. El título está fijo en «El Ojo del Amo · Estado y plan».
  2. **`…\scratchpad\pdf\render.cjs`**: `node render.cjs entrada.html salida.pdf`. Usa `createRequire(<repo>/package.json)("playwright")` (v1.64.0, Chromium 1248 instalado) con `page.pdf` A4, encabezado y número de página. **El encabezado está fijo con la fecha del 27-oct: hay que hacerlo parámetro.**
  3. `…\scratchpad\pdf\shot.cjs`: una captura de una página para revisarla a ojo.
  4. Hay una variante en `…\scratchpad\defensa\html-a-pdf.cjs` que recibe el título del pie como argumento.
- La carpeta completa es `C:\Users\mateo\AppData\Local\Temp\claude\C--Users-mateo-WORK-SPACE-OjoDelAmo-Ojo-Del-Amo\25efdbcb-21cb-43f0-8933-24c22f0736a9\scratchpad\pdf\`, junto con `…\scratchpad\defensa\`.
- **Están solo en el scratchpad, que es temporal.** Conviene copiarlas a `herramientas-claude\pdf\` y escribir siempre primero el `.md` en `docs/dueno/…` para que quede documentado. El PDF del 25-oct se hizo igual, con un anexo.

## 7. Para el plan: orden y peso de lo pesado

- **Barato, sin base (minutos):**
  - Corregir `docs/00` (§1), README, CHANGELOG y `docs/30` §6.1.
  - La puerta de RLS en `verificar-privilegios.mjs`.
  - Ampliar el escáner de secretos.
  - Borrar `supabase/borradores/` y `lib/demo` (plan, orders, baskets, calendar, expenses, people, payments) con su prueba.
  - Hacer de `CONTACT_RETENTION_DAYS` el valor de la base.
- **Medio:** `lib/services/rpc.ts` tipado, que quita los 23 `as never` y las 5 copias de `ServiceResult`. Va con `npm run check`.
- **Pesado:** **un solo `ci:local` completo al día, de 35–40 min, más el `db reset` y la restauración (F-233 todavía no está probada).** Va sobre una base nueva y con Opera cerrado. Ahí entran F-18, F-242, F-244, F-245, F-246 y F-247.
- **Builds:** solo con `npm run ci:local -- --solo build`, nunca `npm run build` a secas en esta carpeta.
- **Términos:** el borrador según §7.4 del plan, luego el abogado. Al publicar: `PRIVACY_VERSION`, `privacy_version`, `legal.changelog.*` y las 7 traducciones.


## Preguntas abiertas

- Production module states could not be checked: no database access. Are module_clientes, module_mapa, the reservation advance, the delivery fee tiers and the 10 % service charge on in production? That decides how urgent each mismatch in the terms and the privacy policy is.
- Which email is the privacy contact, and which of the two legal entities (legal name and RUC) is the data controller shown on /privacidad (DR43)? It waits for the owner.
- Are the delivery drivers (motorizados) staff or third parties? It changes whether the privacy policy must name them as processors.
- Should the loyalty program be turned off until privacy policy v2 is published? docs/32 asks for that; docs/10:534 says it stays 'encendido mientras nadie lo use'.
- Owner approval needed to delete or archive: lib/demo (plan, orders, baskets, calendar, expenses, people, payments), supabase/borradores/, Doc1.docx in the repo root (a copy of the one on the Desktop), the temporary files in herramientas-claude (60 logs, the 15-oct SQL dumps and mutants, old copies of docs/10 and of the plan), aplicar-uno.js and consultar-prod.js.
- Branch consolidation: confirm that the 5 pre-rebase branches (fase/automatizaciones, fase/ci-barata, fase/ci-barata-2, fase/pagos-y-reservas, fase/pagos-y-reservas-2) stay out, since merging them would duplicate migrations. Local main is 173 commits behind origin/main and needs a fetch or fast-forward, which a read-only scout cannot do.
- Is a plain `npm run build` acceptable for the 'check + build' rule, given that .env.local holds production values? Or should every build use `npm run ci:local -- --solo build` so the owner's local app never ships production NEXT_PUBLIC_* values?
- The restore script after `db reset` (F-233) is fixed but never proven end to end. Run `--probar` before the next full ci:local cycle on the owner's seeded base?
- Should the TypeScript twins kept only for tests (invoiceAmounts in lib/sri-pure.ts, the legal-watch formulas) move into tests/, or stay in lib/ as documented test oracles?
- Not verified: RPC result handling was sampled, not checked exhaustively (92 `.rpc(` calls return {result,error} to callers). tsc and ESLint durations were not measured. knip --production was not run.
