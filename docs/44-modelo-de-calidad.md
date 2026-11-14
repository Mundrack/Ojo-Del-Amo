# 44 · Modelo de calidad (ISO/IEC 25010:2023)

**Alcance.** Los requisitos no funcionales se especificaron y se miden
conforme al modelo de calidad de producto de ISO/IEC 25010:2023, adoptado como
marco de referencia en la fase de documentación (anteproyecto del
22-oct-2026); las prácticas que agrupa existían antes de nombrarlo. No se
afirma conformidad ni certificación.

**Estado:** completado el 25-oct-2026 (B9.5 del plan de cierre) con la tabla
de las 40 subcaracterísticas; la base es del 23-oct (B4.6). El 27-oct (E1 del
plan de la tesis) se volvieron a medir las cifras del repositorio y de la base
local; las que dicen otra fecha se miden de nuevo el día de la entrega. Cada fila dice su
métrica, cómo se mide, el valor con su fecha, dónde se mide (el repositorio,
la base local, el build local, producción o el dueño) y su estado: ✅ medida
con su prueba, 🟡 en parte (se dice qué falta), ⬜ sin medir todavía y — si no
aplica (con el porqué).

## Las 40 subcaracterísticas (25-oct-2026)

| Característica | Subcaracterística | Métrica | Cómo se mide | Valor (fecha) | Dónde | Estado |
| --- | --- | --- | --- | --- | --- | --- |
| Adecuación funcional | Completitud funcional | Requisitos del anteproyecto con su prueba | `docs/45` y `tests/unit/trazabilidad.test.ts` | 6 de 6 RF y 8 de 8 RNF; las 203 filas de `docs/23` con su requisito o en la nota de marketing (27-oct) | Repositorio | ✅ |
| Adecuación funcional | Corrección funcional | Reglas de dinero, stock y permisos que la base hace cumplir | `verify:schema` y las suites SQL | 2 372/2 372 verificaciones (22-oct, base nueva); 56/56 suites (25-oct) | Base local | ✅ |
| Adecuación funcional | Pertinencia funcional | Lo que el dueño aceptó al revisar en local | Las actas (`docs/dueno/actas/`) y el SUS | Revisiones del 21 al 23-oct; el SUS va en B10.1 | El dueño | 🟡 |
| Eficiencia de desempeño | Comportamiento temporal | p95 de `create_order` de a uno (≤ 1 s) | `scripts/carga/create-order.mjs` | Probada en pequeño: 52 ms (25-oct); la corrida de 20 va sobre base nueva (B3.3) | Base local | 🟡 |
| Eficiencia de desempeño | Utilización de recursos | JavaScript inicial por página (tope 265 kB; 250 en Finanzas) | `tests/e2e/rendimiento.spec.ts` | Portada 246, `/menu` 237, `/pedido` 254, Órdenes 262 y Finanzas 247 kB (23-oct) | Build local | ✅ |
| Eficiencia de desempeño | Capacidad | Pedidos a la vez sin perder stock ni errores | `verify:schema` §6 y la carga | 20 pedidos contra 10 unidades en 1,15 s; los 100 a la vez van sobre base nueva (techo de diseño: 120 pedidos públicos en 10 minutos) | Base local | 🟡 |
| Compatibilidad | Coexistencia | — | — | Corre en el navegador, sin instalar nada en los equipos del local ni compartir sus recursos | — | — |
| Compatibilidad | Interoperabilidad | Comprobantes en el formato del SRI | `verificar-sri.sql` y la autorización en el ambiente de pruebas | XML de la ficha 2.34 autorizado en pruebas; producción espera el RUC y la firma del restaurante (B11) | Ambiente de pruebas del SRI | 🟡 |
| Capacidad de interacción | Reconocibilidad de la adecuación | Que buscadores y clientes entiendan qué ofrece | Lighthouse (SEO) y `smoke.spec.ts` (canonical, JSON-LD, sitemap) | SEO 100 en la portada, la carta y el pedido (25-oct) | Build local | ✅ |
| Capacidad de interacción | Aprendizaje | Que el personal aprenda sin capacitación | El manual del dueño y el SUS | Se mide con el SUS de B10.1 | El dueño y el personal | ⬜ |
| Capacidad de interacción | Operabilidad | Toque de 44 px, sin desborde, foco | `celular-tableta.spec.ts` (Chromium y WebKit), `teclado.spec.ts` | Sin desborde de 320 a 1 440 px; en WebKit, 107 de 108 (25-oct) | Build local | ✅ |
| Capacidad de interacción | Protección contra errores del usuario | Confirmación en lo que no se deshace y aviso por campo | `useConfirm` (F2) y `accesibilidad.spec.ts` (aviso por campo) | Los cobros, devoluciones y borrados piden confirmar; once formularios del panel y el pedido guiado marcan el campo (25-oct) | Build local | ✅ |
| Capacidad de interacción | Compromiso del usuario | — | La pregunta del SUS sobre el gusto de usarla | Sin métrica todavía: va en el SUS de B10.1 | El dueño y el personal | ⬜ |
| Capacidad de interacción | Inclusividad | WCAG 2.2 AA y siete idiomas | axe (`accesibilidad.spec.ts`, 18 pantallas, dos temas), Lighthouse, `i18n:check` | 0 violaciones; Lighthouse 100; 7 idiomas en la web y 2 en el panel (25-oct) | Build local | ✅ |
| Capacidad de interacción | Asistencia al usuario | Cada error de la base con su mensaje para la persona | `errores-sql.test.ts` (T7) | Ningún código sin mensaje (25-oct) | Repositorio | ✅ |
| Capacidad de interacción | Autodescriptividad | Nombres accesibles y pasos que se explican | axe (nombres accesibles, `aria-describedby`) y el pedido guiado | 0 violaciones (25-oct) | Build local | ✅ |
| Fiabilidad | Ausencia de fallos | Fallas registradas y cerradas con su prueba | `docs/41` y `medir-calidad` | 149 fallas (15 altas, 44 medias y 90 bajas); 128 cerradas (25-oct) | Repositorio | ✅ |
| Fiabilidad | Disponibilidad | Porcentaje del monitor externo (objetivo ≥ 99,5 %) | `/api/health` y un monitor gratuito (Q-B4.2) | Sin monitor todavía | Producción | ⬜ |
| Fiabilidad | Tolerancia a fallos | La venta sigue si falla un servicio | `rutas.spec.ts` (carta de respaldo), la cola de reintentos del SRI, `client_ref` (CP-03) | Ningún pedido ni factura duplicados al reintentar (25-oct) | Base local | ✅ |
| Fiabilidad | Recuperabilidad | RPO y RTO | El respaldo nocturno cifrado y su restauración ensayada | RPO 24 h y RTO 4 h, ensayado el 12-oct | Producción | ✅ |
| Seguridad | Confidencialidad | RLS en cada tabla y policies explícitas | `medir-calidad --db` | 150/150 tablas con RLS y 165 policies (25-oct) | Base local | ✅ |
| Seguridad | Integridad | Lo que mueve dinero y stock lo decide la base | `verify:schema` §5 y §6; `pg_proc` | 687 funciones `SECURITY DEFINER`, ninguna sin `search_path` fijo (25-oct) | Base local | ✅ |
| Seguridad | No repudio | Quién hizo qué, con hora y motivo | La bitácora del panel y `order_events`; el XML firmado | Cada cambio de estado y de pago con su usuario (25-oct) | Base local | ✅ |
| Seguridad | Responsabilidad | Ajustes sensibles con reautenticación y motivo; cuatro ojos | `verificar-reautenticacion-ajustes.sql`, `verificar-contabilidad.sql` | Seis mutantes atrapados (S15, 25-oct) | Base local | ✅ |
| Seguridad | Autenticidad | Segundo factor del dueño y un solo inicio de sesión | `mfa.spec.ts`, `login-unico.spec.ts` | Nivel aal2 para el dueño (25-oct) | Build local | ✅ |
| Seguridad | Resistencia | Topes de intentos, CSP con nonce, lista blanca y sin permisos de más | `verify:schema` §5b y §5c, `smoke.spec.ts`, `verificar-privilegios.mjs` | 719 funciones en la lista blanca igual al catálogo; 0 permisos de más (F-121, 25-oct) | Base local | ✅ |
| Mantenibilidad | Modularidad | Archivos de 300 líneas como máximo | ESLint `max-lines` y `medir-calidad` | 0 archivos de más de 300 líneas (25-oct) | Repositorio | ✅ |
| Mantenibilidad | Reusabilidad | Piezas comunes en vez de copias | Revisión del código (`Dialog`, `useModalFocus`, `useFieldErrors`, `LabeledField`) | Descrita, sin una cifra que la mida | Repositorio | 🟡 |
| Mantenibilidad | Analizabilidad | Cada decisión y cada falla con su porqué | `docs/09` y `docs/41` | 47 decisiones de arquitectura y 225 fallas con su causa (27-oct) | Repositorio | ✅ |
| Mantenibilidad | Modificabilidad | Cambios de esquema versionados y cobertura con umbral | `supabase/migrations/` y `npm run test:coverage` | 182 migraciones idempotentes; cobertura de `lib/` 66,3 % de sentencias con umbral (27-oct) | Repositorio | ✅ |
| Mantenibilidad | Capacidad de ser probado | Pruebas por nivel | `vitest list`, `playwright test --list`, `suite.json`, `verify:schema` | 1 382 unitarias, 87 suites SQL y 371 e2e (263 en Chromium y 108 en WebKit) (27-oct); 2 372 de `verify:schema` (22-oct, base nueva) | Repositorio | ✅ |
| Flexibilidad | Adaptabilidad | Idiomas, anchos de pantalla y módulos | `i18n:check`, `celular-tableta.spec.ts`, los interruptores | 7 idiomas, de 320 a 1 440 px y 11 módulos que se encienden sin desplegar (25-oct) | Build local | ✅ |
| Flexibilidad | Escalabilidad | Sucursales por configuración y carga | `verificar-domicilio-cercano.sql` y la carga | Una sucursal nueva sin tocar el código; la carga de 100 va sobre base nueva | Base local | 🟡 |
| Flexibilidad | Instalabilidad | Instalar el sistema para otro negocio | La plantilla de `docs/34`; `ci:local` levanta todo desde cero | Documentada; sin una instalación de prueba para otro negocio | Repositorio | 🟡 |
| Flexibilidad | Reemplazabilidad | Cambiar un proveedor sin tocar el resto | Los proveedores van por Edge Functions con su interfaz (IA, imágenes, SRI, pagos) | Descrita, sin una cifra que la mida | Repositorio | 🟡 |
| Protección | Restricción operativa | No se opera fuera de lo seguro | CP-06 (sin captura no hay cocina); la caja con turno | La base lo rechaza con su mensaje (25-oct) | Base local | ✅ |
| Protección | Identificación de riesgos | Evaluaciones de impacto y vigilancia normativa | `docs/31` (EIPD) y el vigilante semanal (R28) | La EIPD de RRHH va en B11 | Repositorio | 🟡 |
| Protección | A prueba de fallos | Ante un fallo, queda en un estado seguro | Los topes de la IA frenan sin romper; los reintentos del SRI | La venta sigue sin la IA ni el SRI (25-oct) | Base local | ✅ |
| Protección | Advertencia de peligro | Aviso de alérgenos | `alergias-cuenta.spec.ts` y el pedido guiado | Si un plato tiene un alérgeno declarado, aviso y confirmación expresa (25-oct) | Build local | ✅ |
| Protección | Integración segura | Lo externo, apagado hasta validarlo | Los interruptores de módulo; `verify:schema` | PayPhone construida y apagada; el SRI en el ambiente de pruebas (25-oct) | Base local | ✅ |

## Mediciones

Medido con `node scripts/medir-calidad.mjs --db --salida <archivo>` (base
local, que nace de las mismas migraciones que producción),
`npm run test:coverage`, `npm run verify:privileges`,
`npx playwright test --list`, `tests/e2e/rendimiento.spec.ts` sobre el build
contra el Supabase local y `node scripts/medir-lighthouse.mjs`. **Cada cifra se
vuelve a medir el día que se cita.**

| Métrica | Valor | Fecha |
| --- | --- | --- |
| Tablas de `public` con RLS | 152/152 | 27-oct |
| Policies en `public` | 166 | 27-oct |
| Funciones `SECURITY DEFINER` | 725, ninguna sin `search_path` fijo | 27-oct |
| Lista blanca de funciones | 759 (19 abiertas a anon, 360 a authenticated, 399 internas), igual al catálogo | 27-oct |
| Privilegios de más para la API | 0 (TRUNCATE, REFERENCES, TRIGGER y MAINTAIN; F-121) | 27-oct |
| Disparadores en `public` | 149 | 27-oct |
| Pruebas unitarias | 1 382 declaradas (`vitest list`); 1 447 pasan y 2 se saltan en `vitest run`, que cuenta cada caso de `it.each` | 27-oct |
| Cobertura de `lib/` | 66,3 % de sentencias, 67,8 % de ramas, 65,4 % de funciones, 67,0 % de líneas; umbral 65/66/64/65 en `vitest.config.ts`, que hace fallar `check` y la CI si baja | 27-oct |
| Pruebas e2e declaradas | 371 en 71 archivos (263 en Chromium y 108 en WebKit) | 27-oct |
| Pruebas SQL | 87 archivos en `scripts/sql/suite.json` | 27-oct |
| `verify:schema` | 2 372/2 372 (base nueva; la próxima, en la `ci:local` final) | 22-oct |
| JavaScript inicial (Next 16.4.3) | portada 246 kB, `/menu` 237, `/pedido` 254, Órdenes 262, Finanzas 247 (tope 265; 250 en Finanzas) | 23-oct |
| Lighthouse en local (perfil de celular) | Accesibilidad, buenas prácticas y SEO: 100 en la portada, la carta y el pedido; rendimiento 83, 84 y 72 (de la laptop: no se compara con producción) | 25-oct |
| Migraciones | 182, idempotentes | 27-oct |
| Edge Functions | 20 | 27-oct |
| Archivos de más de 300 líneas | 0 (sin los tipos generados) | 27-oct |
| Decisiones de arquitectura | 47 | 27-oct |
| Fallas registradas | 225 (22 altas, 76 medias, 127 bajas; 202 cerradas, 15 abiertas, 5 mitigadas, 2 decisiones y 1 riesgo aceptado); ninguna alta abierta | 27-oct |
| Idiomas | 7, con 6 060 textos en español | 27-oct |
| Commits | 578 en la rama, 494 con IA declarada en el trailer; 155 sin publicar | 27-oct |

## Correspondencia con los RNF del anteproyecto

| RNF | Característica (ISO/IEC 25010:2023) | Cómo se mide hoy | Lo que falta medir |
| --- | --- | --- | --- |
| RNF-01 | Seguridad: confidencialidad, integridad, autenticidad | RLS, policies y funciones (`medir-calidad --db`), `verify:privileges`, `verify:schema` §2 y §4b, `csp.spec.ts`, `mfa.spec.ts` | Auditoría final por partes (B9.3) |
| RNF-02 | Fiabilidad: disponibilidad, tolerancia a fallos | `/api/health` (B4.3); respaldo nocturno cifrado y restauración ensayada (12-oct): RPO 24 h, RTO 4 h; carta de respaldo y errores visibles (`rutas.spec.ts`) | La disponibilidad con un monitor externo (objetivo ≥ 99,5 %, Q-B4.2) |
| RNF-03 | Eficiencia de desempeño: comportamiento temporal, utilización de recursos | JavaScript inicial por página (`rendimiento.spec.ts`); 20 pedidos contra 10 de stock (`verify:schema` §6); ~75 ms de CPU por factura; desde B9.4, el p95 de un pedido de a uno (≤ 1 s) y 100 pedidos a la vez (`scripts/carga/create-order.mjs`, paso `carga` de `ci:local`) | Las cifras de la carga: su primera corrida va sobre base nueva (B3.3) |
| RNF-04 | Capacidad de interacción: operabilidad, inclusividad, protección contra errores del usuario | axe WCAG 2.2 AA sin excepciones en dos temas (`accesibilidad.spec.ts`, B9.4), también con el aviso de un campo a la vista; foco atrapado y devuelto en las ventanas y avisos por campo en los formularios (F2); sin desborde en 320 a 1 440 px (`celular-tableta.spec.ts`, en Chromium y en WebKit); confirmación y motivo en cobros y devoluciones | El SUS con el dueño y el personal (B10.1) |
| RNF-05 | Compatibilidad (interoperabilidad) y flexibilidad (adaptabilidad) | XML del SRI (ficha 2.34) autorizado en el ambiente de pruebas; 7 idiomas (`i18n:check`, `i18n:revisar`); Chromium entero y, desde B9.4, WebKit con la pantalla de un iPhone 13 en tres specs (`docs/07`, «Navegadores») | Firefox queda fuera por alcance |
| RNF-06 | Mantenibilidad: analizabilidad, modificabilidad, capacidad de ser probado | 0 `any` (ESLint), 0 archivos de más de 300 líneas, cobertura de `lib/` con umbral que hace fallar `check` (B9.4), y las pruebas por nivel, las migraciones, las decisiones y las fallas con su prueba de la tabla de mediciones | — |
| RNF-07 | Flexibilidad: escalabilidad, adaptabilidad | Sucursales, mesas y módulos por configuración (11 interruptores); el domicilio desde el local más cercano (`verificar-domicilio-cercano.sql`); plantilla para otro restaurante (`docs/34`) | La corrida de carga sobre base nueva (B3.3) |
| RNF-08 | Seguridad (responsabilidad) y protección de datos (LOPDP) | Consentimiento versionado; conservación automática (`run_scheduled_retention`); k ≥ 3 en la analítica; derechos del titular columna por columna (`verify:schema`); escaneo de secretos en cada commit | La política v2 publicada (B11) |
