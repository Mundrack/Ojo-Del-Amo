# 27 · Manual de ingeniería

> **Estado (2026-10-09):** primera versión, escrita sobre el commit que sigue a
> `d448b99` (auditoría 2 y bloque 2c ya repartidos en `docs/21`). Es el manual
> que un colaborador, humano o asistente de IA, lee **antes** de programar una
> fase. No repite las reglas de `docs/00` (las cita por id): explica cómo se
> aplican en la práctica y cataloga los casos raros. Cada estado dice lo que se
> vio en el código o en las migraciones; «planificado (Hxx/Gxx)» remite a
> `docs/21`; «falta» significa que no está en ninguna fase. Lo que las notas de
> investigación marcan PROBABLE o DUDOSO se marca igual aquí (§8).

---

## 1. Cómo usar este manual

### 1.1 Qué es y qué no es

| Es | No es |
| --- | --- |
| Una guía de **cómo** se escribe el código de este repositorio: patrones con su ejemplo real, casos borde con su comportamiento esperado, lista de verificación por PR, definición de «terminado» | Una lista de reglas nueva: las reglas viven en `docs/00` y en la sección 2 de `docs/21` |
| Un catálogo que dice, por cada caso raro, **dónde se decide** (navegador, servidor Next o Postgres) y **qué prueba** lo vigila | Una auditoría: los hallazgos están en `docs/26` y aquí solo se citan por id |
| Un resumen operativo de las notas de `docs/investigacion/seguridad/` | Asesoría legal ni una afirmación de cumplimiento ISO u OWASP |

### 1.2 Qué leer antes de cada fase

| Orden | Qué | Para qué |
| --- | --- | --- |
| 1 | `CLAUDE.md` y `docs/00` (reglas por id: S*, C*, B*, D*, T*, F*, G*, E*) | Las reglas no negociables y su estado real |
| 2 | `docs/21` §2 (reglas 1–21) y la ficha de la fase (`#### Hxx` o `#### Gxx`) | Qué se hace, de qué depende, «terminado cuando» |
| 3 | `docs/21`, tabla «Hallazgos de la auditoría 2 que se suman a otras fases» (al final del bloque 2c) y `docs/26` §6.2 | Qué hallazgos cierra la fase además de su texto |
| 4 | `docs/10` | Qué está hecho y qué quedó a medias |
| 5 | Este manual: §2 (patrones que toca la fase) y §3 (casos borde de las pantallas o RPC que toca) | Cómo escribirlo y qué no olvidar |
| 6 | `docs/23` | Qué fila de la matriz requisito → código → prueba hay que completar al cerrar |
| 7 | Si toca precios, stock o estados: `docs/03` completo. Si toca la base: `docs/02` y `supabase/README.md` | Invariantes que no se pueden romper |

### 1.3 Relación con los otros documentos

| Documento | Relación con este manual |
| --- | --- |
| `docs/00` | Fuente de las reglas. Este manual las cita por id (por ejemplo «C11») y nunca las reescribe |
| `docs/21` | Fuente de las fases y de las reglas transversales 1–21. Cada «fase que lo cierra» de §3 sale de ahí |
| `docs/26` | Fuente de los hallazgos (`rutas-errores-4`, `seguridad-bd-1`…). §3 los cita cuando el caso borde ya es un hallazgo |
| `docs/23` | La matriz que cada fase completa; la definición de «terminado» de §5 exige su fila |
| `docs/30` | Resumen y diseño de seguridad e ISO (SGSI alineado, no certificación), escrito el mismo 2026-10-09 a partir de las mismas notas. §4 y §6 de este manual remiten a él para el mapeo ISO completo; los pendientes del dueño que no están en el código (2FA, plan de Supabase, disco cifrado) viven en su §11 y sus DUDOSOS en su §13. Todavía no figura en `docs/README.md` (tampoco `docs/27`, `docs/28` ni `docs/29`) |
| `docs/investigacion/seguridad/*` | Las notas verificadas de donde salen §3, §4, §6 y §8: `casos-borde-y-errores.md` (CB), `owasp-y-lineas-base.md` (OW), `iso-27001-27002.md` (ISO), `iso-27701-y-lopdp.md` (PIMS) |
| `docs/investigacion/gerencia/proteccion-de-datos.md` y `documentos-del-empleado.md` | LOPDP aplicada a empleados, clientes y documentos; de ahí salen los puntos LOPDP de §4 |

Abreviaturas de fuentes en §3: `CB F01` = fuente F01 de `casos-borde-y-errores.md`; `OW F30` = fuente F30 de `owasp-y-lineas-base.md`.

---

## 2. Patrones de código del proyecto

Cada patrón trae un ejemplo real (archivo:línea al 2026-10-09; si el archivo va a cambiar antes de la fase, se cita por símbolo, regla 14 de `docs/21`), el antipatrón que reemplaza y la regla que lo respalda.

### 2.1 Capa de servicios (`lib/services/*.ts`)

- **Qué:** las llamadas a Supabase (`.from()`, `.rpc()`, `storage.from()`) viven en `lib/services/<modulo>.ts`; los componentes reciben datos tipados y un resultado `{result, error}`.
- **Ejemplo real:** `lib/services/purchases.ts:35` (`registerPurchase`) y `:54` (`deletePurchase`), usados por `components/admin/PurchaseForm.tsx:87`. Para el servidor, `lib/services/expenses.ts:13` recibe el cliente como parámetro y así no importa `lib/supabase/server.ts`.
- **Antipatrón:** `.from()` dentro del componente (49 llamadas sobre tablas más 3 de Storage en 22 archivos según `docs/26` `clean-code-3`; `docs/00` §2 dice «24 archivos» con la misma cifra de 49; `components/admin/OrderCard.tsx:179`). La lectura de `expenses` con `select("*")` está en 5 sitios.
- **Regla:** `docs/00` §2 «Capa de servicios» (⬜: «se arma por partes») y regla del boy scout (regla 7 de `docs/21`): si a un archivo se le agrega una función, primero se parte y sus llamadas pasan a `lib/services/`.
- **Estado:** parcial. `purchases.ts`, `expenses.ts` e `images.ts` existen; `orders.ts` llega en H13a (`trackOrders()`), el resto al partir cada archivo (H13a, H13b, H28, H31a, H31b).

### 2.2 Módulos puros (`-pure.ts`)

- **Qué:** lo que se calcula en los dos lados (navegador y servidor) va en un módulo sin dependencias de servidor, con pruebas unitarias.
- **Ejemplo real:** `lib/finance-pure.ts:1-7` (sin `next/headers`; lo importan componentes de cliente), `lib/csp.ts:9` («Módulo puro: recibe el origen de Supabase y el modo, y devuelve la cadena»), `lib/env.ts:7`.
- **Antipatrón:** importar `lib/supabase/server.ts` desde un `"use client"`: rompe el build (`CLAUDE.md`). Fórmulas de negocio dentro de la vista (`app/admin/(panel)/finanzas/page.tsx:123`, `clean-code-8`, que H31a mueve a `monthlyGoals` en `finance-pure.ts`).
- **Regla:** `docs/00` §1 «Regla de reparto»; decisión D9 de `docs/09`.
- **Estado:** hecho para finanzas y CSP; H31b crea `lib/inventory-pure.ts` (`clean-code-11`).

### 2.3 Validación de entradas con funciones nombradas (`lib/validation.ts`)

- **Qué:** toda entrada externa (parámetro de ruta, `?busqueda`, `#hash`, `localStorage`, cabecera) pasa por una función nombrada antes de usarse. Si no cumple: `notFound()` o valor por defecto; nunca una excepción ni un «reintenta».
- **Ejemplo real hoy:** `lib/validation.ts:70` (`isValidCedula`), `:123` (`isValidPhone`, 7–15 dígitos), `lib/safe-redirect.ts:12` (`safeInternalPath`), `lib/cart-store.ts:38` (`sanitize` de lo leído en `localStorage`). En SQL, `try_uuid` acepta solo la forma canónica 8-4-4-4-12 (`supabase/migrations/20261007100200_funciones.sql:19-26`).
- **Contrato de las funciones que llegan en H06d** (`docs/21`, «Cómo (mini)» de H06d; no existen todavía):

  | Función | Entrada | Devuelve | Dónde se usa |
  | --- | --- | --- | --- |
  | `parseUuid(value: string \| null \| undefined): string \| null` | texto cualquiera | el uuid en **minúsculas** si cumple `^[0-9a-f]{8}-…-[0-9a-f]{12}$` (misma regex que `try_uuid`); si no, `null` | `app/(public)/pedido/[id]/page.tsx` → `notFound()`; `lib/order-tracking.ts` (`readTracked`, filtra y recorta a `MAX_TRACKED`) |
  | `parseDateKey(value, fallback): string` | `?desde=`, `?hasta=` | `YYYY-MM-DD` válido (`^\d{4}-\d{2}-\d{2}$` y `Date.parse`), o `fallback`; rango máximo 400 días | `app/admin/(panel)/finanzas/comparativo/page.tsx` (`rutas-errores-3`) |
  | `parseOrderType(value): OrderType` | `?tipo=` | uno de `ORDER_TYPES` (`lib/types.ts:135`) o `"restaurante"` | `lib/marketing-pure.ts` (el filtro por tipo); el pedido guiado la usó desde 6.1 hasta D112 (antes `OrderFlow.tsx`, que ya no existe; `rutas-errores-9`) |
  | `parseKnownOrderType(value): OrderType \| null` | `?tipo=` | uno de `ORDER_TYPES` o `null` (`parseOrderType` es esta con el respaldo) | `components/public/guided/GuidedOrder.tsx` desde D112: un tipo que no existe abre la elección del tipo, sin ninguno elegido |

  Cada una nace con su prueba en `tests/unit/validation-y-errores.test.ts` y su e2e «URL que no tenemos → 404 de la casa».
- **Antipatrón:** `?tipo=` aceptado con `as OrderType` sin comprobar (`components/public/OrderFlow.tsx:62`, hasta H06d; el archivo ya no existe desde 6.1); `?desde=abc` que lanza `TypeError` fuera de todo `catch` (`finanzas/comparativo/page.tsx:53`); `/pedido/abc` que responde 200 con «intenta de nuevo» (`app/(public)/pedido/[id]/page.tsx:24`).
- **Regla:** S11 (🟡), B12 para lo que llega a una RPC.

### 2.4 Contrato `{ok, error, message}` y `useFriendlyError`

- **Qué:** las RPC devuelven datos, no excepciones (decisión D6 de `docs/09`). El cliente revisa `error` **y** `result.ok`, muestra el `message` del servidor sin reescribirlo y traduce lo técnico por código.
- **Ejemplo real:** tipo `RpcResult` en `lib/types.ts:207`; clasificación por código en `lib/errors.ts:57` (`errorKey`: `23505`, `42501`, `PGRST301`, 429, 401; `P0001` pasa tal cual); hook de la web pública `lib/i18n/use-errors.ts:11`; uso completo en `components/admin/PurchaseForm.tsx:87-102`:

  ```ts
  const { result, error } = await registerPurchase({ ... });
  if (error || !result?.ok) {
    toast.error(result && !result.ok ? result.message : friendlyError(error));
    return;
  }
  ```

  Del lado SQL, `delete_purchase` devuelve `jsonb_build_object('ok', false, 'error', 'forbidden', 'message', …)` (`supabase/migrations/20261009210000_compras_del_hogar.sql:137`) y captura `others` como `internal_error` (`:171-173`).
- **Antipatrón:** `toast.error(error.message)` (C6); hoy el único resto es `app/admin/(panel)/finanzas/error.tsx:28` (`rutas-errores-2`, H06d). Revisar solo `error` y no `result.ok`. Inventar un código que no está en `messages/*.json` (la prueba T7 `tests/unit/errores-sql.test.ts` falla).
- **Regla:** C5 ✅, C6 🟡, C7 ✅, T7 ✅; regla 5 de `docs/21`.
- **Códigos nuevos:** cada `'error', 'codigo'` nuevo en una migración necesita su clave `errors.<rpc>.<codigo>` en `messages/es.json` y `en.json`, o entrar en `PANEL_ONLY_CODES` del test T7.

### 2.5 Lecturas `{rows, degraded}` (regla C11)

- **Qué:** un fallo de lectura nunca se parece a «no hay datos». La función devuelve `{rows, degraded}` (o lanza) y la pantalla muestra un aviso `role="alert"` con texto propio cuando `degraded`.
- **Ejemplo real:** `lib/finance.ts:95` (`fetchDailyPointsResult` devuelve `{points, degraded}`; el `catch` de `fetchPointsBetween`, `:83-86`, marca `degraded: true` si la RPC falla) y su aviso en `app/admin/(panel)/finanzas/page.tsx:66-73` (desde F-309 junta también el desglose, los fijos y la nómina de la meta) y `finanzas/diario/page.tsx:28-35`; `app/admin/(panel)/page.tsx:52` (el `degraded` de `loadDashboard`, que desde D71 lee los mismos puntos con `fetchPointsBetween`).
- **Antipatrón:** `const { data } = await supabase.from("orders")…` sin leer `error`: una base caída se ve como «No hay órdenes» e «Ingresos hoy $0,00» (`app/admin/(panel)/ordenes/page.tsx:30`, `rutas-errores-7`); `lib/menu-loader.ts:35` cae al catálogo estático en silencio y el cliente arma un carrito con ids `local-…` que `create_order` rechaza al final (`rutas-errores-8`).
- **Regla:** C11 ✅ desde el 30-oct (F-309: el Contraste, el desglose de gastos y la nómina de la meta de Finanzas eran lo último que faltaba). H06d lo corrigió en el panel, «Mis pedidos» y `loadMenu`; después, grep en CI de `const { data` sin `error`.

### 2.6 Registro de errores con `logError` (regla C12)

- **Qué:** un solo punto de registro, sin datos personales: ámbito, nombre del error, `digest` y un contexto con lista blanca (`orderId`, `code`). El mensaje no se guarda.
- **Ejemplo real:** `lib/log.ts:22` (`logError(scope, error, context)`); uso en `app/error.tsx:23` (`logError("pagina", error)`).
- **Antipatrón:** `console.error(err)` con el objeto completo (10 sitios fuera de `lib/log.ts` y `lib/site.ts` al 2026-10-09: `app/(public)/registro/page.tsx:98`, `lib/finance.ts:118`…, `rutas-errores-15` = `clean-code-14`).
- **Regla:** C12 🟡; H06d agrega la regla ESLint `no-console` con excepción solo en `lib/log.ts` y `lib/site.ts`. Sentry se conectará en `lib/log.ts` (DR8).

### 2.7 Textos por clave (`messages/*.json`, `docs/20`)

- **Qué:** ningún texto visible escrito en un componente de la web pública; el panel se traduce por partes con claves `admin.*` (DR4).
- **Ejemplo real:** `app/not-found.tsx:10` (`getTranslations("not_found")`), `app/error.tsx:20` (`useTranslations("error_page")`), `lib/errors.ts:16` (importa `messages/es.json` como única fuente de redacción). Verificación: `scripts/verificar-i18n.mjs` (`npm run i18n:check`), paridad de claves en `tests/unit/i18n.test.ts`.
- **Antipatrón:** `<p>Texto fijo</p>` en `components/public/`; un `fallback` en español escrito en el componente de la web pública; el alias del correo del admin fijo en `app/admin/login/page.tsx:28` (`rutas-errores-10`, G01).
- **Regla:** `docs/00` §3 «Textos de la interfaz» ✅ web pública; regla 6 de `docs/21`. El escáner aún no revisa los 7 archivos del panel ya traducidos (`i18n-a11y-perf-19`, H06d).

### 2.8 `Dialog` base y tokens de color (F1 y F2)

- **Qué:** todo overlay nuevo se monta sobre `components/ui/Dialog` (`role="dialog"`, `aria-modal`, foco atrapado, Esc, retorno del foco); todo color sale de un token `--ojo-*` con valor por tema.
- **Ejemplo real:** `components/ui/Dialog.tsx:36` (props `open`, `onClose`, `labelledBy`, `variant`); tokens del tema claro en `app/globals.css:15-25` y del oscuro en `:42-52`.
- **Antipatrón:** `text-emerald-400` / `text-yellow-500` en chips de 10 px, a 1,2–1,9:1 sobre blanco en el tema por defecto (`components/public/OrderTracker.tsx:278`, hallazgo alto `i18n-a11y-perf-1`); 11 overlays sin `Dialog` (`components/public/CheckoutSheet.tsx:345`, `i18n-a11y-perf-12`).
- **Regla:** F1 🟡, F2 🟡 (adelantada por `docs/26` P6). H06d crea `--ojo-ok`, `--ojo-warn`, `--ojo-danger`, `--ojo-info` con contraste ≥ 4,5:1 y la prueba `tests/unit/theme-contrast.test.ts`; los overlays públicos pasan a `Dialog` en H13a y los del panel en H33.

### 2.9 Límites espejo (`lib/limits.ts`, regla B12)

- **Qué:** los topes que React aplica a un dato que llega a `create_order`, `set_recipe`, `register_purchase` o un UPDATE directo se repiten en SQL (`invalid_input` con mensaje) y tienen su fila en `verify:schema`. Una sola constante alimenta `maxLength`, `sanitize` y la prueba contra las migraciones.
- **Ejemplo real hoy:** `lib/cart-store.ts:21-24` (`MAX_LINES = 50`, `MAX_QTY = 99`, `MAX_NAME = 120`, `MAX_NOTES = 300`, «mismos topes que `create_order`»), `lib/validation.ts:35-36` (`PHONE_MIN_DIGITS = 7`, `PHONE_MAX_DIGITS = 15`), `lib/order-tracking.ts:40` (`MAX_TRACKED = 20`, el mismo tope que `track_orders`).
- **Antipatrón:** la regla solo en React: teléfono sin formato en SQL (`validacion-entradas-1`), domicilio sin dirección aceptado por la base (`validacion-entradas-2`), límites repartidos sin fuente única ni prueba (`clean-code-18`).
- **Regla:** B12 🟡 (espejo en SQL: H06b); `lib/limits.ts` con prueba tipo T7 que lee las migraciones: H13a (`docs/21`, tabla del bloque 2c; boy scout en H16 y H31b). **No existe todavía.**

### 2.10 Fechas en hora de Ecuador (`lib/utils.ts`)

- **Qué:** todo «día» (ventas, cierre, retención) se calcula en SQL con `America/Guayaquil`; el navegador solo formatea con `timeZone: EC_TZ`. Las fechas que afectan dinero las fija el servidor.
- **Ejemplo real:** `lib/utils.ts:9` (`EC_TZ`), `:74` (`toEcuadorDateKey`), `:104` (`ecuadorLocalToUTC`); `daily_points` agrupa con `at time zone 'America/Guayaquil'` (`supabase/migrations/20261009210000_compras_del_hogar.sql`, función `daily_points`); pruebas en `tests/unit/utils.test.ts`. Ecuador continental no tiene horario de verano desde 1993 y Galápagos es `Pacific/Galapagos`, UTC-6 (CB F19, CONFIRMADO).
- **Antipatrón:** `new Date().toISOString().slice(0, 10)` como fecha por defecto (`components/admin/ExpenseForm.tsx:21`, `clean-code-5`: entre 19:00 y 24:00 el gasto cae en mañana); la zona como literal (`-05:00` o `America/Guayaquil`) en 29 sitios de 10 archivos (`clean-code-6`, H31a); `paid_at` escrito por el navegador del admin (`components/admin/OrderCard.tsx:204`, `seguridad-bd-13`, trigger en H06b).
- **Regla:** B12 (fechas de dinero por trigger), C3. Si el sistema se vende fuera de la zona continental, la zona pasa a ser un dato del negocio (§7).

### 2.11 Componentes de 300 líneas o menos y regla del boy scout

- **Qué:** ESLint exige `max-lines: 300` en `app/`, `components/` y `lib/` (`eslint.config.mjs:53`); los 15 archivos que hoy lo pasan están en `scripts/excepciones-max-lines.json`, una lista que solo puede achicarse (`tests/unit/limite-lineas.test.ts`). `docs/00` C1 todavía dice «16»: es la cifra de H04, antes de que H05 sacara `PurchaseForm.tsx` (cabe corregirla en H06e).
- **Ejemplo real:** H05 partió `PurchaseForm.tsx` (339 → 278 líneas) y lo sacó de la lista; `lib/database.types.ts` es generado y se excluye con `ignores`, no cuenta como excepción.
- **Antipatrón:** agregar una función a un archivo de la lista sin partirlo; corregir un aviso de ESLint sin bajar `--max-warnings` (en `package.json`) en el mismo commit (`clean-code-13`).
- **Regla:** C1 🟡; regla 7 de `docs/21` y su tabla «Archivos de más de 300 líneas → fase que lo parte».

### 2.12 Migraciones idempotentes y plantilla de función `SECURITY DEFINER`

- **Qué:** un archivo `supabase/migrations/YYYYMMDDHHMMSS_que_cambia.sql`, idempotente y que solo agrega (lo que se quita va en una fase posterior); `docs/02` y los tipos (`npm run types:gen`) en el mismo commit; la CI falla si `lib/database.types.ts` quedó viejo.
- **Ejemplo real:** la higiene está escrita en `supabase/migrations/20261007100200_funciones.sql:7-13`; `delete_purchase` (`…20261009210000_compras_del_hogar.sql:124-179`) es el ejemplo completo: `is_admin()` dentro, validación antes de tocar nada, `for update`, `{ok,…}`, `exception when others`, `revoke` + `grant`. La revocación a `anon` y `authenticated` de las funciones internas vive en `…20261009170000_fase4_privilegios_de_funciones.sql:22-27`; la revocación solo a `anon` de las RPC con sesión, en `:30-36`.
- **Plantilla** (sigue la regla 2 de `docs/21`; elegir el bloque de permisos según el tipo de función):

  ```sql
  -- Qué hace y por qué (español). Devuelve {ok,error,message}: nunca lanza.
  create or replace function public.nombre_de_la_rpc(p jsonb)
  returns jsonb
  language plpgsql security definer
  set search_path = public          -- el proyecto usa `public` (37 funciones); Supabase
                                    -- recomienda '' con esquemas explícitos (OW §3.1): ver §8
  as $fn$
  declare
    v_id uuid;
  begin
    -- 1. Permiso, antes que nada (RPC de admin). Las públicas omiten este bloque.
    if not public.is_admin() then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'Solo el administrador puede hacer esto.');
    end if;

    -- 2. Validar ANTES de castear: un cast fallido lanzaría y rompería el contrato.
    v_id := public.try_uuid(p->>'id');
    if v_id is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Falta el identificador.');
    end if;

    -- 3. Bloquear en orden fijo y escribir en una sola transacción.
    perform 1 from public.tabla where id = v_id for update;
    if not found then
      return jsonb_build_object('ok', false, 'error', 'not_found',
        'message', 'El registro ya no existe.');
    end if;

    return jsonb_build_object('ok', true, 'id', v_id);
  exception when others then
    raise warning 'nombre_de_la_rpc falló: % / %', sqlstate, sqlerrm;
    return jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'No se pudo completar la acción.');
  end;
  $fn$;

  -- 4. Permisos. Supabase da EXECUTE a anon y authenticated por defecto: revocar siempre.
  revoke all on function public.nombre_de_la_rpc(jsonb) from public;
  revoke execute on function public.nombre_de_la_rpc(jsonb) from anon, authenticated;
  -- RPC de admin o del titular:   grant execute … to authenticated;  (is_admin() dentro)
  -- RPC pública (invitados):      grant execute … to anon, authenticated;
  -- Función interna (jobs, helpers): sin grant; la llaman otras SECURITY DEFINER.
  -- Función de servicio (SRI):    grant execute … to service_role;
  -- Excepción: funciones que evalúan policies, DEFAULT o CHECK (is_admin,
  -- current_tenant_id, is_translations…) conservan EXECUTE para anon y authenticated.
  ```

- **Después de la migración:** fila nueva en la matriz rol × función de `verify:schema` (H06c) y, si devuelve códigos nuevos, sus claves en `messages/*` (T7). Script que escribe en la base: guardia `IS_LOCAL` / `--allow-remote` y `try/finally` (B13, H06b).
- **Regla:** B1, B2, S4 ✅; reglas 2, 3 y 4 (orden seguro) de `docs/21`.

### 2.13 RLS con `(select auth.uid())`

- **Qué:** toda tabla nueva nace con `enable row level security` y una policy por comando, con `to authenticated` o `to anon` explícito, usando `(select auth.uid())` y `(select public.is_admin())` para que Postgres lo evalúe una vez por consulta y no por fila.
- **Ejemplo real:** `supabase/migrations/20261007100300_seguridad_rls.sql:9-11` (el porqué), `:31-33` (`profiles_select_own_or_admin`), `:99-102` (`orders_select_own_or_admin`). Las columnas que el usuario no debe cambiar las protege un trigger (`guard_profile`), porque RLS filtra filas, no columnas (S3).
- **Antipatrón:** `using (true)` (lint 0024 del Advisor de Supabase); `auth.uid()` sin `select`; policies que leen `raw_user_meta_data` (lint 0015); una vista sin `security_invoker = true` (salta la RLS). Hoy las tablas solo-admin usan `for all` (`seguridad_rls.sql:88-96`, `recipes` y `purchases`); para tablas nuevas, una policy por comando, como pide la línea base de Supabase (OW §3.1, CONFIRMADO OW F30).
- **Plantilla:**

  ```sql
  alter table public.tabla_nueva enable row level security;
  drop policy if exists "tabla_nueva_select_own_or_admin" on public.tabla_nueva;
  create policy "tabla_nueva_select_own_or_admin" on public.tabla_nueva
    for select to authenticated
    using (customer_id = (select auth.uid()) or (select public.is_admin()));
  -- insert / update / delete: una policy cada una; sin policy = nadie.
  create index if not exists tabla_nueva_customer_idx on public.tabla_nueva (customer_id);
  ```

- **Regla:** S2 ✅, S3 ✅, B5 ✅; regla 2 de `docs/21` (vistas y vistas materializadas).

### 2.14 `tenant_id` por defecto (regla 13 de `docs/21`)

- **Qué:** si DR12 = sí (recomendado), desde H07 toda tabla **nueva** nace con `tenant_id uuid not null default public.current_tenant_id()` y sus policies ya incluyen `tenant_id = (select public.current_tenant_id())`. Cuando H37 haga que `current_tenant_id()` lea el claim del JWT, esas tablas quedan aisladas solas.
- **Ejemplo real:** no existe todavía. H07 crea `tenants` (una fila) y `current_tenant_id()`: STABLE, `search_path` fijo, con `grant` a `anon` y `authenticated` porque la evalúan los DEFAULT y las policies (excepción de la regla 2). G01 (`audit_log`), G02, G05 y H14 (interruptores de módulos) ya lo prevén en su texto.
- **Antipatrón:** `where id = 1` repartido por el código para leer la configuración; una RPC que recibe la identidad por parámetro en vez de sacarla de `auth.uid()` o del JWT.
- **Regla:** regla 13 de `docs/21`; ASVS 8.4.1 (L2, aislamiento multi-tenant) según OW §1.3.
- **Estado:** planificado (H07, H37, H39a).

### 2.15 Lo que ya se decidió sobre Server Actions

Solo existe una: `app/actions/locale.ts:7` (`setLocale`), que valida con `isLocale` y escribe una cookie; no toca datos. Si una fase necesita otra, aplica la línea base de Next (OW §3.3, CONFIRMADO OW F80 y F82): validar los argumentos, re-verificar sesión **y** permiso dentro de la action, devolver solo lo que la UI necesita, y recordar que un `matcher` del `proxy.ts` que excluya una ruta también excluye sus actions. La frase «no hay API routes ni Server Actions» de `docs/00` §2 se corrige en H06e (`docs-vs-codigo-2`).

---

## 3. Catálogo de casos borde y errores

Leyenda de «Hoy»: **hecho** (visto en el código o en las migraciones), **parcial** (una parte hecha, el resto con su hallazgo), **brecha** (con el id de `docs/26` si existe), **falta** (sin hallazgo ni fase). «Dónde» = navegador / servidor Next / Postgres (incluye Auth y Storage). «Prueba» nombra la existente o propone archivo y título.

| Id | Caso | Comportamiento esperado | Dónde | Hoy en el repo | Fase | Fuente | Prueba |
| --- | --- | --- | --- | --- | --- | --- | --- |
| CB-01 | URL inexistente en la web pública (`/lo-que-sea`) | HTTP **404** real con página propia, en el idioma del visitante, enlaces al inicio y a la carta, `<title>` propio y `noindex`. **Nunca** redirigir al inicio: Google lo trata como *soft 404* (DR38) | Servidor | parcial: `app/not-found.tsx` (H02) responde 404 con `not_found.*`; falta exportar `metadata` con el título (hereda el del layout) | H06d cierra DR38; el `metadata` no está en su texto (sugerencia, §7 nº 4) | CB F01, F02, F04, F27, F37 | e2e existente `tests/e2e/smoke.spec.ts:187` («una ruta que no existe muestra la 404 en español», `status 404`); ampliar: título propio y `<meta name="robots" content="noindex">` |
| CB-02 | `/admin/*` sin sesión | 307 a `/admin/login` sin revelar si la ruta existe; en G01, `?next=` interno validado para volver | Servidor | hecho: `updateSession` en `lib/supabase/middleware.ts` (`auth.getUser()`, `:32`); `?next=` del panel falta (`rutas-errores-13`) | hecho; G01 (`?next=`) | CB F08, F09 | e2e existente `smoke.spec.ts:58`; nueva en G01: `/admin/inventario` sin sesión → `login?next=…` y vuelve |
| CB-03 | `/admin/*` con sesión de **cliente** | La nota CB propone 404 (igual que «no existe») más una fila en `audit_log`; hoy redirige a `/` sin aviso. `docs/26` `pruebas-9` prueba la redirección actual. **Decisión pendiente** (§7) | Servidor + Postgres | parcial: redirección en `middleware.ts:49-52` y en `app/admin/(panel)/layout.tsx`; sin e2e ni registro (`pruebas-9`, `rutas-errores-13`) | G01 | CB F05, F08, F09b | e2e nueva `tests/e2e/cliente.spec.ts` («cliente en /admin no ve el panel») + fila en `audit_log` si G01 adopta la bitácora para este caso |
| CB-04 | `/admin/ruta-inexistente` siendo admin | DR38 y S11: «lleva al inicio del panel con el menú visible»; la nota CB y `rutas-errores-12` lo concretan como 404 **dentro** del layout del panel, con el menú lateral y enlace a `/admin` (H06d exige que «conserve el menú») | Servidor | brecha `rutas-errores-12`: hoy sale la 404 pública y manda a la portada; hace falta un catch-all `[...rest]/page.tsx` que llame a `notFound()` (un `not-found.tsx` anidado solo no basta, pista corregida por el verificador de `docs/26` §5.2) y `app/admin/(panel)/error.tsx` | H06d | CB F04 | e2e nueva `tests/e2e/admin-rutas.spec.ts` («`/admin/no-existe` conserva el menú», `docs/21` H06d «Terminado cuando») |
| CB-05 | Id de pedido **malformado** (`/pedido/abc`, `/pedido/123`, uuid con llaves o mayúsculas) | 404 real sin consultar la base; solo se acepta la forma canónica y en minúsculas se compara | Servidor | brecha `rutas-errores-4` = `validacion-entradas-10`: responde 200 con «intenta de nuevo» y hace polling cada 10 s sin fin (`app/(public)/pedido/[id]/page.tsx:24`) | H06d (`parseUuid` + `notFound()`, parar el polling) | CB F18, F21 | e2e `/pedido/abc` → 404; unit `parseUuid('{A0EE…}') === null`; e2e contando llamadas a `/rpc/track_orders` |
| CB-06 | Id **inexistente** o **ajeno** | El mismo mensaje `tracking.not_found` con enlace a Mis pedidos y al inicio; nunca «es de otra persona». RLS devuelve cero filas sin error; `track_orders` solo devuelve campos seguros, máximo 20 ids | Postgres | parcial: RLS por fila hecha (`seguridad_rls.sql:99-102`); `OrderTracker.tsx` distingue `not_found` de `error`; **`track_orders` no tiene prueba directa** (`pruebas-1`, alto) | H06c (§5c de `verify:schema`) | CB F13, F09b, F05 | `verify:schema` §5c nueva: 1 fila con `items` y sin `customer_phone`; uuid al azar → `[]`; 25 ids → ≤ 20; e2e `pedidos.spec.ts` ve el plato |
| CB-07 | `?next=` y redirecciones abiertas | Solo rutas internas que empiezan por **una** barra; se rechazan `//`, `/\`, esquemas, caracteres de control y más de 500 caracteres; si no pasa, destino por defecto | Navegador + servidor (misma función) | hecho: `lib/safe-redirect.ts:12` (`safeInternalPath`), usado por `/login` y `/registro`; `/admin/login` no usa `?next=` | hecho; G01 extiende al panel | CB F10; OW ASVS 3.7.2 | unit existente (`tests/unit/validation-y-errores.test.ts`) y e2e `smoke.spec.ts:64`; ampliar unit con `/\evil.com`, `javascript:alert(1)`, `%2F%2Fevil.com` decodificado |
| CB-08 | Sesión vencida a mitad de un formulario | Lo escrito no se pierde; el error se mapea a `session_expired` con botón «Volver a ingresar» → `/login?next=<ruta>`; al volver se restaura el borrador. El checkout de invitado nunca depende de la sesión | Auth + servidor + navegador | parcial: `lib/errors.ts:48` (`PGRST301`) y `:81` (401 y «jwt/expired») mapean a `session_expired`; no hay borrador por ruta ni `?next=` desde el panel | G01 (`?next=` del panel); borrador: falta (§7) | CB F31, F32, F24, F22, F39, F26 | unit nueva `errorKey({status: 401}) === "session_expired"` (hoy ninguna unitaria cubre `session_expired`); e2e nueva: admin llena `NewOrderModal`, `context.clearCookies()`, envía → toast y datos intactos |
| CB-09 | Cuenta **sin confirmar** o **bloqueada** | Sin confirmar: «Confirma tu correo» + «Reenviar» (límite 60 s; el remitente integrado solo manda 2 correos/hora: el SMTP propio de DR25 es requisito). Bloqueada: mensaje genérico sin motivo y cierre de sesión en el navegador. Credenciales malas: un solo mensaje | Auth + servidor | parcial: el login distingue `email_not_confirmed` e `invalid_credentials` (CB §B2); falta `user_banned` en `lib/errors.ts:42-50` y el botón de reenvío | falta (§7; G04 cubre el bloqueo del personal) | CB F34, F38, F40, F41, F42 | unit `errorKey({code: "user_banned"}) === "account_blocked"`; integración con `service_role`: banear al cliente de prueba y llamar `export_my_data()` → `user_banned` |
| CB-10 | Cambio de rol con sesión abierta | Efecto inmediato en la base (la policy corre en cada consulta); la pantalla avisa «Tus permisos cambiaron» en la siguiente acción; al ascender o degradar, el servidor cierra sus sesiones | Postgres + servidor | parcial: `is_admin()` lee `profiles.role` en cada consulta (`funciones.sql:55-64`), el proxy relee el rol (`middleware.ts:44-48`); no hay cierre de sesiones ni mensaje | G04 (solo la baja: «se bloquea en Auth y se cierran sus sesiones», `docs/25` §6.3); cierre al ascender o degradar y mensaje: falta (§7 nº 8) | CB F13, F43, F39, F44 | integración nueva en la matriz de H06c: ascender por SQL con el **mismo JWT** → `select expenses` devuelve filas; degradar → `[]` |
| CB-11 | El admin se borra o se degrada a sí mismo | Rechazado; borrar o degradar a **otro** admin pide confirmación y MFA (H09); regla «último admin» en trigger; fila en `audit_log` | Postgres | parcial: `delete_my_account()` devuelve `forbidden` si `is_admin()` (migración `20261009160000:715`); sin prueba en la suite (cabe como fila de la matriz rol × función de H06c, `pruebas-4`); regla «último admin» no existe en las migraciones (diseño propio, CB DUDOSO 9) | H06c (prueba); G03/G04 (último admin, sugerencia de la nota CB: no está en su texto) | repo; CB F09; ISO 8.2 (título PROBABLE) | `verify:schema` §8: admin → `rpc('delete_my_account')` → `ok:false, forbidden`; futuro: `update profiles set role='cliente'` sobre el único admin → `P0001` |
| CB-12 | Doble clic, doble envío y **reintento tras corte de red** al crear el pedido o subir el comprobante | Botón deshabilitado (ya está); clave `client_ref` generada **al abrir** el checkout; misma clave → mismo `order_id` sin descontar stock dos veces; misma clave con otro carrito → `request_mismatch`; comprobante en ruta con la misma clave, «ya existe» = éxito | Postgres (índice único parcial) + navegador | hecho en el pedido (4-nov): el pedido guiado crea su `client_ref` al abrirse y uno nuevo después de un pedido creado (`lib/order-flow/use-order-submit.ts:46` y `:91-92`), y «Nueva orden» del panel igual (`lib/order-flow/use-panel-order.ts:86` y `:153`); con la misma clave, `create_order` devuelve el mismo pedido (DR42). Antes, brecha `rutas-errores-5` (`CheckoutSheet.tsx`, retirado con el pedido guiado). El comprobante con la misma clave no se volvió a mirar | H06b (DR42: `client_ref`) | CB F14, F15, F17, F48 | `verify:schema` §5: dos llamadas con el mismo `client_ref` → un pedido, stock descontado una vez; 10 simultáneas → 1; e2e doble clic en «Confirmar» → una fila |
| CB-13 | Stock agotado entre armar el carrito y confirmar | `out_of_stock` con el nombre del plato; el carrito se conserva, el ítem queda marcado y hay «Quitar y continuar»; el mensaje es el del servidor | Postgres | hecho en la base: `create_order` bloquea `order by id for update` (`funciones.sql:203`) y verifica todo antes de escribir (`docs/03`); falta la e2e del carrito intacto | hecho; la e2e cabe en H13a (sugerencia: su texto no la nombra) | CB F16, F23, F26 | `verify:schema` §6 existente (20 pedidos vs 10 unidades); e2e nueva `pedidos.spec.ts` «stock agotado conserva el carrito» (poner a 0 un ingrediente con `service_role`) |
| CB-14 | Precio cambiado mientras el cliente tenía el carrito abierto | El checkout manda `expected_total`; `create_order` recalcula y, si difiere, devuelve `{ok:false, error:'price_changed', expected, actual, items}`; la persona ve la diferencia y confirma de nuevo (WCAG 3.3.4). Nunca se cobra un total distinto del aceptado | Postgres + navegador | falta: el carrito guarda `unit_price` solo para mostrar; un cambio de precio se cobra sin aviso. No está en `docs/26` ni en `docs/21` | falta (§7) | CB F23; `docs/03`; B6 | `verify:schema`: subir el precio y llamar con el total viejo → `price_changed`; con el nuevo → `ok`; e2e con cambio de precio entre carta y checkout |
| CB-15 | Dos cajeros cierran la misma caja (G05) | Solo uno cierra; el otro recibe «La caja ya la cerró X a las HH:MM» y ve el resumen en solo lectura; una sola sesión abierta por caja; todo en `audit_log` | Postgres (`for update` + índice único parcial) | planificado: G05 define `open_cash_session`, `close_cash_session`, «una sola sesión abierta por caja» y la prueba «segunda sesión abierta → error» | G05 | CB F16, F17; `docs/investigacion/gerencia/sucursales-y-caja.md` | `verify:schema` de G05: dos cierres simultáneos → exactamente un `ok:true`, el otro `already_closed`; segundo turno → `already_open` (mapeo de `23505`) |
| CB-16 | Cliente sin JavaScript | Portada, carta, horarios, `/privacidad` y `/terminos` se leen desde el HTML; el flujo de pedido y el seguimiento muestran un `<noscript>` con alternativa (WhatsApp, teléfono); el panel exige JS | Servidor (SSR) + navegador | parcial: la carta se renderiza en servidor (H02); sin `<noscript>` (`rutas-errores-16`, nuevo sin fase); el `h1` nace con `opacity: 0` y depende de JS (`i18n-a11y-perf-5`) | H33 (DR30) | CB F49, F50, F51 | Playwright con `javaScriptEnabled: false`: `/menu` muestra nombres y precios; `/pedido/<id>` muestra el `<noscript>` en vez de un spinner eterno |
| CB-17 | Red lenta | Más de 1 s: indicador con texto y `role="status"`; 2–10 s: animación; más de 10 s: estimación y cancelar. Las lecturas tienen tiempo de espera (p. ej. 15 s) y «Reintentar»; **crear pedido no se aborta** (el servidor pudo crearlo) y solo se reintenta con la clave de CB-12 | Navegador + Postgres (`statement_timeout`) | parcial: mientras envía, el pedido guiado deshabilita el botón y lo marca `aria-busy`, con un indicador que gira (`components/public/guided/GuidedFooter.tsx:35-41`), sin el texto con `role="status"`; no hay tiempo de espera en el cliente (ni `AbortSignal` ni `timeout` en `lib/supabase`, 4-nov) (supabase-js no lo trae: `global.fetch` + `AbortSignal.timeout`). `statement_timeout` por defecto: 3 s para `anon`, 8 s para `authenticated`; `create_order` midió 1,15 s con 20 simultáneos (`docs/03`) | falta (§7; cabe en H13a, hook `useOrderSubmit`) | CB F35, F36, F25, F52, F53, F48 | Playwright con CDP `Network.emulateNetworkConditions` (3G): botón deshabilitado, `[role=status]` visible, una sola fila en `orders`; unit: el `fetch` envuelto aborta a 15 s en lecturas y no en `create_order` |
| CB-18 | Supabase caído o lento | Carta desde caché (ISR) o catálogo de respaldo **con aviso** y sin poder confirmar; escrituras fallan rápido, sin reintento automático, con «Si ya enviaste el pedido, revisa Mis pedidos»; panel con aviso «Sin conexión con la base desde HH:MM»; `57014` (`query_canceled`) mapeado a `timeout` | Servidor + Postgres + navegador | parcial: finanzas avisa con `degraded` (`lib/finance.ts:127`, `finanzas/page.tsx:127`); el resto del panel lee `data` sin `error` (`rutas-errores-7`); `loadMenu` cae en silencio a `FALLBACK_MENU` con ids `local-…` (`rutas-errores-8`); `revalidate = 60` no hace nada (`i18n-a11y-perf-8`); `lib/errors.ts` no mapea `57014` | H06d (`degraded` en panel y carta); H33 (caché); `57014` y timeout: falta (§7) | CB F54, F53, F18, F55, F56, F02 | e2e `page.route` → 500 en `/rest/v1/orders`: aviso `role="alert"` y no «No hay órdenes» (`docs/21` H06d); unit `errorKey({code: "57014"}) === "timeout"`; local: `supabase stop` + `next start` → `/menu` con aviso |
| CB-19 | Rate limit alcanzado | Mensaje con tiempo de espera, carrito intacto, sin reintento automático; Auth: «Demasiados intentos»; las páginas públicas nunca devuelven 429 a Googlebot; `track_orders` distingue `rate_limited` de «no existe» | Postgres (`rate_limit_hit`) + Auth + borde (WAF opcional) | parcial: `rate_limit_hit` en `create_order` (10/min y 40/h por IP, 10/h por teléfono, 5 sin pagar) y `track_orders` (60/min); `lib/errors.ts:68` mapea 429. Brechas: `client_ip()` confía en el primer valor de `x-forwarded-for` (`seguridad-bd-1`, alto); el límite de `track_orders` devuelve `[]` (`rutas-errores-1`); 40/h y 10/h sin prueba (`pruebas-19`); el Wi-Fi del local comparte IP (CB DUDOSO 7) | H06b (IP y contrato `rate_limited`); H06c (pruebas); IP compartida: falta (§7, H07) | CB F57, F34, F41, F02, F58; OW ASVS 15.3.4 | `verify:schema` §5b existente (11.º intento → `rate_limited`); nuevas: 11 llamadas con `X-Forwarded-For` distinto → la 11.ª sigue `rate_limited`; e2e `route` 429 en `/auth/v1/token` → `errors.rate_limited` |
| CB-20 | Archivo demasiado grande, tipo falso o malware | Tamaño comprobado en el navegador y en el bucket; tipo por **primeros bytes** (`FF D8 FF`, `89 50 4E 47`, `RIFF…WEBP`, `%PDF`) además de la lista del bucket; nombre puesto por la app (uuid); comprobantes en bucket **privado** con URL firmada; imágenes re-codificadas sin EXIF; sin antivirus en la plataforma se reduce la superficie | Storage + navegador + servidor | parcial: buckets `payment-receipts` 5 MB (jpeg, png, webp, pdf) y `menu-images` 2 MB con policy de forma de ruta; el tipo guardado es el **declarado** (`validacion-entradas-9`); subida de comprobantes abierta a anon sin tope ni vínculo con el pedido (`seguridad-bd-2`); extensión tomada del nombre y no del MIME (`validacion-entradas-8`); bucket público (D17) | H06d (extensión por MIME); H14 (privado, tope, firma por bytes, `nosniff`); antivirus: G10 con DR37 | CB F28, F29, F30, F60, F61, F12; OW ASVS 5.2.2, 5.4.3 | `verify:schema` §3 existente (6 MB → rechazo; ruta fuera del patrón → rechazo); documentar que `.png` con bytes de PDF **se acepta** (limitación); unit `sniffImageType`; e2e con HTML renombrado → rechazado |
| CB-21 | Zona horaria (Ecuador UTC-5, Galápagos UTC-6) | Todo «día» se calcula en SQL con `America/Guayaquil`; `timestamptz` en columnas; fechas sin hora se interpretan como hora de Ecuador; si se vende en Galápagos, `tenants.timezone`; los jobs de `pg_cron` se programan sabiendo que corren en UTC (DUDOSO) | Postgres | hecho: `daily_points` con `at time zone`, `lib/utils.ts:9` `EC_TZ`, `toEcuadorDateKey`; brechas: `ExpenseForm.tsx:21` en UTC (`clean-code-5`), literal en 29 sitios (`clean-code-6`), `paid_at` desde el navegador (`seguridad-bd-13`) | H06d, H31a, H06b; zona por negocio: falta (§7); `pg_cron` UTC: riesgo anotado en H08 | CB F19, F20; ISO 8.17 (título PROBABLE) | unit existente `tests/unit/utils.test.ts`; nuevas: `2026-10-09T04:30:00Z` → `2026-10-08`; `verify:schema`: pedidos a 23:59:59 y 00:00:01 hora Ecuador caen en días distintos de `daily_points` |
| CB-22 | Números con coma o con punto | Mostrar con la convención del idioma (`es-EC` → `1.234,50`); al escribir en el panel aceptar `2,50` y `2.50` con una `parseDecimal()` pura; cédula, RUC y teléfono como `type="text" inputmode="numeric"`, nunca `type="number"`; el rango y los dos decimales los impone la base | Navegador + Postgres | parcial: `lib/utils.ts:21` (`formatMoney` por idioma) y `tests/unit/utils.test.ts` espera `12,50`; `parseDecimal()` no existe; `inputmode` sin revisar | falta (§7; cabe en H31b) | CB F62; comprobación local Node 22 (ICU 77) | unit `parseDecimal('2,50') === 2.5`, `('1.234,50') === 1234.5`, `('abc') === null`; e2e compra con «2,50» → `purchases.unit_cost = 2.50` |
| CB-23 | Textos largos, emojis y alfabetos no latinos | Se aceptan emojis, tildes y otros alfabetos; texto libre se limita por **longitud** (Postgres cuenta caracteres, `maxlength` cuenta unidades UTF-16: el navegador es igual o más estricto); se rechazan caracteres de control (salvo salto de línea en notas) y los bidireccionales U+202A–U+202E y U+2066–U+2069; NFC una sola vez en `create_order`; una constante alimenta `maxLength` y la prueba T7 | Postgres + navegador | parcial: `CHECK` con `char_length` y `cart-store.ts:21-24`; sin `normalize(NFC)` ni rechazo de control/bidi en las migraciones (grep del 2026-10-09: 0 resultados); límites sin fuente única (`clean-code-18`); ningún campo del checkout con `maxLength` (`validacion-entradas-17`; sí lo llevan `components/public/OrderNotes.tsx:74`, `app/(public)/registro/page.tsx:211` y `components/public/AccountPanel.tsx:137`) | H13a (`lib/limits.ts`, `maxLength`); NFC y control: falta (§7) | CB F63, F64, F65, F12 | `verify:schema`: nombre de 121 caracteres → `invalid_input`; `"José 🇪🇨🍽️"` → aceptado; nota con `\u0000` o `‮` → `invalid_input`; unit: `MAX_NAME` igual en `lib/limits.ts`, el formulario y T7 |
| CB-24 | Cambio de idioma a mitad del pedido | El carrito y el paso no cambian; los nombres se vuelven a resolver por id desde la carta en el idioma nuevo; el total no cambia (USD); errores por código traducido; cocina y panel siempre en español | Navegador + Postgres | parcial: errores por código (`lib/i18n/use-errors.ts:11`, T7); `order_items.name` lo escribe el servidor en español (`docs/20`); el pedido guiado pinta el `name` que se guardó al agregar el plato (`components/public/guided/CartSummary.tsx:44`; lo arma `pickerCartLine`, `lib/order-flow-pure.ts:194`) y no lo vuelve a resolver por id: tras cambiar de idioma, el nombre queda en el idioma viejo (visto en el código el 4-nov; sin e2e) | falta (§7; cabe en H13a, hook `useCart`) | `docs/20`; repo | e2e `pedidos.spec.ts` nueva: agregar en español, cambiar a inglés, checkout muestra el nombre en inglés y el mismo total; `order_items.name` en español; unit existente de paridad `tests/unit/i18n.test.ts` |
| CB-25 | Cookies bloqueadas | Pedir como invitado sigue funcionando (sin sesión; si también se bloquea `localStorage`, el carrito vive en memoria); el login avisa «Tu navegador bloquea las cookies» en vez de un bucle; el selector de idioma avisa que no recordará la elección | Navegador | falta: sin detección ni aviso; el flujo de invitado ya no depende de la sesión (diseño) | falta (§7; H33) | CB F32, F47 | Playwright `context.route` que elimina `Set-Cookie`: el login muestra el aviso y no entra en bucle; pedido de invitado completo con cookies bloqueadas |
| CB-26 | Navegador antiguo | Política escrita: la de Next por defecto (Chrome, Edge y Firefox 111+, Safari 16.4+); fuera de eso no se garantiza el flujo de pedido; la carta se lee igual (HTML renderizado); un aviso mínimo dice «actualiza o pide por WhatsApp» | Build (browserslist) + navegador | falta: la política no está en `docs/07`; la cuota real de navegadores viejos en Quito no se verificó (CB DUDOSO 10) | falta (§7; H33) | CB F59 | manual (P6) en el celular más viejo del dueño; Playwright no prueba navegadores antiguos (DUDOSO: herramienta) |
| CB-27 | Impresora de comandas sin conexión | El pedido **es** la fila en la base; imprimir es un efecto secundario por una cola `print_jobs (order_id, status, attempts, last_error)` que un agente local consume; «Impresora sin conexión desde HH:MM · N pendientes» y reimprimir; **ningún cambio de estado se bloquea** por la impresora | Postgres (cola) + agente local + navegador | falta: no hay impresión ni fase de impresión en `docs/21` (grep «impresora/imprimir» del 2026-10-09 sin resultados); la cola es diseño propio (CB DUDOSO 9) | falta (§7) | regla propia | unit de la máquina de estados de la cola; manual: desconectar la impresora y mover pedidos de estado |
| CB-28 | Mensaje de error que filtra detalles técnicos | Nunca `error.message` de PostgREST, Auth o Next; mapeo por **código** (`23505`, `42501`, `PGRST301`, `57014`, 429…) a `messages/*.json`; los `P0001` propios van redactados para personas; las páginas de error muestran el `digest` como código de referencia; el registro del servidor no guarda datos personales | Navegador (mapeo) + servidor (`lib/log.ts`) + Postgres (redacción) | parcial: `lib/errors.ts` + `friendlyError`/`useFriendlyError`; `lib/log.ts` no guarda el mensaje; restos: `finanzas/error.tsx:28` muestra `error.message` y consejo obsoleto (`rutas-errores-2`); 10 `console.error` sueltos (`rutas-errores-15`); «Credenciales incorrectas» ante cualquier fallo del login del admin (`rutas-errores-10`) | H06d (error.tsx y `no-console`); G01 (login del admin) | CB F11, F03, F18; OW ASVS 16.5.1 | unit: `friendlyError({code: "42P01", message: 'relation "public.secret"…'})` no contiene «relation»; prueba de repositorio (como `limite-lineas.test.ts`): falla si aparece `toast.error(` con `.message` en `app/` o `components/`; e2e: forzar un 500 → `error_page.text` sin stack |
| CB-29 | Páginas de error y de carga accesibles | Cada carga con `role="status"` y texto (visible o `sr-only`); cada página de error con `<title>`, `<h1>`, texto y un botón o enlace real; el foco va al encabezado; errores de formulario señalados en texto; `prefers-reduced-motion`; contraste AA | Navegador | parcial: `app/error.tsx` (reintentar + inicio), `app/global-error.tsx` (estilos en línea, `lang`), `app/admin/(panel)/loading.tsx:12` (`role="status"` + `sr-only`); faltan `metadata` en `not-found.tsx`, `role="status"` en el `Suspense` de `/pedido/[id]` (`page.tsx:29`), foco al `<h1>`, `reduced-motion` (`i18n-a11y-perf-4`), axe en CI (`i18n-a11y-perf-22`) | H33 (E7 ⬜); el `metadata` es sugerencia para H06d (§7 nº 4) | CB F25, F33, F27, F26, F03, F04 | e2e nueva `tests/e2e/a11y.spec.ts` con `@axe-core/playwright` sobre `/404`, `/pedido/<id malo>` y un 500 forzado: 0 violaciones serias; `[role=status]` visible durante la carga; Lighthouse accesibilidad ≥ 90 |

---

## 4. Lista de verificación de seguridad por PR

Sale de OW §4 (26 puntos con su id ASVS 5.0.0, CONFIRMADOS uno a uno por el verificador de la nota) más los puntos de LOPDP y las reglas nuevas de `docs/00` v1.6. Marcar «n/a» explica por qué. El id se cita como `v5.0.0-x.y.z`; aquí va abreviado.

**Datos y acceso (Postgres)**

| # | Punto | ASVS 5.0 | Regla |
| --- | --- | --- | --- |
| 1 | Toda tabla nueva nace con `enable row level security`, una policy por comando y `to authenticated` / `to anon` explícito; nada de `for all` ni `using (true)` | 8.2.1, 8.2.2 | S2; regla 2 de `docs/21` |
| 2 | Las policies usan `(select auth.uid())` / `(select public.is_admin())` y las columnas que filtran tienen índice | 8.2.1 | S2, B5 |
| 3 | Una vista nueva lleva `security_invoker = true`; una materializada no es visible para `anon` ni `authenticated` | 8.2.1 | regla 2 de `docs/21` |
| 4 | Toda función `security definer` fija `search_path`, valida antes de castear, hace `revoke` a `public`, `anon` y `authenticated` y da `grant execute` solo a quien la llama (plantilla §2.12) | 8.3.1 | S4 |
| 5 | Ningún `EXECUTE` con concatenación de texto en PL/pgSQL; parámetros siempre | 1.2.4 | sin id propio en `docs/00` (propuesta: sumarlo a S4) |
| 6 | Columnas que el usuario no debe cambiar están protegidas por trigger o por `grant update (columnas)` | 8.2.3, 15.3.3 | S3 |
| 7 | Toda entrada pública tiene `CHECK` de rango o longitud y los límites viven en constantes nombradas (`lib/limits.ts` desde H13a) | 2.2.1, 2.2.2 | S6, B4, C3 |
| 8 | Toda validación que React hace sobre un dato que llega a una RPC o a un UPDATE se repite en SQL (`invalid_input` con mensaje) y tiene su fila en `verify:schema`; las fechas de dinero las fija un trigger | 2.2.1 | B12 |
| 9 | Las operaciones de varios pasos van en **una** RPC transaccional que devuelve `{ok, error, message}`; el cliente revisa `error` y `result.ok` | 2.3.3, 16.5.3 | B8, C5; regla 5 de `docs/21` |
| 10 | La migración es idempotente, no destructiva, con nombre `YYYYMMDDHHMMSS_…`; `docs/02` y los tipos cambian en el mismo commit | — | B1, B2; regla 3 de `docs/21` |
| 11 | `verify:schema` tiene una prueba por invariante nueva y la función nueva agrega su fila a la matriz rol × función (anon y cliente reciben 0 filas o error de permiso) | 8.2.2 | B11, T8 (H06c) |
| 12 | Toda entrada externa (ruta, búsqueda, hash, `localStorage`, cabecera) pasa por una función nombrada de `lib/validation.ts`; si no cumple, `notFound()` o valor por defecto | 2.2.1 | S11 |
| 13 | Si se toca Realtime, ningún evento (incluido DELETE, que no pasa por RLS) expone datos personales | — | `docs/02` «Realtime y Storage»; OW F54 |

**Next.js y navegador**

| # | Punto | ASVS 5.0 | Regla |
| --- | --- | --- | --- |
| 14 | Las comprobaciones de sesión del `proxy.ts` o de un layout no son la única barrera: la RLS o la capa de datos deciden | 8.3.1 | S1; OW F80, F86 |
| 15 | Toda Server Action nueva valida sus argumentos, re-verifica sesión **y** permiso sobre el recurso y devuelve solo lo que la UI necesita | 8.2.2, 15.3.1 | S1, S11 (§2.15) |
| 16 | Ningún `"use client"` recibe por props más de lo que pinta (nada de pasar la fila entera) | 15.3.1 | sin id propio en `docs/00`; OW F82 |
| 17 | Nada de `dangerouslySetInnerHTML` con datos del usuario; el JSON-LD pasa por `serializeJsonLd` (`lib/seo.ts`) | 1.2.1, 1.2.3 | sin id propio en `docs/00` |
| 18 | Toda redirección a partir de `?next=` u otra entrada pasa por `safeInternalPath` | 3.7.2 | S11 |
| 19 | Un dominio, WASM o worker nuevo se agrega en `lib/csp.ts` y en `images.remotePatterns` con `protocol`, `hostname` y `pathname` completos, y la e2e de cabeceras se actualiza | 13.2.5 | S9; regla 14 de `docs/21` |
| 20 | Ninguna cookie nueva sin `Secure` (en producción), `SameSite` y `HttpOnly` cuando el navegador no la necesita | 3.3.1, 3.3.2, 3.3.4 | sin id propio en `docs/00`; ejemplo: `app/actions/locale.ts:11` |
| 21 | Ningún dato personal nuevo en `localStorage`, en la URL ni en un log (`logError` con lista blanca) | 14.2.1, 14.3.3, 16.2.5 | D5, C12 |
| 22 | Todo texto de error que ve el usuario viene de `messages/*.json` o del `message` de la RPC; nunca `error.message` de Postgres | 16.5.1 | C6, C7 |
| 23 | Toda lectura nueva devuelve `{rows, degraded}` y la pantalla muestra `role="alert"` cuando `degraded`; una RPC pública devuelve `{ok:false, error}` cuando limita, nunca `[]` | 16.5.3 | C11 |

**Secretos, dependencias y despliegue**

| # | Punto | ASVS 5.0 | Regla |
| --- | --- | --- | --- |
| 24 | Cero secretos en el diff (`scan:secrets` pasa) y ninguna variable `NEXT_PUBLIC_` con un valor secreto | 13.3.1 | S5, G5; OW F66 |
| 25 | Dependencia nueva: justificada en el PR, fijada en `package-lock.json`, sin avisos altos o críticos (`audit:deps`), licencia compatible | 15.1.2, 15.2.1 | S10 |
| 26 | Action de GitHub nueva o actualizada: fijada por SHA completo y con `permissions` mínimos (H06c, §6) | — | `docs/00` §8; OW F106 |
| 27 | Si se sube un archivo: tipo y tamaño limitados en el bucket, ruta generada por el servidor, bucket privado + URL firmada si el contenido es personal, firma por bytes cuando H14 la traiga | 5.2.1, 5.3.2 | S6; «Comprobantes bancarios» de `docs/00` §5 |
| 28 | Si se toca Auth (contraseña, MFA, sesión): la decisión queda en `docs/06` y, si es un ajuste del panel de Supabase, en `docs/08` como paso manual con permiso | 6.1.3, 7.1.1 | regla 10 de `docs/21` |

**Datos personales (LOPDP)**

| # | Punto | ASVS 5.0 | Regla |
| --- | --- | --- | --- |
| 29 | Dato personal nuevo → fila en la tabla «Conservación de datos personales» de `docs/02` con **finalidad, base legal, plazo y la función que lo limpia** (`export_my_data`, `delete_my_account`, `anonymize_old_orders`), y una prueba por columna en `verify:schema` | 14.1.1, 14.1.2 | D10; regla 8 de `docs/21` |
| 30 | Finalidad nueva o cambio de texto legal → sube `PRIVACY_VERSION` (`lib/legal.ts:46`), pasa por la revisión LOPDP (P4) y, si es un módulo, nace apagado y por negocio | — | D1, D7; regla 8 de `docs/21` |

---

## 5. Plantilla de PR y definición de «terminado» ampliada

### 5.1 Plantilla para `.github/PULL_REQUEST_TEMPLATE.md`

Hoy no existe ninguna plantilla (`.github/` solo tiene `workflows/`) y G6 de `docs/00` sigue ⬜. Se propone crearla en H06e («documentación veraz»; **no está en el texto actual de H06e en `docs/21`**: hay que agregarlo). Copiar tal cual:

```markdown
## Qué cambia y por qué

<!-- Problema que resuelve, en dos líneas. Fase: Hxx / Gxx. Hallazgos que cierra: ids de docs/26. -->

## Lista de verificación

### Siempre
- [ ] `npm run check` y `npm run build` pasan en local; la CI rápida (job `check`) está en verde. Si trae una migración o cambia SQL, policies o Edge Functions, también la pesada: la etiqueta `ci-completa` en verde o `npm run ci:local` en verde con su resumen aquí (`docs/08`, regla B10).
- [ ] Sin `any`, sin secretos, sin datos personales reales, sin mensajes técnicos al usuario (docs/00 §12).
- [ ] Textos nuevos en `messages/es.json` y `en.json`, nunca en el componente (`npm run i18n:check`).
- [ ] Archivos tocados: ninguno entra a `scripts/excepciones-max-lines.json`; los que se partieron salen de ella.
- [ ] Toda llamada nueva a Supabase vive en `lib/services/*` (regla del boy scout).
- [ ] Entradas externas nuevas pasan por `lib/validation.ts` (S11).
- [ ] Lecturas nuevas devuelven `{rows, degraded}` y avisan con `role="alert"` (C11); errores por `logError` (C12).
- [ ] Overlays sobre `components/ui/Dialog`; colores por token `--ojo-*` (F1, F2).

### Si toca la base
- [ ] Migración nueva, idempotente y no destructiva; `docs/02` y `supabase/README.md` en este commit; tipos regenerados.
- [ ] Toda tabla nueva con RLS y una policy por comando; `tenant_id` por defecto (regla 13, desde H07 si DR12 = sí).
- [ ] Toda función `SECURITY DEFINER` con la plantilla de docs/27 §2.12 (search_path, validar antes de castear, revoke, grant).
- [ ] Fila nueva en la matriz rol × función y una prueba por invariante en `verify:schema`, columna por columna (T8).
- [ ] Validaciones de React repetidas en SQL (B12). Fechas de dinero por trigger.
- [ ] Orden seguro (regla 4 de docs/21): CI en verde → permiso → respaldo → aplicar → tipos → docs → prueba del dueño → borrar datos de prueba → rollback escrito.

### Si toca datos personales
- [ ] Fila en la tabla de conservación de docs/02 (finalidad, base legal, plazo, función que limpia) y prueba por columna (D10).
- [ ] `PRIVACY_VERSION` subida y revisión LOPDP (P4) si cambia el texto o la finalidad.

### Seguridad (docs/27 §4)
- [ ] Repasados los 30 puntos; los «n/a» tienen su porqué aquí: <!-- … -->

### Documentación
- [ ] `docs/10` refleja el nuevo estado; `docs/09` si hubo decisión; `docs/00` si cambió una regla; `CHANGELOG.md`.
- [ ] Fila de `docs/23` completada con la prueba citada por archivo y sección.
- [ ] Commit en español (Conventional Commits) con el porqué y `Co-Authored-By` si intervino IA.
```

### 5.2 Definición de «terminado», ampliada

La base es `docs/00` §12 (seis puntos). Se amplía con lo que entró en la v1.6 y con `docs/23`:

| # | Condición | De dónde sale |
| --- | --- | --- |
| 1 | Compila (`tsc --noEmit`), pasa lint, formato, unitarias, escaneo de secretos e i18n (`npm run check`) y `npm run build` | `docs/00` §12.1; regla 9 de `docs/21` |
| 2 | Si toca la base: migración nueva, aplicada en la CI contra el Supabase local y, con permiso, en producción con el orden seguro; `docs/02` actualizado; tipos regenerados | `docs/00` §12.2; reglas 3 y 4 de `docs/21` |
| 3 | Si toca una regla de negocio: la invariante en `docs/` está actualizada y tiene su prueba (o una tarea creada) | `docs/00` §12.3 |
| 4 | No introduce `any`, secretos, datos personales reales ni mensajes técnicos al usuario | `docs/00` §12.4 |
| 5 | El commit explica el porqué y referencia el hallazgo o requisito que cierra | `docs/00` §12.5 |
| 6 | `docs/10` refleja el nuevo estado | `docs/00` §12.6 |
| 7 | **Pruebas por columna (T8):** toda prueba de RPC asserta columna por columna contra una lista versionada en el script; todo ✅ de `docs/00` §7 y toda fila de `docs/23` citan la prueba por archivo y sección; si fue manual, «manual, fecha» | T8 (🟡 hasta H06c) |
| 8 | **Lista de cierre de fase (T9):** `grep -rn "en H0N\|Fase [5-7]\|pendiente" docs/ README.md CHANGELOG.md` sobre la fase cerrada, revisando cada línea; `AGENTS.md` idéntico a `CLAUDE.md` (unitaria de igualdad, H06e) | T9 (🟡 hasta H06e) |
| 9 | **Matriz de trazabilidad:** la fila de `docs/23` tiene requisito, código y prueba; «una fila sin prueba no cuenta como requisito cumplido» | `docs/23`; regla 16 de `docs/21` |
| 10 | **Hallazgos de la fase:** los ids de `docs/26` asignados a la fase (tabla del bloque 2c) quedan cerrados o se anota por qué no | `docs/21`, bloque 2c |
| 11 | `knip` sin hallazgos antes de cerrar la fase (manual hasta que H06c lo meta en CI) | C9 |
| 12 | Prueba del dueño (P6) al cerrar el bloque, con lista corta, y datos de prueba borrados | regla 17 de `docs/21` |

---

## 6. Herramientas de CI que conviene sumar

**Lo que ya existe y no se propone de nuevo** (`.github/workflows/ci.yml`, `package.json`): `tsc`, ESLint 9 (`no-explicit-any`, `max-lines`), Prettier, Vitest, Playwright (humo, pedidos, compras, imágenes, cabeceras), `verificar-esquema.mjs` contra Supabase local en Docker, `escanear-secretos.mjs` (claves de Supabase, JWT, URLs con contraseña, claves privadas, `.p12`, cédulas, clave de Anthropic), `auditar-dependencias.mjs` (falla cerrado), `verificar-i18n.mjs`, `knip` (manual; H06c lo mete en CI, `pruebas-17`), Husky + lint-staged, `permissions: contents: read`, `concurrency`, CLI de Supabase fijada en 2.120.0.

**Restricción que manda:** el repositorio es privado. En GitHub, CodeQL, dependency review, secret scanning y push protection son gratis **solo en repos públicos**; en privados exigen GitHub Code Security o Secret Protection, que piden plan Team o Enterprise (OW §5, CONFIRMADO F91, F93, F95); la licencia del CodeQL CLI prohíbe usarlo con código que no sea abierto sin licencia de GHAS (CONFIRMADO F92). Si la tesis se publica como código abierto, se activan gratis; mientras siga privado, lo de abajo.

La columna «Fase sugerida» es propuesta de este manual: ninguna de estas herramientas está escrita hoy en el texto de H06c, H32 ni H33 en `docs/21`, salvo «Lighthouse y axe en la CI» (H33) y `knip` (H06c).

| Herramienta | Qué detecta | Costo real (según OW §5) | Fase sugerida | Estado de la fuente |
| --- | --- | --- | --- | --- |
| **Dependabot** (`.github/dependabot.yml` para `npm` y `github-actions`, semanal, agrupado) | Dependencias con CVE en el GitHub Advisory Database; PR automáticos de actualización, incluidos los SHA de las actions | Alertas y dependency graph incluidos «in all plans» | H06c | CONFIRMADO alertas (F91, F94); PROBABLE el detalle de version updates |
| **Fijar las actions por SHA** (`actions/checkout`, `setup-node`, `supabase/setup-cli`, `upload-artifact`; hoy por tag `@v7` y `@v3`) | Secuestro de una action por tag movido; es «la única forma de usar una action como release inmutable» | — | H06c | CONFIRMADO (F106) |
| **secretlint** (`npx secretlint "**/*"` en CI y `--no-glob` en lint-staged) **o gitleaks** | Claves de AWS, GCP, Azure, GitHub, npm, Slack, Stripe, OpenAI, Anthropic, Vercel, claves privadas, cadenas de conexión. Complementa al escáner propio, que cubre cédulas y `.p12` (cosas que secretlint no sabe) | MIT (secretlint); MIT (gitleaks, «feature complete», solo parches) | H06c | CONFIRMADO (F96, F97); DUDOSO si `gitleaks-action` pide licencia a organizaciones (OW DUDOSO 10) |
| **gitleaks, corrida única sobre el historial** (`gitleaks git`) | Credenciales en commits viejos (`docs/10`, sección «Bloqueantes para operar de verdad», registra que la contraseña del admin estuvo en el README y en el historial; el proyecto Supabase original se eliminó) | MIT | H06c (una vez; documentar el resultado sin reproducir hallazgos) | CONFIRMADO (F96) |
| **Semgrep CE** (`semgrep scan --config p/default --config p/owasp-top-ten --metrics=off --error` en el job `check`) | `eval`, `dangerouslySetInnerHTML`, regex peligrosas, SQL concatenado, secretos hardcodeados; salida SARIF | Motor LGPL 2.1 («at work, on private and proprietary code»); reglas del Registry para «internal business purposes» | H06c | CONFIRMADO licencia y `--metrics=off` (F98, F99); PROBABLE los nombres `p/default`, `p/owasp-top-ten`, `--error`; DUDOSO que exista `p/nextjs` (OW DUDOSO 9) |
| **ZAP baseline** (`zaproxy/action-baseline` contra `next start`, con `.zap/rules.tsv` para aceptar lo conocido) | Escaneo pasivo: cabeceras faltantes o débiles, CSP con `unsafe-inline` o comodines (regla 10055), CSP ausente (10038), cookies sin `HttpOnly`/`Secure`, fugas de información | Apache 2.0; imagen `ghcr.io/zaproxy/zaproxy:stable` | H32 (cuando `script-src` pase a nonces; antes, 10055 avisaría de `unsafe-inline` y habría que silenciarlo) | CONFIRMADO (F100–F103); PROBABLE que 10038/10055 corran dentro del baseline |
| **axe** (`@axe-core/playwright` en `tests/e2e/a11y.spec.ts`: `/`, `/menu`, `/pedido`, `/login`, `/admin/ordenes`, ambos temas, 0 `serious`/`critical`) | Violaciones WCAG detectables por máquina | La nota no evalúa su licencia ni costo; ya hay Playwright en la CI | H33 (`i18n-a11y-perf-22`) | `docs/21` H33 («Lighthouse y axe en la CI») |
| **Lighthouse CI** (`@lhci/cli autorun` con `lighthouserc.json`, `assert` y `upload.target: "filesystem"` + artifact; **no** `temporary-public-storage`, que publica el informe en un enlace público) | Regresiones de accesibilidad, SEO, buenas prácticas y rendimiento con umbrales; H02 ya exige SEO ≥ 90 y H33 accesibilidad ≥ 90 | Apache 2.0; `treosh/lighthouse-ci-action` es de la comunidad | H33 | CONFIRMADO (F104, F105); PROBABLE que «best practices» incluya CSP/HTTPS |
| Opcional: **Supabase Security Advisor en CI** (`supabase db advisors` contra el Supabase local en el job `schema`, fallar si hay ERROR) | Lints 0010–0029: RLS ausente, `search_path` sin fijar, buckets públicos listables, funciones ejecutables por anon… | Incluido en la CLI | H06c, solo si el comando existe en la 2.120.0 fijada | CONFIRMADO que la página de Advisors documenta el comando; DUDOSO en la versión 2.120.0 (OW DUDOSO 7) |
| Opcional: **eslint-plugin-security** (como `warn` dentro del `--max-warnings` actual) | `eval` con expresión, `RegExp` no literal, `child_process`, timing attacks | Apache 2.0; «finds a lot of false positives» | sin fase (decidir en H06c) | CONFIRMADO (F107) |

Orden barato → caro, como propone OW §5: (1) Dependabot + SHA, (2) secretlint en lint-staged y CI, (3) corrida única de gitleaks, (4) Semgrep CE, (5) ZAP baseline y Lighthouse CI en el job `schema` (ya hay servidor levantado), (6) Advisor de Supabase, (7) si el repo pasa a público: CodeQL, dependency review y secret scanning.

---

## 7. Brechas del catálogo que no están en `docs/26` ni en `docs/21`

De CB §4 (15 brechas) y de §3 de este manual, quedan fuera de toda fase las siguientes. La fase es una sugerencia; la decide el autor al abrir la fase.

| # | Brecha | Caso | Fase sugerida | Nota |
| --- | --- | --- | --- | --- |
| 1 | Sin `expected_total`: un cambio de precio se cobra sin aviso (`price_changed`) | CB-14 | La nota propone H13a + migración; como H13a es «deploy sin migración», cabe en la migración única de H06b o en una subfase H13c | Diseño atómico en CB §C3; alternativa `quote_cart()` menos atómica |
| 2 | Sin `normalize(NFC)` ni rechazo de caracteres de control y bidireccionales en `create_order` | CB-23 | Misma migración de H06b (es «solo agrega») | El rechazo de bidi es buena práctica sin fuente citada (CB DUDOSO 11) |
| 3 | Sin tiempo de espera en el cliente ni mapeo de `57014` a `timeout`; sin mensaje «si ya enviaste el pedido, revisa Mis pedidos» | CB-17, CB-18 | H13a (hook `useOrderSubmit`) y `lib/errors.ts`; H31b para el resto del panel | Depende de CB-12 para que el reintento manual sea seguro |
| 4 | Falta `metadata` (título propio) en `app/not-found.tsx` | CB-01, CB-29 | H06d, junto con DR38 | Una línea; CB §A1 |
| 5 | `user_banned` sin mapear en `lib/errors.ts` y sin botón «Reenviar confirmación» | CB-09 | La nota dice H07/H09; G04 trae el bloqueo de cuentas del personal, así que conviene H09 (toca Auth) | Requiere SMTP propio (DR25) para que el reenvío sirva |
| 6 | Sin `<noscript>` en pedido y seguimiento; sin aviso de navegador antiguo ni de cookies bloqueadas; política de navegadores no escrita en `docs/07` | CB-16, CB-25, CB-26 | H33 | `rutas-errores-16` ya está en `docs/26` sin fase; el resto no |
| 7 | `Suspense` de `/pedido/[id]` sin `role="status"`; foco al `<h1>` en páginas de error | CB-29 | H33 | axe no detecta el foco; prueba manual con lector de pantalla |
| 8 | Regla «último admin no se degrada ni se borra»; cierre de sesiones y mensaje «tus permisos cambiaron» al cambiar el rol | CB-10, CB-11 | G03/G04 (G04 ya cierra sesiones en la baja) | `auth.admin.signOut(userId, 'global')` sin verificar (CB DUDOSO 4) |
| 9 | Límite de 10 pedidos/min por IP frente al Wi-Fi compartido del local | CB-19 | H07 (parámetro configurable en Configuración) | Medir tráfico real antes (CB DUDOSO 7); alternativa: contar por IP + teléfono |
| 10 | Zona horaria por negocio (`tenants.timezone`) y jobs de `pg_cron` en UTC | CB-21 | H08 (anotado como riesgo, falta la prueba) y H37 (multi-tenant) | `pg_cron` en UTC sigue sin fuente (CB DUDOSO 6) |
| 11 | La guía SSR de Supabase recomienda `getClaims()` en el proxy; el repo usa `getUser()` (válido, verifica contra Auth) | CB-02, CB-08 | Al subir `@supabase/ssr` (H09 o G01, que tocan `lib/supabase/middleware.ts`) | CONFIRMADO en OW §3.1 (F49) |
| 12 | `parseDecimal()` y `inputmode="numeric"` en los formularios del panel | CB-22 | H31b | Unitarias en CB §E3 |
| 13 | Nombres del carrito por id al cambiar de idioma | CB-24 | H13a (hook `useCart`) | El pedido guiado pinta el `name` guardado (visto en el código el 4-nov, CB-24): falta resolverlo por id |
| 14 | Borrador de formularios del panel en `sessionStorage` para sobrevivir a una sesión vencida | CB-08 | H13b (mismos hooks del panel) o G01 | WCAG 2.2.5 es AAA; es práctica correcta, no obligación |
| 15 | Cola de impresión de comandas (`print_jobs`) | CB-27 | Fase nueva después de G05, solo si el dueño la pide | Diseño propio (CB DUDOSO 9) |
| 16 | Cliente con sesión en `/admin`: 404 + bitácora (nota CB) frente a redirección a `/` (hoy, y lo que `pruebas-9` prueba) | CB-03 | G01 decide y escribe la decisión en `docs/09` | RFC 9110 permite 404 para ocultar; no es obligación |

---

## 8. Puntos DUDOSOS heredados de las notas que afectan a este manual

Ninguno bloquea empezar. Mientras se resuelven, el manual adopta lo que dice la columna «Qué hace el manual».

| Id | Punto | Nota de origen | Qué hace el manual mientras tanto |
| --- | --- | --- | --- |
| D-01 | Supabase Storage no inspecciona los bytes de los archivos ni escanea malware (ausencia en la documentación, no afirmación oficial) | CB DUDOSO 1; OW DUDOSO 4 | CB-20 exige firma por bytes en el cliente (H14) y antivirus externo para documentos de personal (DR37, G10) |
| D-02 | Supabase Auth no bloquea cuentas por intentos fallidos (solo límites por IP) | CB DUDOSO 2 | CB-09 y CB-19 cuentan solo con los límites documentados (F41) y S8 |
| D-03 | `email_not_confirmed` se devuelve antes o después de validar la contraseña (revela existencia de la cuenta) | CB DUDOSO 3 | Se acepta el riesgo menor (CB §B2); registro y recuperación ya no revelan existencia |
| D-04 | `auth.admin.signOut(userId, 'global')` para cerrar sesiones al cambiar el rol | CB DUDOSO 4 | §7 nº 8 lo deja como PROBABLE para G04 |
| D-05 | Custom claims en el JWT quedan viejos hasta el refresco | CB DUDOSO 5 | Motivo para **no** meter el rol en el token (CB-10); aplica a G03/H38 |
| D-06 | `pg_cron` programa en UTC en Supabase | CB DUDOSO 6; OW DUDOSO 6 (Cron en Free) | H08 lo anota como riesgo; CB-21 pide probarlo con fechas simuladas |
| D-07 | 10 pedidos/min por IP frente al Wi-Fi del local | CB DUDOSO 7 | §7 nº 9: medir y parametrizar en H07 |
| D-08 | Quitar PDF de los comprobantes | CB DUDOSO 8 | Decisión del dueño; CB-20 mantiene la lista actual del bucket |
| D-09 | Regla «último admin» y cola de impresión: diseño propio sin fuente externa | CB DUDOSO 9 | §7 nº 8 y nº 15 |
| D-10 | Cuota de navegadores antiguos en Quito y herramienta para probarlos | CB DUDOSO 10 | CB-26 se prueba a mano (P6) |
| D-11 | Rechazo de caracteres bidireccionales como buena práctica | CB DUDOSO 11 | §7 nº 2 lo incluye igual, marcado como regla propia |
| D-12 | Títulos de los controles ISO/IEC 27002:2022 (dos fuentes secundarias; iso.org devolvió 403) | CB DUDOSO 12; ISO nota de método | Este manual cita solo números y títulos y los marca PROBABLE (CB-11, CB-21) |
| D-13 | JSON siempre con punto decimal (RFC 8259 no consultado) | CB DUDOSO 13 | CB-22 lo da por PROBABLE; `parseDecimal` normaliza antes de enviar |
| D-14 | El selector de idioma no funciona sin JS; el pedido guiado (antes `OrderFlow`) pinta el `name` guardado en el carrito | CB DUDOSO 14 | CB-16 y CB-24 lo prueban antes de corregir |
| D-15 | Cambio de contraseña sin pedir la actual (ASVS 6.2.3 L1): `updateUser({password})` en `actualizar-contrasena` | OW DUDOSO 1 | Revisar en H09 (Auth); documentar en `docs/06` |
| D-16 | Qué cabecera de IP pone el gateway de Supabase de forma confiable (ASVS 15.3.4) | OW DUDOSO 2; `docs/26` seguridad-bd-1 | H06b mira primero con la RPC temporal de DR41 y recién después cambia `client_ip()` |
| D-17 | Atributos reales de las cookies `sb-*` de `@supabase/ssr` (no pueden ser `HttpOnly` porque el cliente las lee) | OW DUDOSO 3 | §4 nº 20 aplica solo a cookies nuevas; la desviación se documenta en `docs/06` cuando se compruebe en DevTools |
| D-18 | OpenAPI de PostgREST expuesto en la raíz de `/rest/v1/` (ASVS 13.4.5) | OW DUDOSO 5 | Comprobar con `curl`; no afecta a la RLS |
| D-19 | `supabase db advisors` existe en la CLI 2.120.0 fijada | OW DUDOSO 7 | §6 lo deja como opcional condicionado |
| D-20 | Nombres de los rulesets de Semgrep (`p/default`, `p/owasp-top-ten`; `p/nextjs` sin confirmar) | OW DUDOSO 9 | §6: listar con `semgrep --config` antes de citarlos en `ci.yml` |
| D-21 | Licencia de `gitleaks-action` para organizaciones | OW DUDOSO 10 | §6 recomienda secretlint en CI y gitleaks solo como corrida única del historial |
| D-22 | `Cache-Control: no-store` en las páginas del panel (ASVS 14.3.2) | OW DUDOSO 11 | Añadir la aserción a la e2e de cabeceras en H32 (`pruebas-16`) |
| D-23 | `search_path = public` (37 funciones) frente a `''` con esquemas explícitos que recomienda Supabase | OW §3.1 (CONFIRMADO la recomendación; abierta la decisión del proyecto) | La plantilla de §2.12 sigue el patrón del repo (`public`) y anota la alternativa; decidir en H06b y escribirlo en `docs/09` |
| D-24 | Región real de las funciones de Vercel del proyecto (`iad1` es el valor por defecto; `docs/08` no lo documenta) | PIMS DUDOSO 11 | Confirmar en el panel de Vercel; afecta al texto de la política v1.1 (H07), no al código |
| D-25 | Plan de Supabase del proyecto, 2FA en las cuentas de GitHub, Vercel y Supabase, cifrado del disco del portátil: no están en el repo | ISO DUDOSO 11 | Fuera del alcance del código; `docs/30` ya los lleva como riesgos R26 y R27 (§3), como DUDOSO en A.7.10, A.8.2 y A.8.13 (§4) y como tareas del dueño (§11) |
| D-26 | Fecha exacta de publicación del OWASP Top 10:2025 (noviembre de 2025 solo en secundarias) | OW DUDOSO 8 | Este manual cita las categorías A01–A10 (CONFIRMADAS) sin fecha |

**Pendiente del dueño que toca este manual:** DR38 (404 propia; recomendado y ya en H06d), DR39 (pedidos abandonados), DR41 (RPC temporal de cabeceras), DR42 (idempotencia en H06b), DR37 (antivirus), quitar o no el PDF de los comprobantes (D-08), y la decisión de §7 nº 16 (cliente en `/admin`: 404 o redirección).

---

## Verificación (2026-10-09)

Revisión adversarial hecha por un segundo agente el mismo día: solo lectura del repositorio (commit `bec7853`, el que sigue a `d448b99`) y escritura únicamente en este archivo.

**Qué se revisó.** (1) **84 citas `archivo:línea`** de §2 y §3: se abrió cada archivo y se comparó la línea con lo que el manual dice (`lib/services/purchases.ts:35,54`, `PurchaseForm.tsx:87-102`, `OrderCard.tsx:179,204`, `lib/validation.ts:35-36,70,123`, `lib/safe-redirect.ts:12`, `lib/cart-store.ts:21-24,38`, `funciones.sql:7-13,19-26,55-64,203`, `lib/types.ts:135,207`, `lib/errors.ts:16,42-50,57,68,81`, `compras_del_hogar.sql:124-179,193`, `lib/finance.ts:117-119,127`, `finanzas/page.tsx:123,127-129`, `finanzas/diario/page.tsx:23-25`, `(panel)/page.tsx:58`, `ordenes/page.tsx:30`, `lib/menu-loader.ts:35`, `lib/log.ts:22`, `app/error.tsx:20,23`, `registro/page.tsx:98`, `app/not-found.tsx:10`, `admin/login/page.tsx:28`, `Dialog.tsx:36`, `globals.css:15-25,42-52`, `OrderTracker.tsx:278`, `CheckoutSheet.tsx:248,345`, `lib/order-tracking.ts:40`, `lib/utils.ts:9,21,74,104`, `ExpenseForm.tsx:21`, `eslint.config.mjs:53`, `fase4_privilegios:22-36`, `seguridad_rls.sql:9-11,31-33,88-96,99-102`, `app/actions/locale.ts:7,11`, `middleware.ts:32,44-52`, `pedido/[id]/page.tsx:24,29`, `OrderFlow.tsx:62`, `comparativo/page.tsx:53`, `smoke.spec.ts:58,64,187`, `loading.tsx:12`, `lib/legal.ts:46`, `20261009160000:715`). (2) **Las 29 filas del catálogo**: cada fuente `CB Fnn` existe en `casos-borde-y-errores.md` y pertenece al caso citado; cada «Hoy» se contrastó con el código y con el id de `docs/26` (incluidos los rebajados de su §5.2); cada «Fase» con el texto de la fase en `docs/21`. (3) **Los 36 ids ASVS** de §4 y §2.14: todos figuran en `owasp-y-lineas-base.md` (§1.3 o §4, verificados allí contra la rama `v5.0.0`). (4) **Contradicciones con `docs/00` v1.6 y `docs/21` §2**: se buscaron regla por regla (S1–S11, C1–C12, B1–B13, D1–D10, T7–T9, F1, F2, E7, G6 y reglas 1–21). (5) **Hechos del repo** medidos de nuevo: 3 módulos en `lib/services/`, 15 archivos en `excepciones-max-lines.json`, `PurchaseForm.tsx` con 278 líneas, `--max-warnings=17`, 10 `console.error` fuera de `lib/log.ts` y `lib/site.ts`, 37 `set search_path = public`, 0 `normalize(` en migraciones, 0 `<noscript>`, 0 `tenant` en código, actions `@v7`/`@v3`, CLI 2.120.0, `.github/` solo con `workflows/`, sin plantilla de PR, sin mención de impresoras ni de `expected_total`/`price_changed` en `docs/21` y `docs/26`. (6) Datos personales, secretos y rutas locales: ninguno (el correo fijo del login se cita por archivo y línea, no por su valor).

**Resultado.** 213 afirmaciones revisadas; 23 corregidas o precisadas (tabla). Ninguna cambia una decisión: todas afinan una cita, un estado o una atribución a fase.

| Dónde | Antes | Después |
| --- | --- | --- |
| §1.3 `docs/30` | «no existe todavía» | Existe desde el mismo día (`docs/30-seguridad-de-la-informacion.md`, 13 secciones); se remite a su §11 y §13. Ni `docs/27` ni `docs/28`–`docs/30` están aún en `docs/README.md` |
| §2.1 regla | «`docs/00` §2 Capa de servicios (🟡 desde H05)» | `docs/00` §2 la tiene **⬜** («se arma por partes»); se corrige la marca |
| §2.1 cifra | «en 22 archivos» sin más | Se anota que `docs/00` §2 dice 24 archivos y `docs/26` clean-code-3 cuenta 22 (misma cifra de 49 `.from()`) |
| §2.2 cita | «módulo puro: recibe el origen y devuelve la cadena» | Cita textual de `lib/csp.ts:9`: «…recibe el origen de Supabase y el modo, y devuelve la cadena» |
| §2.3 | `lib/cart-store.ts:37` (`sanitize`) | `:38` (la 37 es el cierre del comentario) |
| §2.5 | «`:119` marca `degraded: true`» atribuido a `fetchDailyPointsResult` | Es el `catch` de `pointsBetween` (`:117-119`), que `fetchDailyPointsResult` llama |
| §2.8 | `OrderTracker.tsx:277` | `:278` (la línea con `text-emerald-400`, como cita `docs/26`) |
| §2.10 | «la zona como literal en 29 sitios» | «(`-05:00` o `America/Guayaquil`) en 29 sitios de 10 archivos», tal como lo cuenta clean-code-6; solo `America/Guayaquil` aparece 21 veces |
| §2.11 | «15 archivos» sin aviso | Se mantiene 15 (medido) y se anota que `docs/00` C1 todavía dice 16 (cifra de H04, anterior a H05) |
| §2.12 | `fase4_privilegios…:22-36` como revocación a anon y authenticated | `:22-27` revoca a ambos (internas); `:30-36` revoca solo a `anon` (RPC con sesión) |
| CB-01 fase | «H06d (DR38)» | H06d cierra DR38, pero el `metadata` de `not-found.tsx` no está en su texto: queda como sugerencia (§7 nº 4) |
| CB-04 esperado | «404 dentro del layout del panel» | Se cita primero lo decidido (DR38 y S11: «lleva al inicio del panel con el menú visible») y luego la concreción de la nota CB y de rutas-errores-12; la pista del catch-all se atribuye a `docs/26` §5.2 |
| CB-08 hoy | `lib/errors.ts:81` mapea `PGRST301`, 401 y «jwt/expired» | `PGRST301` está en `:48` (`CODE_KEYS`); 401 y «jwt/expired» en `:81` |
| CB-08 prueba | «unit existente `errorKey({status: 401}) === "session_expired"`» | **No existe**: ningún archivo de `tests/unit` cubre `session_expired`; pasa a «unit nueva» |
| CB-10 | `funciones.sql:57-64`, `middleware.ts:46`; «G04 (baja = sesiones cerradas)» | `:55-64` (la función empieza en 55), `:44-48`; G04 solo cubre la baja; el cierre al cambiar de rol y el mensaje quedan en §7 nº 8 |
| CB-11 | «sin prueba (`pruebas-4`)»; «G03/G04 (último admin)» | Cabe como fila de la matriz de H06c; G03/G04 es sugerencia de la nota CB (no está en su texto); se cita `20261009160000:715` |
| CB-13 | «hecho; e2e en H13a» | H13a no nombra esa e2e: «cabe en H13a (sugerencia)»; se cita `funciones.sql:203` para el `for update` |
| CB-23 | «ningún campo con `maxLength`» | Hay tres (`OrderNotes.tsx:74`, `registro/page.tsx:211`, `AccountPanel.tsx:137`); validacion-entradas-17 habla del checkout, y así se escribe |
| CB-29 fase | «H06d (`metadata`); H33 (resto)» | H33; el `metadata` es sugerencia para H06d (§7 nº 4); se cita `page.tsx:29` para el `Suspense` |
| §4 nº 16 | regla «D5» | D5 habla de datos personales en logs y `localStorage`, no de props: «sin id propio en `docs/00`» |
| §5.1 plantilla | «`tenant_id` por defecto (regla 13)» | «(regla 13, desde H07 si DR12 = sí)», que es lo que dice la regla |
| §6 tabla | columna «Fase» | «Fase sugerida», con nota: solo «Lighthouse y axe» (H33) y `knip` (H06c) están escritos en `docs/21` |
| §6 gitleaks | «`docs/10` §3 registra que las hubo» | `docs/10` no numera secciones; es la sección «Bloqueantes para operar de verdad» (contraseña del admin en README e historial; proyecto Supabase original eliminado) |
| §8 D-25 | «entran en `docs/30` cuando exista» | Ya están en `docs/30`: R26 y R27 (§3), A.7.10/A.8.2/A.8.13 (§4) y tareas del dueño (§11) |

**Confirmado sin cambios (muestra).** `registerPurchase`/`deletePurchase` y su uso con `error || !result?.ok`; `try_uuid` solo acepta la forma canónica; `RpcResult` y `errorKey` (`23505`, `42501`, `PGRST301`, 429, 401; `P0001` devuelve `null`); `delete_purchase` con `forbidden`, `for update`, `others → internal_error`, `revoke`/`grant`; `is_admin()` conserva `grant` a anon y authenticated; policies con `(select auth.uid())` y `for all` en `recipes`/`purchases`; `MAX_LINES/QTY/NAME/NOTES` y `MAX_TRACKED = 20` frente a `p_ids[1:20]` y 60/min; `daily_points` con `at time zone 'America/Guayaquil'`; `ExpenseForm` en UTC; `paid_at` desde el navegador; `setLocale` única Server Action con `isLocale` y `secure` solo en producción; `updateSession` con `getUser()` y redirecciones a `/admin/login` y `/`; `layout.tsx:29` redirige a `/`; `lib/menu-loader.ts:35` cae a `FALLBACK_MENU`; `ordenes/page.tsx:30` ignora `error`; `finanzas/error.tsx:28` muestra `error.message`; `loading.tsx` con `role="status"` + `sr-only`; `not-found.tsx` sin `metadata`; `docs/03` registra 1,15 s con 20 pedidos simultáneos; H07 crea `tenants` y `current_tenant_id()` con grant a anon y authenticated; H08 anota «`pg_cron` trabaja en UTC» como riesgo; G01 trae `?next=` con `safeInternalPath` y `audit_log` con `tenant_id`; G05 trae `open_cash_session`/`close_cash_session` y la prueba de segunda sesión; H14 cierra D17 y nombra firma por bytes y `nosniff`; H33 trae «Lighthouse y axe en la CI» y accesibilidad ≥ 90; DR8, DR12, DR25, DR30 y DR37–DR42 dicen lo que el manual les atribuye; `docs/09` tiene D6, D9 y D17; `docs/07` no escribe política de navegadores; los 26 puntos de OW §4 y sus ids ASVS coinciden con §4; CB DUDOSO 1–14, OW DUDOSO 1–11, PIMS DUDOSO 11 e ISO DUDOSO 11 corresponden a D-01…D-26.

**Sigue DUDOSO** (este manual no resuelve ninguno): D-01 a D-26 de §8 tal como están. Pendiente del dueño: DR38 (ya recomendado en H06d), DR39, DR41, DR42, DR37, quitar o no el PDF de los comprobantes (D-08), la decisión de §7 nº 16 (cliente en `/admin`: 404 o redirección) y, fuera del código, 2FA, plan de Supabase y cifrado del portátil (`docs/30` §11).
