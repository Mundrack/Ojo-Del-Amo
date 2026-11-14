# 12 · Plan de remediación (Fases 1 a 4 ejecutadas)

**Fecha:** 2026-10-08 · **Insumo:** [11 · Auditoría capstone](11-auditoria-capstone-2026-10.md)
(90 hallazgos confirmados + 45 pendientes de contraste) · **Estado:** Fases 1, 2,
2b, 3 y 4 ejecutadas; el resto sigue en `docs/21` (ver la nota). Ninguna fase
de código arranca sin la aprobación del autor.

> **Nota del 2026-10-09:** las Fases 1, 2, 2b, 3 y 4 están ejecutadas. Lo que
> quedaba de las Fases 5, 6 y 7 se reordenó y repartió en la hoja de ruta
> [`docs/21`](21-hoja-de-ruta.md) (fases H01–H40); sus tareas siguen descritas aquí.

> Cómo se ordenó: primero lo que **más riesgo reduce con menos esfuerzo**
> (seguridad explotable y compatibilidad con el esquema nuevo), después lo que
> hace al sistema **verificable** (pruebas y CI), luego lo **legal y ético**, y
> al final la calidad interna y el pulido. Cada fase tiene un criterio de
> "hecho" medible y cierra hallazgos concretos del informe.

## Cifras de partida

| Dimensión | Nota | Confirmados | Pendientes de contraste |
| --- | --- | --- | --- |
| Base de datos, RLS y migraciones | 7/10 | 10 | — |
| Documentación y mantenibilidad | 7/10 | — | 15 |
| Seguridad de aplicación | 6/10 | 11 | — |
| Clean code | 6/10 | 15 | — |
| Arquitectura y robustez | 6/10 | 14 | — |
| Rendimiento | 6/10 | 14 | — |
| Datos personales y cifrado | 4/10 | 11 | — |
| Tooling, proceso y pruebas | 4/10 | 15 | — |
| Accesibilidad | 4/10 | — | 15 |
| Ética, legalidad y transparencia | 4/10 | — | 15 |

Los hallazgos de documentación y tooling se midieron sobre el commit `9c1c2d2`
(mañana del 2026-10-08); varios de ellos quedaron resueltos ese mismo día en
`46418e8` y `5057072` (estado de `docs/10`, verificación reproducible,
promoción del admin, ADRs). Al ejecutar cada fase se revisa cuáles siguen
vigentes.

---

## Fase 0 · Hecho hoy ✅

- Esquema consolidado en `supabase/migrations/` con enums, límites, índices,
  validación previa al cast, auditoría, derechos LOPDP y RPC transaccionales.
- Ocho correcciones del propio esquema detectadas por la auditoría antes de
  aplicarlo (listado de comprobantes, realtime, estado legacy, URL de
  comprobante, pedido nacido cancelado, ascenso por correo, auditoría del
  borrado, cola de borrado de comprobantes).
- Aplicado al proyecto nuevo y verificado: `scripts/verificar-esquema.mjs`
  **57/57**. Cierra: SEC-01, SEC-06, SEC-08, SQL-01…SQL-07 (parcial), ARQ-10,
  TOOL-01 (parcial: existe la suite de integración del esquema).

---

## Fase 1 · Seguridad que se explota hoy (≈ 1 sesión de trabajo)

| Tarea | Cierra | Esfuerzo |
| --- | --- | --- |
| Actualizar Next.js a la última 15.x (`npm audit fix`), repetir `npm audit` hasta 0 críticas/altas, `tsc` y build | SEC-02, TOOL-02 | pequeño |
| Dejar de decidir autorización por la cabecera `x-pathname` en `app/admin/layout.tsx`: mover `/admin/login` a su propio grupo de rutas con layout propio | SEC-02 | pequeño |
| `lib/safe-redirect.ts` y usarlo en login y registro (solo rutas internas) | SEC-05 | trivial |
| Cabeceras de seguridad en `next.config.ts`: CSP, `frame-ancestors 'none'`, `Referrer-Policy`, `Permissions-Policy`, HSTS | SEC-07 | pequeño |
| Rate limiting en Postgres (tabla `rate_limits` + ventana por IP y por teléfono) para `create_order`, `track_orders` y registro; tope de pedidos sin pagar por teléfono | SEC-03 | medio |
| Sacar los datos bancarios del bundle: tabla `payment_settings` (una fila, lectura pública de solo banco/tipo/número/titular, **sin cédula**) o render solo en el paso de pago; eliminar la copia duplicada | SEC-04, DAT-04, CLN-03 (parcial) | medio |
| Reemplazar los 20–25 `toast.error(error.message)` por mensajes propios (`lib/errors.ts` con mapa de códigos) | CLN-10 | medio |
| Contraseña mínima 10 caracteres en Supabase y formularios; evaluar MFA TOTP para el admin (`aal2` en `is_admin()`) | SEC-09 | pequeño / medio |

**Hecho cuando:** `npm audit` sin críticas ni altas; `scripts/verificar-esquema.mjs`
57/57; un `GET /admin` sin sesión redirige aunque se envíe `x-pathname`;
`?next=https://otro.sitio` no redirige fuera; 20 pedidos en 10 s desde la
misma IP devuelven `rate_limited`; el bundle público no contiene cédula alguna.

**Decisión del autor:** qué cuenta bancaria mostrar (idealmente a nombre del
negocio con RUC) y si se muestra el nombre del titular.

**Estado al 2026-10-08 (ejecutada con luz verde del autor):**

| Tarea | Estado |
| --- | --- |
| Next.js 15.1.11 → **15.5.27**; `npm audit` sin críticas | ✅ Queda `postcss` (alta) que solo se resuelve con Next 16: afecta al procesado de CSS no confiable en build, no a la app en producción. Decisión pendiente: subir a Next 16 en la Fase 3 |
| Autorización sin `x-pathname`: panel en `app/admin/(panel)/` con layout propio; `/admin/login` fuera | ✅ |
| `lib/safe-redirect.ts` en login y registro | ✅ |
| Cabeceras de seguridad en `next.config.ts` | ✅ CSP con `'unsafe-inline'`; nonces por petición en Fase 5 |
| Rate limiting en Postgres (`rate_limits`, `rate_limit_hit`) en `create_order` y `track_orders`; tope de 5 pedidos sin pagar por teléfono | ✅ Migración `20261008190000`; el registro sigue con los límites de Supabase Auth |
| Datos bancarios fuera del bundle: tabla `payment_settings` + `get_payment_settings()` | ✅ La cédula del titular se muestra mientras `show_holder_id = true` (decisión del dueño pendiente) |
| `lib/errors.ts` y reemplazo de `toast.error(x.message)` | ✅ 16 reemplazos en 11 archivos |
| Contraseña mínima 10 en formularios | ✅ en registro y actualizar contraseña; ⬜ falta fijar el mínimo en Supabase (Authentication → Policies) y decidir MFA |

Criterio de "hecho": `npm audit` sin críticas ✅ (1 alta aceptada y documentada);
suite **50/50** ✅ (sección de cliente omitida por no existir cliente de
prueba); `/admin` sin sesión redirige por el layout del grupo ✅; `?next=`
externo cae al valor por defecto ✅; el intento 11 seguido desde la misma IP
devuelve `rate_limited` ✅; el build no contiene datos bancarios ✅.

---

## Fase 2 · Compatibilidad con el esquema y cableado de las RPC (≈ 1 sesión)

| Tarea | Cierra | Esfuerzo |
| --- | --- | --- |
| `PurchaseForm` → `register_purchase`; `ProductionPanel`/`MenuItemRow` → `set_recipe` | ARQ-01, ARQ-02 | pequeño |
| `lib/finance.ts` → `daily_points` (agregación en SQL; elimina el tope silencioso de 1 000 filas); contrato `{data, degraded}` en vez de ceros | ARQ-04, PERF-01, PERF-02, D10 | medio |
| Registro: validar cédula/teléfono con el mismo patrón que la base (constante compartida), cédula **opcional**, mensajes claros, quitar el fallback obsoleto | SQL-03, DAT-05, DAT-06 | pequeño |
| `OrderCard`: actualizaciones con precondición de estado (`.eq("status", prev)`) y botones acordes a la matriz del trigger; mostrar las **notas por ítem** a cocina | ARQ-03, ETI-03 | pequeño |
| `cart-store`: inmutabilidad (contrato de `useSyncExternalStore`), `combo_extra_price` desde la base, validar lo leído de `localStorage` | ARQ-09, CLN-03 | pequeño |
| Checkout: subir el comprobante **después** de crear el pedido (o limpiar el huérfano si el RPC rechaza) | ARQ-05 | pequeño |
| `lib/types.ts` alineado con el esquema: 14 códigos de error, sin estados legacy, tipos para las RPC nuevas y `order_events`; generar `Database` con `supabase gen types` | DOC-02, CLN-02 | medio |
| Aviso de mayoría de edad al agregar alcohol; alérgenos visibles en la carta | ETI-04, ETI-06 | pequeño |

**Hecho cuando:** ninguna escritura del panel pasa por `insert`/`update`
directos donde exista RPC; `tsc` limpio con tipos generados; prueba manual del
flujo compra → inventario y receta → stock; finanzas iguales entre dashboard y
módulo de finanzas para el mismo día.

**Estado al 2026-10-08 (ejecutada):**

| Tarea | Estado |
| --- | --- |
| `PurchaseForm` → `register_purchase`; `ProductionPanel` → `set_recipe` | ✅ |
| `lib/finance.ts` → RPC `daily_points` (sin tope de 1 000 filas); contrato `{points, degraded}` con aviso en panel general, resumen y diario | ✅ |
| Registro: validación compartida (`lib/validation.ts`), cédula opcional, sin fallback obsoleto | ✅ |
| `OrderCard`: precondición de estado y pago; notas por ítem para cocina | ✅ |
| `cart-store`: inmutable, `combo_extra_price` desde la base, `localStorage` saneado con los topes de `create_order` | ✅ |
| Checkout: `discard_receipt` encola el comprobante huérfano si `create_order` rechaza (migración `20261008220000`) | ✅ |
| `lib/types.ts`: 16 códigos de `create_order`, `OrderStatus` sin legacy, `OrderEvent`, `PaymentSettings`, `RpcResult`, `Allergen`; `Reservation` eliminado | ✅ a mano. ⬜ `supabase gen types` queda para la Fase 3 junto con la CI |
| Aviso de mayoría de edad al agregar alcohol; alérgenos visibles en carta y detalle; editor de alérgenos y bandera de alcohol en `MenuItemForm` | ✅ |

Pendiente de prueba manual del autor en producción: compra → inventario,
receta → stock y una compra con comprobante rechazado.

---

## Fase 2b · Internacionalización (≈ 4 sesiones) · requisito del 2026-10-08

Diseño completo en [`docs/20-internacionalizacion.md`](20-internacionalizacion.md).

| Tarea | Esfuerzo |
| --- | --- |
| `next-intl` sin prefijo de ruta (cookie), `LanguageSwitcher` "Idioma / Language" en navbar, pie y panel; portada y navegación en `messages/es.json` y `messages/en.json` | sesión 1 |
| Carta, flujo de pedido, checkout, seguimiento y errores de RPC traducidos por código | sesión 2 |
| Auth y cuenta; migración `translations jsonb` en `menu_items` y `menu_categories` + editor en el panel | sesión 3 |
| `npm run i18n:check`, regla lint contra texto fuera de i18n, pruebas e2e en ambos idiomas | sesión 4 |

**Hecho cuando:** un pedido completo se hace en inglés de principio a fin; el
botón de idioma está en el mismo lugar en toda pantalla pública; CI falla ante
una clave faltante. El panel administrativo se traduce en una fase posterior.

**Estado al 2026-10-09 (ejecutada):**

| Tarea | Estado |
| --- | --- |
| `next-intl` 4 sin prefijo de ruta: cookie `NEXT_LOCALE` (acción de servidor), `Accept-Language` en la primera visita, español por defecto; `LanguageSwitcher` "Idioma / Language" en barra (escritorio y móvil) y pie; `<html lang>` por idioma | ✅ |
| Portada, navegación, carta, selector de plato, pedido, checkout, seguimiento, mis pedidos, avisos, login/registro/contraseña y errores por clave: `messages/es.json` + `messages/en.json`, 419 claves por idioma; dinero y fechas por idioma (USD y zona Ecuador fijas) | ✅ |
| Migración `20261009120000_fase2b_traducciones_carta.sql`: `translations jsonb` en `menu_items` y `menu_categories` validado por `is_translations`; `loadMenu(locale)`; editor del panel con un bloque por idioma y aviso en los platos sin traducir; seed con el inglés de las categorías | ✅ aplicada en producción el 2026-10-09 con permiso del autor; tipos regenerados |
| `npm run i18n:check` (paridad de claves y marcadores, sin texto fijo en la web pública) en `check` y en CI; 6 pruebas unitarias de i18n; e2e del botón de idioma; Playwright pide español | ✅ 41 unitarias, 6 e2e |

El panel administrativo sigue en español; la regla lint "sin texto fuera de
i18n" se cumple con el script (heurística), no con una regla de ESLint.

---

## Fase 3 · Calidad automatizada y pruebas (≈ 1 sesión)

| Tarea | Cierra | Esfuerzo |
| --- | --- | --- |
| ESLint (`eslint-config-next` + `typescript-eslint`), Prettier, `.editorconfig`, `.nvmrc`, scripts `typecheck`/`lint`/`format`/`test`/`check` | TOOL-03, C10 | pequeño |
| Husky + lint-staged (pre-commit: typecheck, lint, format, escaneo de secretos y de patrones de cédula) | TOOL-05, TOOL-14 | pequeño |
| GitHub Actions: `check` + `scripts/verificar-esquema.mjs` contra un **proyecto de pruebas** (segundo proyecto gratuito o Supabase local con `supabase init` + Docker) | TOOL-05, TOOL-08, B10 | medio |
| Vitest unitarias: `finance-pure` (bill_day, bisiestos), `utils` (fechas Ecuador), `cart-store`, `order-tracking` | TOOL-01 | medio |
| Playwright e2e mínimo: pedido de invitado, admin avanza estado, tema | TOOL-01 | medio |
| `knip`/`ts-prune` para código muerto; borrar `projectNext`, `LineProjection`, `Reservation`, `formatShortDate` si siguen sin uso | C9 | pequeño |

**Hecho cuando:** `npm run check` pasa en CI en cada push; cobertura de las
invariantes de `docs/03`/`04`/`05` con al menos un test cada una; un evaluador
clona y corre en 10 minutos siguiendo el README.

**Estado al 2026-10-08 (ejecutada):**

| Tarea | Estado |
| --- | --- |
| ESLint 9 (flat config con las reglas de Next + TypeScript, sin `any`), Prettier, `.editorconfig`, `.nvmrc`, `.gitattributes` (LF), scripts `typecheck` / `lint` / `format` / `test:unit` / `test:e2e` / `verify:schema` / `scan:secrets` / `dead-code` / `check` | ✅ Todo el código formateado una sola vez |
| Husky + lint-staged: pre-commit con ESLint, Prettier y `scripts/escanear-secretos.mjs` (claves de Supabase, JWT, URLs con contraseña, claves privadas, cédulas junto a la palabra) sobre los archivos tocados, más `typecheck` | ✅ |
| GitHub Actions (`.github/workflows/ci.yml`): job `check` (tipos, lint, formato, unitarias, secretos, build) y job `schema` que levanta un **Supabase local con Docker**, aplica migraciones y seed, crea admin y cliente de prueba y corre `verificar-esquema.mjs` y las e2e. Producción nunca se toca desde CI | ✅ Primer run en verde el 2026-10-09 (run `37886613377`), sin segundo proyecto ni secretos. El token de `gh` necesitó el permiso `workflow` (`gh auth refresh -s workflow`) |
| Vitest: 35 pruebas unitarias en `tests/unit/` sobre `finance-pure` (prorrateo, `bill_day`, bisiestos), `utils` (fechas Ecuador), `cart-store`, `order-tracking`, `validation`, `errors`, `safe-redirect` | ✅ |
| Playwright: 5 pruebas de humo en `tests/e2e/` (portada, carta, redirección del panel, `?next=` externo, cabeceras de seguridad); el pedido de invitado y el admin llegan con la Fase 2b, cuando los textos pasen por i18n | ✅ parcial |
| `knip`: eliminados `LineProjection.tsx`, `FREQUENT_PURCHASES`, `nowEcuador`, `projectNext`, `Reservation`; exports internos cerrados | ✅ `npm run dead-code` limpio |
| `supabase gen types` → `lib/database.types.ts` conectado a los tres clientes; obligó a subir `@supabase/supabase-js` 2.47 → 2.117 y `@supabase/ssr` 0.5 → 0.12 y destapó 12 errores reales de tipos (estados legacy, `total` nulo, `variants` jsonb) ya corregidos | ✅ Cierra CLN-02 |

Los tipos se regeneran (`npx supabase gen types …`) cada vez que cambia el
esquema. Desde H01 (`docs/21`) la CI lo comprueba: los regenera contra el
Supabase local y falla si `lib/database.types.ts` quedó desactualizado.

---

## Fase 4 · LOPDP, ética y transparencia (≈ 1 sesión)

| Tarea | Cierra | Esfuerzo |
| --- | --- | --- |
| Páginas `/privacidad` y `/terminos` (responsable, finalidad, base legal, derechos, contacto) y checkbox de consentimiento en registro y checkout de invitado | DAT-03, ETI-02 | medio |
| Pantalla "Mi cuenta": descargar mis datos (`export_my_data`) y eliminar cuenta (`delete_my_account`); procesamiento de `receipt_cleanup_queue` desde el panel | DAT-07, SEC-10 | medio |
| Política de retención: comprobantes borrados N días después de verificar el pago (job o acción del admin) | DAT-07 | pequeño |
| Textos veraces: no prometer "factura" ni correos que no se envían; costo de envío informado antes de pagar; cifras de la portada calculadas o eliminadas | ETI-05…ETI-10 | pequeño |
| Alergias como dato de salud: aviso y consentimiento explícito antes de escribirlas | DAT-08 | trivial |
| `AI-USAGE.md`: herramientas, para qué, qué decidió el autor, cómo se revisó | ETI-13, G4 | trivial |
| Gastos de hogar: indicador separado ("meta personal") y no mezclado con la utilidad del restaurante | ETI-07 | pequeño |

**Hecho cuando:** ningún dato personal se recoge sin aviso ni consentimiento;
un cliente puede ejercer acceso y eliminación desde la app; ningún texto de la
interfaz promete lo que el sistema no hace.

**Estado al 2026-10-09 (ejecutada):**

| Tarea | Estado |
| --- | --- |
| `/privacidad` y `/terminos` en español e inglés (responsable, finalidades y base legal, plazos, destinatarios, derechos, menores, cookies, seguridad), enlazadas en el pie, el registro y el checkout; casilla sin marcar de mayoría de edad y aceptación en registro y checkout; versión y hora del servidor en `profiles` y `orders` | ✅ borrador para revisión del autor; faltan razón social, RUC y correo del responsable (`lib/legal.ts`) |
| Mi cuenta: rectificar, ver y aceptar la política, descargar mis datos, eliminar la cuenta; Panel → Datos personales: borrar comprobantes en cola | ✅ |
| Conservación: `anonymize_old_orders` (contacto 90 días, facturación 7 años, comprobantes a la cola) desde el panel | ✅ manual y, desde H08 (2026-10-10), automática el día 1 de cada mes con `pg_cron` (`run_scheduled_retention`, `retention_runs`) |
| Textos veraces: sin correos prometidos, correo solo para factura, costo de envío avisado también al pagar, cifras de la portada calculadas (categorías, formas de pedir) y sin calificación inventada | ✅ |
| Alergias como dato de salud: campo propio con autorización, constraint en la base y aviso resaltado para cocina | ✅ |
| `AI-USAGE.md` | ✅ |
| Gastos del hogar fuera de utilidad, margen, neto y runway; sección "Meta personal · hogar" | ✅ |
| Cédula/RUC por algoritmo (D4, DAT-06), en navegador y base; teléfono y cédula fuera de los metadatos de Auth (DAT-05) | ✅ |
| Migración `20261009160000_fase4_lopdp_consentimiento_y_retencion.sql` | ✅ validada en CI y aplicada en producción el 2026-10-09; tipos regenerados |
| **Hallazgo nuevo (D21):** anon podía ejecutar todas las funciones de `public` (privilegios por defecto de Supabase), incluida `rate_limit_hit`; migración `20261009170000` revoca EXECUTE en las internas y en las RPC con sesión; la suite lo comprueba | ✅ aplicada en producción el 2026-10-09 y comprobada en el catálogo (anon ya no ejecuta `rate_limit_hit`) |

---

## Fase 5 · Clean code y arquitectura (≈ 2 sesiones)

| Tarea | Cierra | Esfuerzo |
| --- | --- | --- |
| Partir `OrderFlow` (966), `CheckoutSheet` (690), `admin/finanzas/page` (674), `lib/finance` (651), `NewOrderModal` (636), `OrderCard` (555) en hooks y componentes ≤ 300 líneas; `NewOrderModal` reutiliza el flujo público | CLN-04…CLN-08 | grande |
| `lib/services/*.ts` (orders, inventory, finance): toda llamada a Supabase sale de los componentes | ARQ-13, C2 | medio |
| `lib/env.ts` con validación al arrancar; constantes centrales (límites, estados); estilos `.input` únicos en `globals.css` | ARQ-14, C3, CLN-09 | pequeño |
| Error boundaries (`app/error.tsx`, `global-error`, `not-found`, `loading`) y logger estructurado + Sentry (plan gratuito) | ARQ-11, ARQ-13 | medio |
| Helpers de fecha Ecuador en compras y gastos; JSDoc en `lib/` | CLN-12, T5 | pequeño |

**Hecho cuando:** ningún archivo de `components/`/`app/` supera 300 líneas;
`grep "\.from(" components app` → 0; un error en producción llega a Sentry con
el id del pedido.

---

## Fase 6 · Accesibilidad y rendimiento (≈ 1 sesión)

| Tarea | Cierra | Esfuerzo |
| --- | --- | --- |
| Contraste del dorado en tema claro (≥ 4.5:1) y badges con tokens del tema en vez de colores fijos | A11Y-01, A11Y-02 | pequeño |
| Modales y sheets con `role="dialog"`, focus trap, Escape y retorno del foco (un componente base reutilizable) | A11Y-03 | medio |
| Estado accesible en selectores (`aria-pressed`/`aria-checked`), labels en formularios, `prefers-reduced-motion` y pausa en animaciones | A11Y-04, A11Y-05 | medio |
| `next/dynamic` para Recharts; `motion` importado por partes; carta con caché (`unstable_cache` + cliente sin cookies) | PERF-07, PERF-04 | pequeño |
| Paginación y columnas explícitas en listados del admin; realtime que actualiza la fila en vez de recargar la página | PERF-05, PERF-06, PERF-08, PERF-09 | medio |

**Hecho cuando:** Lighthouse accesibilidad ≥ 90 en `/`, `/menu`, `/pedido` y
`/admin/ordenes`; `/admin/finanzas` < 250 kB de JS inicial.

---

## Fase 7 · Artefactos de tesis y mejoras estructurales (≈ 1 sesión + decisiones)

- `docs/requisitos.md` (RF/RNF numerados por actor), glosario, diagramas C4
  (contexto y contenedores) y de secuencia del pedido, matriz requisito →
  código → prueba, `CHANGELOG.md`, `LICENSE`, `CONTRIBUTING.md`. Cierra TOOL-09, DOC-11.
- Bucket privado + URL firmada para el admin (cierra el riesgo aceptado D17).
- Normalizar `menu_items.variants` en tabla cuando el autor defina el alcance
  final de la carta.
- Evaluar recrear el proyecto Supabase en `us-east-1` (menor latencia desde
  Ecuador) mientras la base sigue casi vacía.

---

## Decisiones que necesita tomar el autor

1. **Cuenta bancaria mostrada al cliente**: ¿a nombre del negocio (RUC)? ¿se
   muestra el nombre del titular? (Fase 1)
2. **Cédula opcional en el registro** (solo obligatoria para factura). (Fase 2)
3. **Actualizar Next.js ya** (cambio de dependencia dentro de la misma versión
   mayor; riesgo bajo; cierra el CVE del middleware). (Fase 1)
4. **Entorno de pruebas**: segundo proyecto Supabase gratuito o Supabase local
   con Docker. (Fase 3)
5. **MFA para el admin**: sí/no. (Fase 1)
6. **Región del proyecto**: dejar `ca-central-1` o recrear en `us-east-1`
   ahora que está casi vacío. (Fase 7)

## Revisión propuesta del estándar (`docs/00`)

| Regla | Cambio |
| --- | --- |
| C4 | Añadir: usar tipos generados (`supabase gen types`) para que la capa de datos no sea `any` implícito (CLN-02) |
| G5 | Pasar de ✅ a 🟡 hasta que exista escaneo automático de secretos y de patrones de cédula en pre-commit/CI (TOOL-14) |
| S8 | Precisar: rate limiting en Postgres por IP y por identificador del cliente, con límite de pedidos sin pagar (SEC-03) |
| Nueva F1 | Colores siempre por token del tema; prohibidos los colores fijos de Tailwind en texto y badges (A11Y-02) |
| Nueva F2 | Todo overlay (modal, sheet, drawer) usa el componente base accesible (A11Y-03) |
| Nueva T7 | El contrato de errores TS ↔ SQL se genera o se prueba (snapshot de códigos de `create_order`) (DOC-02) |
| B10 | Añadir: la CI ejecuta `verificar-esquema.mjs` contra el entorno de pruebas en cada push |

Ya aplicadas en `docs/00`: C4, G5, S8 y B10. Las reglas nuevas entran cada una
en su fase de `docs/21`: F1 en H03, T7 en H04 y F2 en H33.
