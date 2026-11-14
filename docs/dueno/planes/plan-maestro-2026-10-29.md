# Plan maestro · 29 y 30 de octubre de 2026 (versión final)

> **Archivo:** `docs/dueno/planes/plan-maestro-2026-10-29.md`. Lo armó Fable 5.1
> (planificación) la madrugada del 29-oct a partir de la orden maestra del 28-oct
> 23:30, de cinco exploraciones de solo lectura (inventario, estado,
> órdenes-contabilidad, marketing-finanzas, calidad-seguridad) y de la revisión
> crítica del borrador (33 observaciones; qué se aceptó y qué se matizó está en el
> Anexo C). Lo ejecuta Opus 5.5.
>
> **Fuente de verdad:** este archivo, `docs/dueno/bitacora.md` y la memoria del
> proyecto. Al cerrar cada etapa se actualiza la tabla del §1; los reportes
> programados la copian.
>
> **Nada inventado:** cada afirmación sobre el código cita archivo (y línea cuando
> sirve), viene de los informes de los exploradores o va marcada **«por
> verificar»**. Lo que se comprobó directamente para esta versión está en el
> Anexo D. Las referencias a documentos largos van por **encabezado**, no por
> línea, porque las líneas se mueven con cada commit.

## 0. Resumen para Mateo (en corto)

**Qué se va a hacer, en este orden. Nada de push ni de producción.**

1. **Una sola rama local con todo lo que no está publicado.** Hoy solo hay una
   rama con trabajo nuevo: `fase/cierre-post-sri` (10 commits sobre
   `origin/main`; el último, `542d7e1`, trae «Agregar platos» F-247 y sus
   arreglos F-248 a F-250). Las otras cinco ramas que Git marca «sin fusionar»
   son borradores viejos del 15-oct que ya se publicaron con otros nombres: **no
   se fusionan** (duplicarían migraciones); se etiquetan como respaldo y se
   dejan donde están. Antes de mover nada se guarda una copia completa del
   repositorio fuera de él.
2. **Probar la rama entera sobre una base nueva, una sola vez por día.** Antes
   se respalda tu base dos veces, se pone al día su historial de migraciones
   (hay una trampa conocida, §4.2) y se aplica la séptima migración («Agregar
   platos»). Al terminar, tu base vuelve igual que estaba más esa migración, y
   la app local queda servida con lo nuevo. La corrida completa dura entre 33 y
   41 minutos (medido el 27-oct), no 12–16. Hoy va a las ~02:30 y mañana a las
   ~03:30, de noche, con Opera cerrado.
3. **Revisión módulo por módulo**, Órdenes y Contabilidad/nóminas con lupa:
   cada flujo tiene su lista de verificación, cada hallazgo entra en `docs/41`
   con gravedad y en un informe por módulo (`docs/dueno/informes/revision-2026-10-29/`).
   Lo que no se pueda comprobar queda escrito como «por verificar», nunca como
   hecho.
4. **Nóminas y contabilidad contra lo oficial** (SRI, IESS, Ministerio del
   Trabajo, Registro Oficial) y contra el Excel de tu contador, del que solo se
   usan su estructura y sus fórmulas: ningún nombre, cédula ni sueldo de nadie
   sale de ahí. Se recalcula **cada nómina que ya existe en tu base** y se
   construye lo que te faltaba para el contador: el **rol general descargable**
   (CSV con una columna por rubro).
5. **Primero se escribe el plan de arreglos, después se arregla.** Lo que toca
   dinero, stock, estados o permisos va primero, con migración, prueba y
   documentación en el mismo commit.
6. **Tus pedidos concretos.** El bloque «Con el stock actual podrías
   generar…» pasa a Inventario como pestaña «Producción posible», con una cifra
   que sí se puede lograr (hoy cuenta varias veces los insumos compartidos y
   sale inflada); en Finanzas queda una tarjeta que enlaza allá. Mapa de calor
   «Cuándo vendo» en Finanzas. Marketing: ver limpio lo que se manda a la IA y
   lo que devuelve, red social por propuesta, informe imprimible, subir el
   video hecho, ficha de la competencia y del nicho. Lo que necesita claves de
   pago o cambia una decisión tuya queda diseñado y preguntado, no a medias.
7. **Buenas prácticas, limpieza y seguridad:** capa de servicios sin código
   repetido (diseñada; se construye solo si cabe en un ciclo de pruebas), código
   muerto fuera con respaldo antes y sin tocar bitácoras ni evidencia, puerta
   automática que falle si una tabla nace sin RLS, escáner de secretos ampliado.
8. **Términos y condiciones:** borrador alineado con lo que hace el sistema, al
   final, como pediste. Lo que debes decidir tú (responsable, correo, política
   de anticipos y devoluciones) espera.
9. **Dos PDF en tu escritorio**, desde las ~05:30 de hoy y actualizados en cada
   reporte: «Decisiones y cambios» (qué, por qué, decisión) y «Preguntas y
   dudas». Reportes a las horas que pediste (§13.3).

**Qué necesita de ti (nada frena el trabajo; se asume lo más prudente y se te
pregunta en el PDF):**

- Confirmar que tu orden («pruebas más completas de todo») cubre el **ciclo
  completo** respaldo → base nueva → `ci:local` → restaurar → migración, **una
  vez por día**, de noche. Si además quieres una corrida extra el 30-oct por la
  tarde (~17:00) para probar lo que se construya de día, dilo en el reporte de
  las 10:00; si no, lo construido de día queda listo para el ciclo del 31-oct.
- Permiso para **poner `main` local al día** con `origin/main` (173 commits
  atrás; es mover una etiqueta local) y para **borrar las 5 ramas viejas y los
  4 `worktree-agent-*`** después de etiquetarlas. Si no, quedan.
- **Tres decisiones que cambian pruebas** (se registran en `docs/09` como D48,
  D49 y D50; si no estás de acuerdo, se revierte): (a) «Producción posible» ya
  no suma máximos por plato; (b) Finanzas gana la pestaña «Cuándo vendo»;
  (c) Órdenes muestra «Ventas de hoy» con la misma definición que Finanzas
  (sin el 10 % de servicio) en vez de «Ingresos de hoy».
- **Una orden del panel nunca se puede «Cancelar»**, solo anular, y al anular
  todos sus insumos van a merma aunque nadie cocinó (N1, §5). ¿Cómo quieres
  deshacer una orden registrada por error? Mientras tanto no se cambia.
- Para el **contador**: el formato del rol general (se propone CSV con una
  columna por rubro, como su hoja «ROL GRAL.») y sus respuestas a F-200…F-205,
  F-215, N4, N7, N9 y las preguntas 46–50 de `docs/25` §8.
- Para los **términos**: razón social responsable, correo de reclamos, política
  de anticipos (48 h es provisional) y de devoluciones, si los motorizados son
  tuyos o terceros.
- **Marketing:** qué redes usa el negocio; si autorizas un «estudio» con
  búsqueda web de la IA (cambia DR24 y cuesta); claves de Anthropic y Google en
  Configuración → IA para corridas reales.
- Lo que sigue solo tuyo: la llave `age` fuera del escritorio (F-243), limpiar
  los respaldos en claro (F-234), terminar las pruebas del SRI (Q-B3.3), el
  token del bot de Telegram, los paneles de Supabase (B11.6).

## 1. Etapas y avance (la tabla que actualizan los reportes)

Horas de Quito. «Horas» es trabajo estimado; varias etapas se solapan porque
corren agentes de solo lectura en paralelo (máximo 3 a la vez, §14), pero
**todo proceso pesado va de a uno** (§14.3). **Avance** se actualiza al cerrar
cada etapa (0 / 25 / 50 / 75 / 100 %) y, si una etapa termina parcial, la
celda dice «parcial: …». Suma: ≈ 62 h de trabajo en 46 h de reloj.

| Id | Etapa | Hecho cuando… | Horas | Ventana prevista | Avance |
| --- | --- | --- | ---: | --- | ---: |
| E0 | Preparación | Plan guardado y enlazado desde `docs/10` y la memoria; herramientas copiadas (§2); consultas de solo lectura del estado inicial de tu base hechas y anotadas; Opera y apps de fondo cerradas; `pesado.lock` en uso | 1,0 | 29-oct 00:00–01:00 | 100 % (01:30–01:45; herramientas en `herramientas-claude/`, lock en uso) |
| E1 | Rama única local | Tags de respaldo y bundle hechos; `main` al día; `integracion/2026-10-29` creada por avance rápido; las 5 viejas documentadas en `ramas.md` y no fusionadas; `npm run check` verde con su duración anotada | 1,0 | 01:00–02:00 | 100 % (01:45; `ramas.md`; `npm run check` 77 s, 5 avisos de ESLint) |
| E2 | Ciclo de base nueva nº 1 | Respaldos A y B (B con 190 migraciones) ensayados; historial de migraciones reconciliado; `20261028021000` aplicada y registrada; `db reset` + `ci:local --guardar --seguir` 13/13 (o con sus fallos anotados); tu base restaurada y contada; build servido; PDF v1 en el escritorio | 3,5 | 02:00–05:30 | 100 %, parcial en un paso: 11 de 12 (SQL 92/93 por F-252, arreglada y ensayada); base restaurada 02:16 (`ciclo-base-nueva.md`); PDF v1 02:22 |
| E3 | Revisión Órdenes (con Reservas, Caja y el cobro) | O1–O24 del §5 marcados con evidencia; N2 y N3 reproducidos o descartados; `docs/41` al día; `ordenes.md`; `docs/03` corregido | 5,0 | lectura 02:30–10:30; ensayos solo tras la puerta de §4.1 | 100 % (03:10; `ordenes.md`, F-253…F-276; verificación adversaria de Fable) |
| E4a | Revisión Contabilidad y nómina (lectura, Excel, nóminas existentes) | C1–C16 y N-1…N-4 con evidencia; cada nómina de tu base recalculada; `contabilidad.md`, `nomina.md`, `excel-del-contador.md` | 6,0 | 02:30–11:00 | 100 % (03:20; `contabilidad.md`, `nomina.md`, `excel-del-contador.md`, F-277…F-301; N-1…N-11 iguales al centavo) |
| E4b | Parámetros oficiales 2026 en línea | P1–P23 con URL, fecha y valor, o «por verificar» con la URL intentada; `parametros-2026.md` | 3,0 | 06:00–09:00 (agente aparte) | 100 % (02:30; `parametros-2026.md`: 20 de 23 con el texto oficial, P5 en parte, P22 y P23 por verificar) |
| E5 | Revisión del resto de módulos (incluye web pública, RRHH operativo, Inicio y Automatizaciones) | Listas del §7 recorridas; informes; `cobertura.md` | 4,0 | 10:30–14:30 | 100 % (04:15; 4 informes y `cobertura.md`, F-302…F-364) |
| E5b | Plan de arreglos | `plan-de-arreglos.md` revisado por el verificador adversario antes de la primera rama de E6 | 1,0 | 14:30–15:30 | 100 % (04:10 y 04:50; `plan-de-arreglos.md`, A1–A9 y B1–B9) |
| E6a | Arreglos obligatorios (dinero, stock, estados, permisos) | Cada arreglo en rama corta con migración, prueba, docs y fila de `docs/41`; `npm run check` verde; ensayos con rollback | 6,0 | 15:30–21:30 | 100 % (08:00: A1–A4, A6, A7 y B1–B5 fusionados; 9 migraciones aplicadas con respaldo antes; validación completa en E11) |
| E7a | Producción posible (5a, mínimo) y rol general CSV | Función SQL + suite + pestaña de Inventario; botón CSV de la nómina con su unitaria; fusionados antes del congelamiento de las 03:00 | 5,5 | 21:30–03:00 | 75 % (rol general CSV fusionado 08:28; «Producción posible» en ejecución) |
| E8a | Limpieza y documentación de base | `docs/00`, README, CHANGELOG, `docs/30`, `docs/10` corregidos; `supabase/borradores/` y `lib/demo/*` muertos fuera con respaldo; `limpieza.md` | 3,0 | 22:00–02:00 (agente; fusiones en carril único) | 25 % (lista de 134 errores de documentación confirmados; su corrección en curso en `../ojo-docs`) |
| E9 | Seguridad | Puerta de RLS en `verificar-privilegios.mjs`; escáner ampliado con unitaria; guardia de `servir-build`; `transversal-seguridad.md` | 2,5 | 30-oct 00:00–02:30 | 0 % |
| — | **Congelamiento** de `integracion/2026-10-29` | Ningún commit nuevo hasta que tu base esté restaurada y contada | — | 03:00 | — |
| E11 | Ciclo de base nueva nº 2 | Mismo ciclo que E2 con todos los arreglos; tag `validado/2026-10-30-ci-local`; tu base restaurada; build servido | 2,5 | 03:30–06:00 | 0 % |
| E10 | Términos y condiciones | `docs/48-borrador-terminos-v2.md` alineado al sistema, con marcadores de lo que decides tú; `legal-textos.test.ts` corrida contra el borrador; nada publicado | 2,0 | 06:00–08:00 | 90 % (adelantado: `docs/48-borrador-terminos-v2.md`, verificado por Fable; espera TC-1…TC-31 y al abogado) |
| E7b | Mapa de calor «Cuándo vendo» (5b) | RPC + cuadrícula + invariante + e2e, en rama `feat/finanzas-cuando-vendo` pendiente de ciclo completo | 3,0 | 08:00–11:00 | 0 % |
| E7c | Marketing (5c, mínimo) | «Nada se pierde», subir video, informes imprimibles, en rama pendiente de ciclo; lo demás diseñado en `marketing-ia.md` | 5,0 | 11:00–16:00 | 0 % |
| E6b | Arreglos «si cabe» (F-244 web, constantes, enlaces, unitarias que faltan) | En rama pendiente de ciclo o con fila explícita en `docs/41` | 3,0 | 16:00–19:00 | 0 % |
| E8b | Capa de servicios (`lib/services/rpc.ts`) | Diseño en `plan-de-arreglos.md`; código solo si hay un ciclo completo que lo pruebe | 2,0 | 16:00–18:00 | 0 % |
| E12 | Cierre | §1b cumplido; `docs/10`, `docs/41`, bitácora, CHANGELOG y los dos PDF al día; reporte final 22:00 con esta tabla; memoria actualizada | 3,0 | 19:00–22:00 | 0 % |

### 1b. Estado mínimo al cierre (lo que E12 verifica y el reporte de las 22:00 atestigua)

1. Tu base local restaurada, con **todas** las migraciones de la rama aplicadas
   **y registradas** en `supabase_migrations.schema_migrations`, y sus conteos
   iguales a los del último respaldo bueno (`--ensayo`).
2. La app local servida con el build que pasó el último ciclo completo (tag
   `validado/…`); si hay commits posteriores sin ciclo, su lista va en
   `docs/10` y en el reporte, bajo «pendientes de ciclo completo».
3. Árbol de trabajo limpio; `integracion/2026-10-29` es la única rama con
   trabajo nuevo; tags y bundle de respaldo existen.
4. `docs/10`, `docs/41`, `docs/dueno/bitacora.md`, `CHANGELOG.md` y los dos PDF
   del escritorio al día; cada informe de `revision-2026-10-29/` dice
   «completo» o «parcial: qué falta».
5. `pesado.lock` borrado; el `functions serve` del SRI de pruebas relanzado con
   `functions-sri-pruebas-proxy.env`; `mantener-despierta.ps1` detenido; sin
   procesos de Playwright ni `next start` huérfanos.
6. **Regla de emergencia:** si una restauración falla, **no se intenta ningún
   otro `db reset`**; se conservan todos los respaldos del día, se escribe
   primero en el PDF de decisiones y en el reporte siguiente, y la app sigue
   servida contra la base que haya. La decisión de volver a intentar es tuya.

### 1c. Si falta tiempo, qué cae primero

De lo último a lo primero que se sacrifica: E8b (capa de servicios) → E7c
(Marketing) → E6b → E7b (mapa de calor) → E8a cosmética (CSV duplicados,
comentarios) → E5 módulos chicos (Activos, Plataforma, Configuración) → E9
parcial (queda la puerta de RLS). **Nunca se sacrifican:** E1, E2, E3, E4a,
E4b (al menos P1, P2, P4, P5, P7, P8, P12, P17), E5b, E6a, E11, el PDF de
preguntas y el §1b.

## 2. E0 · Preparación (00:00–01:00)

1. **Guardar y enlazar este plan:** fila en `docs/10` («Ramas sin publicar» pasa
   a «Rama única: ver plan maestro 29-oct»), entrada en la bitácora con la hora
   y la nota de memoria `proyecto-orden-maestra-28-oct.md` (se crea si no
   existe) con el calendario de reportes del §13.3, para rehacerlos tras
   cualquier reinicio.
2. **Herramientas fuera del scratchpad (es temporal):**
   - `scratchpad/pdf/{md2html.py,render.cjs,shot.cjs}` → `herramientas-claude/pdf/`
     (la carpeta no existe hoy; verificado). Parametrizar el título (hoy fijo
     «El Ojo del Amo · Estado y plan») y el encabezado con fecha (hoy fijo
     «27 de octubre»; según el explorador calidad §6, **por verificar** las
     líneas exactas).
   - `scratchpad/liberar-memoria.ps1` y `scratchpad/mantener-despierta.ps1` →
     `herramientas-claude/` (hoy solo existen en el scratchpad; verificado).
3. **Carril único:** crear `herramientas-claude/pesado.lock` vacío; el protocolo
   está en §14.3.
4. **Consultas de solo lectura sobre tu base** (con el `psql` del contenedor,
   como el paso `privilegios` de `ci:local`; se guardan en
   `docs/dueno/informes/revision-2026-10-29/sondas/00-estado-inicial.sql` y su
   resultado, sin datos personales, en el `README.md` del informe):
   - `select count(*), max(version) from supabase_migrations.schema_migrations;`
     y la lista de versiones `>= '20261028'`. Decide el §4.2.
   - Los interruptores `module_*` (los lee `get_module_switches`;
     **por verificar** la tabla y la clave exactas). El manual
     (`docs/dueno/manual/README.md`, nota inicial) dice que Caja, Contabilidad,
     Activos y RRHH estaban apagados en la laptop.
   - Si existe la cuenta del admin de pruebas (`pruebas@local.test`, la que crea
     `node ../herramientas-claude/app-local.mjs admin-pruebas` y usa
     `e2e-dev.mjs`); la cuenta del dueño no se usa ni se toca.
   - La cola del SRI de pruebas (facturas pendientes de envío en
     `electronic_invoices`; **por verificar** la columna de estado): decide
     cuándo se puede parar su `functions serve`.
   - `payroll_runs` (cuántas, de qué meses, en qué estado), `ledger_role_accounts`
     (roles sin cuenta) y `cron.job` (deben ser 21).
5. **Memoria y máquina:** `liberar-memoria.ps1` (cierra Opera y apps de fondo;
   nunca ChatGPT, WPS ni WhatsApp; protege Windows, Docker/WSL y VS Code);
   `mantener-despierta.ps1` encendido hasta E12; comprobar ≥ 3 GB libres antes
   de cada pesado.
6. **Lectura obligatoria** (CLAUDE.md): `docs/README.md`, `docs/00`, `docs/10`,
   `docs/41`; para Órdenes `docs/03` completo; para la base `docs/02` y
   `supabase/README.md`.

## 3. E1 · La rama única (01:00–02:00; comandos exactos, en orden)

**Estado verificado el 29-oct 00:40:** árbol limpio; `HEAD = 542d7e1` en
`fase/cierre-post-sri`, **10 commits por delante** de `origin/main` (`f78f0cd`)
y 0 por detrás (avance rápido); `main` local `4f1f2ca`, 173 commits atrás; sin
stash; **cero tags**; 190 migraciones en el árbol, la última
`20261028021000_agregar_platos_al_ticket.sql`. Las 5 ramas que
`git branch --no-merged origin/main` lista aparte de la actual:
`fase/automatizaciones`, `fase/ci-barata`, `fase/ci-barata-2`,
`fase/pagos-y-reservas`, `fase/pagos-y-reservas-2` (del 15-oct). Según el
explorador «estado»: `merge-tree` en modo trivial da entre 71 y 282 bloques en
conflicto; `range-diff` muestra que solo difieren de lo publicado por el
contexto del rebase (p. ej. la vieja trae `20261015070000_automatizaciones.sql`
y `origin/main` tiene `20261015100000_automatizaciones.sql`); sus equivalentes
publicados son `c3e4538`, `8721b47`, `60b3aec`; `b66f7ab`; `077b6da`; `e5d0722`
(PR #83); `65acc45`, `01f5044`, `d481f18`.

1. **Respaldo de referencias (no destructivo):**
   - `git tag respaldo/2026-10-29/<rama> <rama>` para las 5 viejas, los 4
     `worktree-agent-*`, `fase/cierre-post-sri` y `main` (como
     `respaldo/2026-10-29/main-local`).
   - `mkdir ../herramientas-claude/respaldos-git` (no existe; verificado) y
     `git bundle create "../herramientas-claude/respaldos-git/2026-10-29.bundle" --all`,
     después `git bundle verify …`. Es la única copia del código sin push fuera
     del repo; el respaldo nocturno de GitHub guarda la base de producción, no
     el repositorio, y hoy ni corre (sin minutos hasta el 1-nov).
2. **`main` al día sin tocar el árbol:** `git branch -f main origin/main`
   (nadie usa `main` local; sin push). Se anota en el PDF como permiso asumido;
   deshacerlo es `git branch -f main respaldo/2026-10-29/main-local`.
3. **La rama de integración:** `git switch -c integracion/2026-10-29 fase/cierre-post-sri`.
   Como su base de fusión es `origin/main`, **no hay conflictos**.
   `fase/cierre-post-sri` se conserva como puntero.
4. **Lo que no se fusiona y por qué**, escrito en
   `docs/dueno/informes/revision-2026-10-29/ramas.md`: para cada rama vieja,
   `git log --oneline origin/main..<rama>`, el commit publicado equivalente y
   `git diff --stat <rama> origin/main -- supabase/migrations` como prueba de
   que fusionarlas duplicaría migraciones.
5. **Verificación de la rama única:** `npm run check` (tsc, ESLint con tope de 5
   avisos, Prettier, unitarias con cobertura, secretos, i18n, knip). Se anotan
   su **duración real** (no está medida; el crítico estima 4–6 min, **por
   verificar**) y cuántos avisos de ESLint quedan (el explorador de calidad
   contó 5 de 5 el 27-oct; **por verificar** aquí). `git log --oneline
   origin/main..HEAD` debe dar los 10 commits conocidos. **El build no se hace
   aquí**: va en E2 con `npm run ci:local -- --solo build`; nunca
   `npm run build` a secas en esta carpeta, porque toma `.env.local`, que
   apunta a producción.
6. **Trabajo posterior:** cada arreglo de E6–E9 va en rama corta `fix/<tema>` o
   `feat/<tema>` desde `integracion/2026-10-29` y se fusiona con `--no-ff` tras
   `npm run check` verde (lección F-44/F-93: el hook de pre-commit corre
   `lint-staged` y `tsc`, no las pruebas; verificado en `.husky/pre-commit`).
   Archivos calientes (los tocan varios commits de la rama): `docs/10`,
   `docs/41`, `docs/02`, `docs/03`, `lib/database.types.ts`,
   `scripts/funciones-publicas.json`, `scripts/verificar-esquema.mjs`,
   `messages/*.json`, `scripts/sql/suite.json`: **un solo agente a la vez**;
   `database.types.ts` se regenera con `npm run types:gen` (corre contra la
   base local, `scripts/generar-tipos.mjs:20`), nunca se fusiona a mano;
   `docs/10`, `docs/41` y la bitácora los escribe el orquestador al cerrar cada
   bloque.
7. **Borrar ramas viejas locales:** solo tras los tags y con tu OK (pregunta en
   el PDF). Las remotas no se tocan (borrarlas es un push).

## 4. E2 y E11 · El ciclo de base nueva (el único proceso pesado de cada día)

### 4.1 Hechos verificados que mandan el orden

- `node ../herramientas-claude/app-local.mjs servir-build` ejecuta `npm run start`
  (`next start`, `package.json:10`) en `127.0.0.1:3000`
  (`herramientas-claude/app-local.mjs:112-141`). El paso `e2e` de `ci:local`
  **se niega si algo escucha ahí**: «Algo ya escucha en … Ciérralo: puede usar
  producción» (`scripts/ci-local.mjs:744-748`; `E2E_BASE_URL` en
  `scripts/ci-local-pure.mjs:41`). Y el paso `build` reescribe `.next`. Por eso
  **la app se sirve al final del ciclo, nunca antes.**
- Las e2e exigen el marcador `.next/ci-local.json` que deja el paso `build`
  (`BUILD_MARKER`, `scripts/ci-local-pure.mjs:39`; «Haz antes el build»,
  `scripts/ci-local.mjs:741`).
- **Trampa 12 / F-26** (`docs/10`, «Trampas», punto 12): `supabase migration up`
  en la base local **vuelve a aplicar** lo que se aplicó a mano (el historial no
  lo tiene) y la deja inconsistente; en local lo nuevo va con `db reset`. Las
  seis del 28-oct se aplicaron «de verdad» a las 22:41 con respaldo antes
  (`docs/10`, sección de la rama; bitácora del 28-oct, noche). Cómo se
  aplicaron **no está escrito**; si fue con `herramientas-claude/aplicar-lote.mjs`,
  esa herramienta por diseño **no registra nada** en `schema_migrations`
  (líneas 11-12 de su encabezado) y exige `supabase/migrations` limpio.
- La restauración **exige la misma lista de migraciones**: `sameMigrations`
  compara las listas ordenadas con igualdad exacta
  (`scripts/respaldar-local-pure.mjs:181-183`); `respaldar-local.mjs:135` lee
  `supabase_migrations.schema_migrations` y `:297-299` rechaza si difieren. El
  respaldo `herramientas-claude/respaldos-local/2026-10-28-2240/conteos.json`
  lista **183 migraciones, la última `20261027640000`** (verificado): se tomó
  antes de las seis. Un `db reset` deja 190. **Hoy, ningún respaldo existente
  se podría restaurar sobre una base nueva** (Anexo A explica cómo sí).
- La séptima (`20261028021000`) se ensayó con rollback el 29-oct a las 00:20 y
  **no está aplicada** (`docs/10`; bitácora).
- Duración real de la corrida completa en la laptop: **32 min 42 s a 40 min 40 s**
  (e2e 30–37 min, 370 pruebas) según `docs/historial/pruebas/2026-10-27-fase-b9-cierre-{4,6,7}.md`.
- `ci:local` **reutiliza** cualquier `functions serve` que ya responda
  (`docs/08`, tabla de pasos, fila `funciones`) y, si arranca el suyo, en
  Windows el hijo **no es `detached`** (`scripts/ci-local.mjs:315-321`): puede
  quedar vivo al terminar. Si el `serve` del dueño con
  `functions-sri-pruebas-proxy.env` sigue arriba, las e2e de facturación
  saldrían por el proxy del SRI de pruebas.
- Los respaldos guardan `vault.secrets` (`respaldar-local-pure.mjs:15-23`) y la
  base del dueño conserva la firma electrónica del autor mientras duren sus
  pruebas del SRI; `docs/08` («Orden con el SRI de pruebas») pide borrar la
  firma de la copia antes de respaldar. Los archivos de Storage **no viajan**
  en el respaldo: viven en el contenedor y el `reset` no los borra (`docs/08`,
  «Qué no trae»).
- Trampa 13 (`docs/10`): si un build se corta por memoria, borrar `.next`
  antes del siguiente.
- **Puerta dura (`pesado.lock`):** ningún ensayo contra la base del dueño hasta
  que el orquestador anote en el lock «base del dueño restaurada y contada
  (B)». Hasta entonces E3/E4 son solo lectura de código.

### 4.2 Orden exacto de E2 (29-oct, 02:00–05:30)

1. **Parar lo que escucha:** cualquier `next start`/`npm run dev` servido y, tras
   comprobar en solo lectura que la cola del SRI está vacía (E0), el
   `functions serve` del SRI de pruebas. Anotar la hora. Mateo duerme: sus
   pruebas del SRI no corren de noche; de día (fuera de E2/E11) ese `serve` no
   se toca y **nunca se lee, busca ni edita `supabase/functions` del árbol**.
2. **Respaldo A:** `node scripts/respaldar-local.mjs` → carpeta
   `respaldos-local/2026-10-29-HHMM`; `--ensayo` sobre ella. Su lista de
   migraciones será la que tenga el historial de la base (183 o 189: lo dice
   la consulta de E0).
3. **~~Reconciliar el historial~~ — no hace falta (verificado el 29-oct
   01:33, Anexo E):** tu base tiene **189** filas en
   `supabase_migrations.schema_migrations`, la última `20261028020000`; las
   seis del 28-oct se aplicaron con `supabase migration up --local`, que sí
   las registra. Lo que sigue de este paso queda solo como referencia.
   (Texto original:) **Reconciliar el historial** (solo si E0 dio menos de 189 filas): registrar
   las seis del 28-oct en `supabase_migrations.schema_migrations` **sin volver
   a ejecutarlas**. Opciones, en este orden: (a)
   `npx supabase@2.120.0 migration repair --status applied <version> --local`
   por cada una (**por verificar** que `repair` acepta `--local` en 2.120.0,
   con `--help` antes); (b) si no, un `insert` directo con las columnas de la
   tabla (**por verificar** con `\d supabase_migrations.schema_migrations`), en
   una transacción, con respaldo A ya tomado. Comprobar con
   `npx supabase migration list --local` que las 189 aparecen aplicadas. Nunca
   `migration up`.
4. **Aplicar la séptima con el mismo método del 28-oct** (corregido el 29-oct
   01:45: el método del 28-oct fue `npx --yes supabase@2 migration up --local`
   y después `notify pgrst, 'reload schema'`; aplica solo la que falta y la
   registra, así que no hace falta `aplicar-lote.mjs` ni registrar a mano). El
   texto original decía:
   `node ../herramientas-claude/aplicar-lote.mjs --env <env de la base LOCAL> --desde 20261028020000 --hasta 20261028021000`
   (ensayo, se deshace) y después con `--confirmar`. Exige el árbol de
   `supabase/migrations` limpio (lo está) y toma el SQL del commit de HEAD. El
   archivo `--env` debe tener el `DATABASE_URL` **local**; **por verificar**
   cuál se usó el 28-oct; jamás `.env.local`. Después registrar
   `20261028021000` como en el paso 3. Resultado: 190 aplicadas y 190
   registradas.
5. **Respaldo B:** `node scripts/respaldar-local.mjs` → debe decir **190
   migraciones**; `--ensayo`. Si no dice 190, no se sigue: se revisa el paso 3.
   B es el que se restaura.
6. **Base nueva y corrida completa:** `npx supabase db reset` (190 + semilla) y
   `npm run ci:local -- --guardar --seguir` (13 pasos; `--seguir` sigue aunque
   un paso falle, así una sola corrida reporta todos los fallos; `--guardar`
   deja el resumen en `docs/historial/pruebas/`). Mientras corre: como mucho 1
   agente de lectura; nada más pesado. Si se corta por memoria, borrar `.next`
   y **no repetir la corrida completa**: la siguiente es E11.
7. **Repetir solo lo barato:** un paso fallido se repite con `--solo <paso>`
   únicamente si dura menos de 2 min (`sql` ~43 s, `esquema` ~1 min, `build`
   ~1 min, `privilegios`, `tipos`, `usuarios`, `limites`, `conservacion`,
   `carga`, `candado`); un fallo de **e2e** se reproduce con
   `node ../herramientas-claude/e2e-dev.mjs <spec>` sobre la spec que falló
   (requiere la app local servida, §4.4) y la repetición completa espera a E11.
8. **Restaurar B:** `node scripts/respaldar-local.mjs --restaurar <B> --probar`
   (cuenta dentro de la transacción y la deshace: es la prueba de punta a punta
   que F-233 nunca tuvo) y después sin `--probar`. Comparar los conteos con el
   `--ensayo` de B. F-233 ya restaura con el host de Storage del respaldo
   (`e9158e9`); `app-local.mjs host-local` solo si los comprobantes locales
   fallan (**por verificar**).
9. **Procesos:** matar el `functions serve` que dejó `ci:local` si sigue vivo;
   relanzar el del SRI con `functions-sri-pruebas-proxy.env`; anotar la hora.
10. **Servir:** `node ../herramientas-claude/app-local.mjs servir-build` con el
    `.next` que dejó `ci:local` (lleva `ci-local.json`). Abrir la carta en la app
    servida y comprobar que las fotos y el visor 3D cargan (Storage intacto).
11. **Registrar:** `docs/dueno/informes/revision-2026-10-29/ciclo-base-nueva.md`
    (horas de cada paso, resultado por paso, las cuatro medidas de
    `rendimiento.spec`, conteos antes/después), bitácora, tag
    `validado/2026-10-29-ci-local` sobre el commit probado, **PDF v1** de
    decisiones y preguntas en el escritorio (~05:30), y en el lock: «base del
    dueño restaurada y contada (B)».

### 4.3 Riesgos propios del ciclo

- **Tope de JavaScript:** `tests/e2e/rendimiento.spec.ts:16-20` fija 265 kB
  para la web pública, 265 para Órdenes y **250 para Finanzas**. Órdenes medía
  261 kB el 27-oct y desde entonces entraron `use-buyer-lookup`,
  `use-menu-portions` y los componentes de F-247 (**por verificar** en E2). Si
  falla, no se sube el tope: se carga diferido el cuadro «Agregar platos»
  (`AppendItemsDialog` con `lazy-modals`) y se registra en `docs/41`. Las
  cuatro medidas se anotan en E2 y se vuelven a medir con
  `e2e-dev.mjs tests/e2e/rendimiento.spec.ts` antes de E11; todo componente
  nuevo de Finanzas o del pedido nace con carga diferida.
- **Suites SQL nunca corridas sobre base nueva:** hoy son 93 en `suite.json`
  (según el inventario); la última corrida en verde tuvo 88. Las cinco nuevas
  (`platos-agotados`, `registro-con-perfil`, `semilla-r37-fuera`,
  `datos-por-cedula`, `agregar-platos-ticket`) corren por primera vez en E2.
- **Los respaldos A y B contienen la firma y las claves de Vault:** se anota en
  `docs/41` (misma familia que F-234/F-243) y en el PDF; se conservan solo los
  dos últimos buenos de cada día, nunca se copian fuera de la laptop, y se
  borran con tu OK cuando el siguiente esté verificado (o se cifran con `age`
  si la herramienta está en la laptop, **por verificar**).
- **Prohibido:** `supabase stop --no-backup` y recrear volúmenes (perderían los
  archivos de Storage; **por verificar** el alcance exacto, se adopta por
  prudencia). Para una Edge Function nueva basta reiniciar `functions serve`,
  y en este encargo no se editan Edge Functions fuera de E2/E11 (§9.4).
- **Semilla:** `db reset` siembra `supabase/seed.sql`; **por verificar** que la
  restauración vacíe esas filas antes de cargar las del respaldo (es el flujo
  diseñado en `docs/08`; el `--probar` lo confirma con los conteos).

### 4.4 E11 (30-oct, 03:30–06:00) y lo que viene después

Mismo ciclo que §4.2 con la rama congelada a las 03:00. Al pasar: tag
`validado/2026-10-30-ci-local`, build servido, base restaurada. **Es la última
corrida completa del encargo** (una por día calendario). Todo commit posterior
a ese tag queda en su rama `feat/*` o `fix/*` **sin fusionar** a la integración
(o fusionado solo si Mateo autoriza la corrida extra del 30-oct por la tarde,
§0). Para probar esas ramas de día: unitarias, ensayos con rollback, pasos
`--solo` baratos y specs sueltas con `e2e-dev.mjs` contra la app servida
(`e2e-dev.mjs` usa el admin de pruebas, `herramientas-claude/e2e-dev.mjs:1-14`).

### 4.5 Ciclo por migración (cómo entra una migración nueva a tu base)

Vale para todo arreglo de E6–E9 y E7a que traiga SQL. Solo el orquestador lo
ejecuta, de a uno:

1. Escribir la migración `202610290NNNNN_<que_cambia>.sql` idempotente y no
   destructiva, con `revoke … from public, anon, authenticated` y `grant`
   exacto, RLS y policies si hay tabla; `docs/02`, `scripts/funciones-publicas.json`
   y la matriz §4b de `verify:schema` en el mismo commit; `npm run check`;
   **commit** (aplicar-lote exige árbol limpio y toma HEAD).
2. Ensayo con rollback sobre tu base: `aplicar-lote.mjs … --desde <última aplicada> --hasta <esta>` sin `--confirmar`,
   y la suite SQL nueva en una sesión aparte, como la CI.
3. Aplicar con `--confirmar` **solo con tu base ya restaurada** (lock) y
   registrar la versión como en §4.2 paso 3.
4. `npm run types:gen` (contra la base local) → commit de `lib/database.types.ts`.
5. Anotar en `ciclo-base-nueva.md` qué migraciones tiene tu base y cuáles
   registradas; la validación completa la da el siguiente ciclo (E11).

**Prefijos reservados** (evita colisiones entre agentes; ya pasó con el plan de
DR40, que proponía `20261028020000`, ocupado por los platos agotados):

| Prefijo | Para |
| --- | --- |
| `20261029010000` | Columnas protegidas de `orders` para todos, incluido el dueño (N2/N3, §5 O12–O13) |
| `20261029020000` | `orders_kpis` y la definición única de «Ventas de hoy» (§5 O16) |
| `20261029030000` | Restos de API: revocar `compliance_obligation_detail` y `request_ip_headers` a `authenticated`; destino de `revert_payment` y del rol `tips_payable` (§10) |
| `20261029040000` | `inventory_production_possible` (§9.1) |
| `20261029050000` | `finance_sales_heatmap` (§9.3) |
| `20261029060000` | Marketing «nada se pierde»: columnas de `marketing_proposals`, `weekly_briefs.data_quality_note`, tabla `ai_run_io` (§9.4) |
| `20261029070000` | `update_marketing_profile`, campos nuevos de `marketing_profile`, tabla `competitor_profiles` (§9.4) |
| `20261029080000` | Medios: video subido y conservación de lo publicado (§9.4) |
| `20261029090000` | «Agotado» en la web pública (F-244, parte web; §8.2) |
| `20261029100000`… | Imprevistos, en orden de llegada, anotados aquí |
| `20261029110000` | Por la API solo cambia el estado de un pedido (A2, D51; F-264, F-265, F-276): ocupa el lugar de `010000`, que queda sin usar (renumeración del 29-oct, plan de arreglos §4) |
| `20261029120000` | `orders_kpis` y `order_net_sale`: «Ventas de hoy» y «Cobrado hoy» (A3, D50; F-260): ocupa el lugar de `020000`, que queda sin usar |
| `20261029130000` | `order_status_guard` v6: la reserva descuenta al empezar en la cocina aunque la receta llegue después (A4, D53; F-255) |
| `20261029140000` | `move_reservation_item` v4: «Pasar platos» lleva el permiso de salud con las alergias (A7; F-272) |

## 5. E3 · Revisión de Órdenes (lo más detallado)

**Método.** Tres revisores Opus de solo lectura, cada uno con una lente, que
**arrancan desde el informe del explorador «órdenes-contabilidad»** (no
redescubren: verifican y amplían): (1) dinero y stock (totales, servicio,
anticipos, mermas); (2) estados y concurrencia (disparadores, PATCH, dos
pantallas); (3) permisos y datos personales (quién puede, bitácora, cédulas).
Un verificador adversario único (Fable) reproduce cada hallazgo en el código
antes de que entre en `docs/41` y rechaza lo no reproducible. El SQL vigente se
lee con `npm run sql:vigente -- <fn>`; las Edge Functions con `git show HEAD:`.
Las comprobaciones «en base» son transacciones que se deshacen sobre tu base
con `set local role authenticated` y `request.jwt.claims`, como las suites, y
**solo después de la puerta del lock**; nunca la suite completa (F-106).

**Dónde van los hallazgos.** Fila en `docs/41` (ID correlativo desde **F-251**:
la última es F-250, verificado; gravedad Alta/Media/Baja, estado, prueba) más
su fila en «Pendientes, por prioridad (B9.5)» (la vigila
`tests/unit/registro-de-fallas.test.ts`); el informe
`docs/dueno/informes/revision-2026-10-29/ordenes.md` con la plantilla del
informe del 25-oct (cómo se revisó, tabla de hallazgos, pruebas corridas,
preguntas) y sus sondas en `revision-2026-10-29/sondas/ordenes-*.sql`.

| # | Qué se verifica | Cómo | Prueba que lo cubre o que se crea |
| --- | --- | --- | --- |
| O1 | Para cada tipo (restaurante, para llevar, domicilio, reserva), `nextKitchen` (`components/admin/order-card/order-card-meta.ts:84-93`) coincide con `order_status_guard` (`20261027110000`), también ante un PATCH a mano con saltos y regresos inválidos (`docs/03`, «Invariantes», nº 17) | Lectura cruzada; ensayo con rollback: PATCH de `status` como personal con `.eq` del estado viejo y sin él | `verificar-decisiones-del-flujo.sql`; sección nueva «saltos inválidos» si falta |
| O2 | Dos pantallas: el PATCH con precondición (`lib/services/order-admin.ts:20-30`) avisa «stale» y no pisa el cambio de la otra | Ensayo con dos sesiones (`scripts/dos-sesiones.mjs`, el del paso `candado`) | Caso nuevo en `verificar-decisiones-del-flujo.sql` o suite propia |
| O3 | Sin captura no hay cocina (inv. 16): transferencia sin comprobante, plazo 2 h / 24 h reserva, `receipt_claim` / `receipt_in_use` (F-85); `cancel_expired_unpaid` (`20261027110000`) nunca anula lo que tiene captura ni lo cobrado | Lectura de `attach_order_receipt` (`20261028010000`) y `cancel_expired_unpaid`; ensayo | `verificar-comprobante-despues.sql` §1–§9, `verificar-pedidos-vencidos.sql`, `verify:schema` §5e |
| O4 | **F-246 y N1:** toda orden del panel nace «preparando» (`lib/order-payload-pure.ts:215-217`, verificado); por eso `cancel_order` responde «La cocina ya empezó» y solo queda `void_order` → `order_void_waste` (`20261016047000`), que da de baja **todo** `stock_consumed` como merma aunque nadie cocinó; ni `docs/03` ni el manual lo dicen | Lectura; ensayo: crear por `create_order` como admin y llamar `cancel_order` | Sección nueva en `verificar-anular.sql`; **decisión del dueño** (PDF, pregunta 1): ventana «deshacer creación» que devuelva stock, o motivo «registrada por error, no se preparó» sin merma; mientras, `docs/03` y `manual/ordenes.md` lo documentan |
| O5 | **F-247:** `append_order_items` solo según `order_items_blocker` (`docs/03`, «La orden del panel va a la cocina y el ticket admite más platos»); concurrencia con «Cobrar» (F-249: `confirm_payment` recibe el total que vio); doble clic (sin clave de idempotencia, límite documentado); el 10 % recalculado por `trg_orders_amounts_guard` | Lectura de `20261028021000`; ensayo con dos sesiones | `verificar-agregar-platos-ticket.sql` (9 secciones), `cobro.spec.ts`, unitarias `agregar-platos-ticket*` |
| O6 | Cancelar (solo «nueva») y anular (desde preparación): motivo y contraseña de quien autoriza, dueño incluido (`lib/services/authorize.ts:103-112`); el stock vuelve o va a merma según el caso | Lectura `cancel_order` (`20261027100000`), `void_order` (`20261027160000`) | `verificar-cancelar.sql`, `verificar-anular.sql`, `verify:schema` §8w |
| O7 | Devolución en dos pasos (P4b): el pedido queda en pausa sin cocina hasta decidir; `refund_requests_expire` a 72 h | Lectura `request_refund` / `decide_refund` (`20261027460000`) | `verificar-cancelar.sql`; sección nueva si la expiración no está probada |
| O8 | Revertir: solo sin factura, en dos pasos (`request_revert` → `decide_refund`); «deshacer» 30 min (`order_can_undo`); **`revert_payment` es un resto** (solo responde `revert_request_required` y conserva EXECUTE para `authenticated`, ningún cliente la llama) | Lectura; `npm run sql:vigente -- revert_payment` | Destino en `20261029030000` (§10); `funciones-publicas.json` |
| O9 | Quitar plato (P6a): deja ≥ 1 unidad, nota de crédito parcial (P6b), F-169, servicio proporcional | Lectura `request_item_removal` (`20261027450000`), `order_remove_item` | `verificar-quitar.sql`, `verificar-quitar-con-rechazada.sql` |
| O10 | Corregir plato y cortesía (P5): cortesía a $0 y sin factura; merma a 5.3.05 | `correct_order_item` (`20261027080000`), `add_courtesy_item` (`20261027240000`) | `verificar-ajustes.sql`, `verificar-perdidas*.sql` |
| O11 | «Volver a la cocina» con motivo y «No retirado» (B6.6); F-93: entregado y cobrado no se devuelve | `reopen_order`, `close_not_picked_up` (`20261027080000`) | `verificar-decisiones-del-flujo.sql`, `cancelar.spec` |
| O12 | **N2 (amplía F-241):** con sesión del dueño, un PATCH cambia `cash_session_id`, `branch_id`, `order_type`, `payment_receipt_url`, `receipt_deadline_at`, `reservation_date` sin guardián (`orders_staff_guard` sale con `is_admin()`, `20261016070000`; columnas de `trg_orders_action_guard`, `20261024035000`; `trg_orders_cash_session` solo en `update of payment_status`, `20261012180000`) | Ensayo con rollback: PATCH de `cash_session_id` de un cobro hacia un turno cerrado y `cash_expected` antes/después | **Arreglo E6a** (`20261029010000`): disparador que bloquee esas columnas para todos salvo vía RPC; suite nueva `verificar-columnas-protegidas.sql`; fila F-nueva Alta |
| O13 | **N3:** el personal con `orders.update_status` o `payments.confirm` puede poner `stock_deferred=false` en una reserva y la cocina la empieza sin descontar insumos (`c_staff_columns` de `orders_staff_guard`; `order_status_guard` rama 4.4) | Ensayo con rollback | Mismo arreglo: sacar `stock_deferred` de `c_staff_columns`; caso en la misma suite |
| O14 | Cobro: forma de pago; consumidor final o datos; tope 50 USD con `sri_invoice_amount` (`20261027450000`); con `module_caja`, el efectivo del personal exige turno y el dueño no; `orders_auto_invoice` inmediata; la reserva se factura al entregar (R4); PayPhone no se ofrece | Lectura `confirm_payment` (vigente en `20261028021000`), `get_charge_rule` (`20261027080000`) | `verificar-reautenticacion-pedidos.sql`, `verificar-servicio-en-mesa.sql`, `verificar-tarjeta-en-linea.sql`, `cobro.spec` |
| O15 | F-245 `billing_buyer_lookup` (`20261028019000`): solo `payments.confirm`, identificación exacta, 60 / 10 min, bitácora con cédula enmascarada, nunca otro negocio ni anonimizados | Lectura; ensayo | `verificar-datos-por-cedula.sql` |
| O16 | **Lo que muestra la pantalla.** Hoy «Ingresos de hoy» = suma de `total` de pedidos pagados desde `todayStart` por `paid_at` (`lib/admin-orders.ts:148-166`, verificado): incluye el 10 % de servicio (que `docs/03` F-136 y `docs/05` no consideran ingreso), por `paid_at` y no por `order_sale_at`, y cortando a las 00:00 (`startOfDay`) mientras la lista corta a las 06:00 (`ORDERS_DAY_CHANGE_HOUR`, `lib/admin-orders-pure.ts:34`). Finanzas define `daily_points.revenue = sum(total − service_charge)` por `order_sale_at`, día calendario de Quito, **sin restar el anticipo** (`20261027600000`, verificado). Además el KPI por REST sale filtrado por RLS (el personal ve su sucursal), mientras `daily_points` es de todo el negocio | Lectura; consulta de lectura en tu base: KPI de hoy frente a `daily_points(hoy, hoy)` | **Arreglo E6a** (`20261029020000`, decisión **D50**): «Ventas de hoy» y «Cobrado hoy» salen de una RPC `orders_kpis()` con guardia `orders.view` que **reutiliza la misma expresión** de `daily_points` (helper SQL compartido; **por verificar** si ya existe) y la misma visibilidad que la lista (`order_visible_without_history` para el personal; todo para el dueño). Invariante nueva en `verificar-finanzas.sql`: para el dueño, `orders_kpis().ventas_hoy = daily_points(hoy).revenue`. Textos `admin.orders.kpi.*` nuevos; unitaria `admin-orders-pure`; e2e `ordenes.spec`. «Sin pagar» y «Activas» siguen contando cualquier fecha (H33, se mantiene) |
| O17 | El personal solo ve su sucursal y sin historial (`order_visible_without_history`, inv. 9), con pedidos de días anteriores | Ensayo con claims de personal | `verificar-ordenes-historial.sql`, `verify:schema` §8z |
| O18 | Enlaces: Stock (`stock_consumed`, `stock_restored_at`), Caja (`cash_expected` con anticipos y 10 %), Contabilidad (`acct_order_target`), Finanzas (`order_sale_at`), Marketing (sin cortesías ni quitados), Bitácora (`order_events`, `audit_log`) | Una venta de tu base seguida de punta a punta con consultas de lectura: mismo monto en caja, libros y Finanzas | `verificar-auditoria-dinero.sql`, `verificar-sembrador-finanzas.sql` §2; la sonda queda en `sondas/ordenes-18-punta-a-punta.sql` |
| O19 | Web pública: precios, stock y forma de pago los decide `create_order` (inv. 1, 2, 8); «Agotado» **solo existe en el panel** (`menu_portions_available`, `PanelOrderPanel.tsx`) | Lectura | `verificar-pedido-guiado.sql`, `verify:schema` §5; la parte web va en E6b (§8.2, `20261029090000`) |
| O20 | Reservas: anticipo (50/100 %) contado una sola vez (inv. 14) en caja, libros, factura y flujo; hasta 20 cuentas; juntar / mover / cancelar; stock el día del evento (4.4); «No llegó» retiene (`acct_reservation_retained_target`); devolución en dos pasos con 48 h provisional; `reservations_closeout_daily` | Lectura `create_reservation` (`20261028010000`), `reservation_apply_advance`, `close_no_show_reservation`; una reserva de tu base seguida | `verificar-reservas.sql` §10–§14, `verificar-anticipo-*.sql`, `reservas-panel.spec` |
| O21 | Caja: conteo ciego y fondo; salidas y retiros (F-137); cerrar exige pedidos cobrados o cancelados; revisa otra persona salvo el dueño; permiso temporal y revocación (F-159); asientos de movimiento y cierre; dos cajas abiertas (F-36) | Lectura `close_cash_session` (`20261027290000`), `cash_close` (`20261027230000`) | `verificar-cajas-y-arbol.sql`, `verificar-caja-*.sql`, `caja.spec` (1 e2e: hueco en `cobertura.md`) |
| O22 | Nueva orden guiada: `PanelOrderPanel` → `create_order` / `create_reservation`; `menu_portions_available` (`20261028020000`); respeta `module_mapa` y `module_clientes`; nunca lleva `customer_id` (inv. 7) | Lectura; e2e existente | `verificar-platos-agotados.sql`, `nueva-orden-guiada.spec`, `verify:schema` §5 |
| O23 | Envíos desde la tarjeta: `dispatch_order`, `mark_driver_paid`, DR22 (el motorizado no resta de la utilidad), `delivery-drivers-daily`, coordenadas borradas a 90 días | Lectura | `verificar-plazo-motorizados.sql`, `verificar-domicilio-cercano.sql`, `envios.spec` |
| O24 | `docs/03` desactualizado: la invariante 10 todavía dice que la reversión va por `revert_payment` con contraseña (desde P4c va en dos pasos); la tabla de «Cancelar y anular (3.5, P4)» dice «llega en P6» para «entregado cobrado»; el párrafo «Pendiente antes de facturar en producción (9.4)» ya no vale (`acct_order_target` aplica F-24); falta la consecuencia de F-246 en cancelar | Lectura | Corrección en el mismo commit de `ordenes.md` |

**Definición de hecho de E3:** las 24 filas marcadas ✓/✗ en `ordenes.md` con
evidencia; cada ✗ con fila en `docs/41`; N2 y N3 reproducidos (o descartados
con prueba); `docs/03` corregido; las preguntas al dueño (N1, «Ventas de hoy»,
«Agregar platos» a la vista o en «Más») en el PDF de preguntas.

## 6. E4 · Contabilidad y nómina (lo más detallado)

Se parte en tres: **E4a** lectura, Excel y las nóminas que ya existen (6 h);
**E4b** parámetros oficiales en línea, un agente de solo lectura aparte con tope
de 3 h; **E4c** los casos nuevos de prueba y el rol general CSV, que son
construcción y van en E7a (§9.2) con sus horas. Informes:
`revision-2026-10-29/contabilidad.md`, `nomina.md`, `excel-del-contador.md`,
`parametros-2026.md`; sondas en `sondas/contabilidad-*.sql`, `sondas/nomina-*.sql`
y la hoja de esperados `sondas/esperados-nomina.csv` (sintéticos, sin datos
personales). Fuente de verdad: `docs/36` (§3 invariantes, §5 asientos, §8
pruebas) y el SQL vigente.

### 6.1 Contabilidad: lista de verificación (E4a)

| # | Qué | Cómo | Prueba |
| --- | --- | --- | --- |
| C1 | Puesta en marcha: `module_contabilidad`, fecha de inicio y asiento de apertura; plan validado; método periódico/perpetuo; **cada rol con hoja activa** (1.1.07 `vat_credit`, 2.1.16, 2.1.17, 5.3.05) | Consulta de lectura en tu base: `ledger_role_accounts`, `acct_overview`. Si el módulo está apagado (E0), la verificación es por SQL en tu base y por pantalla en la base nueva de E2/E11 con el admin de pruebas (`scripts/sembrar-operacion.mjs` siembra operación: **por verificar** si incluye Contabilidad/RRHH); **no se encienden módulos en tu base sin tu OK** | `verificar-contabilidad.sql` §1 |
| C2 | Ventas: IVA de `order_tax_lines` (`20261016120000`), tarifa por fecha (`sri_tax_rate`, `20261012190000`), centavo de redondeo con aviso > 0,05, «Ingresos por entrega», **el 10 % a 2.1.17 y no a venta**; con factura autorizada en producción, de la factura menos NC (F-24) | Lectura `acct_order_target` (`20261027450000`); casos 17,00 / 14,78 / 2,22 | `verificar-contabilidad.sql` §3 |
| C3 | Reservas: anticipo a 2.1.16 el día que se verifica; al consumirse pasa a ventas e IVA; devolución (`acct_reservation_refund_target`, `20261027590000`) y retenido (`…_retained_target` → 4.2.04) | Lectura + una reserva de tu base seguida | `verificar-anticipo-*.sql` |
| C4 | Cobrado y cancelado → Valores por devolver; reembolsado; plato quitado; F-24 | Lectura | §3 y §4 |
| C5 | Caja: entrada, salida (cuenta o «por clasificar»), retiro (efectivo por depositar), devolución, cierre (5.3.03 / 4.2.01); Caja contable = lo contado | Lectura `acct_cash_movement_target`, `acct_cash_close_target` | §7 (−1,50), `verificar-sembrador-contabilidad.sql` |
| C6 | Compras: total a Costo (periódico) / Inventario (perpetuo) contra 2.1.02; **sin IVA aparte, sin proveedor ni RUC** (`purchases` no tiene esas columnas; F-215, contador); **N6**: siempre sucursal principal (`default_branch_id()`, `20261016110000`) | Lectura | §8; N6 queda documentado (una sola sucursal hoy) y como pregunta al desarrollador |
| C7 | Costo de ventas del día (perpetuo, costo promedio); mermas y cortesías a 5.3.05 (R5) | `acct_inventory_day_target` (`20261016050000`) | `verificar-perdidas.sql` |
| C8 | Gasto fijo: devengo el último día del mes con `expense_amount_between`, gemelo de `amountOnDay`; aprobado queda congelado | Lectura `acct_expense_target` (`20261013120000`); comparar los gemelos | unitaria `contabilidad` |
| C9 | Motorizados: 5.3.02 contra 2.1.04 y su pago | `acct_driver_cost_target` | §9 |
| C10 | Nómina (`acct_payroll_target`, `20261013120000`): cuadra al centavo con `employer_cost` (777,27; 681,13; 556,94); **N4**: la provisión 2.1.11 solo se libera en una salida, nunca al gozar vacaciones (gasto doble ≈ bruto/24 al año; el Excel hace lo mismo); **N5**: rol `tips_payable` (2.1.13) obligatorio y sin uso desde F-136; **N7**: multas a 4.2.03 (el Excel usa pasivo); **N10**: un solo 5.2.01 para sueldo, horas y bonos | Lectura; `git grep tips_payable` | §2; N4 y N7 → preguntas al contador; N5 → `20261029030000` (§10) |
| C11 | Salida y utilidades (`acct_termination_target`, `acct_profit_sharing_target`) | Lectura | §2 |
| C12 | Activos: `acct_depreciation_target`, `acct_asset_event_target` (`20261013140000`) | Lectura | `verificar-activos.sql` |
| C13 | Control: cuatro ojos; lo aprobado no cambia ni como `postgres`; generar dos veces = igual; «Simular» no escribe; cierre de mes ordenado, sin borradores ni «por clasificar», numeración sin huecos, `acct_before_close` por tandas (F-79), solo se reabre el último; cierre de año a 3.3 | Lectura `acct_set_period_status` (`20261013110000`), `acct_close_year` (`20261013120000`) | §4, §5, `verificar-sembrador-contabilidad.sql` |
| C14 | El hogar nunca entra; sin datos personales en automáticos; nada por REST | Lectura de policies | §6, `verify:privileges` |
| C15 | Reportes: diario (numerado / provisional), mayor, balance (sumas iguales), estados (A = P + Pat + resultado); CSV «;» y coma decimal (`lib/accounting-reports-pure.ts`); conciliaciones (`acct_reconciliation`, `20261027600000`) con tu base | Consultas de lectura sobre tu base; pantalla solo donde el módulo esté encendido | §10, `contabilidad.spec` |
| C16 | Docs: `docs/36` §5 sin los asientos de anticipos (`reservation_payment`, `reservation_refund`, `reservation_retained`, B11.5), del 2.1.17 (F-136) ni de activos | Lectura | Corrección en el mismo commit de `contabilidad.md` |

### 6.2 Nómina: parámetros oficiales 2026 que se verifican en línea (E4b)

Un agente de solo lectura con WebFetch/WebSearch anota en
`parametros-2026.md` la tabla «Verificado el 29-oct»: **URL, fecha de consulta
y valor**; si difiere del repo, abre fila en `docs/41` y propone la versión
nueva en `legal_parameter_versions` por `platform_param_draft` (solo el
desarrollador; G07). Si la fuente no abre o sirve PDF ilegible, queda **«por
verificar»** con la URL intentada. Prioridad: los que usa toda nómina (P1, P2,
P4, P5, P7, P8, P12, P17); el resto si alcanza. Valores del repo según las
semillas `20261013020000`, `20261013070000`, `20261013080000` y `20261027610000`
(explorador órdenes-contabilidad §3.3).

| # | Parámetro | Repo hoy | Fuente oficial | Qué se prueba |
| --- | --- | --- | --- | --- |
| P1 | SBU 2026 (y si ya hay 2027) | 482, MDT-2025-195, **sin fecha de fin** (N11) | trabajo.gob.ec (acuerdos), Registro Oficial | Mínimo legal, D14, eventual 35 %; tarea: `applies_to` 2026-12-31 y cargar 2027 en diciembre |
| P2 | Aporte personal / patronal / IECE / SECAP | 9,45 / 11,15 / 0,5 / 0,5 (IECE y SECAP **provisionales**) | iess.gob.ec, tasas de aportación; resolución C.D. vigente | Rubros del rol y planilla; asiento 5.2.02 / 5.2.03 |
| P3 | Base de aportación (bonos, viáticos, transporte, alimentación) | regla 22 de `docs/investigacion/gerencia/nomina-2026.md` (PROBABLE) | LSS art. 11; CT art. 95 | `v_gross`; el Excel mete viáticos → pregunta al contador |
| P4 | Fondos de reserva | 8,33 % desde el mes 13, proporcional a días (**provisional**) | CT 196-201; iess.gob.ec | Caso 46,17 del mesero; caso con aniversario a mitad de mes (N-8) |
| P5 | Divisor de la hora | 240 (**provisional**, MDT-2026-087) | MDT | Horas 50 % y 100 % |
| P6 | Jornada parcial 36 h y eficiente 10 h | MDT-2018-0135 (**prov.**), MDT-2026-059 | MDT | F-206: D14 y mínimo proporcionales (N-5) |
| P7 | Tabla IR 2026 y fracción básica | oficial, F-199 (`20261027610000`, con URL del SRI) | sri.gob.ec | Caso 2 000/mes → 816,28 anual → 68,02 |
| P8 | Canasta familiar básica (tope de gastos personales) | 821,80 (INEC ene-2026) | ecuadorencifras.gob.ec; criterio SRI | Rebaja 18 %, caso 3 000 → 23,02 |
| P9 | Gastos personales: 18 %, topes 7/9/11/14/17/20, 100 con discapacidad; cargas (hijos «≤ 21» hoy, `employee_dependents_count`, `20261013030000`) | LRTI y reglamento | sri.gob.ec | `ir_personal_expense_rebate` (`20261013060000`) |
| P10 | Exoneraciones tercera edad / discapacidad (60/70/80/100) | **provisional** (reglamento 2012) | Reglamento de la LOD 2025 | `ir_exemptions` |
| P11 | Recargos 25/50/100/100 y pago del feriado | CT 49, 55, 65 | CT codificado | `classify_interval`, `employee_month_hours` (N-9) |
| P12 | D13 y D14: periodos, fechas límite, regiones | CT 111, 113; MDT-2023-140 | MDT | Acumulados: noviembre; julio Sierra / febrero Costa |
| P13 | Vacaciones 15 días, +1 desde el 6.º año (máx. 15), 1/24, art. 74 | CT 69-76 | CT | `employee_vacation_balance`, `termination_compute` |
| P14 | Maternidad 25 % empleador, enfermedad 3 días al 100 %, paternidad 15, lactancia | 25 y 100 **provisionales** | LSS; IESS; CT 152-155 | `payroll_paid_units` (N-12) |
| P15 | Eventual / ocasional +35 % | **provisional** | CT art. 17 | N-6 |
| P16 | Salida: desahucio 25 %, despido 3 o 1/año hasta 25, ineficaz 12, discapacidad 18, prueba 90 d, aviso 15 d | fracción **provisional** | CT 185-195, 216; LOD 2025 art. 56 | Caso 2.470,25 |
| P17 | Utilidades 10/5, pago 15-abr; salario digno 2026 | 506,99 (2025) | MDT | `profit_sharing_compute` |
| P18 | Feriados 2026 (11) y local de Quito (7-dic); 2027 | **provisionales** | Decretos de traslado | Horas 100 % |
| P19 | Plazos: 103, RDEP, 107, planilla IESS día 15, aviso de entrada 15 d, novedades 3 d, SUT 1 mes, finiquito 15 d, pago o consignación 30 d | 103 y 30 **provisionales** | Calendario SRI 2026; LSS 73; MDT-2025-053 | `compliance_calendar` |
| P20 | Esquema RDEP (XSD 2023) y CSV de Salarios en Línea | Edge `compliance-files` (HEAD) | sri.gob.ec; portal MDT | unitarias `rdep-xml`, `mdt-csv` |
| P21 | IVA 15 % y 8 % feriados; tope consumidor final 50 USD | D.E. 198; RCVRC art. 19 | sri.gob.ec | `tax_rate_periods`, `sri_final_consumer_cap` |
| P22 | 10 % de servicio (Acuerdo 00365/2006): vigencia, reparto, IESS | DUDOSO | MDT; Registro Oficial | 2.1.17; pregunta al contador |
| P23 | Salarios sectoriales 2026 (turismo y alimentación) | DUDOSO, sin tabla | MDT, comisiones sectoriales | El mínimo solo mira el SBU: hallazgo Media si el sectorial es mayor |

### 6.3 Cómo se prueba cada rubro (ejemplos trabajados)

El cálculo vive en `payroll_calculate_slip` (`20261013060000_g12_nomina_mensual.sql`;
fórmulas por rubro en el inventario §3.2). **Regla:** el valor esperado se
calcula **a mano antes** (`sondas/esperados-nomina.csv`, aritmética exacta,
redondeo a centavos por rubro) y después se compara con la función en una
transacción que se deshace sobre tu base con datos sintéticos «PRUEBA · …», o
con las suites en el ciclo. Casos que deben dar exactamente:

| Caso | Datos | Esperado (a mano) | Dónde queda |
| --- | --- | --- | --- |
| N-1 Mesero de libro | 482 + 30,13 supl. + 32,13 extra + 10,04 de recargo nocturno (20 h × 25 %; corregido el 29-oct: no es un bono); mes 13+ | Bruto 554,30; IESS 52,38; D13 46,19; D14 40,17; fondos 46,17; **neto 634,45**; patronal 61,80; IECE 2,77; SECAP 2,77; vac. 23,10; **costo 777,27** | `verificar-rrhh.sql` §4a (existe) |
| N-2 Solo SBU | 482, 30 días, décimos y fondos mensuales | **neto 556,94; costo 681,13** (el Excel da 556,96 / 681,15: fondos 1/12 y sin redondear) | §4a; `excel-del-contador.md` |
| N-3 IR | 2 000/mes sin gastos; con 3 000 de gastos | 816,28 anual → 68,02 mensual; con rebaja → 23,02 | §4b |
| N-4 Liquidación por despido | caso de `docs/25` §5.5 | 2.470,25 | §5–§8 |
| N-5 Parcial 20 h | sueldo 482 × 20/40 = 241; D14 proporcional | D14 = 482 × 0,5 × 30/30 / 12 = 20,08 | **nuevo**, E7a → `verificar-nomina-revision.sql` |
| N-6 Eventual | SBU, 30 días, +35 % | recargo 168,70; bruto 650,70; IESS 61,49 | **nuevo** |
| N-7 Ingreso a mitad de mes | entra el 16: 15 días | sueldo 241; D14 20,08 | **nuevo** (borde del Excel: 31 días) |
| N-8 Fondos proporcionales | aniversario el 11 del mes | 8,33 % × días desde el aniversario / días pagados | **nuevo** |
| N-9 Nocturno y feriado | 4 h nocturnas (25 %), 3 h feriado (100 %) | hora = sueldo / 240 | **nuevo** |
| N-10 Multa > 10 % | reglamento aprobado; multa 60 sobre 482 | tope 48,20 (CT 44) | §4 |
| N-11 Discapacidad / tercera edad | IR con exoneración | 0 hasta el tope | §4b |
| N-12 Novedad IESS | enfermedad 10 días | 20 días pagados + 3 al 100 % (**provisional**) | **nuevo** |

**Flujo:** crear → calcular → revisar (`payroll.review`) → aprobar
(`payroll.approve`, otra persona) → cerrar (`payroll_lock_guard`); la «nómina
vieja» si cambian datos; ajustes solo `bonus | advance | discount | fine |
shortfall | decimos_prior` (`20261013060000`). Se prueba por lectura y con
`rrhh.spec.ts` (6 e2e) en el ciclo. **Antes de aprobar una nómina real:**
confirmar el aviso de la tabla del IR 2026 en el panel (pendiente del dueño,
`docs/10`).

### 6.4 Las nóminas que ya existen en tu base («todas y cada una»)

1. Listar `payroll_runs` de tu base (periodo, estado, cuántos roles; consulta
   de lectura, E0).
2. Por cada rol guardado: recalcular con `payroll_calculate_slip` (firma **por
   verificar**) en una transacción que se deshace y comparar rubro por rubro
   con lo guardado; recalcular a mano los rubros simples (sueldo, IESS, D13,
   D14, fondos, patronal) con las fórmulas del inventario §3.2.
3. Por cada nómina cerrada: cuadrar con su asiento (`acct_payroll_target`) y
   con `employer_cost`, si Contabilidad tiene datos; si el módulo está apagado,
   solo el recálculo.
4. Una tabla por nómina en `nomina.md` (los empleados sembrados se llaman
   «PRUEBA · …»; aun así no se copian nombres: se numeran). Diferencias →
   `docs/41`.

### 6.5 El Excel del contador: cómo se usa sin copiar datos personales

- **Regla:** se lee solo con `python -I` desde `scratchpad/excel-contador/scripts/`
  (fuera de la carpeta del archivo), con `openpyxl`, imprimiendo solo tipos de
  celda, rótulos, constantes y fórmulas; **nunca** filas de personas (13-41,
  85-87). Nada de ahí entra al repo salvo la descripción de estructura en
  `excel-del-contador.md`.
- **Lo ya verificado** (explorador §4): 3 hojas («ROL GRAL.» 92×67, «ASIETO
  CONT.», «COMPROBANTE INDIVIDUAL»); tasas iguales al sistema (9,45; 12,15 =
  11,15 + 0,5 + 0,5; 21,6; SBU 482; divisor 240; ×1,5 y ×2); **no calcula IR,
  nocturno, parcial ni fondos proporcionales**; errores probables a confirmar
  con el contador: viáticos en la base del IESS / D13 / fondos, 21,6 % y 9,45 %
  escritos fijos, borde de 31 días en la columna C, `AP` usa `V>1`, bases
  distintas (vacaciones K+R frente a IESS K+R+S+T+U), columnas AA/AB sin
  rótulo, códigos repetidos (510107, 510109, 1010601), «GASTO…» en los ingresos
  del comprobante, columna de transporte oculta que suma.
- **Uso como contraste:** (1) tabla «concepto → columna del Excel → rubro del
  sistema → cuenta del Excel → cuenta del sistema»; (2) reproducir el asiento
  del Excel con sus **fórmulas** (no con sus montos) y compararlo con
  `acct_payroll_target`; (3) N-2 explica la diferencia de 0,02; (4) lo que el
  sistema no tiene: IESS asumido (N9), viáticos / transporte / alimentación y
  préstamos en cuotas (F-205), rol general descargable (N8), gasto por tipo
  (N10) → preguntas al contador.

### 6.6 Lo descargable para el contador

| Qué | Hoy | Tarea |
| --- | --- | --- |
| Rol general (todas las personas × todos los rubros) | **No existe** (`PayrollSlipsTable.tsx` muestra 6 columnas, sin descarga) | **E7a:** botón «Descargar CSV» en `PayrollRunActions` reutilizando el `CsvButton` existente («;» y coma decimal, como Contabilidad): una fila por persona y una columna por rubro (días, sueldo, recargo eventual, horas 50/100, nocturno, bono, D13, D14, fondos, bruto, IESS 9,45, IR, anticipos, descuentos, multas, faltantes, neto, patronal, IECE, SECAP, provisión de vacaciones, costo). Datos de `payroll_run_detail` (**por verificar** que trae cada rubro; si no, ampliar la RPC con migración). Unitaria `rol-general-csv.test.ts` (gemelo de N-1) y paso en `rrhh.spec`. Pregunta al contador: ¿mismas columnas que su «ROL GRAL.»? ¿XLSX? (pediría dependencia nueva; se propone CSV) |
| Asiento de nómina | CSV del libro diario | Enlace desde Nómina |
| Comprobante individual | `PayslipSheet` imprimible (PDF del navegador) | Nada nuevo |
| Planilla IESS (cuadre) | `compliance_iess_dataset` solo en pantalla | CSV con el mismo botón (E6b, si cabe) |
| RDEP XML, 107, Salarios en Línea, finiquito | Existen | Verificar que abran y descarguen en local (`rrhh.spec`, declaraciones) |

### 6.7 RRHH operativo y Mi ficha (va en `nomina.md`, sección propia)

| # | Qué | Cómo | Prueba |
| --- | --- | --- | --- |
| R1 | Fichas: `save_employee*`; `read_employee_sensitive` solo con `hr.sensitive` y con huella en la bitácora | Lectura | `verificar-rrhh.sql` §2, `verificar-ficha-propia.sql` |
| R2 | Documentos: Edge `employee-documents` (HEAD), bucket privado `employee-documents`, `*_finalize_authorize` | Lectura con `git show HEAD:` | `rrhh.spec` (documentos); sin unitaria propia → `cobertura.md` |
| R3 | Horarios: `classify_interval`, `employee_month_hours`; cruces de medianoche y feriados (`holidays`) | Lectura; N-9 | `verificar-rrhh.sql` §3 |
| R4 | Marcar entrada y salida (`clock_in_out`, `my_clock_status`) | Lectura | `verificar-ficha-propia.sql`; **sin e2e** → `cobertura.md` |
| R5 | `/mi-ficha/rol` (`my_payslips`) y `/mi-ficha/107` (`my_tax_certificates`): solo lo propio | Ensayo con claims de un empleado | `verificar-ficha-propia.sql`, `verificar-ficha-solo-nomina.sql` |
| R6 | Confidencialidad: `accept_confidentiality`, `has_confidentiality` y las puertas `RrhhNotice` / `AccountingNotice` | Lectura | `verify:schema` §8r |
| R7 | Cuenta de ex-personal y conservación | Lectura | `verificar-cuenta-ex-personal.sql`, `verificar-rrhh-conservacion.sql` |
| R8 | Avisos legales: `confirm_legal_notice`, `legal_watch_payroll_alerts` (el aviso de la tabla del IR) | Lectura | `verificar-nomina-revision.sql` |

**Definición de hecho de E4:** C1–C16 y R1–R8 con evidencia; P1–P23 con URL y
fecha o «por verificar»; N-1…N-4 comparados y N-5…N-12 calculados a mano en
`esperados-nomina.csv` (sus suites se escriben en E7a); cada nómina de tu base
recalculada; `excel-del-contador.md` sin datos personales; rol general CSV
construido en E7a o, si no alcanza, diseñado con fila en `docs/41`.

## 7. E5 · Los demás módulos (una lista por módulo) y E5b · el plan de arreglos

Informes en `docs/dueno/informes/revision-2026-10-29/`: `facturacion-sri.md`,
`finanzas.md` (con el Inicio), `gastos-inventario-carta.md`, `activos.md`,
`gerencia.md`, `marketing-ia.md`, `web-publica.md`, `configuracion-datos.md`
(con Automatizaciones), `transversal-seguridad.md`, `cobertura.md`, y el
`README.md` índice con la tabla de hallazgos de todos. Cada ítem: lectura de
código salvo que diga otra cosa; «en app» = pantalla local con tu base solo
donde el módulo esté encendido, si no, SQL en tu base y pantalla en la base
nueva de E2/E11; hallazgos → `docs/41`. Cada informe cierra con la lista de
huecos de prueba que alimenta `cobertura.md`.

### 7.1 Facturación electrónica (SRI) → `facturacion-sri.md`

Numeración y clave de acceso de 49 dígitos (`prepare_invoice`, `20261027450000`);
IVA por línea (F-172 P2; F-139 riesgo aceptado); tarifa por fecha; el 10 % como
propina; reserva con dos formas de pago; reautenticación en cambios del emisor
(S15); firma vence 2027-09-04; entidad de pruebas en producción (S13, dueño);
correo de salida (Integraciones). Pruebas: `verificar-sri*.sql`,
`facturacion*.spec`. Hecho: sin hallazgo nuevo abierto o con fila.

### 7.2 Finanzas e Inicio → `finanzas.md`

- **Tabla única de definiciones** (la misma que O16): ingresos = `total −
  service_charge` por `order_sale_at`; cobrado; el hogar nunca resta. Debe
  verse igual en Inicio (`app/admin/(panel)/page.tsx`: **por verificar** qué
  KPI carga y de dónde), Órdenes, Finanzas → Resumen, Diario y la conciliación
  de Contabilidad.
- `monthlyBurn` **ignora `start_date` y `end_date`** (`lib/finance-pure.ts:18-28`,
  verificado) y mueve «Gasto mensual», la Meta del mes y la Salud financiera
  (`finanzas/page.tsx`); `amountOnDay` sí las respeta → **arreglo E6a** con
  unitaria en `finance-pure.test.ts` (caso con `end_date` pasada y `start_date`
  futura).
- `fetchStockProjection`, `fetchExpenseBreakdown` y `fetchPayrollEstimate` no
  revisan `.error` ni marcan `degraded` (regla C11 de `docs/00`;
  `lib/finance.ts`) → arreglo E6a (Baja, misma rama que `monthlyBurn`).
- Meta = fijos + nómina + stock proyectado × 1,3 / 1,5 (F-207); flujo con
  anticipos; hogar solo del dueño (F-149 / F-150); personal va a su primera
  sección (`panelHome`).
- Pruebas: `verificar-finanzas.sql`, `finanzas-*.test.ts`,
  `finanzas-avanzadas.spec`; Resumen y Diario solo con humo de rutas → hueco.

### 7.3 Gastos, Inventario y Carta → `gastos-inventario-carta.md`

- **Gastos:** frecuencia y día de pago; terminar / anular (R6b-2); rubros
  (F-214); la compra suma stock y anular deja de ser costo (F-51); hogar solo
  dueño; la inserción REST de `expenses` (`lib/services/expenses.ts`) protegida
  por policy → verificar policy y disparador. `verificar-anular.sql`,
  `compras.spec`, `gastos-menu.spec`.
- **Inventario y recetas:** libro de movimientos con costo promedio; ajuste con
  motivo; 5 niveles de alerta y mínimo efectivo; recetas por variante y combo
  (F-133, `recipe_lines_for` es la única fuente); archivar, no borrar; tres
  lugares hablan de qué comprar (Inventario, Marketing → Compras, Contenido →
  `PurchaseList`) → se decide en 5a (§9.1). `verificar-inventario.sql`,
  `verificar-recetas-variantes.sql`, `inventario.spec`; Movimientos sin e2e →
  hueco.
- **Carta:** precio en la base (B12), variantes, combos, «Agrégale»; alérgenos
  de una vez (F-54); IVA por plato; fotos y GLB; traducciones que no pisan las
  manuales; escrituras REST de `menu_items` (`lib/services/menu.ts`) protegidas
  → verificar policies y disparadores. `verificar-menu.sql`, `verify:schema`
  §7d, §8u.

### 7.4 Activos → `activos.md`

Calendario contable y deducible; cierre en orden; bajas e impuesto diferido;
toma física con QR; decisiones del contador (`docs/37` §8). `assets-pure` y
`assets-reports-pure` **sin unitarias** → E6b.

### 7.5 Gerencia → `gerencia.md`

Bitácora por área (F-152); un permiso de una sucursal no abre otra (F-158);
cuenta nueva del personal (temporal, MFA, bloqueo); oficios de autoridad (DR40,
F-239 pendientes); historial sin datos de contacto. Bitácora sin e2e propia →
hueco.

### 7.6 Marketing e IA → `marketing-ia.md`

Verificación de los hechos del §9.4 (qué recibe la IA, qué se guarda, qué se
pierde, conservación, inconsistencia `order_items` frente a `order_items_sold`
en `ai_week_input` → fila `docs/41` Baja); enlace roto en Marketing → Compras
(dice Configuración → Marketing; viven en Configuración → IA) → E6b;
`docs/16` viejo (`business_profiles`, `thumbnail_url`, Haiku) → corrección.

### 7.7 Web pública → `web-publica.md` (faltaba en el borrador)

| # | Qué | Cómo | Prueba |
| --- | --- | --- | --- |
| W1 | Precios, stock y forma de pago los decide `create_order` (inv. 1, 2, 8); nadie inserta por la API | Lectura; `verify:schema` §2, §5 | `verificar-pedido-guiado.sql` |
| W2 | Los términos se aceptan una vez por teléfono (B6.2); `consent_version` comparada con `app_settings.privacy_version` (consulta de lectura en tu base: ¿es `2026-10-09`, igual que `lib/legal.ts:24`?) | Lectura | `pedido-guiado.spec`, unitaria `legal-consent-pure` |
| W3 | Alergias por plato solo con el permiso de salud (inv. 15); `DishAllergies.tsx` y `StepReview.tsx` usan la constante de 90 días y no el valor de Configuración → Datos | Lectura | `verificar-alergias-cuenta.sql`; arreglo E6b |
| W4 | Domicilio: local abierto más cercano y tarifa por tramos (`delivery_zone_for`, `delivery_fee_quote`); `module_mapa` apagado → el paso no se ofrece | Lectura | `verificar-domicilio-cercano.sql`, `mapa.spec`, `tarifa-envio.spec` |
| W5 | Seguimiento 30 días (`track_orders_v2`), sonidos, push apagado (`get_push_config`) | Lectura | `verify:schema` §3; `seguimiento.spec` |
| W6 | Mis pedidos: `export_my_data`, `delete_my_account`, alergias de la cuenta, URL firmada del RIDE/XML; `InvoiceDownload` (pública) importa `lib/services/sri.ts` (módulo del panel) → separar `invoiceFileUrl` en E8a | Lectura | `verificar-borrar-mi-cuenta.sql`, `cuenta.spec` |
| W7 | Registro y login: `handle_new_user`, `ensure_my_profile` (F-238 / F-242: un perfil con correo ajeno ya no se puede crear por la API) | Lectura; `20261028016000` | `verificar-registro-con-perfil.sql`, `login-unico.spec` |
| W8 | Páginas legales: `LegalDocument`, datos del responsable desde la base (DR43), lo que falta se omite | Lectura | unitaria `legal-textos` (en E10) |
| W9 | «Agotado» en la web **no existe** (F-244, parte web) | — | E6b (`20261029090000`), §8.2 |
| W10 | CSP: `font-src` bloqueando `fonts.gstatic.com` en `/login` y `/admin/ordenes` (`herramientas-claude/logs/app-local.log`, 28-oct 16:08Z) | Causa **por verificar** (CSP frente a una fuente que carga una librería) | `csp.spec`; arreglo o nota en E9 |
| W11 | Presupuesto de JS público 265 kB | Medida de E2 | `rendimiento.spec` |
| W12 | Ningún texto fijo en componentes públicos; 7 idiomas con «prevalece el español» | `npm run i18n:check` (en `check`) | unitarias `i18n`, `mensajes-*` |

### 7.8 Configuración, Datos personales y Automatizaciones → `configuracion-datos.md`

- Cada valor con rango que la base valida (`validate_app_setting`), texto de
  ayuda claro y grupo correcto (14 pestañas, `lib/config-sections.ts`).
- Datos personales: 90 días contacto / 7 años factura; dos pantallas para el
  mismo tema (`/admin/datos` y Configuración → Datos) → decidir si se unen o se
  explican (pregunta); 90/7/7 copiados en `configuracion/datos/page.tsx` → E6b;
  cédulas sin cifrar (riesgo aceptado; DR40 pendiente).
- Clientes frecuentes: `module_clientes` «encendido» según `docs/10` sin la
  política v2 (`docs/32`) → pregunta (apagar o publicar v2).
- **Automatizaciones (faltaba):** tabla de las 21 tareas de pg_cron (nombre,
  horario, función que llama, última corrida en `cron.job_run_details` por
  consulta de lectura en tu base, y si Config → Automatizaciones la lista con
  `list_automations`); `set_automation` pide reautenticación fuerte
  (`verificar-automatizaciones.sql`); las que llaman Edge Functions con pg_net
  (`sri-dispatch`, `ai-weekly`, `sources-weekly`, `translation-dispatch`,
  `compliance-daily`, `receipt-cleanup-daily`, `payphone-reverse`) usan el token
  de Vault (`jobs_token_ok`, HEAD) → lectura con `git show HEAD:`.

### 7.9 Plataforma y transversal → `transversal-seguridad.md`

`/admin/plataforma` solo `is_platform_admin`; **sin e2e** y fuera de
`rutas-panel.spec.ts` → humo en E6b. Layout del panel (sesión, rol, MFA aal2),
`proxy.ts` (CSP con nonce), `/api/health`, `/api/csp-report`. El resto en §11.

### 7.10 `cobertura.md` (faltaba): los huecos de prueba y su destino

| Hueco (inventario §3) | Prioridad | Destino |
| --- | --- | --- |
| `/admin/plataforma` sin e2e ni humo | Media | E6b: ruta en `rutas-panel.spec` |
| Mi ficha (marcar entrada / salida, rol, 107) sin e2e | Media | CP nuevo en `docs/43`; fila `docs/41` |
| Contabilidad UI: generar, clasificar, roles, cerrar mes y año solo en SQL | Media | CP pendiente; `contabilidad.spec` crece cuando haya ciclo |
| Caja UI: aprobaciones, permisos temporales, alertas, anulaciones | Media | CP pendiente |
| `assets-pure`, `assets-reports-pure` sin unitarias | Baja | E6b |
| `stockProjection` sin unitaria propia | — | La reemplaza la suite de 5a (§9.1) |
| Inventario → Movimientos sin e2e | Baja | CP pendiente |
| Gerencia → Bitácora sin e2e propia | Baja | CP pendiente |
| `payroll-pure`, `rrhh-pure`, `annual-pure` sin unitarias | Baja | E6b: `payroll-pure` (la que formatea el rol) |
| `refund-pure`, `audit-actions-pure` sin unitarias | Baja | E6b: `refund-pure` |
| Edge `asset-documents`, `authority-requests` sin unitaria propia | Baja | CP pendiente (no se tocan Edge Functions fuera de E2/E11) |
| «Agotado» en la web | Media | E6b con su e2e |

### 7.11 E5b · `plan-de-arreglos.md` (14:30–15:30, Fable)

Entre la revisión y el primer arreglo, como pide el punto 8 de la orden. Por
arreglo: hallazgo (fila `docs/41`), diseño (qué cambia y por qué así, con la
práctica de `docs/00` que aplica), archivos, migración (prefijo reservado),
prueba, riesgo, horas, y si va en E6a (obligatorio), E7a (antes del
congelamiento) o E6b/E7b/E7c (pendiente de ciclo). El verificador adversario lo
revisa antes de la primera rama de E6. Es también el lugar del diseño de
`lib/services/rpc.ts` (§10) y de todo lo de Marketing que no se construye (§9.4).

## 8. E6 · Los arreglos

Cada arreglo: rama corta desde `integracion/2026-10-29`, migración idempotente
si toca la base (§4.5), prueba (SQL / unitaria / e2e), docs en el mismo commit,
fila de `docs/41` cerrada o mitigada, `npm run check` verde antes de fusionar
con `--no-ff`. Los arreglos chicos de docs y constantes se agrupan en **una**
rama para pagar un solo `check`. Primera rama de E6a: corregir al menos dos de
los cinco avisos de ESLint (`plataforma/page.tsx`, `ThemeToggle.tsx`,
`PurchaseForm.tsx`, `GuestOrdersView.tsx`, `WelcomeNotice.tsx`, según el
explorador de calidad) para abrir margen sin subir el tope de `--max-warnings=5`
(`package.json`, verificado).

### 8.1 E6a · Obligatorios (15:30–21:30, 6 h; entran a E11)

| Arreglo | Hallazgo | Diseño | Prueba | Horas |
| --- | --- | --- | --- | ---: |
| Margen de ESLint | Tope lleno (5/5) | Arreglar ≥ 2 avisos de react-hooks | `npm run check` | 0,5 |
| Columnas protegidas de `orders` (N2, N3; `20261029010000`) | O12, O13 | Disparador `before update` que rechace cambios directos a `cash_session_id`, `branch_id`, `order_type`, `payment_receipt_url`, `receipt_deadline_at`, `reservation_date`, `stock_deferred` salvo desde las RPC (misma técnica que `orders_action_guard`, **por verificar** cómo distingue la vía RPC); `stock_deferred` fuera de `c_staff_columns` | `verificar-columnas-protegidas.sql` (PATCH del dueño y del personal, antes/después de `cash_expected`) | 2,0 |
| «Ventas de hoy» (D50; `20261029020000`) | O16 | RPC `orders_kpis()` con la expresión de `daily_points` y la visibilidad de la lista; `loadOrdersKpis` la llama; textos nuevos | Invariante en `verificar-finanzas.sql`; unitaria `admin-orders-pure`; `ordenes.spec` | 1,5 |
| `monthlyBurn` con fechas + `degraded` en Finanzas | §7.2 | `monthlyBurn(list, day)` respeta `start_date`/`end_date` (reutiliza `amountOnDay`); los tres cargadores revisan `.error` y marcan `degraded` | `finance-pure.test.ts`, `finanzas-lib.test.ts` | 1,0 |
| Restos de API (`20261029030000`) | O8, C10 (N5), inventario §5 | Revocar `compliance_obligation_detail` y `request_ip_headers` a `authenticated`; `revert_payment`: revocar a `authenticated` (se conserva para `verificar-reautenticacion-pedidos.sql` si la suite la llama, **por verificar**); `tips_payable`: quitarlo de los roles obligatorios de `acct_generate_core` o apuntarlo a 2.1.17 (decisión en `plan-de-arreglos.md`) | `verify:privileges`, `funciones-publicas.json`, `verificar-contabilidad.sql` §1 | 1,0 |

### 8.2 E6b · «Si cabe» (30-oct 16:00–19:00; rama pendiente de ciclo)

- **«Agotado» en la web pública (F-244, parte web; `20261029090000`), 2 h:**
  función para `anon` que solo responda sí/no por plato (sin cantidades, sin
  caché, con el mismo criterio de `menu_portions_available`), insignia en
  `StepMenu` / `DishSheet`, caso en `verificar-platos-agotados.sql`, e2e en
  `pedido-guiado.spec`, entrada en `funciones-publicas.json` (anon pasa de 19 a
  20 funciones: se anota en `docs/00` S-tabla y en el PDF).
- Constantes: `DAY_MS` en un solo módulo (6 definiciones); tope 50 de
  consumidor final desde la base en `IssuerForm.tsx`; 90/7/7 de
  `configuracion/datos/page.tsx` desde el SQL; `CONTACT_RETENTION_DAYS` en
  `DishAllergies` / `StepReview` desde Configuración; enlace roto de Marketing
  → Compras; comentario viejo de `lib/menu-catalog.ts`.
- Pruebas que faltan y son baratas: humo de `/admin/plataforma` en
  `rutas-panel.spec`; unitarias `assets-pure`, `assets-reports-pure`,
  `refund-pure`, `payroll-pure`.
- CSV de la planilla IESS (§6.6) si sobra tiempo.

## 9. E7 · Los pedidos concretos (diseño y alcance)

**Lista común de entregables de esquema** (vale para 9.1, 9.3 y 9.4; es lo que
CLAUDE.md exige): migración idempotente con prefijo reservado; toda tabla nueva
con RLS y policies explícitas; toda función `security definer` con
`search_path` fijo, validación antes de castear, `revoke … from public, anon,
authenticated` y `grant` solo a quien la usa; toda vista revocada y con solo
`select`; `docs/02` en el mismo commit; `scripts/funciones-publicas.json`;
matriz §4b de `verify:schema`; suite SQL propia en `suite.json`; `npm run
types:gen`; textos `admin.*` en `es` y `en`; página del manual con la marca
«captura pendiente»; componentes nuevos con carga diferida (`lazy-modals` /
`next/dynamic`) por el tope de JS (§4.3).

### 9.1 (5a) «Con el stock actual podrías generar…» → Inventario, pestaña «Producción posible»; Finanzas conserva una tarjeta

**Decisión y por qué (verificado).** `stockProjection`
(`lib/finance-totals-pure.ts`) calcula cada plato **como si todo el stock fuera
solo para él** y suma; con insumos compartidos (la semilla reparte
`BURGER_BASE` entre 7 o más hamburguesas, `lib/demo/recipes.ts`) el «potencial»
sale varias veces inflado; la propia prueba espera 25 cuando lo posible es 20
(`tests/unit/finanzas-lib.test.ts:239-262`, verificado). Además: precio
promedio de variantes **con IVA** frente a receta base; no filtra `is_active`
ni `archived_at`; ignora recetas por variante y combo; `monthlyBurn` sin fechas;
cobertura sin nómina (F-212) y mezclando el hogar (ETI-07, DR34); al personal
le muestra «Gasto mensual hogar» en 0; sin `.error`; corta en 15 filas sin
avisar. Es un dato de **operación de cocina** (qué alcanza con lo que hay): su
lugar es Inventario, junto a «Objetivos y recetas» y a las alertas de compra,
con `inventory.view`; la cobertura contra gastos sí es financiera y se queda en
Finanzas como tarjeta. Se registra como **D48** en `docs/09`.

**Mínimo de E7a (3,5 h):**
- **SQL** `inventory_production_possible(p_weeks int default 8)`
  (`20261029040000`): guardia `inventory.view` con el patrón de
  `inventory_valuation` (**por verificar**); **una sola fuente de recetas:
  `recipe_lines_for`**. Devuelve por plato activo y no archivado:
  `possible_alone` (porciones si solo se preparara ese plato),
  `unit_price_net` (sin IVA, con `sri_tax_rate`), y una cifra **alcanzable**:
  el mayor `k` tal que `k ×` consumo por porción de la mezcla de ventas de las
  últimas N semanas (`order_items_sold`) ≤ stock de cada insumo;
  `first_to_run_out`; `days_covered` coherente con `inventory_coverage_rows`.
  Respuesta `{ok, data, sample}`.
- **Suite** `verificar-produccion-posible.sql`: el caso de la prueba actual
  (i1 = 10, i2 = 3; Rack 2 + 1, Hamburguesa 4): `possible_alone` 3 y 2,
  alcanzable con la mezcla ≤ 20 en venta y nunca la suma de máximos; plato
  archivado fuera; plato con receta por variante dentro; permiso (personal sin
  `inventory.view` → `{ok:false}`).
- **Pantalla** `/admin/inventario/produccion` con `buildSectionTabs`
  (`lib/section-tabs-pure.ts`, como `FinanzasNav.tsx`): tabla completa, nota
  «las porciones por plato no se suman: comparten insumos», totales
  alcanzables sin IVA, enlace a Marketing → Compras. Textos
  `admin.inventory.production.*`. E2e en `inventario.spec` (la pestaña abre y
  muestra la nota).
- **Cambio de prueba** `finanzas-lib.test.ts` (el 25) **solo** citando D48 en el
  commit (regla «las pruebas no se ajustan»).

**Después (E7b o pendiente):** Finanzas → Resumen reemplaza `StockSection` por
una tarjeta «Producción posible: $X sin IVA · cobertura = X / (fijos vigentes
del mes + nómina estimada)» con enlace; el hogar en línea aparte **solo para el
dueño** (`access.admin`). Docs: `docs/04` («proyección del stock»), `docs/05`
(no es «valor del inventario parado»), `docs/38`, manual `inventario.md` y
`finanzas.md`.

### 9.2 Rol general CSV para el contador (E7a, 2 h)

Como en §6.6. Datos de `payroll_run_detail` (**por verificar**); si falta un
rubro, migración `20261029100000` (primer imprevisto) que amplíe la RPC.
Unitaria `rol-general-csv.test.ts` con el caso N-1; paso en `rrhh.spec`
(descarga). Texto `admin.rrhh.payroll.csv.*`.

### 9.3 (5b) Mapa de calor en Finanzas: pestaña «Cuándo vendo» (E7b, 3 h; rama pendiente)

- **Por qué una RPC nueva:** `mkt_sales_heatmap` exige `is_admin()`
  (`20261016080000`), cuenta unidades y pedidos por `created_at`. Finanzas usa
  `total − service_charge` por `order_sale_at` (`daily_points`,
  `20261027600000`, verificado). **Métrica por defecto:** ventas por hora de
  venta, igual que el Resumen y el Diario (F-211 unificó todas las pantallas
  en `order_sale_at`); «cobrado por hora de cobro» queda como pregunta.
- **SQL** `finance_sales_heatmap(p_from text, p_to text, p_filters jsonb default '{}')`
  (`20261029050000`): misma guardia que `finance_pnl`; celdas día de la semana
  (Quito) × hora con `revenue`, `orders`, `avg_ticket` y `weeks` (cuántas veces
  cae ese día en el rango); filtros `branch_id`, `order_type`, `channel`; eje
  acotado con `business_hours`; 8 semanas por defecto. **Invariante** en
  `verificar-finanzas.sql`: suma de celdas = suma de `daily_points.revenue` del
  rango; personal sin `finance.view` → `{ok:false}`.
- **Componente:** `HeatGrid` compartido extraído de
  `components/admin/marketing/Heatmap.tsx` (leyenda, tabla accesible con `th
  scope`, valor visible al enfocar, `overflow-x-auto`, tokens `--ojo-*` con
  `color-mix`); Marketing lo adopta conservando `data-testid="heatmap"`
  (`marketing.spec.ts`). Vista secundaria «calendario del mes» con
  `fetchDailyPointsResult` y el `DayDetailModal` existente, si cabe.
- **Pestaña:** `FINANCE_TABS` (`lib/finance-advanced-pure.ts:12-23`, verificado)
  gana `{ key: "heatmap", slug: "cuando-vendo" }` antes del hogar; **cambia la
  prueba** `roles-y-permisos.test.ts` (10/9 → 11/10) solo citando **D49**.
- **Pruebas:** SQL (invariante + permiso), unitaria del armado de la cuadrícula,
  e2e `finanzas-calor.spec.ts`. Textos `admin.finance.heatmap.*`. Docs:
  `docs/05`, `docs/38`, `docs/17`, manual.

### 9.4 (5c) Marketing: competencia, nicho, IA visible, video, red social, informes (E7c, 5 h; rama pendiente)

**Hechos verificados por el explorador marketing-finanzas:** Claude recibe solo
texto (`lib/ai/payload.ts`); Gemini recibe la foto del plato del bucket
(`lib/ai/gemini.ts`); el panel muestra solo la miniatura (`MediaTile.tsx`);
`ProposalMediaItem` no guarda prompt ni foto de entrada; el esquema obliga a la
IA a escribir `pillar`, `cta`, `business_reason`, `success_metric`
(`lib/ai/schemas.ts`) **y no se guardan** (`lib/ai/proposal-rows.ts`);
`ai_runs` no guarda lo enviado ni la respuesta; `Proposal` y
`marketing_proposals` **sin campo de red**; `competitors` solo nombre, usuario
y red; **sin búsqueda web** en ningún lado; `marketing_profile` **sin
pantalla** (si está vacía la IA recibe la plantilla con corchetes de
`ai/business-profile.md`); `ai_request_media` rechaza video (`20261026040000`);
la limpieza borra **todo** a los 90 días, también lo publicado
(`ai_media_to_remove`); `ai_week_input` suma `order_items` completos.

**Regla de este encargo:** las Edge Functions (`ai-weekly`, `ai-media`) y
`lib/ai` espejado en `supabase/functions/_shared/ai` **no se editan** fuera de
las ventanas E2/E11 (editar `supabase/functions` reinicia el watcher y corta
los envíos al SRI de pruebas; si el espejo tiene prueba automática es **por
verificar**). Por eso en E7c se construye **solo SQL + UI**, y lo que necesita
la Edge Function queda diseñado en `marketing-ia.md` con fila en `docs/41`,
para ejecutarlo cuando Mateo confirme que terminó las pruebas del SRI
(Q-B3.3) o dentro de una ventana de ciclo con el `serve` parado.

**Se construye (SQL + UI, sin claves):**
1. **Nada se pierde (B8.2 de verdad), parte de esquema** (`20261029060000`):
   columnas `pillar`, `cta`, `business_reason`, `success_metric`, `platforms
   text[]` en `marketing_proposals`; `data_quality_note` en `weekly_briefs`;
   tabla `ai_run_io` (run_id, payload_json, response_json, created_at,
   expires_at) con RLS solo dueño y escritura solo `service_role`, sin datos
   personales (reutiliza la guardia `lib/ai/privacy.ts`), conservación propia
   (propuesta 180 días: pregunta). La escritura desde la Edge Function queda
   diseñada (regla de arriba). Pantalla «Qué se envió / qué volvió» en
   `ProposalHistory` leyendo `ai_run_io` (vacía hasta que la Edge escriba) y
   los patrones de `weekly_briefs.evidence` (hoy guardados y no mostrados); en
   `MediaTile`, la foto de entrada junto a la salida, el prompt, el modelo y el
   costo (ya existen en `proposal_media`).
2. **Perfil de marca con pantalla** (`20261029070000`): `update_marketing_profile`
   (definer, dueño, reautenticación fuerte como `set_module_switch`) y
   formulario en Configuración → Marketing para voz, público, pilares,
   never_say, metas, **nicho, redes activas, platos insignia**; corrige
   `ai/business-profile.md` (hoy dice que el perfil vive en `business_profiles`).
3. **Competencia directa y nicho sin IA** (misma migración): tabla
   `competitor_profiles` (competitor_id, sector, tipo de cocina, rango de
   precios, platos destacados, apps de domicilio, rating y fuente, fecha) con
   RLS dueño; formulario en Marketing → Competencia; Facebook se agrega a las
   plataformas si el dueño lo usa (pregunta). Su resumen en el payload semanal
   queda diseñado (toca `lib/ai/payload.ts`, espejado).
4. **Video a 0 USD** (`20261029080000`): botón «Subir el video hecho» (MP4 ≤ 50
   MB; `kind='video'` ya existe en el bucket) con `ai_request_media` aceptando
   `kind='video'` solo en modo «subido»; «Copiar prompt» se mantiene; la API de
   Gemini (B8.7) sigue apagada hasta clave y prepago. **Conservación:** lo
   publicado y los videos no se borran a los 90 días (propuesta 365 días:
   pregunta) → cambio en `ai_media_to_remove`.
5. **Informes imprimibles** (sin dependencias): rutas
   `/admin/marketing/contenido/imprimir?semana=` y `…/competencia/imprimir` con
   `PrintButton` (`components/admin/PrintButton.tsx`) y `@media print`, como
   RRHH y Contabilidad; incluyen patrones, propuestas, red, formato, imágenes.
6. **Pruebas:** `verificar-ia-io.sql` (RLS, conservación, sin datos personales),
   unitarias `ia-*` nuevas, `contenido-medios.spec` ampliada (subir video
   simulado), `marketing.spec` (perfil). Docs: `docs/16` (§2, §7, §10, §11
   viejos), manual `marketing.md`.

**Diseñado, no construido (necesita a Mateo o claves):** «estudio» de
competencia y nicho con búsqueda web de Claude (`web_search_20260209` en Opus
5.5 según el skill `claude-api`; cambia **DR24**; precio por búsqueda **por
confirmar** en la página oficial; el adaptador `lib/ai/anthropic.ts` no maneja
`pause_turn`; tope propio en `ai_reserve`); red social en el guion (ajustar la
skill exige correr la evaluación de `docs/16` §9 con clave real); video por API;
corridas reales de IA y recolección real (claves en Configuración → IA e
Integraciones; **por verificar** si están cargadas en tu base local; si
`admin_mfa_required` está encendido, `npm run ai:week -- --local` no pasa
`is_admin`, por eso se usa el botón del panel).

## 10. E8 · Buenas prácticas, arquitectura y limpieza

**Método.** (1) `npm run check` como línea base (E1); (2) `npx knip --production`
(no corrido aún; `knip.json` toma las pruebas como punto de entrada y por eso no
ve lo que solo ellas usan; **por verificar** su salida); (3) la lista de exports
que solo usan las pruebas (`scratchpad/calidad/scripts/exports_only_tests.py`,
contrastada con `git grep HEAD -- supabase/functions` y `scripts`); (4)
`docs/00` fila por fila contra el código; (5) un revisor `simplify` /
`code-review` sobre cada rama corta antes de fusionar.

**E8a (29-oct 22:00 – 30-oct 02:00; entra a E11), documentación y limpieza sin
tocar código caliente:**
- **`docs/00` al día:** C1 ✅ (la lista de excepciones está vacía); §2 (existe
  `/api/health` y el cliente aislado `lib/services/isolated-auth.ts`); S10 (Next
  16.4.3); S13 (ya corrió); D1 (DR43: los datos del responsable salen de la
  base); D7 (también `app_settings.privacy_version` y `legal.changelog.*`); C9
  (celda contradictoria); §1 lenguajes (hay `.py`, `.mjs`, Groovy, PowerShell);
  historial ordenado con las filas del 27/28-oct. También `docs/10` «Bloqueantes»
  nº 4 (ya falso) y su largo (735 líneas frente a la promesa de < 300: mover el
  detalle de lo publicado a `docs/historial/`, B3.10), `docs/README` «Estado en
  una línea», `README.md` raíz (`OrderFlow`, `ItemPicker` no existen),
  `CHANGELOG.md` (sin entradas desde el 24-oct), `docs/23` y `docs/28`
  (`OrderFlow`, `CheckoutSheet`), `docs/30` §6.1 proveedores (faltan Anthropic,
  Google, PayPhone, correo, OpenFreeMap, Hugging Face, push), `docs/05`
  (`startOfWeek` ya no tiene código muerto), `docs/04`, `docs/36` §5, `docs/16`.
- **Código muerto (candidatos verificados por el explorador de calidad):**
  `lib/demo/{plan,orders,baskets,calendar,expenses,people,payments}.ts` (1 343
  líneas; solo `tests/unit/demo-plan.test.ts` y dos constantes; `people.ts`
  genera cédulas sintéticas válidas, motivo de F-20) → borrar con su prueba,
  moviendo `DEMO_CLIENT_REF_PREFIX` a `lib/demo/rng.ts`; **se quedan**
  `recipes.ts` (lo usa `scripts/sembrar-operacion.mjs`), `locations.ts`
  (`verificar-esquema.mjs`) y `rng.ts`. `supabase/borradores/` (la migración es
  idéntica byte a byte a la aplicada; más `b115r_migracion.py` y `vigente.py`;
  verificada la carpeta). Exports solo de pruebas: `detailsError`,
  `cartCountOf`, `adminDetailsError`, `checkoutFormError`, `getCart`,
  `quoteForDistance`, `isValidBusinessHour`, `belowQuery`, `toExplorerParams`,
  `EMPTY_HISTORY_FILTERS`, `OrderEvent`. Los gemelos documentados
  (`invoiceAmounts`, `isValidAccessKey`, fórmulas de `legal-watch-*`): `docs/43`
  solo nombra como oráculo a `lib/csp.ts` (verificado), así que **van a
  `tests/`** salvo que `docs/43` se actualice para nombrarlos (decisión en
  `plan-de-arreglos.md`). `InvoiceDownload` deja de importar
  `lib/services/sri.ts`: `invoiceFileUrl` a un módulo propio (W6).
- **Pequeños (C3, C8):** tres `CsvButton` → uno en `components/admin/CsvButton.tsx`
  (lo necesita 9.2); `DAY_MS`; comentario viejo de `lib/menu-catalog.ts`.
- **Archivos fuera del repo o ignorados:** nunca se borran bitácoras,
  evidencia, `humo-prod-*.mjs`, `respaldos-local/`, `logs/`, `ventanas/`,
  `sri-pruebas/`, `tesis/`, `capturas/`, `aplicar-lote.mjs`, `functions-*.env`,
  `avast-root.pem`. Los 60 `.log` de `herramientas-claude/` (15–27 oct), los
  volcados y mutantes del 15-oct, `docs10-completo.md`,
  `plan-de-cierre-2026-10-23.md` (copia vieja), `bloque3-diseno.md`,
  `aplicar-uno.js`, `consultar-prod.js`, `adaptar-priv-prod.py` y `Doc1.docx`
  de la raíz del repo (idéntico al del escritorio): **no se borran; se mueven a
  `herramientas-claude/archivo/2026-10-29/`** con un `README.md` que diga qué
  era cada cosa, y el PDF pregunta qué se borra de verdad. `aplicar-uno.js` se
  arregla (F-237) o se archiva.
- **Registro de lo borrado:** cada eliminación del repo va en su commit
  (Conventional Commits, cuerpo con el porqué), en `CHANGELOG.md`, en
  `revision-2026-10-29/limpieza.md` (qué, dónde estaba, por qué, dónde queda la
  copia: tag / bundle / `archivo/`) y en la bitácora. El tag y el bundle de E1
  cubren el repo; para lo externo, la carpeta `archivo/`.

**E8b (30-oct 16:00–18:00): la capa de servicios.** Deuda verificada por el
explorador de calidad: `ServiceResult` definido 5 veces (`content.ts`,
`delivery.ts`, `inventory.ts`, `loyalty.ts`, `settings.ts`), un `call()` privado
copiado en 13 servicios, 23 `as never` y 15 `fn as "<nombre>"` que apagan los
tipos generados de las RPC. **Diseño** (en `plan-de-arreglos.md`): un solo
`lib/services/rpc.ts` con `callRpc<F extends keyof Functions>` tipado contra
`lib/database.types.ts`, `ServiceResult` y `failureMessage` (hoy en
`settings.ts`, de donde medio panel lo importa); unitaria `rpc.test.ts`. **Se
construye solo si lo prueba un ciclo completo**: toca medio panel y no entra a
`integracion/2026-10-29` sin `ci:local`; si Mateo no autoriza la corrida extra
del 30-oct, queda en `refactor/servicios-rpc` para el ciclo del 31-oct.

## 11. E9 · Seguridad (30-oct 00:00–02:30; entra a E11)

Estado verificado por el explorador de calidad: 152 tablas de `public` con RLS
(lectura estática), ≈ 730 `security definer` con `search_path`, 3 vistas
revocadas, buckets sensibles privados, CSP con nonce y `strict-dynamic`, 19
funciones para `anon` (20 si entra F-244 web). Tareas:

1. **Puerta automática de RLS** en `scripts/verificar-privilegios.mjs`: consulta a
   `pg_class` de `public` con `relrowsecurity = false` → falla; entra al paso
   `privilegios` de `ci:local`. Hoy solo lo mide `scripts/medir-calidad.mjs`.
2. **Escáner de secretos** (`scripts/escanear-secretos.mjs`): sumar
   `AGE-SECRET-KEY-`, `AIza`, `ghp_` / `github_pat_`, `re_[A-Za-z0-9]{20,}` y RUC
   junto a «RUC» de personas; unitaria con cadenas sintéticas.
3. **Guardia del build servido:** `app-local.mjs servir-build` se niega si falta
   `.next/ci-local.json` (`BUILD_MARKER`, verificado) para que nunca se sirva un
   `next build` hecho con `.env.local`; `docs/08` lo documenta.
4. **N2 / N3:** ya en E6a (§8.1).
5. **Policies con `execute format`** (`accounting_module_enabled`,
   `compliance_modules_enabled`) y las migraciones de la rama
   (`20261028010000`–`021000`) con sus `revoke` / `grant`: lo confirma
   `verify:privileges` en E2; se anota el resultado.
6. **Edge Functions** solo por `git show HEAD:`: `verify_jwt = false` en 12 con
   validación interna (`jobs_token_ok`, `authorize()` de
   `_shared/edge-admin.ts`); `sri-invoices/index.ts` (813 líneas) candidata a
   partir (se anota; no se toca en este encargo).
7. **`font-src`** de la CSP en local (W10): causa y arreglo o nota.
8. **Filas abiertas del dueño:** F-243 (llave `age` en el escritorio), F-234 (174
   `.sql` en claro), F-228 (Avast), token de Telegram, B11.6 (paneles de
   Supabase), DR40 Q1–Q9 (el plan de DR40 vive solo en el scratchpad y chocó con
   los prefijos del 28-oct: se copia a `docs/dueno/planes/plan-dr40.md` con
   prefijos nuevos, sin ejecutarlo). Van al PDF de preguntas con recomendación.
9. **Informe** `transversal-seguridad.md`: tabla «control → cómo se verifica →
   resultado».

## 12. E10 · Términos y condiciones (30-oct 06:00–08:00, después de E11)

**Verificado:** textos en `messages/es.json` (`legal.terms`, `legal.privacy`) y
6 idiomas más; `PRIVACY_VERSION = "2026-10-09"` (`lib/legal.ts:24`) que
`create_order` compara con `app_settings.privacy_version`;
`tests/unit/legal-textos.test.ts` existe y, al subir la versión, exige que
desaparezcan las 4 frases falsas y estén los 8 temas; la guía de contenido está
en `plan-cierre-2026-10-23.md` §7.4 y B11.1–B11.2, con las respuestas del dueño
en su §10. **Lo que hoy contradice al sistema** (exploradores calidad §5 y
estado §5): «tarjeta aún no» (existe `card_on_site`); envío «se acuerda por
WhatsApp» (DR22 cobra tarifa por distancia); reservas «se confirman por
WhatsApp» (anticipo 50/100 %, cuentas, retención «No llegó», devolución solo con
> 48 h, `reservation_refund_policy`); cancelaciones sin el anticipo y distintas
a `checkout.refund_policy_note`; factura «la emite el restaurante por sus
canales» (factura electrónica al cobrar); 10 % de servicio ausente (F-136);
plazo de 2 h de la captura ausente; proveedores de la política solo Supabase y
Vercel; F-245 es una finalidad nueva; «Anticipo retenido según la política de
reservas» sin política publicada.

**Pasos:** (1) borrador único en `docs/48-borrador-terminos-v2.md` (el número 48
está libre; verificado) con cada sección alineada al sistema y marcadores
`[DECIDE MATEO: …]` para el responsable (razón social y RUC de Configuración →
Negocio), el correo de reclamos, la política de anticipos (48 h provisional) y
de devoluciones (R1), motorizados propios o terceros, casilla única de +18
(Q-B6.3), clientes frecuentes (apagar o v2); (2) `legal-textos.test.ts` corrida
contra el borrador para comprobar los 8 temas; (3) **no se publica ni se sube la
versión**: al aprobarlo el abogado (Q-B11.1) va en un solo commit
`PRIVACY_VERSION`, `app_settings.privacy_version` (migración),
`legal.changelog.v2026_xx_xx` y las 7 traducciones (`npm run i18n:sync`); (4)
las decisiones pendientes al PDF.

## 13. Entregables y documentación

### 13.1 Los dos PDF del escritorio

- `C:\Users\mateo\Desktop\El Ojo del Amo - Decisiones y cambios (29 de octubre de 2026).pdf`:
  tabla qué cambió · por qué · decisión tomada · dónde se revierte (incluye lo
  de E1/E2: no fusionar las 5 ramas, mover `main`, reconciliar el historial,
  aplicar la séptima, tags; D48–D50).
- `C:\Users\mateo\Desktop\El Ojo del Amo - Preguntas y dudas (29 de octubre de 2026).pdf`:
  numeradas, con la opción recomendada y qué se asumió mientras tanto.
- **Fuentes en el repo:** `docs/dueno/informes/revision-2026-10-29/decisiones.md`
  y `preguntas.md`. **Versiones:** v1 al cerrar E2 (~05:30), regeneradas en cada
  reporte programado y al cierre.
- **Herramienta (reutilizada, verificada en el scratchpad):** `md2html.py`
  (Markdown → HTML A4 con la paleta) y `render.cjs` (Playwright del repo → PDF
  con encabezado y número de página), `shot.cjs` para revisar a ojo; copiadas
  en E0 a `herramientas-claude/pdf/` y parametrizadas (§2). El PDF del 27-oct se
  hizo así (metadatos Chromium / Skia).

### 13.2 Documentos al día en el mismo commit de cada bloque

`docs/41` (filas F-251…, pendientes por prioridad), `docs/10` (estado, «Ramas
sin publicar» → rama única, bloqueante nº 4 corregido, detalle viejo a
`docs/historial/`), `docs/dueno/bitacora.md` (entradas del 29 y 30-oct con horas
de Quito), `CHANGELOG.md`, `docs/02` / `docs/03` / `docs/36` / `docs/04` /
`docs/05` / `docs/16` / `docs/09` (D48–D50), el manual del dueño de lo que cambie
de pantalla (`ordenes.md`, `inventario.md`, `finanzas.md`, `rrhh.md`,
`marketing.md`; texto en el mismo commit con la marca «captura pendiente»; una
sola sesión de capturas con `scripts/capturas-manual.mjs` en E12 si cabe, sobre
la base nueva de E11 antes de restaurar, o pendiente en `docs/10`), `docs/23`
(trazar F-244…F-250 y lo nuevo), `docs/43` (CP nuevos), memoria del proyecto.

### 13.3 Reportes de avance

Hay 9 tareas programadas en la sesión (verificado con la lista de la sesión:
one-shot a las :55 para publicar en punto): 29-oct 10:00, 15:00, 20:00; 30-oct
10:00 (porcentajes con tablas), 12:00, 16:00, 18:00, 20:00, 22:00. **Son de la
sesión:** si Claude Code se reinicia o la PC se congela, desaparecen; por eso el
calendario queda aquí y en la memoria, y tras cualquier reinicio se vuelven a
crear antes de seguir. Formato: la tabla del §1 con el % real por etapa, hecho /
probado / sigue / bloqueos, aviso de una línea y copia en la bitácora (para que
el siguiente reporte pueda reconstruir el estado).

## 14. Método de trabajo

1. **Modelos:** Fable 5.1 planifica (este plan, `plan-de-arreglos.md`, los
   subplanes de E7 y la **verificación adversaria**); Opus 5.5 ejecuta
   (lectura, arreglos, pruebas, docs).
2. **Fan-out con tope:** como mucho **3 agentes a la vez**; cada revisor arranca
   desde el informe del explorador de su frente y solo verifica y amplía; el
   verificador adversario es único y trabaja en serie; E3 y E4 se solapan solo
   en lectura; durante un `ci:local`, 1 agente de lectura como máximo. E6: un
   ejecutor por arreglo, uno a la vez sobre archivos calientes. E8: un revisor
   `simplify` / `code-review` por rama corta.
3. **Carril único para lo pesado:** `npm run check`, `ci:local` (entero o
   `--solo`), `db reset`, restaurar, `types:gen`, `e2e-dev.mjs`, builds y
   `capturas-manual.mjs` los corre **solo el orquestador**; los agentes nunca.
   `herramientas-claude/pesado.lock` lleva el nombre del proceso y la hora; si
   existe, se espera. Franjas: `ci:local` 29-oct 02:30 y 30-oct 03:30; `npm run
   check` al cerrar cada rama corta; ensayos con rollback en cualquier momento
   tras la puerta. Antes de cada pesado: `liberar-memoria.ps1` y ≥ 3 GB libres.
4. **Commits:** solo locales; Conventional Commits en español, cuerpo con el
   porqué y la fila F-/D- que cierra; docs en el mismo commit;
   `Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>` (y Opus donde
   ejecute); `npm run check` antes de cada commit; nunca `--no-verify`.
5. **Compactación segura:** antes de compactar se actualizan este plan (tabla
   §1), la memoria y la bitácora; cada agente recibe solo este plan y el informe
   de su módulo; los resultados viven en archivos, no en el chat.
6. **Verificación, no invención:** toda afirmación de un informe cita archivo y
   línea o el resultado de una consulta guardada en `sondas/`; lo no comprobado
   se marca «por verificar»; SQL con `npm run sql:vigente -- <fn>`; Edge
   Functions con `git show HEAD:`; nunca `.env.local`.

## 15. Riesgos y mitigaciones

| Riesgo | Mitigación |
| --- | --- |
| Memoria (1–2 GB libres; Playwright + Docker) y corridas cortadas | Opera y apps de fondo cerradas de noche; `mantener-despierta.ps1`; un pesado a la vez; `ci:local --guardar --seguir` deja resumen aunque se corte; si se corta, no se repite completo: `--solo` barato o `e2e-dev.mjs`, y la corrida completa cuenta al día siguiente; `.next` borrado tras un build cortado |
| Restaurar tu base falla por la lista de migraciones | E0 lee el historial; §4.2 lo reconcilia antes de respaldar; B se toma con 190; `--probar` antes del real; Anexo A para restaurar un respaldo con menos migraciones; regla de emergencia del §1b |
| El `functions serve` del SRI de pruebas y el watcher | Nunca leer, buscar ni editar `supabase/functions` del árbol; el `serve` se para solo en E2/E11, tras ver la cola vacía, con horas anotadas; las Edge Functions no se editan en este encargo salvo dentro de esas ventanas |
| La base sembrada del dueño | Ningún `verify:schema`, suite completa ni e2e completa sobre ella (F-106); solo ensayos con rollback y consultas de lectura tras la puerta; módulos no se encienden sin su OK |
| Un solo `ci:local` por día | Lo del 29-oct se valida de día con unitarias, ensayos y `--solo` baratos; la corrida completa es E11 a las 03:30; lo del 30-oct de día queda en ramas pendientes salvo corrida extra autorizada |
| Topes de JS (265 / 265 / 250) | Medir las cuatro páginas en E2 y antes de E11; carga diferida de todo componente nuevo; nunca subir un tope sin decisión registrada |
| Respaldos con la firma y Vault | Solo los dos últimos buenos por día; nunca fuera de la laptop; borrado o cifrado con tu OK; fila en `docs/41` |
| Lo que necesita claves de producción o al dueño | Construido hasta donde se puede en local con simulados; lo demás diseñado y en el PDF de preguntas; `.env.local` jamás |
| Cambios de prueba por decisión | Cada cambio cita D48/D49/D50 en `docs/09` y la fila de `docs/41`; si Mateo no está de acuerdo, se revierte el commit |
| Reportes de sesión que desaparecen al reiniciar | Calendario en el plan y la memoria; recrear tras reinicio; copia de cada reporte en la bitácora |
| Deriva de documentación al compactar | Plan, memoria y bitácora como fuente de verdad; tabla §1 al cerrar cada etapa |
| Datos personales (Excel, escritorio, cédulas) | Scripts `python -I` fuera de la carpeta; solo estructura; nunca nombres ni montos de personas en informes, commits ni chat; `.p12` y llave `age` solo por su nombre |
| Colisión de prefijos de migración entre agentes | Tabla de prefijos reservados (§4.5); solo el orquestador aplica |
| Vistas previas de Vercel contra producción | Ningún push en este encargo (`docs/08`: un preview usa la base de producción) |

## Anexo A · Restaurar un respaldo que tiene menos migraciones que la base

Procedimiento escrito, **no probado**: se ensaya siempre primero con `--probar`.
Sirve para el respaldo A de hoy o para `2026-10-28-2240` (183) si B fallara.

1. Leer `conteos.json` del respaldo: su última versión `V`.
2. Mover **fuera de `supabase/migrations`** (a `scratchpad/migraciones-aparte/`)
   los archivos con prefijo `> V`. El árbol queda sucio (borrados): no correr
   `aplicar-lote.mjs` hasta devolverlos.
3. `npx supabase db reset` → la base queda con las migraciones del respaldo y la
   semilla.
4. `node scripts/respaldar-local.mjs --restaurar <carpeta> --probar`, después sin
   `--probar`; comparar conteos con su `--ensayo`.
5. Devolver los archivos: `git checkout -- supabase/migrations` (y mover de
   vuelta los que no estén en git, si los hubiera).
6. Aplicar las que faltan con `aplicar-lote.mjs` (ensayo y `--confirmar`) y
   registrarlas como en §4.2 paso 3; `npm run types:gen`.
7. Anotar todo en `ciclo-base-nueva.md` y en el PDF de decisiones.

## Anexo B · Calendario de reportes y plantilla

| Momento | Qué lleva |
| --- | --- |
| 29-oct 10:00 | Tabla §1; resultado de E1/E2 (13 pasos, medidas de JS, restauración); hallazgos nuevos de E3/E4a hasta la hora; preguntas acumuladas; PDF v2 |
| 29-oct 15:00 | E3/E4 cerradas o parciales; E4b con sus URL; E5 en curso; `plan-de-arreglos.md` si ya existe |
| 29-oct 20:00 | E6a: qué arreglos entraron, cuáles esperan; lo que va a E11 |
| 30-oct 10:00 | **Porcentajes con tablas**: §1 completa; resultado de E11; estado de tu base; E10 borrador; qué quedó pendiente de ciclo |
| 30-oct 12:00, 16:00, 18:00, 20:00 | Avance de E7b/E7c/E6b/E8b; preguntas nuevas |
| 30-oct 22:00 | Reporte final: §1 al 100 % o con lo que quedó; §1b verificado punto por punto; enlaces a los informes y a los dos PDF |

Plantilla de cada reporte: (1) la tabla del §1 con «Avance»; (2) hecho /
probado / sigue / bloqueos; (3) decisiones tomadas desde el reporte anterior;
(4) preguntas nuevas; (5) copia en `docs/dueno/bitacora.md`.

## Anexo C · Críticas descartadas o matizadas, y por qué

De las 33 observaciones del crítico, **31 se aceptaron tal cual** y están
incorporadas (orden de E2, trampa 12, respaldo A, puerta del lock, Edge
Functions fuera de E7, definición de «Ventas de hoy», horas realistas, E4 en
tres partes, E6/E8/E9 reestimadas, `rpc.ts` solo con ciclo, `--seguir`, módulos
apagados, web pública / RRHH operativo / Inicio / Automatizaciones, nóminas
existentes, `cobertura.md`, `plan-de-arreglos.md`, PDF v1 temprano, reportes de
sesión, los tres topes de JS, Vault y firma en los respaldos, `functions serve`
incondicional, volúmenes de Storage, ciclo por migración y prefijos, entregables
de esquema en 5b/5c, E11 de 2,5 h, §1b, tope de 3 agentes, manual con «captura
pendiente», D48/D49 en `docs/09`, citas por encabezado, margen de ESLint, F-244
web con horas, sondas en el repo). Dos se **matizan**:

| Crítica | Qué se matiza y por qué |
| --- | --- |
| «`--solo <paso>` es una segunda corrida pesada» | Cierto para `e2e` (30–37 min). No para los demás pasos: `sql` tardó 43 s, `esquema` ~1 min, `build` 23 s–1 min, `carga` 1,3 s (resúmenes del 27-oct). Por eso el §4.2 paso 7 permite `--solo` en pasos de menos de 2 min y prohíbe repetir `e2e`, que se reproduce spec por spec con `e2e-dev.mjs`. |
| «Nadie más existe en su base; el admin de pruebas lo crea `ci:local usuarios` solo en la base nueva» | `herramientas-claude/e2e-dev.mjs:1-14` dice que las e2e sueltas usan el admin de pruebas que crea `node app-local.mjs admin-pruebas` **en la base local del dueño**, y que desde el 22-oct no es `admin@local.test`. Así que esa cuenta puede existir ya: E0 lo comprueba con una consulta de lectura en vez de darlo por hecho. Lo demás de la crítica (módulos apagados, no encenderlos de noche, verificar por SQL y por pantalla en la base nueva) se acepta. |

Una afirmación del crítico queda **«por verificar»** en vez de aceptada como
hecho: que `supabase stop --no-backup` o recrear volúmenes borre los archivos
de Storage. No está en el repo; la prohibición se adopta por prudencia (§4.3).

## Anexo D · Lo que se comprobó directamente para esta versión (29-oct 00:30–00:50)

Solo lectura; sin base, sin comandos pesados, sin tocar `supabase/functions`.

- **Git:** `git log --oneline origin/main..HEAD` = 10 commits (`e9158e9`…`542d7e1`);
  0 por detrás; árbol limpio; 190 migraciones, última
  `20261028021000_agregar_platos_al_ticket.sql`; 0 tags; 0 stash; `main`
  local `4f1f2ca`, `origin/main` `f78f0cd`; `git branch --no-merged origin/main`
  = las 5 ramas viejas más la actual.
- **Herramientas:** `herramientas-claude/app-local.mjs:112-144`
  (`servir-build` → `npm run start`; subcomandos `preparar | host-local |
  admin-pruebas | servir | servir-build`); `package.json` (`start: next start`,
  `lint: eslint . --max-warnings=5`, scripts `check`, `ci:local`, `types:gen`,
  `sql:vigente`, `scan:secrets`, `i18n:sync`); `scripts/ci-local.mjs:9-12`
  (`--seguir`, `--solo`), `:315-321` (`detached: !IS_WINDOWS`), `:741-748`
  (build antes; puerto ocupado); `scripts/ci-local-pure.mjs:39-41`
  (`BUILD_MARKER`, `E2E_BASE_URL`), `:81-125` (13 pasos);
  `scripts/respaldar-local-pure.mjs:15-23` (`vault.secrets` en el respaldo),
  `:181-183` (`sameMigrations`); `scripts/respaldar-local.mjs:12-14, 135,
  297-299` (`--ensayo`, `--restaurar`, `--probar`, rechazo por migraciones);
  `herramientas-claude/aplicar-lote.mjs:1-14` (árbol limpio, HEAD, no registra);
  `herramientas-claude/respaldos-local/2026-10-28-2240/conteos.json` (183
  migraciones, última `20261027640000`); `herramientas-claude/e2e-dev.mjs:1-14`;
  `scripts/generar-tipos.mjs:20` (`--local`); `.husky/pre-commit` (`lint-staged`
  + `typecheck`); existencia de `capturas-manual.mjs`, `dos-sesiones.mjs`,
  `escanear-secretos.mjs`, `verificar-privilegios.mjs`, `medir-calidad.mjs`,
  `sembrar-operacion.mjs`, `registro-de-fallas.test.ts`, `legal-textos.test.ts`,
  `rutas-panel.spec.ts`, `functions-sri-pruebas-proxy.env`,
  `functions-npm-proxy.env`; **no existen** `herramientas-claude/pdf`,
  `respaldos-git`, `mantener-despierta.ps1` ni `liberar-memoria.ps1` (los dos
  últimos y `pdf/{md2html.py,render.cjs,shot.cjs}` están en el scratchpad).
- **Docs:** `docs/10` trampas 12 y 13, sección de la rama (las seis aplicadas
  a las 22:41; la séptima ensayada el 29-oct 00:20), 735 líneas;
  `docs/dueno/bitacora.md` (28-oct noche); `docs/03` encabezados (`##
  Invariantes`, invariante 10 con `revert_payment`, «Cancelar y anular (3.5,
  P4…)», «La orden del panel va a la cocina… (F-246 y F-247…)»,
  `order_items_blocker`); `docs/08` (fila `funciones` reutiliza el `serve`;
  «Qué no trae»; «Orden con el SRI de pruebas»; previews de Vercel);
  `docs/09` numera `## D44`…`## D47`; `docs/36` secciones 1–8; `docs/41` termina
  en F-250 (registro y pendientes); `docs/dueno/manual/README.md` (módulos
  apagados en la laptop); `docs/dueno/informes/revision-2026-10-25/{README.md,
  revision-nomina.sql, sondas-b115/}`; `docs/dueno/planes/` sin este archivo;
  `docs/48` libre (dos documentos comparten el 25).
- **Código:** `tests/e2e/rendimiento.spec.ts:16-20` (265 / 265 / 250);
  `supabase/migrations/20261027600000` (`daily_points`: `total −
  service_charge` por `order_sale_at`, día de Quito, sin restar anticipo);
  `lib/admin-orders.ts:136-168`; `lib/admin-orders-pure.ts:34`;
  `lib/finance-pure.ts:18-28`; `tests/unit/finanzas-lib.test.ts:239-262`;
  `lib/finance-advanced-pure.ts:12-23`; `tests/unit/roles-y-permisos.test.ts:104-110`;
  `lib/legal.ts:24`; `lib/order-payload-pure.ts:215-217`; existencia de las 27
  suites SQL citadas, de `supabase/borradores/` (3 archivos), `lib/demo/` (10),
  `components/admin/{PrintButton,FinanzasNav}.tsx`,
  `components/admin/marketing/Heatmap.tsx`, `lib/section-tabs-pure.ts`.
- **Sesión:** 9 tareas programadas one-shot `[session-only]` a las :55 (29-oct
  09:55, 14:55, 19:55; 30-oct 09:55, 11:55, 15:55, 17:55, 19:55, 21:55).

## Anexo E · Correcciones verificadas al empezar (29-oct 01:30–01:50, Opus)

Consultas de solo lectura sobre tu base y comandos de Git; corrigen lo que el
plan daba por supuesto:

| Supuesto del plan | Lo que hay de verdad | Consecuencia |
| --- | --- | --- |
| El historial podía tener 183 filas (§4.1, §4.2 paso 3) | **189** filas, la última `20261028020000`; `append_order_items` no existe (la séptima no está aplicada) | Sin reconciliar; la séptima entra con `migration up --local` (registra) |
| `cron.job` debe tener 21 tareas (§2) | **20**, las mismas 20 que programan las migraciones; `unpaid-expiry` está **apagada** (`active = false`) | Se revisa en E3 (O3) por qué está apagada |
| «Cada nómina que ya existe en tu base» (§6.4) | `payroll_runs` tiene **0** filas | La verificación de la nómina se hace con los casos N-1…N-12 calculados a mano |
| Interruptores (por verificar) | Encendidos: Facturación y Personalización. Apagados: Activos, Caja, Clientes, Contabilidad, Declaraciones, Envíos, Mapa, RRHH, Sucursales | Contabilidad, Caja y RRHH se revisan por SQL en tu base y por pantalla en la base nueva |
| Admin de pruebas (por verificar) | `pruebas@local.test` existe; tu base tiene 20 cuentas | `e2e-dev.mjs` se puede usar contra tu base |
| Cola del SRI (por verificar) | Ambiente 1: 1 257 autorizadas, 3 no autorizadas, **2 pendientes** (del 28-oct, 21:49) | Se para el `serve` antes del respaldo; las 2 pendientes siguen en la cola al restaurar |
| Las 5 ramas viejas ya publicadas | Verificado commit por commit (mismo asunto en `origin/main`: `60b3aec`, `8721b47`, `c3e4538`, `b66f7ab`, `077b6da`, `12e11a9`, `d481f18`, `01f5044`, `65acc45`) | No se fusionan; tags `respaldo/2026-10-29/*` (11) y bundle `herramientas-claude/respaldos-git/2026-10-29.bundle` (20,9 MB, verificado) |
| Disco | **12 GB libres de 476 GB (98 %)** | Riesgo: se anota en `docs/41`; los respaldos y el bundle son chicos (≈ 2,5 MB y 21 MB) |
| Memoria | 2,4 GB libres antes de cerrar nada | `liberar-memoria.ps1` y parar `next start` y el `serve` antes del ciclo |
| El `serve` del SRI de pruebas | Lo reinició su vigilante a las 01:34 al detectar «cambios» en `supabase/functions` (`_shared`, `compliance-files`, `sri-invoices`) sin que nadie escribiera ahí: lo más probable es que un `git status` (lee esas carpetas) lo dispare | Desde ahora `git status --untracked-files=no`; lo no versionado se mira solo en carpetas fuera de `supabase/functions` |

Lo que **no** se comprobó y queda marcado «por verificar» en el texto: el
historial real de `schema_migrations` de tu base; cómo se aplicaron las seis
del 28-oct; si `migration repair` acepta `--local` en la CLI 2.120.0; los 5
avisos de ESLint y la duración de `npm run check`; las medidas de JS tras
F-247; qué rubros trae `payroll_run_detail`; la firma de
`payroll_calculate_slip`; si el espejo de `lib/ai` tiene prueba; los
interruptores `module_*` y las claves de IA en tu base; el costo oficial de la
búsqueda web; el alcance de `supabase stop --no-backup`.

## Erratas (29-oct)

El plan es un registro de lo que se planeó: no se reescribe. Lo que decía mal,
comprobado en E8a contra el código y la base local del dueño:

- **§5, O5:** «el 10 % recalculado por `trg_orders_amounts_guard`». Ese
  disparador no calcula nada: rechaza con 42501 los cambios de montos por la
  API (`orders_amounts_guard`, `20261027480000`). El servicio de lo agregado lo
  calcula `create_order` sobre las líneas nuevas (`order_lines_service`) y lo
  suma al del pedido.
- **§5, O12, y §8.1, E6a («Columnas protegidas de `orders`»):** la columna es
  `reservation_at` (`orders` no tiene `reservation_date`) y el disparador se
  llama `trg_orders_turno_de_caja` (renombrado en `20261015090000`; misma
  función, `orders_cash_session`). La vía RPC no hizo falta distinguirla: D51
  dejó a `authenticated` con UPDATE solo en `orders.status` (privilegio por
  columna, `20261029110000`).
- **§5, O13:** además de `orders.update_status` o `payments.confirm` hace falta
  `orders.view` (el UPDATE solo alcanza las filas que se ven). Y «sacar
  `stock_deferred` de `c_staff_columns`» rompía el paso de toda reserva a la
  cocina, porque `order_status_guard` lo apaga en el mismo UPDATE: D51 lo
  descartó por eso y lo cerró con el privilegio por columna.
- **§6.1, C10:** 556,94 no es un costo del empleador: es lo neto por pagar con
  los décimos mensuales (el asiento de ese caso suma 681,13 al debe;
  `verificar-contabilidad.sql`, 2c). Y el gasto doble de N4 es cerca de 1/24 de
  lo ganado en el año (con 482: 12 × 20,08 = 240,96), no «bruto/24 al año».
- **§6.3, N-4:** el caso de 2.470,25 está en `docs/25` §5.3 («Nómina 2026»),
  no en §5.5 («Declaraciones y registros»). (N-1 ya se había corregido en el
  mismo plan: los 10,04 son el recargo nocturno, no un bono.)
- **§6.6 y §9.2, Rol general:** el espacio de los textos es `admin.hr.payroll`
  (`admin.rrhh` no existe). Hay tres botones de CSV
  (`components/admin/marketing/CsvButton.tsx`,
  `components/admin/finance/advanced/CsvButton.tsx` y
  `components/admin/inventory/MovementsCsvButton.tsx`); Contabilidad usa el de
  Marketing, que solo pone el «;» (`toCsv`): la coma decimal la pone cada
  reporte con `csvAmount`. A la lista de columnas le faltan rubros que el
  sistema escribe: las horas suplementarias de madrugada
  (`late_supplementary`), los décimos acumulados pagados y sus provisiones
  (`d13_accumulated`, `d14_accumulated`, `d13_provision`, `d14_provision`), los
  fondos depositados en el IESS (`reserve_fund_iess`) y los décimos de meses
  anteriores (`decimos_prior`); `admin.hr.payroll.concepts` tiene 26. Lo que se
  construyó en A9 (D54, 29-oct) ya no sigue esa fila: tiene su propio botón
  (`components/admin/rrhh/PayrollCsvButton.tsx`, un cuarto CSV que pide el
  motivo), la coma decimal y las 52 columnas de `excel-del-contador.md` §10.3,
  con esos rubros (`admin.hr.payroll.csv.columns`).
- **§6.6, Planilla IESS:** no es «solo en pantalla»: toda declaración se
  imprime desde su detalle (`FilingDetailView`, «Imprimir»), también el 103.
  Ni la planilla del IESS ni el 103 se bajan en CSV: el archivo existe solo
  para las anuales, el anexo RDEP y las de Salarios en Línea
  (`FilingFileBox`, `ANNUAL_FILING_KINDS`).
- **§7.7, W4:** con `module_mapa` apagado el paso «Dirección» sí se ofrece
  (`GUIDED_STEPS` de `lib/guided-order-pure.ts`); solo se esconde el mapa
  (`StepDelivery.tsx`).
- **§7.8:** las tareas de pg_cron son 20, no 21 (`cron.job` y
  `automation_catalog`), como ya decía el Anexo E.
- **§7.10:** `assets-reports-pure.ts` solo tiene tipos, `assets-pure.ts` y
  `refund-pure.ts` solo constantes y tipos, y la única función de
  `audit-actions-pure.ts` (`isKnownAction`) ya la prueba `bitacora.test.ts`:
  no hay lógica que probar en esas cuatro.
- **§5, O23 (agregada el 3-nov, F-271):** «DR22 (el motorizado no resta de la
  utilidad)». DR22 se decidió el 12-oct: el costo del motorizado va aparte en
  el Resumen, pero Resultados (`finance_pnl`) lo resta como gasto de
  operación y Contabilidad lo asienta (`acct_driver_cost_target`); `docs/05`
  ya lo dice (E8a, error 56).
