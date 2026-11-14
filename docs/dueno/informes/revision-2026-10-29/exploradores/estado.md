# Explorador «estado» (plan maestro, 29-oct madrugada)

> Informe de solo lectura de un agente Fable/Opus del flujo de planificación. Lo que dice se verifica antes de darlo por hecho (plan, §14.6).

# Scout «estado»: Git y pendientes (28-oct-2026, ~23:50 Quito, solo lectura)

**Cómo lo revisé.** Solo usé comandos de lectura:
- `git branch -a -vv`, `--merged` y `--no-merged` contra `main` y `origin/main`, `rev-list`, `cherry`, `range-diff`, `reflog` y `ls-tree HEAD`.
- `git merge-tree` en modo trivial, que no escribe objetos.
- Lectura de los documentos.
- Dos scripts `python -I` en el scratchpad, `...\scratchpad\estado-scout\f41.py` y `f41b.py`, para contar las filas de `docs/41`.

Lo que no hice:
- No consulté ninguna base de datos.
- No corrí tsc, eslint, vitest, build ni e2e.
- No leí `supabase/functions` del árbol de trabajo; solo `git ls-tree HEAD`.
- No cambié ningún archivo del repo.

Raíz del repo: `C:\Users\mateo\WORK SPACE\OjoDelAmo\Ojo-Del-Amo`. Las citas `docs/...`, `scripts/...` y `lib/...` cuelgan de ahí; las rutas absolutas clave están en el §8.

## 0. En una mirada

- **Solo una rama tiene trabajo sin publicar: `fase/cierre-post-sri`.**
  - Son 9 commits sobre `origin/main` (`f78f0cd`): 118 archivos, +9 402 / −2 526, y 6 migraciones (`20261028010000` a `20261028020000`).
  - Además está **F-247 en curso, sin commit**: a las 23:5x, 30 archivos modificados y 11 nuevos, entre ellos `supabase/migrations/20261028021000_agregar_platos_al_ticket.sql`.
  - Desciende en línea recta de `origin/main`, así que consolidar es un avance rápido, **sin conflictos**.
- **Las otras 5 ramas «sin fusionar» son borradores viejos del 15-oct.** Ya están rebasados y publicados con otros hashes. Fusionarlas daría entre 71 y 282 bloques en conflicto. No se fusionan.
- **El `main` local está 173 commits atrás** (sigue en el PR #127). Por eso `git branch --merged main` muestra 18 ramas «sin fusionar» cuando en realidad solo son 6.
- **`docs/41` tiene 36 filas no cerradas: 9 P1, 18 P2 y 9 P3.**
  - 5 de las 9 P1 se cierran con el `ci:local` sobre base nueva: F-18, F-242, F-244, F-245 y F-246.
  - F-247 necesita además terminar su programación.
  - F-243 y F-234 son del dueño.
- **Lo que queda del plan de cierre es casi todo del dueño o de terceros:**
  - las pruebas del SRI, el contador, el abogado, PayPhone, el dominio, el correo, las recetas, el SUS y la tesis (E11/E12);
  - más DR40 (diseñado, no hecho) y la documentación atrasada: CHANGELOG, `docs/10`, `docs/23` y la bitácora.

## 1. Git: ramas, worktrees, stashes y plan de consolidación

### 1.1 Foto

| Qué | Valor |
| --- | --- |
| Rama actual | `fase/cierre-post-sri` en `e07e78a` (F-246, 28-oct 22:37) |
| `main` local | `4f1f2ca` (PR #127, 21-oct), **173 commits atrás** de `origin/main` |
| `origin/main` | `f78f0cd` (PR #130, 27-oct 23:58). El último fetch fue el 28-oct a las 23:39 (`.git/FETCH_HEAD`) y no movió nada |
| Ramas locales | 142. Hay 136 fusionadas en `origin/main` y 124 en el `main` local |
| Ramas remotas | 124 más `origin/main`. **Todas** están fusionadas (`git branch -r --no-merged origin/main` sale vacío) |
| Worktrees | Solo el principal. No existe `.git/worktrees` |
| Stashes | Ninguno |
| Tags | **Ninguno** |

### 1.2 Las 6 ramas que no están en `origin/main`

| Rama (todas solo locales) | Punta | Commits fuera de `origin/main` | ¿Dentro de `fase/cierre-post-sri`? | Equivalente ya publicado | Veredicto |
| --- | --- | --- | --- | --- | --- |
| `fase/cierre-post-sri` | `e07e78a`, 28-oct | 9: `e9158e9`, `c649a4c`, `70b1503`, `72438fc`, `51194ea`, `a9b93e0`, `8b4a759`, `742704b`, `e07e78a` | — | Ninguno (`git cherry`: 9 «+») | **La única con trabajo nuevo.** Su merge-base es `f78f0cd` (avance rápido). No tiene copia remota |
| `fase/automatizaciones` | `b99d3fe`, 15-oct | 3 | No | `c3e4538`, `8721b47`, `60b3aec` (mismos asuntos) | Superada. `merge-tree`: 187 bloques en conflicto en 54 archivos |
| `fase/ci-barata` | `b075f1c`, 15-oct | 1 | No | `b66f7ab` | Superada. 79 bloques en 16 archivos |
| `fase/ci-barata-2` | `cbe1e6f`, 15-oct | 2 | No (está dentro de `fase/pagos-y-reservas-2`) | `b66f7ab` y `077b6da` (`cbe1e6f` tiene el mismo patch-id: `git cherry` «−») | Superada. 71 bloques en 18 archivos |
| `fase/pagos-y-reservas` | `95777a7`, 15-oct | 1 | No | `e5d0722` (PR #83) | Superada. 162 bloques en 50 archivos |
| `fase/pagos-y-reservas-2` | `87e8ea6`, 15-oct | 6 | No | `b66f7ab`, `077b6da`, `e5d0722`, `65acc45`, `01f5044`, `d481f18` | Superada. 282 bloques en 76 archivos |

Sobre las 5 ramas viejas:
- `range-diff` muestra que las copias viejas solo difieren de las publicadas por el contexto del rebase. Las diferencias están en:
  - `CHANGELOG.md`, `docs/00`, `docs/10` y `supabase/README.md`;
  - `messages/pendientes/*` y `messages/it.json`;
  - `scripts/funciones-publicas.json`, `scripts/verificar-i18n.mjs`, `scripts/sql/suite.json` y `.github/workflows/ci.yml`.
- **La copia publicada es la más nueva.** Por ejemplo, `ci.yml` publicado ya trae el paso del candado de la IA, y la descripción de la migración de automatizaciones ya trae S15 para el régimen y el IVA del plato.

### 1.3 Ramas que parecen sin fusionar solo porque el `main` local está atrasado

Son 12 y todas están en `origin/main` (PR #128–#130):
- `docs/publicacion-27-oct`, `fix/next-16-4`;
- `fase/avisos-push`, `fase/rrhh-conservacion`, `fase/semana-sin-datos`;
- `fase/b4-evidencia`, `fase/b5-sembrador`, `fase/b6-pulido`, `fase/b7-traduccion`, `fase/b8-ia`, `fase/b9-cierre`;
- `fase/pedido-guiado`.

### 1.4 Restos sin trabajo

- **4 ramas `worktree-agent-*`**, todas en `eb2490a` (PR #90, 15-oct). Están fusionadas y ya no tienen worktree.
- **`.claude/worktrees/docs-respuestas`**: carpeta vacía desde el 15-oct, ignorada por `.gitignore:64`.
- **Ramas locales sin upstream pero fusionadas:** `docs/estado-bloque-2`, `docs/gerencia-rrhh`, `fase/ci-barata-3`, `fase/pagos-y-reservas-3`, `fase/ia-arreglo` y `fase/pulido-salir-y-mapa`.
- **`fase/b9-cierre` local** está en `f78f0cd`. Dice «ahead 3» de su remoto solo porque se adelantó hasta `origin/main`; no tiene nada que publicar.
- **`origin/docs/pausa-15-oct`** existe solo en el remoto y está fusionada.
- **Riesgo:** el código sin publicar vive solo en este disco. La rama no tiene push y el respaldo nocturno guarda la base, no el repositorio.

### 1.5 Plan de consolidación (propuesta; no ejecuté nada)

0. **Esperar el commit de F-247** en `fase/cierre-post-sri`. Con el árbol sucio no se consolida ni se ensaya un lote; `aplicar-lote.mjs` ya se niega (F-237).
1. **Respaldar las referencias (local).** Tags `respaldo/2026-10-29/<rama>` para:
   - las 5 ramas viejas (obligatorio: sus hashes exactos solo existen aquí);
   - los 4 `worktree-agent-*`;
   - la punta de `fase/cierre-post-sri` con F-247.

   Recomendable, con permiso: `git bundle create <herramientas-claude>\respaldos-git\2026-10-29.bundle --all`, fuera del repo, como copia del código que no tiene push.
2. **Poner `main` al día sin tocar el árbol:** `git branch -f main origin/main` (`main` no está en uso). Sin push.
3. **Crear la rama de integración:** `git switch -c integracion/2026-10-29 fase/cierre-post-sri` (o seguir en `fase/cierre-post-sri`).
   - Es avance rápido: **0 conflictos**.
   - **No se fusiona ninguna de las 5 ramas viejas.**
4. **Cada arreglo de la revisión grande va en su rama corta**, fusionada con `--no-ff` en la integración (§1.13 del plan de cierre). Una a la vez sobre los archivos calientes.
5. **Con permiso, un `ci:local` por día** (ver los riesgos de abajo).
6. **Borrar ramas viejas locales** solo después de los tags y con el OK del dueño. Los remotos no se tocan, porque borrarlos es un push.

**Conflictos esperados.**
- Al consolidar, ninguno.
- En el trabajo paralelo de después, los archivos calientes. Entre paréntesis, cuántos de los 9 commits los tocan:
  - `docs/10` (5), `docs/41` (5), `docs/02` (4), `docs/03` (4);
  - `lib/database.types.ts` (3), `scripts/funciones-publicas.json` (3), `scripts/verificar-esquema.mjs` (3);
  - `messages/*.json` y `messages/pendientes/*.json` (2), `scripts/sql/suite.json` (2), `supabase/README.md` (2);
  - `docs/dueno/bitacora.md` (2), `docs/dueno/manual/ordenes.md` (2).
- El trabajo de F-247 toca **24** de los mismos archivos que los 9 commits.
- Recomendación:
  - `database.types.ts` se regenera con `npm run types:gen`, no se fusiona a mano;
  - los mensajes se rehacen con las herramientas de i18n;
  - `docs/10`, `docs/41` y la bitácora los escribe una sola persona al cerrar cada bloque.

**Riesgos del ciclo `ci:local` y la restauración (verificados en el código).**
- **La restauración exige la misma lista de migraciones.** La regla es `sameMigrations` (`scripts/respaldar-local-pure.mjs:180-183`) y el rechazo está en `scripts/respaldar-local.mjs:297-299`.
  - El respaldo `herramientas-claude/respaldos-local/2026-10-28-2240/conteos.json` lista **183 migraciones, la última `20261027640000`**: se tomó antes de aplicar las seis de hoy.
  - No se puede restaurar sobre un `db reset` con 189 o 190 migraciones.
  - Opciones: un respaldo nuevo con todas las migraciones de la integración ya aplicadas y registradas en la base del dueño, o un plan explícito de reset a 183 → restaurar → migrar.
- **Trampa 12 / F-26** (`docs/10:677-681`): si las seis se aplicaron con psql, `supabase_migrations.schema_migrations` no las tiene. No pude comprobarlo (no tengo acceso a la base).
- **Duración real:** el último `ci:local` completo tardó **32 min 42 s**, de los cuales las e2e fueron 30 min 25 s (370 pruebas en Chromium y WebKit), según `docs/historial/pruebas/2026-10-27-fase-b9-cierre-7.md`. No son 12–16 min.
- **Pruebas SQL:** hoy son **93** en el árbol; la última corrida en verde tuvo 88.
  - +4 en HEAD: `platos-agotados`, `registro-con-perfil`, `semilla-r37-fuera` y `datos-por-cedula`.
  - +1 en curso: `agregar-platos-ticket`.
  - Ninguna corrió todavía sobre base nueva.
- **Tope de JavaScript de Órdenes:** 265 kB (`tests/e2e/rendimiento.spec.ts:16-19`). Se midió 261 kB el 27-oct (bitácora:75-77). Desde entonces el flujo del panel sumó `use-buyer-lookup`, `use-menu-portions` y los componentes y hooks de F-247. Es probable que `rendimiento.spec` falle.
- **Build local:** el que se sirve es del 28-oct 22:41 (`.next/BUILD_ID`). Incluye F-246, no F-247.
- **Vistas previas de Vercel:** no hay `vercel.json`, así que cualquier push crea una vista previa contra la base de producción (`docs/08:549-551`).

## 2. `docs/10`: «Ramas sin publicar» y secciones de estado

**Qué dice:**
- Producción es `main` hasta el PR #129 (`cde65b4`). Última migración `20261027640000`. Producción vaciada el 27-oct (`docs/10:13-38`).
- «Ramas sin publicar» (`docs/10:90-102`): `fase/cierre-post-sri` con F-233, F-85, F-80, F-18, F-238, F-242, F-235, las fechas del SRI, F-245 y F-244. Dice que las seis migraciones «no están aplicadas en ninguna base» y que se ensayaron a las 15:54 con rollback.
- «El plan del dueño (fase 2)» (`docs/10:523-537`). Pendiente:
  - 8.1 (panel en 5 idiomas);
  - 9.1 a 9.5 (lo legal);
  - lo que falta de 5.1 y 5.2 (trabajo futuro);
  - el visto bueno de 6.5;
  - 7.1 y el video por API (B8.7).
- «Pendiente del dueño» (`docs/10:579-597`), «Bloqueantes» (`docs/10:618-632`) y «Deuda técnica» (`docs/10:634-643`).

**Qué está atrasado o contradice al código:**
1. **Largo.** `docs/10:3-7` promete menos de 300 líneas y el archivo tiene **722**. B3.10 (pasar el detalle a `docs/historial/`) no se hizo: las líneas 104–449 son detalle de lo ya publicado.
2. **Producción.** `docs/10:13` dice PR #129, pero `origin/main` es el #130 (`f78f0cd`; solo documentos).
3. **«Ramas sin publicar» atrasada:**
   - le faltan F-246 (`e07e78a`) y F-247 (en curso);
   - según el encargo, las seis migraciones ya están aplicadas en la base local del dueño después del respaldo de las 22:40, y **ningún archivo del repo lo registra** (la bitácora termina a las 16:30).
4. **`docs/10:589-592`** pide responder la pregunta 3 del §7 de `flujo-del-pedido-y-botones.md`. Ya está respondida (plan §10, punto 20, Q-B6.6) y construida: «No retirado», B6.6 (`docs/10:211-213`).
5. **`docs/10:630-632`** dice que `lib/legal.ts` tiene en null la razón social, el RUC, el correo y el año. **Ya no es así:** por DR43, `lib/legal.ts:6-16` toma esos datos de la base y solo deja fijos el nombre y el WhatsApp. Lo pendiente de verdad son los datos del dueño en Configuración → Negocio (casillas sin marcar en el checklist §1).
6. **`docs/10:597`** dice «App autenticadora: la activa después». En local ya está hecho (`docs/10:179-183`); en producción sigue pendiente (plan §10, punto 52).
7. **`docs/dueno/planes/estado-y-plan-2026-10-27.md` §0 y §5** dicen «P1: ninguna». Quedó viejo el 28-oct: hoy hay 9 P1.

## 3. Plan de cierre del 23-oct: lo que no está hecho

| Bloque | Estado (evidencia) | Qué falta | Quién |
| --- | --- | --- | --- |
| B1 · visor 3D | Hecho; en producción con el #129 (`docs/10:533`) | Q-B1.1: cargar los 3 platos servidos en producción (que está vacía, sin carta). Q-B1.3: datos de cocina | Dueño |
| B2 | Hecho | — | — |
| B3 · Publicación 1 | Absorbida por el #129 (`docs/10:194-197`) | B3.5: el acta de la revisión final está «Por hacer» (`docs/dueno/actas/README.md`) y el acta del 22-oct sigue sin firma. B3.9: **no existe `scripts/humo/`**, aunque `docs/43:84-88` dice que los humos pasan ahí. B3.1(b): borrar la firma local espera Q-B3.3 | Claude y dueño |
| B4 | Hecho (`/api/health`, LICENSE, CONTRIBUTING, plantilla de PR y `medir-calidad` existen en HEAD) | Q-B4.2: la cuenta del monitor externo | Dueño |
| B5 | Hecho | — | — |
| B6 | Hecho | El visto bueno de 6.5 (`docs/10:534`) | Dueño |
| B7 | Hecho salvo B7.7 | La corrida real del panel en 5 idiomas (F-23): clave y permiso | Dueño, luego Claude |
| B8 | Hecho salvo B8.7 | El piloto 7.1, la clave de Google y el video por API después del piloto | Dueño |
| B9 | Hecho (las 8 partes de la auditoría) | DR40: diseñado (D47, `docs/09:1298`), no hecho; espera Q-B3.3 y las preguntas Q1–Q9 del §5.C. Lighthouse CI y la corrida pesada de GitHub el 1-nov. Lighthouse en producción, con permiso | Claude, cuando haya respuestas |
| B10 | Código hecho | B10.1: la semana con el manual, el SUS, el acta y rehacer las capturas de Caja, Contabilidad, Activos y RRHH con el módulo encendido. B10.2: recetas reales y conteo inicial. B10.3: la reemplazó el vaciado, salvo la entidad de pruebas del SRI y la firma del autor (S13). B10.4: trabajo futuro | Dueño y Claude |
| B11 | B11.5 hecho; el resto, ~20 % | 9.1: los textos legales (GPT y abogado; `legal-textos.test.ts` ya está listo). 9.2: publicarlos en orden. 9.3: PayPhone. 9.4: el SRI real (S1–S13). Preguntas 55 y 56. B11.6: revisar los paneles. EIPD de `docs/31` y `docs/47` | Dueño, abogado y contador |
| B12 · tesis | v4 de 229 páginas armada (bitácora:108-112) | E11 (que el dueño la lea), E12 (día de medición) y el §6 del plan de la tesis | Dueño y Claude |
| B3.6 · documentos | — | El «Sin publicar» del CHANGELOG nunca pasó a publicado (§7) | Claude |

## 4. `docs/41`: las 36 filas no cerradas

Las 36 están en el registro y en la tabla de pendientes (`docs/41:308-345`); comprobé que coinciden, sin faltantes.

**P1 (9): antes de la próxima publicación**

| ID | Gravedad / estado | Qué | Dónde se resuelve |
| --- | --- | --- | --- |
| F-18 | Baja / mitigada | La exención de la semilla R37 sigue en producción (L65) | Migración `20261028017000`, `ci:local` y publicar antes de cargar la carta real |
| F-234 | Alta / mitigada | Respaldos manuales de producción en claro (L281). Hoy hay 174 `.sql` en claro y 40 `.age` en `C:\Users\mateo\respaldos-ojodelamo` (contados por nombre, sin abrirlos) | El dueño: permiso para limpiar y decidir cuánto se guardan |
| F-237 | Media / mitigada | `aplicar-lote` aceptaba migraciones sin commit | `aplicar-uno.js` sigue «por arreglar» (L284) |
| F-242 | Alta / abierta | Un perfil con correo ajeno se podía crear por la API | `20261028016000` y `ci:local` |
| F-243 | Alta / abierta | La llave privada age está en el escritorio. El archivo sigue ahí (lo vi por su nombre: «LLAVE DEL RESPALDO») | El dueño |
| F-244 | Media / abierta | «Agotado» al elegir el plato | `20261028020000` y `ci:local`; **la web pública queda aparte** |
| F-245 | Media / abierta | La cédula trae los datos del comprador | `20261028019000` y `ci:local` |
| F-246 | Media / abierta | La orden cobrada al crearla nacía «Entregado» | `e07e78a` y `ci:local` |
| F-247 | Media / abierta | Agregar platos a un ticket sin cobrar | En curso |

**P2 (18): antes de la entrega**
- **Contador o abogado:** F-200 a F-205 (nómina) y F-215 (el IVA de las compras y el proveedor para el ATS).
- **El `ci:local` sobre base nueva:** F-85, F-80 y F-238. Además, F-238 deja dos casos sin cubrir (L285).
- **Las pruebas del SRI del dueño:** F-172.
- **Excepciones de Avast:** F-228.
- **Probar la restauración y el ensayo en un proyecto vacío:** F-233 y F-235.
- **El OK del dueño para el nocturno desde una copia fija:** F-236.
- **DR40, bloque C, con Q2 y el plazo del abogado:** F-239.
- **Una migración para la descripción de las llaves en Vault:** F-240.
- **Quitar la excepción de `orders_state_changed_at`:** F-241.

**P3 (9): riesgos aceptados o esperan algo de afuera**
- F-218: Jenkins y Python; ya se pueden rehacer.
- F-23: el panel en 5 idiomas (B7.7).
- F-99: la decide el abogado.
- F-36 y F-38: riesgos aceptados.
- F-95: se ve al encender los avisos push.
- F-106: queda como regla.
- F-128: H37/H38.
- F-139: riesgo aceptado.

## 5. Decisiones que esperan al dueño (o a terceros)

**A. Destraban lo de hoy**
- El permiso para el ciclo completo: respaldo → base nueva → `ci:local` → restaurar (bitácora:56-59).
- Terminar las pruebas del SRI (Q-B3.3, plan:864) y después borrar la firma de la copia local.

**B. Términos y condiciones (punto 8 de la orden)**

Los términos publicados (`PRIVACY_VERSION 2026-10-09`, `lib/legal.ts:24`; `messages/es.json` → `legal.terms.sections[1..4]`) todavía dicen:
- «el pago con tarjeta en la web aún no está disponible»;
- «el costo de envío no está incluido»;
- «las reservas se confirman por WhatsApp»;
- y la sección de cancelaciones no menciona el anticipo.

Lo que espera al dueño o al abogado:
- **El texto de cancelaciones** (bitácora:56). Es Q-B11.3 (plan:922) y la pregunta 56 de `docs/25` (`docs/25-gerencia-rrhh-activos.md:772`, 48 h).
- **Los datos del responsable:** razón social, correo de privacidad y año. Siguen sin marcar en el checklist §1.
- **La casilla única de 18 años o más** (Q-B6.3, la confirma el abogado).
- **Una sola versión nueva**, hecha con GPT y revisada por el abogado (Q-B11.1).
- **El dominio** (DR2, Q-B11.2).
- **El correo de salida** (DR25 y Q-B11.4: Resend con dominio, o Gmail por SMTP) y el SMTP de Auth (DR21).
- **PayPhone:** el token, el storeId, registrar la web y la notificación externa (Q-B11.5).
- **Las EIPD** de `docs/31` y `docs/47`.

**C. DR40: preguntas Q1–Q9**

Están en el plan del scratchpad, `...\scratchpad\dr40\plan.md:667-677`. La recomendación va entre paréntesis.
- Q1: ¿se cifra también `electronic_invoices.buyer_id`? (sí)
- Q2: `authority_requests.subjects` (minimizar, más un plazo del abogado).
- Q3: la cédula del personal (corregir D47 y aceptar el riesgo con fecha).
- Q4: qué se ve entero (sí a lo propuesto).
- Q5: ¿una copia impresa de la clave? Es la mitad abierta de Q-B9.2b.
- Q6: borrar los respaldos que están en claro.
- Q7: qué se hace con los respaldos de antes de M3.
- Q8: autoridades e invitados (sí, en una pieza aparte).
- Q9: los permisos y los días de cada paso.

**D. Contador y abogado**
- Las 56 preguntas de `docs/25` §8 (líneas 596-776). Ninguna está marcada como respondida.
- Las 13 del informe del 25-oct, §6 (`docs/dueno/informes/revision-2026-10-25/README.md:324-357`).
- 8c y 8d, el régimen, el método de inventario y las cuentas 5.3.05 y 2.1.16.
- Confirmar en el panel el aviso de la tabla del IR 2026 antes de aprobar una nómina (`docs/10:36-38`).

**E. Cuentas y seguridad (acciones del dueño)**
- Revocar el token del bot de Telegram (bitácora:559-561).
- Las excepciones de Avast y volver a encender su análisis HTTPS (F-228).
- Sacar la llave del respaldo del escritorio (F-243) y limpiar los respaldos en claro (F-234).
- El OK para F-236.
- En Supabase: contraseña mínima de 10, confirmar que el proyecto anterior sigue eliminado (si no, rotar su clave secreta), MFA en producción y SMTP (B11.6).
- La facturación de GitHub y los topes en las consolas de Anthropic y Google.
- Reinstalar Python y rehacer Jenkins (F-218).

**F. Operación**
- Las recetas reales y el conteo inicial.
- El pin del local y los tramos de envío.
- La carta real: producción está vacía.
- Los modelos 3D en producción (Q-B1.1) y los datos de cocina (Q-B1.3).
- El visto bueno de 6.5.
- Probar 2.1 en su iPhone y 2.4 en su PC.
- El piloto 7.1, el monitor externo (Q-B4.2) y Sentry (DR8, más adelante).

**G. Tesis** (`docs/dueno/planes/plan-tesis-2026-10-27.md:607-686`)
- Q1: las fechas (DR1, **bloquea**).
- Q4: si habrá ventas reales.
- Q5: la fecha del SUS.
- Q6: qué publicaciones salen antes de la entrega.
- Los datos de las preguntas 10, 11, 12, 14, 15 y 17.
- Firmar el acta del 22-oct.
- Dar el permiso para medir Lighthouse en producción.

**H. Checklist**

`docs/dueno/negocio/datos-del-negocio-checklist.md` tiene **59 filas sin marcar** y solo 4 marcadas.

## 6. Bitácora: lo prometido que no se entregó

| Línea | Promesa | Estado |
| --- | --- | --- |
| 24-25 | El «Agotado» también en la web pública (F-244) | Pendiente |
| 38-40 | Aplicar las migraciones y pasar el `ci:local` con permiso | Las migraciones se aplicaron en local (según el encargo); falta el `ci:local`. **No hay entrada de la noche del 28-oct** (F-246, la aplicación de las 22:40, F-247) |
| 349-353 | «Rehacemos» las capturas de Caja, Contabilidad, Activos y RRHH con el módulo encendido | Sin hacer: el manual sigue con los módulos apagados (`docs/dueno/manual/caja.md:7`, `contabilidad.md:8`, `rrhh.md:7`) |
| 363-365, 374-375 | El SUS y las recetas | Del dueño, pendientes |
| 412-416 | Medir Lighthouse en producción con permiso | Pendiente |
| 497-506 | Q-B9.2b, revocar el token de Telegram y los datos de DR43 | Q-B9.2b respondida a medias (falta la copia impresa); lo demás, pendiente |
| 655-657 | Borrar la firma local al terminar las pruebas del SRI | Pendiente: las pruebas siguen; `funciones-sri.log` se escribió a las 23:50 |
| 116-119 | Leer la tesis, firmar el acta y el día de medición E12 | Pendiente |

## 7. Otros hallazgos útiles para la revisión grande

- **`CHANGELOG.md` está atrasado.** Lo tocaron por última vez el 24-oct (`6a066ba`). El «Sin publicar» (líneas 7-16) todavía lista F-78 y `fase/pedido-guiado`, ya publicados. No hay entradas para los PR #128–#130, B8 a B11.5 ni lo del 28-oct.
- **`docs/23` y `docs/45` no trazan F-244, F-245 ni F-247.** Ninguna de estas palabras aparece en ellos: `billing_buyer_lookup`, `menu_portions_available`, `Agotado` ni «agregar platos».
- **Basura para quitar:** `supabase/borradores/20261027590000_anticipo_revision.sql` es **byte por byte igual** a la migración publicada (mismo hash `942944e…`). Junto a él están los scripts `b115r_migracion.py` y `vigente.py`.
- **El plan de DR40 vive solo en el scratchpad y ya chocó con las migraciones de hoy:**
  - propone `20261028020000_cedula_cifrada_ampliar` y `…030000`, pero `020000` ya es la de los platos agotados y `021000` es la de F-247;
  - además, `create_order` cambió en `010000` y `017000` después de escrito el plan.
- **Índices viejos:**
  - `docs/dueno/README.md:20` todavía señala `decisiones-pendientes-2026-10-14.md` como la lista vigente, cuando la reemplazó el §10 del plan de cierre;
  - la tabla de DR de `docs/21` (desde la línea 2992) no tiene columna de estado en la mayoría de las filas.
- **Archivos sensibles en el escritorio** (los vi por su nombre, no los abrí):
  - la llave age (F-243);
  - una firma `.p12` en `C:\Users\mateo\Desktop` y otra copia en `C:\Users\mateo\OneDrive\Desktop`, que es una carpeta de OneDrive (su nombre lleva un número de identificación; no lo copio).
- **Advertencias de la CSP en local:** `herramientas-claude\logs\app-local.log` registra `font-src` bloqueando `fonts.gstatic.com` en `/login` y `/admin/ordenes` (28-oct, 16:08Z). Es para el revisor de seguridad o del frontend; la causa no está verificada.
- **Documentos del dueño en la raíz del repo** (ignorados): la tesis, la rúbrica, `solicitudAprobada.pdf` y otros. No son basura: se quedan.
- **Edge Functions:** HEAD tiene 20 sin contar `_shared`; se despliegan 17, porque las 3 simuladas no. La rama de hoy no toca ninguna, así que la próxima publicación es solo migraciones (6 + 1 de F-247) y la web.

## 8. Archivos clave (rutas absolutas)

- `C:\Users\mateo\WORK SPACE\OjoDelAmo\Ojo-Del-Amo\docs\10-estado-y-pendientes.md`
- `C:\Users\mateo\WORK SPACE\OjoDelAmo\Ojo-Del-Amo\docs\41-registro-de-fallas.md`
- `C:\Users\mateo\WORK SPACE\OjoDelAmo\Ojo-Del-Amo\docs\dueno\planes\plan-cierre-2026-10-23.md`
- `C:\Users\mateo\WORK SPACE\OjoDelAmo\Ojo-Del-Amo\docs\dueno\planes\estado-y-plan-2026-10-27.md`
- `C:\Users\mateo\WORK SPACE\OjoDelAmo\Ojo-Del-Amo\docs\dueno\bitacora.md`
- `C:\Users\mateo\WORK SPACE\OjoDelAmo\Ojo-Del-Amo\docs\25-gerencia-rrhh-activos.md`
- `C:\Users\mateo\WORK SPACE\OjoDelAmo\Ojo-Del-Amo\docs\dueno\negocio\datos-del-negocio-checklist.md`
- `C:\Users\mateo\WORK SPACE\OjoDelAmo\Ojo-Del-Amo\scripts\respaldar-local.mjs` y `scripts\respaldar-local-pure.mjs`
- `C:\Users\mateo\WORK SPACE\OjoDelAmo\Ojo-Del-Amo\docs\historial\pruebas\2026-10-27-fase-b9-cierre-7.md`
- `C:\Users\mateo\WORK SPACE\OjoDelAmo\herramientas-claude\respaldos-local\2026-10-28-2240\conteos.json`
- `C:\Users\mateo\AppData\Local\Temp\claude\C--Users-mateo-WORK-SPACE-OjoDelAmo-Ojo-Del-Amo\25efdbcb-21cb-43f0-8933-24c22f0736a9\scratchpad\dr40\plan.md`

## Preguntas abiertas

- ¿Cómo se aplicaron las seis migraciones del 28-oct en la base local del dueño: con `supabase migration up` o con psql? ¿Están en `supabase_migrations.schema_migrations`? El respaldo 2026-10-28-2240 lista 183 migraciones (hasta 20261027640000) y la restauración exige la misma lista.
- ¿Autoriza el dueño estos pasos? Poner `main` local al día con `origin/main` (173 commits). Crear tags `respaldo/2026-10-29/*`. Hacer un `git bundle` del código sin push fuera del repo. Borrar las 5 ramas viejas y los 4 `worktree-agent-*` locales después de los tags.
- ¿Terminó el dueño las pruebas del SRI (Q-B3.3)? De eso dependen borrar la firma local, el `ci:local` sobre base nueva, F-172 y DR40.
- ¿Sigue en producción la clave de Anthropic? El checklist dice «cargada y probada» (14-oct), el vaciado conservó `integration_secrets` y `docs/10` dice que B7.7 espera la clave. Comprobarlo requiere leer producción con permiso.
- ¿Se corrió `verificar-privilegios-prod.mjs` después del PR #129 (81 migraciones)? No encontré ningún registro en docs ni en la bitácora.
- ¿Qué responde el dueño a DR40 Q1–Q9 y a la copia impresa de la clave (Q-B9.2b)? ¿Se pasa el plan de DR40 del scratchpad al repo, con números de migración nuevos?
- ¿Qué texto de cancelaciones va en los términos (Q-B11.3 y pregunta 56)? ¿Cuáles son los datos del responsable (razón social, correo de privacidad, año), el dominio (DR2), el proveedor de correo (DR25) y las claves de PayPhone?
- ¿Sigue Órdenes dentro de su tope de 265 kB de JavaScript después de F-244, F-245 y F-247? Hace falta un build para medirlo; el 27-oct estaba en 261 kB.
- ¿Autoriza el dueño limpiar los 174 `.sql` en claro de los respaldos de producción (F-234) y sacar del escritorio la llave age (F-243) y las copias de la firma `.p12`, una de ellas en una carpeta de OneDrive?
