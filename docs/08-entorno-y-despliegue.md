# 08 · Entorno, despliegue y operación

## Variables de entorno

Solo se necesitan **dos** para que la app funcione:

```
NEXT_PUBLIC_SUPABASE_URL=https://pbfzrteqrbbbzzordvgp.supabase.co
NEXT_PUBLIC_SUPABASE_ANON_KEY=sb_publishable_...
```

El proyecto de producción es **`pbfzrteqrbbbzzordvgp`** (`us-east-1`,
Estados Unidos, Postgres 17) desde la decisión del dueño del 4-nov-2026
(D122). El anterior, `ewsjwcqnklixhgfstrix` (`ca-central-1`), de otra cuenta
de Supabase, queda de respaldo sin datos que conservar de 2 a 4 semanas y
después se pausa o se borra desde esa cuenta. El cambio sigue el orden de
«Publicar en un proyecto nuevo», abajo.

Y una **opcional**, que no es secreta (H02, `docs/24`):

```
NEXT_PUBLIC_SITE_URL=https://ojo-del-amo.vercel.app
```

Es la dirección pública del sitio para el canonical, el sitemap y la ficha
de Google (`lib/site.ts`). Si falta, se usa `VERCEL_PROJECT_PRODUCTION_URL`,
que Vercel pone sola, y si tampoco existe, el dominio publicado hoy. Se
cambia el día que haya dominio propio (paso «Cambio de dominio» de `docs/21`).

Las dos variables de Supabase se validan en `lib/env.ts` (H04): si falta una, el error dice cuál y dónde configurarla, en vez de un fallo lejano. Los clientes de `lib/supabase/` ya no usan `process.env.X!`.

**La web y el panel no usan la service role key.** Todo pasa por RLS con la
anon key. Verificado: `grep -rn "SERVICE_ROLE" app components lib` no
devuelve nada. En el servidor la usan solo las Edge Functions
(`supabase/functions/`), que la reciben de Supabase sin que nadie la escriba
(S14 de `docs/00`). Las pruebas contra el Supabase local (`ci:local`,
`verify:schema` y algunas e2e) usan la de ese Supabase local, que
`ci:local` lee de `supabase status`; nunca la de producción.

### Los archivos de entorno

| Archivo | ¿Lo lee Next? | ¿Va a git? | Contenido |
| --- | --- | --- | --- |
| `.env.local` | **Sí** | No (ignorado) | Credenciales reales de producción |

No hay `.env.example` (decisión «un solo `.env.local`», `docs/00` y
`CLAUDE.md`): el **contrato** de variables es `lib/env.ts`, que valida al
arrancar las dos que necesita la web (`NEXT_PUBLIC_SUPABASE_URL`,
`NEXT_PUBLIC_SUPABASE_ANON_KEY`). Solo la CI, `npm run ci:local` y
`verify:schema` usan además `ADMIN_EMAIL`, `ADMIN_PASSWORD`, `TEST_CLIENT_EMAIL`
y `TEST_CLIENT_PASSWORD` (las definen `.github/workflows/ci.yml` y
`scripts/ci-local.mjs` para el Supabase local).

### Las claves de la IA (H22; desde B8.5, en Configuración → IA)

**Desde Configuración → IA:**
- El dueño pega la clave de Anthropic (Claude) y la de Google (Gemini) en
  **Configuración → IA** (hasta B8.5 estaban en Integraciones).
- La Edge Function `integrations` las prueba (lista los modelos, sin costo) y
  las guarda en Vault.
- La de Anthropic la leen `ai-weekly` (H23b: el lote, los guiones y las
  variantes) y `translate` (B7.2: la traducción con IA, solo con el motor
  «ai»; con el traductor del navegador no se usa).
- La de Google la lee `ai-media` (B8.6: las imágenes con IA).
- Lo de abajo sigue valiendo para los scripts locales.


`ANTHROPIC_API_KEY` solo la usa `npm run ai:week` / `npm run ai:eval` (y, desde
H23, el trabajo semanal del servidor). Nunca es `NEXT_PUBLIC_`, nunca llega al
navegador y el escáner de secretos la detecta si se cuela en un archivo. El
dueño la crea en la consola del proveedor **con un límite de gasto** y la pone
en `.env.local`. Sin ella, `--simulado` corre el lote completo sin red ni
costo. El lote no corre contra producción sin `--allow-remote` y permiso
explícito; si se hace, se borran después las filas de prueba de `ai_runs` y
`weekly_briefs`.

> La regla `env.download` sigue en `.gitignore` a propósito: es el nombre que
> usa el botón de descarga de Supabase. Si alguien vuelve a bajar credenciales,
> git las ignora solas.

## Correr en local

```bash
npm install
npm run dev        # http://localhost:3000
```

Si el puerto 3000 está ocupado, Next salta al 3001 y lo avisa. Para liberarlo
en Windows:

```powershell
Get-NetTCPConnection -LocalPort 3000 -State Listen |
  Select-Object -ExpandProperty OwningProcess -Unique |
  ForEach-Object { Stop-Process -Id $_ -Force }
```

Otros comandos:

```bash
npm run build      # build de producción (en la laptop del dueño, no: abajo)
npm start          # sirve el build
npm run lint       # eslint
npx tsc --noEmit   # solo chequeo de tipos (rápido)
```

En la laptop del dueño `.env.local` apunta a producción, y `npm run build` a
secas mete esas `NEXT_PUBLIC_*` en el JavaScript del navegador: la app armada
hablaría con la base de producción. Ahí el build se arma con
`npm run ci:local -- --solo build`, que lo hace contra el Supabase local y deja
el marcador `.next/ci-local.json`. Lo sirve una herramienta local del dueño,
fuera de este repositorio (D80), que se niega (código 3) si `.next` no es ese
build: sin el marcador, con otro `apiUrl` que el de `supabase status` o con un
`.next/BUILD_ID` más nuevo que el marcador. Es la regla de las e2e,
`isLocalBuildMarker` de `scripts/ci-local-pure.mjs`: sin esa herramienta, se
comprueba lo mismo antes de `npm start` (F-352). En la CI y en Vercel,
`npm run build` sigue igual: tienen su propio entorno.

## Conectarse a la base de datos

La "direct connection" de Supabase (`db.<ref>.supabase.co:5432`) **solo
resuelve por IPv6**. Desde una red sin IPv6 hay que usar el pooler IPv4:

| Dato | Valor |
| --- | --- |
| Host | el «Session pooler» de `us-east-1`: se copia de Dashboard → Connect (el prefijo `aws-0` o `aws-1` depende del proyecto) |
| Puerto | `5432` (sesión) |
| Usuario | `postgres.pbfzrteqrbbbzzordvgp` |
| Base | `postgres` |

La contraseña va **percent-encoded** en la URL (la CLI lo exige: un `@`, `#`,
`/` o `%` sin codificar da `28P01`). El proyecto anterior estaba en
`ca-central-1`, con el host `aws-1-ca-central-1.pooler.supabase.com` y el
usuario `postgres.ewsjwcqnklixhgfstrix`.

> La dirección IPv6 del host directo **cambia sola** con el tiempo. No la
> guardes en ningún lado.

## Aplicar cambios de esquema

El esquema vive en `supabase/migrations/` (un archivo por bloque lógico, con
timestamp en el nombre) y los datos de catálogo en `supabase/seed.sql`.

**Para levantar un proyecto vacío:** aplicar en orden **todas** las migraciones
de `supabase/migrations/` (la lista completa y al día vive en
`supabase/README.md`; aquí no se duplica), después `seed.sql`, y crear el
usuario admin y promoverlo (ver `supabase/README.md`). Saltarse una migración
deja la base sin límites, sin `payment_settings`, sin LOPDP o sin la
revocación de privilegios, y `verify:schema` falla.
8. `node scripts/verificar-esquema.mjs` — comprueba RLS, precios, stock
   concurrente, auditoría y derechos del cliente contra el proyecto

Dos formas de aplicarlos: **Supabase → SQL Editor** (pegar y ejecutar en orden)
o **Supabase CLI** (`supabase link --project-ref <ref>` + `supabase db push`,
que además registra qué migraciones ya se aplicaron).

**En `pbfzrteqrbbbzzordvgp` (desde D122)** las migraciones entran con
`npx supabase@2 db push --db-url "<URL del pooler>"`, que aplica cada una en
su transacción y la **registra** en `supabase_migrations.schema_migrations`:
producción tiene historial por primera vez. El ensayo sigue siendo
`aplicar-lote.mjs` sin `--confirmar` (se deshace); la corrida, `db push`,
porque `aplicar-lote --confirmar` no registra y dejaría el historial atrás.

**En el proyecto anterior** no había `schema_migrations` (la última aplicada
está en `docs/10`). Con el respaldo hecho (`respaldar-prod.sh`), las nuevas se aplicaban
desde `herramientas-claude/` (fuera del repositorio) con `aplicar-lote.mjs`,
todas en una transacción (`--env .env.local`, `--desde <la última aplicada>`,
`--hasta <la última del lote>`; sin `--confirmar` las corre y las deshace: es
el ensayo). `aplicar-uno.js`, que las aplicaba una por transacción, quedó
archivado el 4-nov en `herramientas-claude/archivo/2026-10-30/produccion/`.
`aplicar-lote` se niega
si `git status` muestra algo en `supabase/migrations`, incluso un archivo
ignorado, y antes de conectarse toma la lista y el SQL del commit de `HEAD`,
no del disco: solo viaja lo que tiene commit, aunque un archivo cambie durante
la corrida. Imprime el commit y la lista exacta; el ensayo y la corrida con
`--confirmar` tienen que mostrar el mismo commit.

Todos los archivos son **idempotentes** (`if not exists`, `create or replace`,
`drop policy if exists` + `create policy`, seeds con `on conflict`) y nunca
contienen `TRUNCATE` ni `DROP` de datos de negocio.

**Regla:** ningún cambio de esquema se hace a mano en el dashboard. Se escribe
una migración nueva (`<timestamp>_<que_cambia>.sql`), se aplica, y se
actualiza `docs/02-base-de-datos.md` en el mismo commit.

## Repositorio

**`github.com/ojodelamo/Ojo-Del-Amo`** — privado.

Es una **copia independiente**, no un fork: no tiene relación con
`Mundrack/Ojo-Del-Amo` (el repo personal anterior, que quedó desconectado de
esta carpeta pero sigue existiendo).

### Autenticación de git en esta máquina

GitHub CLI guarda el token en el keyring de Windows y el helper de
credenciales es **global**: toda la máquina se autentica como `ojodelamo`.

> ⚠️ Si abres otro proyecto que pertenezca a la cuenta personal `Mundrack`,
> el push **fallará por permisos**. Hay que guardar también esa cuenta
> (`gh auth login`) y alternar con `gh auth switch`.

La identidad de los commits (`user.name` / `user.email`) sigue siendo
`Mundrack <correo-personal-del-autor>` a nivel global. Es solo la etiqueta del
commit, no tiene que ver con permisos.

## Calidad y CI (Fase 3, 2026-10-08; barata desde 2026-10-15)

| Comando | Qué hace |
| --- | --- |
| `npm run check` | tipos + ESLint + Prettier (solo comprueba) + pruebas unitarias + escaneo de secretos + `i18n:check` + `dead-code` + `audit:deps:check` (la auditoría de dependencias; sin red avisa y sigue, D107.8) |
| `npm run test:coverage` | las pruebas unitarias con la cobertura de `lib/` (V8): resumen en la terminal y `coverage/coverage-summary.json` (ignorado por git). El 25-oct-2026: 65,9 % de sentencias, 67,3 % de ramas, 65,2 % de funciones y 66,7 % de líneas. Desde B9.4 tiene umbral (un punto por debajo, en `vitest.config.ts`) y lo corre `npm run check` en lugar de `test:unit`. La lógica de dinero, stock y permisos vive en SQL y la cubren `verify:schema` y `scripts/sql`, no esta cifra |
| `npm run build` | build de producción; en CI se hace con variables públicas de relleno; en la laptop del dueño, con `npm run ci:local -- --solo build` (D80) |
| `npm run test:e2e` | pruebas de humo con Playwright contra `next start` (usa `PORT`/`PLAYWRIGHT_BASE_URL` para no chocar con el dev server) |
| `npm run verify:schema` | suite contra la base configurada en `.env.local` o en el entorno; **no** correrla contra producción sin permiso |
| `npm run ci:local` | la revisión pesada de la CI en la laptop, contra el Supabase local (abajo, «`npm run ci:local`») |
| `npm run dead-code` | `knip && knip --production`: archivos y exports sin uso y, en modo producción, lo que solo usan las pruebas (D107) |
| `npm run audit:deps` | `npm audit` de las dependencias de producción y, desde F-175, de las librerías `npm:` de las Edge Functions (en una carpeta temporal, solo el lockfile); falla ante avisos altos o críticos sin excepción fechada y ante un `npm:` sin versión exacta |
| `npm run format` / `npm run lint:fix` | arreglan formato y lint |

Al commitear, Husky corre lint-staged y `typecheck`. lint-staged pasa ESLint y
Prettier al código, Prettier a JSON, CSS, YAML y Markdown (los `.md` de
`docs/` y `ai/` están en `.prettierignore`) y el escaneo de secretos a todo
archivo tocado. Si la CI falla, el reporte de Playwright queda como artefacto
de la corrida.

### Qué corre en GitHub y cuándo (fila 1.9 del plan de la fase 2)

El repositorio es privado: GitHub Actions da **2 000 minutos al mes** y se
acabaron el 13-oct (la cuenta quedó en «Usage blocked» hasta el 1-nov). Del 10
al 13-oct hubo 77 PR, y cada PR y cada push a `main` corrían la revisión
pesada. El dueño no quiere pagar; desde la rama `fase/ci-barata-3`
(`.github/workflows/ci.yml`):

| Revisión | Cuándo corre | Qué hace | Duración medida |
| --- | --- | --- | --- |
| **Rápida** (`check`) | En cada PR (un push a `main` no corre nada, abajo) | tipos, ESLint, Prettier, unitarias, secretos, i18n, código muerto, auditoría de dependencias y build | 2,5–3,2 min |
| **Pesada** (`schema`) | **Solo a pedido** (abajo) | Supabase local con Docker, tipos al día, admin y cliente de prueba, privilegios contra la lista blanca, jobs de conservación, pruebas SQL de `scripts/sql/suite.json`, el candado del tope de la IA con dos sesiones (`scripts/verificar-candado-ia.mjs`), vigilante con archivos de prueba, `verify:schema`, build y Playwright | 12–16 min; build y Playwright son ~12 |
| **Nada** | Un cambio que solo toca documentación: `docs/`, cualquier `.md`, `graphify-out/`, `.graphifyignore` | — | 0 |

Las duraciones son de las corridas 38419400402 y 38431702228 (13-oct). Los
`.md` de `ai/` sí corren la rápida (son los textos que lee la IA, copiados en
la Edge Function), igual que `CLAUDE.md` y `AGENTS.md` (una prueba exige que
sean iguales).

**Un push a `main` no corre nada.** `main` solo recibe PR que ya pasaron la
rápida: GitHub la corre sobre la mezcla del PR con `main`, así que repetirla
al fusionar gastaba la mitad de los minutos sin revisar nada nuevo. Dos
límites, escritos para no olvidarlos:
- GitHub no lo impone: el repositorio privado gratis no tiene protección de
  rama (`docs/11`, TOOL-05). Es una regla de trabajo: todo entra por PR
  (`docs/27`, lista de verificación) y nadie hace push directo a `main`.
- La rápida del PR revisó la mezcla con el `main` de su último push. Si
  `main` avanzó después (otro PR fusionado), «Update branch» en el PR la
  vuelve a correr sobre el `main` nuevo antes de fusionar.

**Cómo pedir la pesada:**
- **En el PR:** la etiqueta `ci-completa`. Corre al ponerla (con la rápida) y
  en cada push mientras la tenga: quítala cuando ya no haga falta, porque
  cada corrida cuesta ~16 min. Otra etiqueta no gasta minutos, pero sí crea
  una corrida con los dos jobs saltados (abajo, «Jobs saltados»). La
  etiqueta se crea una sola vez:
  `gh label create ci-completa --color 0e8a16 --description "Corre la CI pesada (Supabase local y e2e)"`.
- **A mano:** Actions → CI → **Run workflow**, en cualquier rama. Corre solo
  la pesada; con la casilla `e2e` desmarcada deja fuera el build y Playwright
  (~5 min en vez de ~16). Sirve también para un PR que solo toca
  documentación, que el filtro de rutas no despierta ni con la etiqueta.
- **En la laptop:** `npm run ci:local` (abajo), sin gastar minutos.

**Jobs saltados.** Un job que su `if` deja fuera igual crea su check en el PR,
como «skipped», y GitHub lo cuenta como aprobado; el PR muestra el último
check de cada nombre. Por eso un job saltado no lleva el nombre real: con
otra etiqueta o con «Run workflow», `check` aparece como «Rápida (no corre en
esta corrida)» y `schema` como «Pesada (no corre en esta corrida)», y un
«Tipos, lint, formato, unitarias, build» o un «Esquema y e2e contra Supabase
local» en rojo sigue a la vista. El nombre se calcula con la misma condición
del `if` (lo comprueba `tests/unit/ci-local.test.ts`).

**Cuándo hay que pedirla (regla B10 de `docs/00`):** antes de fusionar un PR
que traiga una migración o cambie una función SQL, una policy, una Edge
Function, `scripts/sql/` o un `scripts/verificar-*.mjs`. Vale la etiqueta en
verde o `npm run ci:local` en verde, con su resumen pegado en el PR. Lo demás
va con la rápida.

**Lo que ya no revisa GitHub:** un cambio que solo toca documentación. Por eso
el pre-commit pasa Prettier también a los `.md` de la raíz (README,
CHANGELOG…) y el escaneo de secretos a todo archivo; quien commitee sin el
hook corre `npm run check` antes de subir.

**Cachés:**
- npm, la de `setup-node`;
- el build de Next (`.next/cache`), con clave por sistema, lockfile y fuentes,
  y si no hay una igual, la última con el mismo lockfile. GitHub solo deja
  usar las cachés del mismo PR y de `main`, y en `main` ya no corre nada: la
  reusan las corridas siguientes del mismo PR (otro push, la etiqueta). El
  build ya tarda ~40 s, así que ahorra poco.
- **Sin caché de los navegadores de Playwright, a propósito.** La pesada
  nunca corre en `main`, así que una caché guardada en un PR solo la verían
  las corridas de ese PR, y `actions/cache` la guarda solo si el job terminó
  bien (justo cuando no hace falta repetir). Con acierto igual hay que
  instalar las dependencias del sistema; el ahorro era de segundos por
  corrida y cada PR sumaba una entrada de cientos de MB a la cuota de 10 GB.

**Cuánto gasta al mes (estimación).** GitHub cobra cada job redondeado al
minuto: la rápida ~3, la pesada ~16 (o ~5 sin e2e), el respaldo ~3 por noche.
Supuestos: cada PR de código corre la rápida una vez (al fusionarse en `main`
ya no corre nada; cada push más al PR suma otra); uno solo de documentación
no corre nada.

| Partida | Supuesto | Minutos |
| --- | --- | --- |
| Rápida | 100 PR de código × 1 corrida × 3 min | 300 |
| Pesada | 10 corridas a pedido × 16 min | 160 |
| Respaldo nocturno | 30 noches × 3 min | 90 |
| Vigilante | su sección, más abajo | 150–450 |
| **Total** | | **~700–1 000 de 2 000** |

Con el esquema anterior, esos mismos 100 PR costaban 100 × 2 × (3 + 16) =
3 800 minutos solo de CI. Si el ritmo vuelve a ser el de octubre (~15 PR al
día, unos 450 al mes), la rápida sola son 450 × 3 = 1 350 (con el push a
`main` eran 2 700, más de lo que hay): entra, pero deja poco para la pesada,
el respaldo y el vigilante. La palanca siguiente es juntar los cambios en
menos PR.

### `npm run ci:local`: la pesada en la laptop

Repite el job `schema` paso por paso, con cronómetro y un resumen ✓/✗ al
final (`scripts/ci-local.mjs`; la lógica pura, en `scripts/ci-local-pure.mjs`,
con sus pruebas en `tests/unit/ci-local.test.ts`).

**Antes de correrlo:**
- Docker encendido y las dependencias instaladas (`npm ci`).
- Chromium y WebKit de Playwright (`npx playwright install chromium webkit`;
  el paso `e2e` lo comprueba y, si falta, lo instala).
- El Supabase local levantado como en la CI, con Mailpit (la suite lo usa):
  `npx supabase@2 start -x studio,imgproxy,edge-runtime,logflare,vector,pg_prove`.

No hace falta `psql` en la máquina (usa el del contenedor
`supabase_db_<project_id>`) ni servir las Edge Functions: si no responden,
las levanta en segundo plano como la CI y las apaga al terminar.

**Con Avast en la laptop (F-228).** Su escaneo HTTPS hace que el runtime de
las funciones no pueda bajar sus paquetes de npm y no arranquen. Mientras no
haya excepciones en el Escudo web para `registry.npmjs.org` y `jsr.io`, antes
de `ci:local` (o de probar el SRI en local) se levantan a mano, por un proxy
del registro que sí confía en la raíz de Avast (archivos en
`herramientas-claude/`):

```bash
NODE_EXTRA_CA_CERTS=../herramientas-claude/avast-root.pem node ../herramientas-claude/npm-proxy.mjs &
npx supabase@2 functions serve --env-file ../herramientas-claude/functions-npm-proxy.env &
```

`ci:local` ve que ya responden y no las levanta otra vez.

**El SRI de pruebas desde local, con Avast (28-oct).** El proxy cubre los
paquetes, no el SRI: Avast también intercepta `celcer.sri.gob.ec` y
`sri-invoices` no confía en su certificado. Mientras no haya excepción para
ese dominio, el análisis HTTPS de Avast se apaga durante las pruebas del SRI
y se vuelve a encender al terminar. Para comprobarlo, el emisor del
certificado que ve Docker tiene que ser el del SRI (DigiCert), no «Avast
Web/Mail Shield Root»:
`docker exec supabase_storage_<project_id> node -e "fetch('https://celcer.sri.gob.ec/comprobantes-electronicos-ws/RecepcionComprobantesOffline?wsdl').then(r => console.log(r.status))"`
da 200.

| Paso | Qué hace |
| --- | --- |
| `funciones` | Si `OPTIONS …/functions/v1/staff-accounts` no da 200, `npx supabase@2 functions serve` en segundo plano, y espera como la CI |
| `tipos` | `supabase gen types` con la CLI de la CI (2.120.0) contra `lib/database.types.ts` |
| `usuarios` | Crea `pruebas@local.test` si falta (contraseña: `ADMIN_PASSWORD` del entorno o la de la laptop), lo promueve, se detiene si tiene una app autenticadora verificada (el panel le pediría el código; con `--limpiar-factores-pruebas` se la quita), comprueba que entre y crea un cliente de prueba nuevo (`cliente-<hora>@local.test`). La cuenta del dueño, `admin@local.test`, no se usa ni se toca: tiene su app autenticadora (B2 del plan de cierre) |
| `limites` | `delete from public.rate_limits`: la suite empieza sin los intentos de corridas anteriores (la CI siempre arranca con una base nueva). Pausa la tarea `unpaid-expiry` (las pruebas siembran pedidos viejos sin pagar a propósito) después de guardar cómo estaba, y al terminar la devuelve así, también con Ctrl+C, con una línea en el resumen: «estaba activa; devuelta» o «ya estaba pausada antes de la corrida; sigue pausada» (F-269). Si la corrida se corta a la fuerza (sin Ctrl+C), la tarea queda pausada y la corrida siguiente la encuentra así: lo dice su resumen. Desde D82, si la base no tiene cuenta para transferir, pone una de prueba (`0000000001`, «Banco de prueba (ci:local)»): la web ofrece la transferencia solo con una cuenta guardada y las pruebas crean transferencias del público. Al terminar (también con Ctrl+C) la borra, solo si sigue con todos sus datos de prueba; una cuenta que ya estaba no se toca. La CI pone la suya en «Crear admin y cliente de prueba». Nunca va en `supabase/seed.sql`, que también se aplica al levantar un proyecto nuevo |
| `privilegios` | `scripts/verificar-privilegios.mjs` con el psql del contenedor (`DB_CONTAINER`): la lista blanca de funciones, las vistas sin escritura y la API sin TRUNCATE, REFERENCES, TRIGGER ni MAINTAIN, y desde D55 tres puertas más: ninguna tabla de `public` sin RLS, ninguna que `anon` pueda escribir y los privilegios por omisión de postgres sin escritura para `anon`; desde D106, otras tres: ninguna secuencia de `public` con algo para `anon`, ninguna tabla que `anon` pueda leer sin una policy de lectura para él y los privilegios por omisión sin SELECT ni secuencias para `anon` |
| `conservacion` | `run_scheduled_retention('cron')` y `clear_old_delivery_coords()` como postgres |
| `sql` | Las pruebas de `scripts/sql/suite.json`, la misma lista que lee la CI. Con `--solo sql` corre antes `limites` (la cuenta de prueba, D82) |
| `candado` | Tres pruebas con dos sesiones a la vez (`scripts/dos-sesiones.mjs`). `scripts/verificar-candado-ia.mjs`: piden el tope de la IA (`ai_reserve`) y la segunda debe esperar a la primera y chocar con el tope. `scripts/verificar-bloqueo-reservas.mjs` (F-69): una tiene la reserva y pide el pedido mientras la otra cancela la última cuenta; no deben cruzarse y la reserva queda cerrada. `scripts/verificar-bloqueo-stock.mjs` (F-16a): un pedido nuevo tiene un insumo mientras la tarea de vencidos cancela dos pedidos que los devuelven al revés; no deben cruzarse y los dos quedan cancelados. Con `PSQL_DOCKER`, sus psql son los del contenedor; las tres borran lo sembrado al final |
| `vigilante` | Solo con `--con-vigilante`: las tres corridas con archivos de prueba y `verificar-vigilante-corrida.sql`. Necesita `pdftotext` (poppler; en Windows lo trae Git Bash) |
| `esquema` | `verify:schema` con las variables de la CI, `CI=1` incluido (lo que en local se omitiría, aquí falla como en la CI), y el token del vigilante de Vault |
| `carga` | `scripts/carga/create-order.mjs` (T4 y T5, B9.4): 20 pedidos de a uno (su p95 no pasa de 1 s) y después 50 usuarios virtuales con 2 pedidos cada uno a la vez, por la API pública como la web; mide p50, p95 y p99, falla si un pedido no sale o el p95 de a uno pasa el límite, y borra lo que creó. Con `--guardar`, su resumen JSON va a `docs/historial/pruebas/` (ver «La prueba de carga», abajo) |
| `build` | `npm run build` con las `NEXT_PUBLIC_*` locales; deja `.next/ci-local.json` |
| `e2e` | `npx playwright install chromium webkit` (si ya están, solo lo comprueba) y `npx playwright test --workers=1` con `CI=1`: todo en Chromium y tres specs también en WebKit con la pantalla de un iPhone 13 (T3, `docs/07`, «Navegadores») |

**Opciones:**
- `--seguir`: no para en el primer fallo.
- `--sin-e2e` y `--sin-build`: los dejan fuera (sin build, las e2e usan el
  último build de ci:local).
- `--con-vigilante`: suma el vigilante.
- `--guardar`: deja el resumen de la corrida en
  `docs/historial/pruebas/AAAA-MM-DD-<rama>.md` (rama, commit, pasos con su
  detalle y veredicto; B4.1 del plan de cierre).
- `--limpiar-factores-pruebas`: quita las apps autenticadoras de
  `pruebas@local.test` (las deja una e2e de MFA cortada a medias). Nunca
  las de otra cuenta.
- `--solo <paso>`: un paso, con lo que necesita antes (`esquema` levanta las
  funciones, los usuarios, los límites y la conservación).
- `CI_LOCAL_E2E_ONLY` (variable, con `--solo e2e`): solo esas specs, con su
  línea si se quiere, separadas por espacios, por ejemplo
  `CI_LOCAL_E2E_ONLY="tests/e2e/celular-tableta.spec.ts:779" npm run ci:local -- --solo e2e`.
  Acepta solo letras, números y `- _ . / :`, porque van a la consola. Sirve
  para repetir lo que falló después de arreglarlo; no reemplaza la corrida
  completa.
- **Antes de la corrida, la ventana de las funciones con el proxy de npm**
  (`herramientas-claude/ventanas/proxy-npm.sh` y `funciones-simuladas.sh`).
  Si `ci:local` no las encuentra, las levanta sin `--env-file`: con Avast,
  `sri-invoices` y `sri-certificate` no arrancan (BOOT_ERROR, trampa 14 de
  `docs/10`) y fallan el SRI de `verify:schema` y `facturacion.spec.ts`. Pasó
  en las corridas 6 y 7.
- `--ayuda`.

Ejemplo: `npm run ci:local -- --sin-e2e`.

**La prueba de carga (T4 y T5, B9.4).** Primero 20 pedidos de a uno, cada
uno de otro cliente: miden lo que tarda `create_order` sin carga (T5, p95 de
1 s como mucho; el plan lo ponía en `verify:schema`, pero ahí todas las
llamadas salen de la misma dirección y chocan con los topes por IP, y aquí
se prueba por el mismo camino que la web). Después, la carga: cada usuario
virtual llama a
`create_order` por PostgREST con la clave pública, el mismo camino que la
web: un pedido para llevar por transferencia (la captura llega después,
B6.1) de un plato de prueba sin receta, así no toca el stock. Cada uno lleva
su dirección (`cf-connecting-ip`, la cabecera que escribe Cloudflare, con
direcciones de documentación 203.0.113.x) y su teléfono inventado: los topes
por IP y por teléfono no frenan la prueba, pero el tope global sí vale (120
pedidos públicos en 10 minutos), y por eso el objetivo es 100 pedidos sin
error; más que eso lo frena la base por diseño, no por falta de capacidad.
Empieza, termina y separa las dos fases borrando los contadores de esos
topes, y al final borra
con service_role los pedidos (por su nombre, `zz carga …`) y el plato. Va
dentro de `ci:local`, que corre siempre sobre una base nueva (F-106): nunca
sobre la base sembrada del dueño. A mano:
`npm run ci:local -- --solo carga`.

**Por qué no toca producción:**
- Se niega a empezar si la API o la base de `supabase status` no son de esta
  máquina (127.0.0.1, localhost o ::1).
- No lee `.env.local`, y no deja pasar a los pasos las variables de la
  terminal que apuntarían a otra base (`NEXT_PUBLIC_SUPABASE_*`,
  `DATABASE_URL`, `PLAYWRIGHT_BASE_URL`…): las pone él, con los valores
  locales. `next build` y `next start` cargan `.env.local`, pero no pisan una
  variable que ya viene en el entorno.
- Las e2e solo corren sobre un build que hizo ci:local contra este Supabase y
  que nadie rehízo después, y nunca reusan un servidor abierto: con
  `npm run dev` en el puerto 3000 (que usa `.env.local`) se niega.
- No imprime ninguna clave.
- El cliente de prueba se borra al final si la suite no lo borró; el admin
  de pruebas `pruebas@local.test` se queda. La cuenta del dueño
  (`admin@local.test`) ni se usa ni se toca, y las e2e que registran o quitan
  apps autenticadoras se saltan con ella (`IS_OWNER_ADMIN` de
  `tests/e2e/helpers.ts`).

**Una base que dura.** La CI levanta cada vez una base nueva y corre las
pruebas SQL antes que las e2e; la de la laptop guarda lo que dejaron las
corridas anteriores, sobre todo las e2e. Una prueba que se tropieza con eso
se aísla de lo que ya había o lo devuelve a su punto de partida:
`verificar-contabilidad.sql` borra
dentro de su transacción (que se deshace) los libros, los datos operativos y,
desde 2026-10-15, los meses de depreciación que deja `activos.spec` (un «POS
e2e» por corrida, con el mes pasado cerrado); `contenido-semana.spec` borra
con `service_role` las corridas simuladas de la semana; y `contenido.spec`
deshace primero la compra de su semana de prueba si una corrida anterior la
dejó «Comprada» (guardar la semana otra vez no cambia ese estado).
`limites` deja `rate_limits` en cero por lo mismo. Desde el 2026-10-15,
el tope de pedidos sin pagar de `verify:schema` (§5b) usa un plato sin
receta: cada `pedidos.spec` deja dos pedidos que descuentan un Rack y, con
el stock de la laptop en 9, el quinto pedido de la prueba ya salía
`out_of_stock`. Desde la fila 2.2 (2026-10-15), con el Rack ya en 1, también
fallaban los pedidos de §5 con el Rack: la suite lo sube al empezar a
`SUITE_MIN_RACK_STOCK` (30) y la limpieza lo devuelve al original, como ya
hacía con la receta. Y en `verificar-contabilidad.sql`, los bloques de la
nómina y de los cambios después de aprobar sacan, además de los pedidos, la
caja, las compras, los gastos y los movimientos de inventario de la base:
la generación del día va en tandas de 150 y los turnos de caja que dejan las
e2e de varias corridas en el mismo día llenaban la primera, así que no
llegaba a la nómina ni al reembolso de la prueba. Además, la propia suite
dejaba dos pedidos por corrida: los del cliente de prueba de §8r (G06), que
la supresión de §8 renombra a «Cliente eliminado» y el borrado por la marca
de la suite no encontraba; con 46 corridas, los de enero de 2020 (cocina
«nueva») llenaban la segunda página de Órdenes y `ordenes.spec` (H33) veía
«Ver órdenes más antiguas» donde no debía. Ahora la limpieza los borra por
id y lo comprueba. Desde el lote 2b (3-nov, F-331), `verify:schema` §8r
borra en su `finally` sus roles «gerente» y «fichas» (con `delete_role`,
después de las cuentas) y sus fichas por id, con sus documentos y archivos
(antes las terminaba con un PATCH que las dejaba sin `retention_until`; solo
si el borrado no pasa quedan terminadas, como antes); §8e borra su
motorizado; §8b ya no vacía la lista de cuentas por borrar (así la del
empleado de G06 se borra al final); y las e2e `envios.spec` (sus
motorizados), `login-unico.spec` y `cuenta.spec` (sus cuentas) y
`rrhh.spec` (cinco de sus seis fichas: la de «Salida» la retiene su salida
cancelada) borran lo suyo. Lo que las corridas ya dejaron en una base que
dura lo limpia `scripts/limpiar-restos-de-pruebas.mjs` («Limpieza de restos
de pruebas en la base local», abajo).

Desde el lote 6 (4-nov), la limpieza de las e2e va en `test.afterEach` y no
en un `finally`: una prueba que se pasa de tiempo ya no corre su `finally`
con el `request` abierto (corrida 1 del 4-nov, `competencia-perfil.spec`).
Cada prueba anota lo que cambia o siembra en su lista (`tests/e2e/undo.ts`)
y el spec la corre al terminar, aunque falle. Además, `tests/e2e/global-setup.ts`
anota los módulos y las formas de pago al empezar la corrida (la tarjeta en
línea, como está guardada en `payment_settings`, con service_role:
`get_payment_options` la junta con las claves de PayPhone) y, al terminar,
devuelve lo que haya quedado cambiado, mira la respuesta de cada RPC y hace
fallar la corrida diciendo cuál quedó cambiado y si se pudo devolver.
`tests/unit/e2e-estado-global.test.ts` exige que ningún spec devuelva un
interruptor global en un `finally` y que los que los cambian tengan su hook.

Desde B5 (23-oct), la base local del dueño puede tener **meses sembrados**
(`npm run demo:operacion`): todos los platos con receta, los libros con meses
cerrados y el método perpetuo, y anticipos de reservas. Las suites SQL se
aíslan de eso dentro de su transacción (F-81): las que necesitan un plato sin
receta crean el suyo si no hay, las de los libros fijan el método periódico y
empiezan sin libros ni reservas (`pg_temp.regimen_de_la_ci` en
`verificar-contabilidad.sql`). Desde el 3-nov (F-365) esa función también deja
la sucursal en la Sierra y sin cantón de feriados y el módulo de caja apagado,
como la base de la CI (y como ya hacían `verificar-rrhh.sql` con la sucursal y
`verificar-quitar.sql` con la caja): ese día la base del dueño pasó su sucursal
a Quito y encendió todos los módulos. Con Quito, el 7 de diciembre de 2026 es
feriado y la nómina de G12 de ese mes salía con otro costo (822,68 en vez de
777,27); con la caja encendida, `orders_cash_session` le pone a una venta en
efectivo del dueño su propio turno abierto (ninguno) y la caja de la prueba no
cuadraba (10,00 en vez de −1,50). Por lo mismo, `verificar-rol-general.sql` fija
la sucursal antes de sus doce nóminas y `verificar-activos.sql` apaga el módulo
de activos antes de pedir «module_disabled». Las demás suites SQL, `verify:schema`
(§5b también busca un plato sin receta) y la mayoría de las e2e todavía no se
revisaron así: la suite completa
corre en el `ci:local` final sobre una base nueva (`db reset`, con el respaldo
antes y la restauración después). Corrida sobre la base sembrada, deja facturas
de prueba con la numeración corrida, movimientos de inventario y pedidos que
no se pueden borrar (F-106). Desde B7.6 (F-105), las que cobran, cancelan,
corrigen, quitan o arman domicilios (`cancelar`, `cobro`, `corregir`, `quitar`,
`marketing-sectores`) crean sus platos de prueba sin receta y los borran
(`createTestDishes` en `tests/e2e/helpers.ts`), las que cobran sin facturar
apagan la facturación mientras corren (`invoicingOff`), y `pedidos` y
`personalizacion` borran sus pedidos; así se pueden correr sueltas sobre la base
del dueño. A la inversa, `verify:schema` y `caja.spec` dejan turnos de caja que
descuadran los libros sembrados (F-80): `npm run demo:operacion -- --estado`
los cuenta en `restos_de_caja`.

**El cliente de prueba no llega a las e2e.** `usuarios` crea un cliente para la
suite, y la suite lo elimina al probar el derecho de supresión (§8), igual
que en la CI. Por eso ninguna e2e lo usa: `gerencia-clientes.spec` registra
el suyo (signup, solo contra el Supabase local) y lo elimina al final con
`delete_my_account`. Antes buscaba el de la CI, que a esa altura ya no
existe: falló en `ci:local` el 2026-10-15 y fallaría igual en la CI, que
también le pasa `TEST_CLIENT_EMAIL` (sin verificar allí: no hay minutos); a
mano solo pasaba sin esa variable, saltándose la ficha.

**Permiso:** corre contra la base local, pero un asistente de IA la corre solo
con permiso explícito del dueño (`CLAUDE.md`): ocupa la máquina un buen rato y
el build y Playwright piden mucha memoria.

### Jenkins local (actividades de DevOps, 24-oct-2026)

`ci/jenkins/` levanta Jenkins en Docker, en la laptop (`127.0.0.1:8080`),
para las tareas de la materia de DevOps. Clona el repositorio privado con una
llave de solo lectura (Deploy key), corre la calidad y las pruebas unitarias
por módulo en paralelo, compila con la caché medida y avisa por Telegram.
**No despliega, no toca Supabase y no usa claves reales**: el build lleva los
mismos valores de relleno que `ci.yml`. No reemplaza a `ci:local` ni a GitHub
Actions: no corre `verify:schema`, las suites SQL ni las e2e.

- Cómo levantarlo, la librería compartida `ojo-ci` y los parámetros
  (`RAMA`, `SIMULAR_FALLO`, `SIN_CACHE`): `ci/jenkins/README.md`.
- Las credenciales (la llave de GitHub y el token del bot) viven solo en
  Jenkins y en `herramientas-claude\jenkins\secretos`, fuera del repositorio;
  la clave del usuario `admin`, en un archivo del escritorio.
- Lo medido el 24-oct (builds #6 y #7): la calidad en paralelo bajó de 72,7 s
  a 38,9 s y las pruebas por módulo de 41,8 s a 9,8 s; con la caché, 0
  descargas y 2 min 28 s; sin ella, 700 descargas y 3 min 14 s.

### Cambios anteriores de las herramientas

Desde H01 (`docs/21`, 2026-10-09): actions en v7 (`checkout`, `setup-node`,
`upload-artifact`), `supabase/setup-cli@v3` con la CLI fijada en 2.120.0,
`supabase/config.toml` versionado en el repo (la CI ya no corre
`supabase init --force`), `permissions: contents: read`, límite de tiempo por
job, auditoría de dependencias de producción (`scripts/auditar-dependencias.mjs`,
sin excepciones desde H06; desde F-175 también las librerías `npm:` de las
Edge Functions, con una excepción fechada: node-forge, que solo lee el `.p12`
y firma) y un paso que regenera los
tipos contra el Supabase local y falla si `lib/database.types.ts` quedó
desactualizado. Para regenerarlos, con el Supabase local levantado:
`npm run types:gen` (o `npm run types:gen -- --db-url "$DATABASE_URL"` contra otra
base, con permiso). El script escribe UTF-8 sin BOM y con LF: **no usar `>` en
PowerShell 5.1**, que agrega BOM y CRLF y hace fallar la CI. El archivo
generado no se formatea (ni Prettier ni el `oxfmt` que sugiere la CLI).

**Next 16 (H06, 2026-10-09).** `proxy.ts` reemplaza a `middleware.ts`; la CSP
vive en `lib/csp.ts` (una prueba la compara con la anterior, carácter por
carácter); `eslint-config-next` 16 se importa como configuración plana. Las
reglas nuevas de react-hooks 7 quedan como aviso con un tope que se baja a
medida que se parten los archivos: 17 al empezar, 5 desde el 23-oct-2026 y 2
desde el 29-oct-2026 (`--max-warnings` en el script `lint` de `package.json`).
Aviso de desarrollo aceptado: `braces` ≤ 3.0.3 (vía `eslint-config-next`), sin
versión corregida publicada al 2026-10-09; solo afecta al lint, nunca llega a
la web.

**CSP con nonces (H32, 2026-10-11).** La CSP de cada página la pone `proxy.ts`
con un nonce nuevo por petición: `script-src 'self' 'nonce-…' 'strict-dynamic'`, sin
`'unsafe-inline'` (`pageCsp` de `lib/csp.ts`; la del panel suma WASM y Hugging
Face). La **misma** política va en la cabecera `content-security-policy` de la
petición, de donde Next saca el nonce para sus scripts (el layout lo lee de
`x-nonce` para el script del tema), y en la respuesta, donde el navegador la hace
cumplir. `next.config.ts` ya no manda CSP a las páginas: solo a `/_next/static`
(y la del panel al arranque del worker de traducción) y, desde F-348 (30-oct), al
service worker de los avisos (`/sw.js`, la pública sin nonce: un service worker se
rige por la CSP de su propio script). Los archivos estáticos de `public/`
(`maplibre/`, `draco/`, `ort/`, `modelos/` y `sw.js`) quedan fuera del proxy: no
necesitan la sesión de Supabase ni la CSP de una página, y así no suman una ida a
Auth por cada archivo (`tests/unit/proxy-matcher.test.ts`, con la misma conversión
del `matcher` que usa Next). **Por qué así:** en Vercel,
una CSP distinta en la respuesta reemplaza la de la petición y Next se queda sin
nonce (vercel/next.js#99360). Se vio en producción con un diagnóstico temporal
(PR #43): la cabecera que le llegaba a Next era la de `next.config.ts`. Por eso no
hubo semana en modo «solo informar» (D26). **Colector:** la política lleva
`report-uri /api/csp-report`; la ruta (fuera del proxy) reduce cada informe a
directiva, origen bloqueado, ruta y archivo (`parseCspReports`, sin consultas ni
datos de nadie) y lo anota en los registros de Vercel como aviso `"scope":"csp"`;
limita 10 KB por informe y, por instancia, 20 por IP y 200 en total cada minuto.
Mientras DR8 (Sentry) no tenga cuenta, no hay otro destino. **Cómo seguirlo:**
Vercel → Logs, filtrar por `"scope":"csp"`. Un informe ahí es un script que el
navegador **bloqueó**: hay que revisarlo. **Pruebas:** `csp-nonce.test.ts`, y la
e2e `csp.spec.ts` exige que todo `<script>` ejecutable lleve el nonce de la
cabecera y que diez pantallas no provoquen ninguna violación.

Node fijado en `.nvmrc` (22). Finales de línea LF por `.gitattributes`.

## Despliegue en Vercel

**Conectado.** Producción es `ojo-del-amo.vercel.app` (el dominio propio se
decide en DR2 de `docs/21`). Para conectarlo de nuevo, por ejemplo en otra
cuenta:

1. Importar `ojodelamo/Ojo-Del-Amo` en vercel.com/new
2. Pegar las dos variables `NEXT_PUBLIC_*` en Environment Variables
3. Deploy — Vercel detecta Next.js solo

> Los previews de Vercel usan la misma base que producción (hay un solo
> proyecto de Supabase): probar en un preview es probar en producción y
> necesita el mismo permiso (`docs/21`, regla 10). Durante el cambio de
> proyecto (D122) el ámbito Preview apunta un tiempo a `pbfz` mientras
> Production sigue con el anterior: es el paso 8 de «Publicar en un proyecto
> nuevo».

**Recordar:** Vercel corre en **UTC**. Todos los cálculos de fecha ya están
anclados a Ecuador (ver [05 · Finanzas](05-finanzas.md)), pero cualquier
código nuevo debe respetarlo.

### Imágenes remotas

`next.config.ts` permite cargar imágenes solo del Storage del Supabase
configurado (F-178 quitó `images.unsplash.com`, que nadie usaba y dejaba el
optimizador abierto como redimensionador; `MenuItemImage` muestra la silueta
con una URL de otro host, que antes rompía la página):
- el Storage del Supabase configurado: desde H05b el host sale de
  `NEXT_PUBLIC_SUPABASE_URL` (solo la ruta `/storage/v1/object/public/**`), así
  que al cambiar de proyecto ya no hay que tocar el código. Antes estaba fijo y
  se rompió una vez.

## Publicar en un proyecto nuevo (D122, plan B del 4-nov-2026)

Cómo la producción pasa de `ewsjwcqnklixhgfstrix` a `pbfzrteqrbbbzzordvgp`
sin que la web quede a medias. Lo corre el orquestador con el dueño: cada
paso que escribe va con respaldo, ensayo y la palabra del dueño. Las URL y
las claves se leen de sus archivos por programa; nunca se imprimen ni van al
chat.

**La regla del orden.** El proyecto anterior y el despliegue de hoy no se
tocan hasta el paso 9. Los pasos 1 a 7 preparan `pbfz` sin nadie que lo use;
el 8 prueba el código nuevo contra `pbfz` en un Preview de Vercel; el 9
cambia producción en un solo despliegue. Si algo falla, el Instant Rollback
de Vercel devuelve el despliegue de antes, que trae el proyecto anterior
incrustado en el build (las `NEXT_PUBLIC_*` van dentro del JavaScript).

| Paso | Qué | Cómo se comprueba |
| --- | --- | --- |
| 0 | El código: la migración `20261104160000` (el host de los comprobantes y la versión `2026-11-04` de la política), el texto de los servidores en Estados Unidos, `npm run check` y `ci:local` sobre una base nueva (respaldar → `db reset` → `ci:local` → restaurar) | 12 de 12; tras el `db reset`, `app-local.mjs host-local` repone el host local |
| 1 | Respaldo del proyecto anterior: `herramientas-claude/respaldar-prod.sh antes-pbfz` | el manifiesto, las tareas de pg_cron y los secretos del extras |
| 2 | `pbfz`: la conexión (contraseña percent-encoded), un inventario de solo lectura y la limpieza del prototipo de septiembre (sus 9 tablas, funciones y tipos de `public`, con guardas, en una transacción; el schema `public` no se borra) y su usuario | `public` sin tablas ni funciones propias |
| 3 | Todas las migraciones desde cero: `npx supabase@2 db push --db-url "<URL>" --dry-run` y después sin `--dry-run`, **sin `--include-seed`** (`seed.sql` trae la carta vieja) | `schema_migrations` completa; las funciones con la huella de la base local salvo `app_storage_host()`; 10 buckets; las tareas de pg_cron; `app_storage_host()` = `https://pbfzrteqrbbbzzordvgp.supabase.co`; `privacy_version` = `2026-11-04`; los módulos apagados |
| 4 | Vault a mano (tabla de abajo) y la cuenta del dueño: Dashboard → Authentication → Users → Add user (Auto Confirm), y por SQL `profiles.role = 'admin'` y su fila en `platform_admins` | 1 perfil admin y 1 de plataforma |
| 5 | Las 17 Edge Functions con `npx supabase@2 functions deploy … --project-ref pbfzrteqrbbbzzordvgp --use-api`; **nunca** `sri-simulado`, `payphone-simulado` ni `push-simulado` | `functions list` con 17; las simuladas dan 404 |
| 6 | Auth en el Dashboard (lo hace el dueño): Site URL y Redirect URLs (producción y los Preview), «Confirm email», contraseña mínima de 10, «Secure password change», SMTP propio y TOTP («Configuración pendiente en Supabase», abajo) | `mailer_autoconfirm: false` |
| 7 | La carta oficial con sus fotos y modelos 3D; por ahora sin insumos, recetas ni stock (con recetas y stock en 0 los platos saldrían agotados) | los conteos por categoría; ningún plato agotado |
| 8 | PR a `main`; en Vercel, solo el ámbito **Preview**: `NEXT_PUBLIC_SUPABASE_URL` y la clave publishable de `pbfz`. Humo sin pedidos ni datos, y el dueño registra su app autenticadora (desde ahí corren las 24 horas de la reautenticación fuerte) | `/api/health` con `db: ok`; la CSP con el host de `pbfz`; la carta con sus fotos |
| 9 | El cambio: las mismas variables en el ámbito **Production** y fusionar el PR | `/api/health` con el commit de la fusión; la CSP con `pbfz`; humo de solo lectura |
| 10 | El negocio y el SRI en el panel: el día 0 los datos del negocio y los módulos (Facturación apagada); el día +1, con la app de más de 24 horas, la cuenta bancaria, el régimen, el emisor, la firma y «Pasar a producción» | la primera factura real, supervisada |
| 11 | Lo de alrededor: `.env.local` (`NEXT_PUBLIC_*` y `DATABASE_URL`) por script, sin abrirlo; en GitHub `SUPABASE_DB_URL`, `VIGILANTE_URL` y `VIGILANTE_TOKEN`; `supabase link --project-ref pbfzrteqrbbbzzordvgp`, opcional | el vigilante en modo prueba y el respaldo nocturno con su artefacto |

**Nunca** `supabase config push`: subiría la Auth de la pila local
(`site_url` en 127.0.0.1 y las confirmaciones apagadas).

**Secretos de Vault en el proyecto nuevo.** Vault no se copia del anterior.

| Secreto | Quién lo crea | Paso |
| --- | --- | --- |
| `loyalty_hmac_key` y `rate_limit_hmac_key` | las migraciones (`20261011080000` y `20261027550000`), dentro de la base | 3 |
| `jobs_base_url` | **a mano**: `select vault.create_secret('https://pbfzrteqrbbbzzordvgp.supabase.co/functions/v1', 'jobs_base_url');` | 4 |
| `jobs_dispatch_token` | **a mano**, nacido en la base y sin salir de ella: `select vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'jobs_dispatch_token');` | 4 |
| `legal_watch_token` | **a mano**, el mismo valor que `VIGILANTE_TOKEN` de GitHub (`openssl rand -hex 32`, a los dos lados sin mostrarlo; «Vigilante normativo», abajo) | 11 |
| La firma del SRI y su contraseña | el panel, al cargar la firma (`sri-certificate`) | 10 |
| Las claves de las integraciones (IA, correo de salida, PayPhone) | el panel (Configuración → IA e Integraciones) | 10 |
| `push_vapid_private` | `push-order`, la primera vez que hace falta (`push_store_keys`) | — |

Sin `jobs_base_url` ni `jobs_dispatch_token`, las tareas de pg_cron no
despiertan las funciones, y Configuración → Automatizaciones lo avisa
(F-336).

**La versión de la política.** La base de `pbfz` nace con `2026-11-04`
(D122) y el código la trae desde el Preview del paso 8: coinciden en la
misma ventana, como pide D81. El despliegue de hoy (con el anterior y
`2026-10-09`) no cambia hasta el paso 9.

**Vuelta atrás.** Hasta el paso 8 no hace falta: nadie usa `pbfz`. Desde el
9: Vercel → Deployments → el despliegue de producción anterior → Instant
Rollback; para volver a armar, primero se devuelven las variables
Production. Lo que se haya escrito en `pbfz` mientras tanto queda allí. El
proyecto anterior se pausa o se borra recién pasadas de 2 a 4 semanas, desde
la cuenta dueña de su organización.

## Si el admin pierde el segundo factor (MFA, H09)

Con `admin_mfa_required` encendido y sin el celular, el admin no puede
entrar ni apagar el interruptor desde el panel (la base lo niega en `aal1`).
Con el celular, desde D56 (migración `20261029180000`) apagarlo en el panel
pide además la contraseña, el código de una app registrada hace más de 24
horas y un motivo. Procedimiento sin el celular, desde el SQL Editor del
proyecto (entra como `postgres`, así que no pasa por esa regla):

1. Apagar la exigencia:
   `update public.app_settings set value = 'false' where key = 'admin_mfa_required';`
2. Borrar el factor perdido en Authentication → Users → el admin → pestaña
   MFA → eliminar, o por SQL:
   `delete from auth.mfa_factors where user_id = '<uuid del admin>';`
3. Entrar con la contraseña, registrar la app nueva en Configuración →
   Seguridad y volver a encender la exigencia.

Mejor prevenir: tener un **segundo admin** con su propia app, o guardar la
clave de respaldo que muestra el registro (sirve para volver a cargar la app
en otro celular). Nunca pegar esa clave en el repositorio ni en el chat.

## Respaldo nocturno de la base (R38)

Supabase en plan gratis **no guarda respaldos descargables**. Este es el
único, y lo pidió el dueño el 2026-10-12 (opción A: gratis, cada noche, 30
días).

**Qué hace.** Cada noche a las 03:00 de Quito, `.github/workflows/respaldo.yml`:

1. Saca cuatro volcados, todos de solo lectura:
   - `supabase db dump`: roles, esquema y datos (`auth`, `public` y `storage`).
   - `scripts/sql/respaldo-extras.sql`: lo que el volcado no trae, que son las
     tareas de pg_cron, **todos** los secretos de Vault (F-185: las llaves
     HMAC, la firma del SRI y su contraseña, las claves de las integraciones
     y los tokens del despertador, en claro hasta que el flujo los cifra con
     age; si la llave privada de age se expone, se rotan) y el
     historial de migraciones si la base lo tiene. El proyecto anterior no
     lo tenía, porque sus migraciones se aplicaban con un script; `pbfz` sí,
     desde que se migra con `db push` (D122).
     Como `vault.create_secret` le da a cada secreto un id nuevo, antes de
     recrearlos anota el id viejo de cada uno y después reapunta por nombre
     las tres columnas que guardan un id de Vault
     (`sri_signing_certificates.p12_secret_id` y `password_secret_id`,
     `integration_secrets.secret_id`): sin eso, en la base restaurada el SRI
     no firma y las integraciones no encuentran su clave, aunque las filas
     cuadren. No lo hacen los respaldos sacados con un generador anterior:
     los nocturnos hasta el del 28-oct-2026 y los de GitHub mientras `main`
     no tenga el cambio. `restaurar.sql` no los reconoce por la fecha sino
     por el contenido («Recuperar la base», paso 3).
2. Con `npm run respaldo:empaquetar` los comprueba:
   - que no falte ninguno;
   - que ninguno esté vacío;
   - que el de datos traiga las tablas obligatorias (`REQUIRED_TABLES` de
     `lib/backup-pure.ts`).
3. Los comprime y los cifra con **age** para la llave pública del dueño.
4. Los sube como artefacto `respaldo-AAAA-MM-DD-<corrida>`, que GitHub guarda
   **30 días**. El resumen de la corrida muestra las filas de las tablas
   principales.

Si la corrida falla, GitHub avisa por correo. Cuesta ~3 minutos por noche
(«Calidad y CI», arriba).

**Sin minutos de GitHub (del 13-oct al 1-nov de 2026).** Con la cuenta en
«Usage blocked», el flujo falla cada noche. Mientras tanto, el mismo respaldo
corre en la laptop del dueño (fila 1.2 del plan de la fase 2):
- la tarea «El Ojo del Amo - respaldo nocturno» del Programador de tareas de
  Windows, a las 03:00, 12:00 y 20:00 (si la laptop estaba apagada, corre al
  encenderla); si el respaldo del día ya está, sale sin hacer nada, así que
  las corridas de la tarde solo reintentan;
- enciende Docker si hace falta, saca los mismos cuatro volcados de
  producción con la `DATABASE_URL` de `.env.local` (sin imprimirla) y los
  cifra con `npm run respaldo:empaquetar` y la misma llave pública;
- cada paso tiene su límite de tiempo (`docker info`, 30 s; esperar a que
  Docker arranque, 10 min; el volcado, 40 min) y deja su línea en
  `respaldo-nocturno.log`; lo que queda a medias se borra, porque puede tener
  datos en claro, y el log anota qué días quedaron sin respaldo;
- guarda 30 días en una carpeta de la laptop, fuera del repositorio.

Se creó el 2026-10-15; su primera corrida es esa madrugada. El 17 y el 18-oct
falló sin dejar rastro: Docker arrancaba recién encendida la laptop, la tarea
se quedó esperando y Windows la cortó a la hora. El 20-oct se agregaron los
límites de tiempo, el registro por etapas y los reintentos. Mientras dependa
de la laptop, un día con la laptop apagada es un día sin respaldo. Desde el
1-nov el flujo de GitHub vuelve solo, sin tocar nada; la tarea local puede
apagarse o quedarse como segunda copia (lo decide el dueño).

**Antes de cada publicación.** `herramientas-claude/respaldar-prod.sh <fase>`
(fuera del repositorio) saca los mismos cuatro volcados de producción y los
comprueba y cifra con el mismo `npm run respaldo:empaquetar` y la misma llave
pública, en la carpeta `respaldos-ojodelamo/<fecha>-antes-<fase>/` de la
laptop: quedan los `*.gz.age` y `manifiesto.json`.
- Tarda unos 5 minutos: desde Claude Code se corre con `run_in_background` o
  con el tope de 10 minutos, nunca con los 2 minutos por defecto.
- Si la carpeta ya tiene `manifiesto.json`, se niega y se usa otra fase (por
  ejemplo `limpieza-2`): el empaquetador pisaría el respaldo bueno archivo por
  archivo.
- Si un paso falla, al salir borra los `.sql` en claro. Si la corrida se corta
  (la ventana que se cierra, un `kill`, un tope de tiempo, un apagón), eso no
  alcanza: el volcado que se estaba escribiendo sigue y queda en claro después,
  y si el proceso muere a la fuerza o se va la luz queda todo lo volcado. Lo
  borra la corrida siguiente al empezar, en las carpetas desde el 28-oct-2026
  que no cambiaron en los últimos 30 minutos, y lo avisa.
- Las copias cifradas se guardan sin plazo, no 30 días como el nocturno, aunque
  la regla 4.3 de `docs/21` dice «borrado al terminar»: el plazo lo decide el
  dueño.
- Para el ensayo de restauración se abre como cualquier respaldo, con
  `npm run respaldo:abrir` y la llave privada del dueño («Recuperar la base»,
  abajo), hacia una carpeta aparte que se borra al terminar.
- Hasta el 28-oct-2026 dejaba los volcados en claro, con los secretos de
  Vault: las 44 carpetas de esas fechas esperan el permiso del dueño para
  borrarse o cifrarse, una sola vez.

**Qué necesita.** Se configura en GitHub → Settings → Secrets and variables
→ Actions:

| Nombre | Tipo | Valor |
| --- | --- | --- |
| `SUPABASE_DB_URL` | Secreto | La `DATABASE_URL` de `.env.local`: pooler IPv4 en modo sesión (puerto 5432) |
| `RESPALDO_DESTINATARIO` | Variable | La llave **pública** (`age1…`). No es secreta: con ella solo se cifra |

Desde B9.3 (partes 5 y 8) el trabajo declara `environment: produccion`: el
secreto va en ese Environment, con «Deployment branches» solo en `main`, para
que una rama cualquiera no lo lea con «Run workflow». Mientras siga como
secreto del repositorio, nada cambia; lo pasa el dueño
(`docs/dueno/guias/revisar-paneles-de-cuentas.md`).

**La llave privada no está en GitHub.**
- Va en dos lugares fuera de la laptop: el gestor de contraseñas del dueño y
  una memoria USB. Al 28-oct-2026 está en un archivo de texto del escritorio
  de la laptop, junto a los respaldos que abre, y la fila «Llave privada del
  respaldo guardada en dos lugares» de
  `docs/dueno/negocio/datos-del-negocio-checklist.md` sigue sin marcar: no
  consta que ya esté en esos dos lugares. Mientras siga en el escritorio, age
  protege las copias que salen de la laptop (los artefactos de GitHub), no las
  de la laptop, que quedan tan protegidas como su disco (R27 de `docs/30`):
  falta que el dueño la guarde en los dos lugares y borre ese archivo.
- Sin ella no se abre ningún respaldo.
- Gracias a eso, quien vea el artefacto o el flujo no puede leer los datos.

Se crea una sola vez por restaurante:
`npm run respaldo:llave -- <archivo fuera del repo>`. El comando también muestra
cómo cargar la pública con `gh variable set`.

**Recuperar la base.** Es el mismo procedimiento que se ensayó:

1. Crear un proyecto Supabase nuevo en la misma región, o usar el Supabase
   local para practicar.
2. Descargar el respaldo, desde Actions → «Respaldo nocturno» → la corrida →
   Artifacts, o con `gh run download <id>`. Los de la laptop (el nocturno y
   el de antes de publicar) ya están en su carpeta.
3. Correr
   `npm run respaldo:abrir -- <carpeta> <llave-privada> [salida]` (sin
   `[salida]`, escribe en `<carpeta>/abierto`). El comando:
   - comprueba la huella SHA-256 de cada archivo contra `manifiesto.json`;
   - descifra y vuelve a contar las filas;
   - escribe `restaurar.sql`, con roles, esquema, datos con los triggers en
     pausa, los extras y, al final, una comprobación (`VAULT_LINKS_CHECK` de
     `lib/backup-pure.ts`): si una fila de la firma del SRI o de las
     integraciones apunta a un secreto de Vault que no existe, la
     restauración se deshace entera;
   - si el `extras.sql` no trae el reapuntado (`hasVaultRepoint`: le falta
     la línea `drop table pg_temp.vault_old_ids;`), lo sacó un generador
     anterior, sea cual sea su fecha. Entonces `restaurar.sql` agrega antes
     de la comprobación el aviso «Este respaldo es anterior al reapuntado de
     Vault…» y `VAULT_LEGACY_REPOINT`, que apunta cada fila rota al único
     secreto con el nombre que le dio su función de guardado
     (`sri_p12_<entidad>_<uuid>`, `sri_p12_pass_<entidad>_<uuid>` e
     `integration_<proveedor>_<uuid>`). Con dos candidatos, o con el mismo
     proveedor en dos tenants, no adivina: la fila sigue rota.
4. Cargarlo: `psql "<URL de la base nueva>" -1 -v ON_ERROR_STOP=1 -f restaurar.sql`.
   Si no hay psql instalado, con Docker:
   `docker run --rm -i postgres:17 psql "<URL>" -1 -v ON_ERROR_STOP=1 < restaurar.sql`.
   O entra todo o no entra nada. Si termina bien, lo último que muestra psql
   es el aviso «Vault: la firma del SRI y las claves de las integraciones
   apuntan a secretos que existen». Si se deshace por la comprobación de
   Vault, lo que psql mostró antes dice la causa:
   - con el aviso «Este respaldo es anterior al reapuntado de Vault», el
     reapuntado por nombre no pudo decidir: había dos candidatos (antes de
     F-164, una firma borrada podía dejar sus secretos en Vault) o ninguno;
   - sin ese aviso, el respaldo sí traía el reapuntado y la base de origen
     ya tenía la firma o una clave rota.

   En los dos casos se carga otra vez agregando `-v skip_vault_check=1` y,
   con la base ya restaurada, se vuelven a cargar desde el panel la firma
   (Configuración → Facturación) y las claves (Configuración →
   Integraciones). Las funciones de guardado borran solo el secreto al que
   apuntaba la fila, que en la base nueva no existe, así que las copias que
   trajo el respaldo quedan sin fila. Cuando la firma y las claves ya
   funcionan, en el SQL Editor se ven sus nombres (no sus valores):

   ```sql
   select s.name from vault.secrets s
    where (starts_with(s.name, 'sri_p12_') or starts_with(s.name, 'integration_'))
      and not exists (select 1 from public.sri_signing_certificates c
                       where s.id in (c.p12_secret_id, c.password_secret_id))
      and not exists (select 1 from public.integration_secrets i
                       where i.secret_id = s.id);
   ```

   y se borran con la misma consulta, cambiando la primera línea por
   `delete from vault.secrets s`.
5. Reapuntar `.env.local` y Vercel a la base nueva.
6. Repetir a mano lo que no es SQL:
   - la «Configuración pendiente en Supabase» de abajo;
   - el TOTP;
   - el SMTP;
   - las imágenes de la carta.
7. **Borrar los `.sql` en claro** (toda la carpeta de salida).

**Qué no trae:**
- Los **archivos** de Storage, es decir, las imágenes de la carta y los
  comprobantes. Solo trae su registro.
- La configuración de la plataforma: Auth, SMTP y variables de Vercel.

Si las imágenes crecen, se agrega su copia al mismo flujo.

**Ensayo del 2026-10-12** (Supabase local con los datos de demostración):
- **El volcado:** 70 tablas y 36 813 filas, igual que la base. Pesó 7,8 MB en
  claro y 1,4 MB cifrado.
- **Restaurado en un Supabase vacío:**
  - las filas son idénticas en las 70 tablas;
  - las 4 tareas de pg_cron, las 90 funciones de `public`, las 48 policies y
    las 34 tablas con RLS coinciden;
  - la llave de Vault es idéntica.
- **La API de la base restaurada respondió:** 59 platos para anon, el perfil
  del negocio, y los pedidos siguen ocultos para anon.

El ensayo mostró tres cosas que `restaurar.sql` ya resuelve:
- El rol `postgres` no puede otorgar `SET ON PARAMETER log_min_messages`, así
  que esa línea se quita.
- `postgres` no puede escribir en tablas internas de Storage (`buckets_vectors`,
  `iceberg_*`), y un COPY vacío igual pide permiso. Por eso se saltan los COPY
  sin filas.
- El volcado no trae pg_cron, Vault ni el historial de migraciones. Para eso
  existe `extras.sql`.

La revisión del 28-oct-2026 encontró una cuarta, que el ensayo no vio porque
comparaba filas y valores, no a qué secreto apunta cada fila:
`vault.create_secret` le da a cada secreto un id nuevo, pero la firma del SRI
y las claves de las integraciones se buscan por id y `data.sql` las trae con
el viejo. Desde entonces `extras.sql` las reapunta por nombre y
`restaurar.sql` termina comprobándolo. Un respaldo sacado antes con el
generador viejo se reconoce por su contenido y se reapunta por el nombre que
les dan las funciones de guardado (paso 3).

**Primera copia de producción (2026-10-12):** 67 tablas y 13 573 filas, iguales
a la base en vivo. Se restauró en un Supabase local vacío y quedó idéntica.

**Probarlo cada mes.** Restaurar el último respaldo en el Supabase local con
estos pasos, sin `skip_vault_check`, y revisar tres cosas:
- que las filas cuadren con el manifiesto;
- que la restauración termine con el aviso de Vault del paso 4;
- que no salga el aviso «Este respaldo es anterior al reapuntado de Vault».
  Si sale, el flujo que sacó el último respaldo corre con un
  `respaldo-extras.sql` viejo, y eso se corrige.

Las filas solas no bastan: antes de la revisión del 28-oct-2026, un respaldo
restaurado cuadraba en filas y aun así dejaba al SRI sin firma y a las
integraciones sin clave. Un respaldo que nunca se restauró no es un
respaldo.

## La salud de la app: `/api/health` (B4.3 del plan de cierre, 2026-10-23)

`GET /api/health` responde si la app y la base están bien, para que un
monitor externo mida la disponibilidad (RNF-02, `docs/44`):

- **200** `{"ok": true, "db": "ok", "version", "time"}` si la base contesta a
  una lectura pública barata (`get_module_switches`, de la lista blanca);
  **503** `{"ok": false, "db": "caida", …}` si no contesta en 5 s o falla.
- `version` es el commit corto desplegado (`VERCEL_GIT_COMMIT_SHA`), o
  «local».
- Nunca devuelve datos. Es pública y barata: la comprobación se guarda 30 s por
  instancia y la respuesta se cachea 30 s en la CDN (`s-maxage=30`), así que
  llamarla mucho no llega a la base. Queda fuera del proxy (sin sesión ni CSP
  de página).
- **El monitor:** una cuenta gratuita de un servicio externo que la llame cada
  5 minutos; la crea el dueño (Q-B4.2 del plan de cierre). El objetivo de
  disponibilidad (≥ 99,5 %) y su medición quedan en `docs/44`.
- Pruebas: `tests/unit/health.test.ts` (base que responde, caída, con error o
  lenta, con `fetch` simulado; dos llamadas en 30 s hacen una consulta) y
  `tests/e2e/rutas.spec.ts` (200, sin datos y con la caché corta).

## Respaldo de la base local (B3.1 del plan de cierre, 2026-10-23)

La base del Supabase local es con la que el dueño revisa la app: tiene su
cuenta con su app autenticadora, su configuración, los modelos 3D y las fotos
cargadas. `npx supabase db reset` la borra. Antes de un reset (o de una
corrida que la reescribe, como `verify:schema`, que cambia el emisor):

| Comando | Qué hace |
| --- | --- |
| `node scripts/respaldar-local.mjs` | Guarda los datos (no el esquema) en `../herramientas-claude/respaldos-local/<fecha-hora de Quito>/` (si ya hay uno de ese minuto, la carpeta lleva `-2`, `-3`…: nunca pisa otro, F-251): `datos.dump` (`pg_dump --data-only` como `supabase_admin`) y `conteos.json` (las tablas, sus filas, la lista de migraciones y el host de Storage) |
| `node scripts/respaldar-local.mjs --ensayo [carpeta]` | Lee el respaldo (el último si no se dice) con `pg_restore` y comprueba que trae las mismas filas que la base al respaldar |
| `node scripts/respaldar-local.mjs --restaurar <carpeta>` | Lo vuelve a cargar en una transacción, sin disparadores: repone el host de Storage, vacía esas tablas y carga los datos. Se niega si las migraciones de la base no son las del respaldo (el esquema cambió) y compara las filas al terminar |
| `node scripts/respaldar-local.mjs --restaurar <carpeta> --probar` | Lo mismo, pero cuenta las filas dentro de la transacción y la deshace: prueba que el respaldo entra entero sin cambiar la base. Mientras dura (segundos), las tablas quedan bloqueadas para la app |

- **Qué guarda:** todas las tablas de `public` (salvo `rate_limits`), las
  cuentas de `auth` con sus apps autenticadoras e identidades, los buckets y
  las filas de Storage, Vault y las tareas de pg_cron. Las sesiones no: hay
  que volver a entrar.
- **Qué no trae:** los archivos de Storage (se quedan en el contenedor; el
  reset no los borra, pero si faltan se cargan otra vez) ni el esquema.
- **Orden con el SRI de pruebas:** primero se borra la firma de la copia
  local (Configuración → Facturación) y después se respalda, para que la
  restauración no la devuelva.
- **Cómo carga (F-233):** el volcado entra al contenedor con `docker cp`,
  `pg_restore` escribe ahí el SQL de los datos y psql lo lee con `\i`: por la
  entrada estándar de `docker exec`, el de un respaldo grande se cortaba
  («spawnSync docker EOF»). Antes de las filas repone `app_storage_host()`
  con el host que anotó el respaldo: un `db reset` lo devuelve al de
  producción y los comprobantes del Storage local (los que permite
  `app-local.mjs host-local`) ya no cumplían `orders_receipt_url_fmt`. Un
  respaldo de antes del 28-oct no lo anota y toma el de la pila local.
- Los respaldos tienen datos de prueba y las claves de Vault de la base
  local: quedan fuera del repositorio y se borran cuando ya no hacen falta.
- Lo puro está en `scripts/respaldar-local-pure.mjs`
  (`tests/unit/respaldar-local.test.ts`).

## Datos de prueba por módulo: el sembrador (B5 del plan de cierre, 2026-10-23)

Para aprender cada módulo con datos, el sembrador llena la base **local** con
semanas o meses de operación creíble y con fechas reales, en el orden
tickets → SRI → contabilidad → finanzas → activos fijos: pedidos de todos los
canales con su historia, turnos de caja con faltantes y sobrantes, envíos,
devoluciones, platos rehechos, cortesías, platos quitados, reservas por
cuentas con anticipo, compras semanales, mermas, facturas con su estado del
SRI (simulado), notas de crédito, gastos fijos, presupuesto, libros generados,
clasificados, aprobados y cerrados, y siete bienes con su depreciación y una
baja. Qué mirar en cada pantalla:
`docs/dueno/guias/recorrido-con-datos-de-prueba.md`.

| Comando | Qué hace |
| --- | --- |
| `npm run demo:operacion -- --estado` | Lo que hay en la base y lo que impide sembrar (un lote anterior, libros o Activos usados, el emisor en producción) |
| `npm run demo:operacion -- --plan` | Siembra en una transacción que se deshace y muestra el resumen por módulo y por mes: no escribe nada |
| `npm run demo:operacion` | Siembra los últimos 91 días hasta ayer (`--desde`, `--hasta`, `--semilla`, `--escala`, `--sin-libros`, `--sin-activos`) |
| `npm run demo:operacion -- --limpiar-libros` | Antes de sembrar, borra los libros y Activos de prueba que dejan las e2e (se niega si hay asientos manuales o bienes que no lo son) |
| `npm run demo:operacion -- --borrar` | Deja la base como estaba: los mismos conteos en cada tabla, el inventario, la numeración del SRI y los ajustes de libros y Activos |
| `npm run demo:operacion -- --rehacer` | Borra lo sembrado y siembra otra vez |

- **Solo local (R6):** se niega si `supabase status` no es de esta máquina y
  corre como `postgres` con el psql del contenedor. En producción no hay
  sembrador ni borrado.
- **Antes, en la base del dueño:** `node scripts/respaldar-local.mjs`.
- **Lo histórico va por `INSERT` con fecha** y sin disparadores, porque
  ninguna RPC de pedido, cobro, caja, reserva ni devolución acepta fecha
  (todas usan `now()`); las filas son las que dejan esas RPC. Lo que acepta
  fecha va por su RPC: compras, inventario, libros, activos y presupuesto. La
  factura sale de `prepare_invoice` y recibe la fecha del cobro; **ninguna
  factura sembrada pasó por el SRI** (no tiene XML firmado) y el sembrador
  nunca llama a la Edge Function `sri-invoices`.
- **Lo de hoy no se siembra:** el rango termina ayer, para que Órdenes de
  hoy quede para practicar en el panel.
- **Los módulos vuelven a como estaban:** la siembra enciende Caja, Envíos,
  Contabilidad y Activos para escribir y los devuelve al terminar; el
  resumen dice cuáles quedaron apagados (se encienden en Configuración →
  Módulos para verlos).
- **Marcas:** `client_ref` en `de300000-d3a0-4000-9000-…` (no el `8000-` de la
  semilla R37, que desde F-18, el 28-oct, la base ya no reconoce: la
  migración `20261028017000` quitó sus excepciones y su sembrador se retiró;
  la `…-9000-` solo la lee este sembrador, ninguna función de la base),
  «PRUEBA · …» en nombres y motivos, y una nota en compras,
  gastos, presupuestos y bienes: desde D113 «PRUEBA · dato de demostración»
  (el dueño la ve en Gastos y en Activos; antes daba el comando
  `npm run demo:operacion -- --borrar`, y lo sembrado con esa nota se sigue
  reconociendo y borrando: en la base del dueño sigue a la vista hasta un
  `--rehacer`); el lote, en `app_settings.demo_operacion_lote`
  (`docs/02`). Sin datos personales: consumidor final o el RUC de prueba
  `1790000000001` y nombres de fantasía; desde D96, **un teléfono de prueba
  por cliente de fantasía**, siempre el mismo: `0900002` y tres cifras (de
  001 a 020 los nombres de quien pide y de 021 a 036 las familias de quien
  reserva; el prefijo 0900 no está asignado, F-20). Antes todos llevaban el
  mismo número de ceros, y Marketing → Clientes y Sectores los contaban como
  una sola persona.
- **Como opera la app (D96):** cada domicilio sembrado lleva su punto, a la
  distancia sembrada desde la sucursal principal (o desde el negocio si la
  sucursal no tiene coordenadas, como `delivery_origin`), con un rumbo fijo
  por pedido; su sector y su celda los da `delivery_location_info`, la misma
  función de la app. Al terminar, la siembra llama al job de privacidad
  (`clear_old_delivery_coords`: las coordenadas solo quedan en los últimos
  `contact_retention_days` días, 90, y las más viejas se quitan con
  `coords_cleared_at`) y refresca la vista del mapa
  (`refresh_zone_daily_stats`); `--borrar` también la refresca. En una base
  sin coordenadas de la sucursal ni del negocio (la CI) los domicilios quedan
  sin sector, como antes. Ojo: el job de privacidad también quita las
  coordenadas viejas de los domicilios de verdad, lo mismo que hace cada día
  `delivery-coords-daily` (08:30 UTC, 03:30 de Quito).
- **Sin sueldos (D96, F-285):** la nómina no se siembra y los sueldos tampoco
  van como gasto fijo: salen solo de la nómina de RRHH (F-212, respuesta 14
  del dueño). El mes sembrado sale sin sueldos, como una base sin nóminas
  aprobadas.
- **Dos rellenos de una sola vez** para una base sembrada antes del lote 2b
  (el sembrador de entonces no ponía ni el sector ni un teléfono por
  cliente). Se aplicaron en la base del dueño el 3-nov-2026, con respaldo
  antes, y **no se corren otra vez**; `--rehacer` ya no los necesita:

  | Archivo | Qué hizo |
  | --- | --- |
  | `scripts/sql/rellenar-sectores-de-domicilios.sql` | A cada domicilio sembrado sin sector, su punto a la distancia sembrada (girando 90° si caía fuera), su sector, su celda y las coordenadas solo dentro del plazo |
  | `scripts/sql/rellenar-telefonos-sembrados.sql` | A cada cliente sembrado que tenía el número de ceros, su propio `0900002NNN` |

  Los dos solo tocan pedidos con la marca del sembrador
  (`tests/unit/sembrador-operacion.test.ts` lo vigila) y son solo locales.
- **Azar determinista:** la misma semilla da los mismos datos (la suite lo
  comprueba).
- **Las pruebas:** las seis suites `verificar-sembrador-*.sql` (en
  `suite.json`) siembran un rango corto con el mismo generador
  (`\ir sembrar-operacion.sql`; `ci:local` expande el `\ir`, porque le pasa el
  SQL a psql por la entrada) y comprueban cada módulo contra sus reglas: las
  cinco primeras, un rango de 2025; `verificar-sembrador-mapa.sql` (D96), los
  últimos cien días, para cruzar el plazo de las coordenadas, con un punto de
  Carcelén en la sucursal si no tiene (la CI): sector y celda de
  `delivery_location_info`, la privacidad, un teléfono por cliente y
  Marketing → Sectores con k pedidos de k personas. Lo puro del comando está
  en `scripts/sembrar-operacion-pure.mjs`
  (`tests/unit/sembrador-operacion.test.ts`).
- **Límites:** la nómina no se siembra (y desde D96 los sueldos tampoco van
  como gasto), ni el cierre del ejercicio de Activos con tres meses; un turno
  que pasa la medianoche del último día del mes deja en la conciliación de
  ese mes el efectivo de su noche (se explica en la guía).

## Limpieza de restos de pruebas en la base local (lote 2b, 3-nov-2026)

Las pruebas automáticas que se corrieron contra la base local del dueño
(`verify:schema` y las e2e, también con su cuenta el 22-oct) dejaron filas
que se ven en Gerencia, RRHH, Activos, Contabilidad y Marketing (F-331). Con
las decisiones 51 y 62 del dueño (30-oct: «los datos de las pruebas
automáticas se borran, con respaldo antes»; «un asiento aprobado no se borra:
se revierte con un asiento contrario»), las limpia un script solo local:

| Comando | Qué hace |
| --- | --- |
| `node scripts/limpiar-restos-de-pruebas.mjs` | Lista lo que reconoce como de las pruebas (por grupo, tabla y acción, con sus ids) y lo que se queda, con el porqué. No escribe nada (una transacción que se deshace) |
| `node scripts/limpiar-restos-de-pruebas.mjs --confirmar --respaldo=<carpeta>` | Lo limpia: una transacción (o entra todo o nada) y después borra los archivos de Storage y las cuentas de Auth por sus API |
| `… --incluir-ia-simulada` (con cualquiera de los dos) | Suma al lote lo de la IA simulada (sus semanas, propuestas y corridas). Sin ella, va a «se queda». La lista dice siempre cuánto hay y de qué días |

- **Qué reconoce** (`scripts/sql/limpiar-restos-de-pruebas.sql`,
  `pg_temp.restos_lote()`), siempre por un patrón exacto de las pruebas:
  los roles «VERIF … gerente|fichas …» de `verify:schema` §8r; las fichas de
  §8r («VERIF … Ana|Marca|Otro», apellido «Prueba …») y de `rrhh.spec.ts`
  (apellido «E2E <13 cifras>»), con sus salidas, documentos y archivos (también
  los que §8r deja con «retención legal» para probar que la retención frena el
  borrado: son de la ficha de prueba), y el personal con correo `@ci.test`; las cuentas `@ci.test`; el bien «POS e2e …»
  de `activos.spec.ts`; el gasto «PRUEBA · Sueldos del personal» que sembraba
  el sembrador (F-285, D96); las semanas de Marketing cuyas propuestas son
  todas de prueba («VERIF …», «Carrusel e2e …», «Video del rack e2e …») y
  las imágenes que quedaron sin propuesta; lo de la IA simulada (las
  propuestas «Idea N inspirada en pNN» y las corridas `ai_runs` con
  `model = 'simulado'`) solo con `--incluir-ia-simulada`: en la pila local
  toda la IA es simulada (sin clave), así que también es simulado lo que el
  dueño genere en Marketing en su app; sin la opción va a «se queda» con su
  motivo (D96); los clientes frecuentes que `clientes.spec.ts`
  registra y retira en el acto (retirados a los segundos y sin pedidos); los
  turnos de caja de `caja.spec.ts` (de una cuenta que ya no existe y con
  «Monedas para cambio») y las alertas de caja de cuentas que ya no existen;
  el asiento «Aporte de prueba e2e …» de `contabilidad.spec.ts`; los
  motorizados «VERIF … moto» y «Moto …» ya desactivados y sin envíos; y los
  platos «zz e2e plato …».
- **Desde D113 (4-nov, revisión visual del 3-nov)** también reconoce: los
  eventos de los pedidos que se borraron fuera de la app (el pedido ya no
  existe y su evento «eliminado» no tiene actor: desde R6 nadie borra un
  pedido por la API, así que lo borró `service_role` o postgres, es decir
  una prueba o el sembrador; llenaban Caja → Anulaciones en efectivo con
  anulaciones de cuentas que ya no existen); el presupuesto de ventas del
  mes «VERIF … prueba» de `verify:schema` §8t y los de junio de 2025 de
  `finanzas-avanzadas.spec.ts` (ventas 1234,50 y gastos 300, sin nota); las
  corridas del recolector simulado de `fuentes.spec.ts`, anotadas mientras
  existía su canal de prueba («Fuente e2e …» o «Fuente §8x», en
  `deleted_rows`) y sin ninguna cuenta de esa red que siga en la base; las
  fotos de menos de 1 KB de menu-images con la ruta del panel (las de las
  pruebas son de 1×1 px: 560 y 212 bytes; una foto de verdad pesa decenas
  de KB), con el plato o el insumo que la muestra, que queda sin foto como
  al quitarla en el panel; y el correo de privacidad `privacidad@ci.test`,
  que queda vacío (Política y Términos omiten la fila). Lista en «se
  queda» la dirección del emisor y la del establecimiento que escribió
  `verify:schema` («VERIF … matriz», «VERIF … local»: van en cada factura;
  la real no se sabe y la escribe el dueño en Configuración → Facturación)
  y los movimientos de inventario de las pruebas (`verify:schema`, «VERIF
  …», las compras anuladas de prueba y los pedidos que ya no existen; una
  fila por insumo): el libro no se cambia (H34) y cada fila lleva el saldo
  de después, así que salen solo al rehacer la base. La lista imprime
  hasta 20 ids por grupo y cuántos más.
- **Por el camino de la app** (como el dueño, con su sesión): los roles con
  `delete_role`; el gasto, anulado con `void_expense` (D70: la próxima
  generación de asientos propone la reversión de cada mes que ya estaba en
  los libros, con la fecha de hoy, y el dueño la aprueba: en su base, los
  6 300 de julio a septiembre contra «Gastos por pagar», que ya se habían
  pagado con los asientos manuales de la siembra, así que esa cuenta queda
  con saldo deudor; `npm run demo:operacion -- --rehacer` lo deja limpio);
  el asiento, revertido con `acct_reverse_entry` y la reversión aprobada con
  `acct_approve_entries`; los platos, archivados con la misma columna que el
  panel. Lo que el panel no borra, por id.
- **El bien de prueba:** si nunca entró en los libros (sin depreciación,
  baja, documentos, impuesto diferido, componentes, conteos físicos ni
  asientos de su origen: su compra no se registró), se borra. Darlo de baja crearía un
  asiento automático de baja (pérdida contra el costo) de un bien que los
  libros nunca tuvieron: no se puede borrar («un automático se corrige en su
  origen»), no deja cerrar el mes y, aprobado, dejaría «Propiedad, planta y
  equipo» por debajo del registro de Activos. En la base del dueño, el «POS
  e2e» era justo la diferencia entre los libros (82 650) y Activos (83 850).
  Un bien de prueba con historia en Activos se da de baja como desecho con
  `asset_dispose`, en el primer mes que Activos no cerró.
- **Los disparadores se apagan solo dos veces**, para filas de prueba que su
  candado retiene: las salidas canceladas de las fichas de prueba (no se
  borra una salida, ni cancelada) y el evento de alta del bien que nunca
  entró en los libros («lo cerrado de activos fijos no se cambia»). Esas
  filas no dejan rastro en `deleted_rows`.
- **Qué no toca:** un asiento aprobado (se revierte), las facturas y los
  pedidos (R6: los cuatro «zz e2e …» facturados se quedan), la bitácora,
  `deleted_rows` y los oficios de autoridad de prueba con sus entregas (el
  registro de entregas es inmutable: se van con un `db reset`); una cuenta
  de dueño (admin) ni su ficha del personal, aunque su correo sea
  `@ci.test` (en la base de la CI el dueño es `admin@ci.test`); los
  movimientos de inventario ni la dirección del emisor (D113); y, sin la
  opción, lo de la IA simulada. Lo lista en «se queda». Todo lo que borra,
  anula, revierte, archiva o manda a las API sale del lote sin «se queda»
  (`pg_temp.restos_a_limpiar()`); además, la precondición se niega si el
  lote se llevara la cuenta de quien limpia, y el script no llama a la API
  de Auth si la respuesta la trajera.
- **El orden:** `node scripts/respaldar-local.mjs` → la lista → `--confirmar`
  con la carpeta del respaldo (se niega si su lista de migraciones no es la
  de la base) → los archivos y las cuentas por las API de Storage y de Auth,
  con la clave de servicio que da `supabase status` (nunca un `.env`, nunca
  se imprime; una cuenta que ya no estaba cuenta como borrada) → lo que queda.
  Se puede correr otra vez: lo ya limpio no aparece y reintenta lo que falló
  en las API.
- **Solo local (R6):** se niega si `supabase status` no es de esta máquina y
  no acepta `--allow-remote`. Lo corre el orquestador.
- **En la base del dueño, sin `--incluir-ia-simulada`** mientras él no diga
  otra cosa: su semana de Marketing del 19-oct (8 propuestas simuladas) tiene
  dos guiones del 28-oct y del 3-nov, y sus 3 corridas (dos guiones y una
  variante, con `week_start` 19-oct) son de esos días. No son de
  `contenido-semana.spec.ts`: esa prueba trabaja la semana en curso y borra
  el guion que escribe. No se sabe si los pidió el dueño; por eso se quedan.
- **Pruebas:** `tests/unit/limpiar-restos-de-pruebas.test.ts` (los patrones
  con muestras, que estén letra por letra en el SQL, que el SQL no borre
  asientos, bienes, gastos, pedidos, facturas ni la bitácora, que solo apague
  los disparadores para las salidas, que todo lo que toca salga de
  `restos_a_limpiar()`, que nunca tome una cuenta de dueño, que lo simulado
  entre solo con la opción, las tandas de Storage y que no imprima correos ni
  teléfonos) y ensayos con rollback sobre la base del dueño: el lote exacto,
  cada acción y que repetirla no hace nada, con y sin la opción; un dueño
  `@ci.test` como el de la CI, que queda con su cuenta y su ficha; y el bien
  en un conteo físico, que se da de baja. Desde D113, siete pruebas más (cada
  regla atada a lo que escriben las pruebas: el disparador que anota el
  actor, las cifras de la e2e del presupuesto, los nombres de los canales,
  el tamaño del fixture y del PNG de la e2e, el correo; y que el emisor y
  el libro de inventario solo se listen) y el ensayo con rollback de la
  lista y de la limpieza completa sobre la base del dueño (4-nov).

## Limpieza final de la base (B10.3 del plan de cierre, 2026-10-25)

Lo que quedó de pruebas en producción se borra una sola vez, con la decisión
escrita del dueño (Q-B10.1: todo, **después de las pruebas del SRI real (S13)
y antes de operar**), con respaldo, prueba en seco, ensayo sobre una
restauración y la palabra de confirmación que el dueño escribe en el chat.

- **El SQL**, versionado y sin datos personales: `scripts/sql/limpieza-final.sql`
  define, solo para la sesión, `pg_temp.limpieza_lote()` (el inventario exacto:
  tabla, id y motivo) y `pg_temp.limpieza_ejecutar(palabra)` (borra ese lote
  solo con `LIMPIAR`, compara los conteos y deja `database.final_cleanup` en la
  bitácora). Reconoce: los 9 «PRUEBA Claude · domicilio N» y su motorizado
  (ids exactos que llegan por `set_config`, y solo si se llaman así), los
  nombres de platos traducidos cuando el plato no los traduce y, aparte, las
  ventas del SRI de pruebas con sus comprobantes del ambiente de pruebas. Las
  capturas de esos pedidos van a la cola de borrado del bucket.
- **Sin la semilla R37 (F-18, 28-oct):** la rama que borraba por su marca
  (el `client_ref` de sus pedidos y la nota de sus compras y gastos) se
  retiró. Esa marca la puede poner cualquiera al crear un pedido, y ese
  pedido se factura: borrarlo dejaría huérfana una factura real y devolvería
  su stock. La semilla de producción la borró el vaciado total del 27-oct
  (abajo).
- **El que lo corre:** `herramientas-claude/limpieza-prod.mjs` (fuera del
  repositorio, junto a `aplicar-lote.mjs`): una transacción; sin `--confirmar`
  imprime el lote y lo deshace; con `--confirmar <palabra>` borra y confirma.
  `--local` va contra la pila local (el ensayo); `--env ruta/.env.local`, contra
  producción; `--sri`, con las ventas del SRI de pruebas. La entidad de
  pruebas y la firma del autor se quitan desde el panel (Configuración →
  Facturación, con la reautenticación fuerte).
- **El orden:** `respaldar-prod.sh limpieza` (cifrado: «Respaldo nocturno de
  la base», arriba) → plan en seco contra producción → ensayo sobre una
  restauración del respaldo en la pila local (lo abre el dueño con
  `npm run respaldo:abrir` y su llave privada; lo abierto se borra al
  terminar) → la palabra del dueño → la corrida → humo de lectura y fila en
  la bitácora.
- **Prueba:** `verificar-limpieza-final.sql` (filas sintéticas con las mismas
  marcas: el lote exacto, otra palabra no borra, `LIMPIAR` borra solo el lote,
  y un pedido con la marca de la semilla, una compra y un gasto con su nota
  quedan) y `tests/unit/limpieza-final.test.ts` (la palabra, los nombres de la
  prueba de domicilio y que no queda nada de la semilla).

## Vaciado total de producción (decisión del dueño, 27-oct-2026)

El 27-oct el dueño pidió más que la limpieza final: dejar producción vacía
antes de operar («los tickets, platos, todo lo demás chao, menos el RUC, el
tipo de empresa»). Eligió conservar también su cuenta, el local y la
configuración. Para esta vez reemplaza a `limpieza-final.sql`.

- **Qué se queda (44 tablas):** la empresa y el SRI (perfil del negocio,
  entidades legales con su régimen, emisor, establecimiento, puntos de emisión
  con sus secuenciales y la firma); el local (sucursales, horario, zonas de
  domicilio, cajas y permisos de funcionamiento); la configuración (ajustes,
  módulos, plan de cuentas y sus roles, roles y permisos del panel, motivos,
  categorías de bienes, catálogos) y las tablas de la ley (parámetros, fuentes
  y lo que detectó el vigilante). Vault, pg_cron y el esquema no se tocan.
- **Solo la cuenta del dueño:** `profiles`, `platform_admins`, `staff_roles` y
  `panel_access_signals`; las demás cuentas de Auth se borran (en cascada sus
  identidades, sesiones y apps autenticadoras) y también `auth.audit_log_entries`.
- **Se vacía lo demás (104 tablas):** pedidos, cobros, facturas de prueba,
  reservas, caja, carta, recetas, inventario, compras, gastos, contabilidad,
  activos, personal, nómina, obligaciones, clientes, marketing, IA y las
  bitácoras. La bitácora queda con una sola fila, `database.full_wipe`.
- **El SQL:** `scripts/sql/vaciado-total.sql` define en `pg_temp` la lista de
  cada tabla, el plan (filas de hoy) y `vaciado_ejecutar('LIMPIAR')`: un solo
  `TRUNCATE … RESTART IDENTITY` (Postgres lo rechaza si una tabla que se queda
  apunta a una que se vacía), con los disparadores que prohíben `TRUNCATE`
  (nómina y obligaciones, R6) apagados solo dentro de la transacción; después
  las cuentas y la comprobación (lo vaciado en 0, lo conservado con las mismas
  filas, solo la cuenta del dueño). Se niega si una tabla de `public` no está
  en ninguna lista; `tests/unit/vaciado-total.test.ts` exige que cada tabla
  de las migraciones esté en una sola.
- **El que lo corre:** `herramientas-claude/vaciado-prod.mjs`. Sin
  `--confirmar` corre todo y lo deshace (el ensayo sobre los datos reales); con
  `--confirmar LIMPIAR` confirma y después quita los archivos de Storage por la
  API (`storage.protect_objects_delete` no deja borrarlos con SQL). Con
  `--local` nunca toca los archivos.
- **El orden:** `respaldar-prod.sh` → ensayo en producción de las migraciones
  y el vaciado en una sola transacción que se deshace → la palabra del dueño en
  el chat → migraciones, funciones y publicación → la corrida → humo de lectura
  y fila en la bitácora del dueño.

## Edge Function de cuentas del personal (G04)

`supabase/functions/staff-accounts` es la única pieza que usa la clave
secreta, y Supabase se la inyecta (`docs/06`, «Cuentas del personal»). No
hay que crear ningún secreto.

- **En local:** `npx supabase functions serve` (además de `supabase start`).
  La suite de la base (§8m) y la e2e `personal.spec.ts` la usan;
  `npm run ci:local` la levanta sola si no responde.
- **En la CI:** el job de la base la sirve antes de las pruebas y espera a
  que responda.
- **En producción:** se publica con la CLI, con una sesión del dueño del
  proyecto:

  ```bash
  npx supabase login                 # una vez, abre el navegador
  npx supabase functions deploy staff-accounts --project-ref <ref del proyecto>
  ```

**Todas las funciones de producción** se publican juntas con `--use-api`, que
empaqueta en Supabase y no necesita Docker:

```bash
npx supabase functions deploy staff-accounts sri-certificate sri-invoices \
  receipt-cleanup integrations employee-documents compliance-files \
  compliance-reminders legal-watch asset-documents authority-requests \
  ai-weekly sources-collect translate payphone push-order ai-media \
  --project-ref <ref> --use-api
```

- `sri-simulado`, `payphone-simulado` y `push-simulado` **nunca** se
  publican.
- `ai-media` (B8.6) genera las imágenes con IA; `receipt-cleanup` borra sus
  archivos vencidos (lo descartado a los 7 días, lo demás a los 90).
- `employee-documents` (G10) sube, revisa y abre los documentos del
  empleado; desde G14a usa `_shared/private-files.ts`, así que se vuelve a
  publicar.
- `compliance-files` (G14a) sube y abre los comprobantes de las
  obligaciones y declaraciones (y, desde G14b, arma el anexo RDEP y el CSV
  de Salarios en Línea).
- `compliance-reminders` (G14a) manda los recordatorios del calendario; la
  despierta el job `compliance-daily` con el token de Vault.
- `receipt-cleanup` borra también los documentos vencidos y los
  comprobantes descartados (G14a), y las facturas vencidas con sus archivos:
  las de producción a los 7 años y, desde D101 (F-372), las del ambiente de
  pruebas pasado el plazo del contacto (90 días por omisión), de a 50 por
  corrida. Un pedido de pruebas más viejo que ese plazo queda sin factura (su
  tarjeta vuelve a ofrecer «Revertir pago»). En la base del dueño no corre
  mientras falte la clave del despertador (F-336).

  `verify_jwt = true` (en `supabase/config.toml`): la puerta de Supabase
  rechaza llamadas sin una sesión válida antes de llegar a la función.
- Si la función no está publicada, Gerencia → Personal lo dice («la función
  de cuentas todavía no está publicada») y no crea nada a medias.

**`sri-invoices`, `receipt-cleanup` y `sri-simulado` (H26):**
- `sri-invoices` firma y envía al SRI. `receipt-cleanup` borra los
  comprobantes de la cola de H08. El despertador (`jobs_dispatch`) la llama
  cuando hay algo en la cola, facturas vencidas, documentos, oficios,
  imágenes con IA y, desde F-367 (migración `20261030175000`), capturas de
  pago que nadie usó en 24 horas o archivos de facturas de prueba que ya no
  existen.
- Las dos validan por dentro el token del despertador o la sesión del dueño
  (`verify_jwt = false`).
- `sri-simulado` solo responde en la pila local y la CI (puerta `kong`); en
  producción responde 404 y **no se publica**.
- Para que pg_cron las despierte en producción, se guardan dos secretos en
  Vault una sola vez (con la conexión de `DATABASE_URL`):

  ```sql
  select vault.create_secret('https://<ref>.supabase.co/functions/v1', 'jobs_base_url');
  select vault.create_secret('<token largo y al azar>', 'jobs_dispatch_token');
  ```

  Sin ellos, los jobs no hacen nada y los envíos se hacen a mano desde el
  panel. Desde F-336 (D78, migración `20261029325000`) la tarea que tiene
  trabajo y no puede despertar su función lo avisa en Configuración →
  Automatizaciones («Esta tarea no hace nada en esta base…», uno cada 20
  horas), en vez de decir «salió bien».

**Correo de las facturas (H27):**
- `sri-invoices` manda el XML y el RIDE por lo que el dueño configuró en
  **Configuración → Integraciones → Correo de salida**:
  - **su correo propio por SMTP**, por ejemplo Gmail con una contraseña de
    aplicación, por el puerto 465;
  - **o un dominio propio en Resend.**
- Supabase no deja salir por los puertos 25 ni 587, y su documentación no
  dice nada del 465. Al guardar se prueba la conexión: si en producción el
  465 tampoco sale, la pantalla lo dice y queda Resend.
- Respaldo: el secreto `RESEND_API_KEY` de la Edge Function, si existe.

  ```bash
  npx supabase secrets set RESEND_API_KEY=...
  ```

- Sin nada configurado, no envía y lo anota («sin proveedor de correo
  (DR25)»).
- En local y en la CI el correo va a **Mailpit**: la CI ya no lo excluye, y
  en local se ve en `http://127.0.0.1:54324`.

**`sri-certificate` (H25)** sigue las mismas reglas: carga la firma `.p12` del
SRI y la guarda en Vault. Se publica igual
(`npx supabase functions deploy sri-certificate --project-ref <ref>`). Para
probarla en local, una firma propia de prueba se genera con
`openssl req -x509 …` y `openssl pkcs12 -export …`; nunca va al repo.

## Vigilante normativo (G08)

Un trabajo de GitHub Actions (`.github/workflows/vigilante.yml`, DR36)
revisa las fuentes oficiales y avisa al desarrollador con un issue de
GitHub cuando algo cambia lo que calcula el sistema (`docs/21` G08,
`docs/25` §5.6). **Nunca aprueba un valor:** solo guarda detecciones; el
desarrollador teclea el valor en la consola (`/admin/plataforma`) y lo
aprueba (G07).

- **Qué revisa** (`legal_sources`): el RSS del Registro Oficial (la fuente
  maestra: abre el sumario y los PDF de cada edición nueva), las
  resoluciones, formularios y calendario del SRI, los archivos y acuerdos
  del Ministerio de Trabajo, la última resolución del Consejo Directivo y
  la tabla de tasas del IESS, y el boletín del IPC del INEC.
- **Cada cuánto** (hora de Quito): de martes a viernes a las 07:00 (las
  fuentes diarias), los lunes a las 07:30 (todas, con el resumen semanal y
  los casos de libro de la nómina) y, del 1 de diciembre al 15 de enero,
  dos veces al día (el SBU y la tabla del IR salen a fin de año). La
  corrida diaria salta cada fuente revisada hace menos de 50 minutos (el
  cron puede repetirse); la semanal nunca salta nada. La fuente revisada
  hace más tiempo va primero, y a los 18 minutos deja de bajar fuentes y
  pasa a los avisos (el trabajo muere a los 25).
- **Lo que no se pudo leer:** una edición del Registro Oficial o un PDF que
  no bajó se reintenta en las corridas siguientes; a la tercera se avisa
  como documento ilegible. Si el RSS ya no empalma con lo visto, se leen
  sus páginas siguientes y, si aun así no empalma, se avisa un posible hueco.
- **Qué hace la base sola** (pg_cron, 06:30): avisa los parámetros que la
  nómina necesita y se acaban en menos de 45 días, y los eventos esperados
  que no llegaron («SBU 2027 no detectado» el 26 de diciembre).
- **Los avisos:** un issue por detección crítica o alta (al instante) y un
  resumen semanal de lo demás, con QUÉ, POR QUÉ, CUÁNDO, A QUIÉN, EVIDENCIA
  y ACCIÓN (el extracto de la norma se queda en la consola: puede traer
  nombres). GitHub los manda por correo a quien vigila el repositorio (y a
  `VIGILANTE_ASIGNADO`): el sistema no guarda ningún correo (R32). Si una
  detección sube de severidad o su issue estaba cerrado, se comenta en él,
  se cambia la etiqueta y se reabre. Sin GitHub (`--sin-issues` o sin
  token) el vigilante solo lista los avisos: no los marca.
- **En cada copia de la plantilla** (`docs/34`): `VIGILANTE_SOLO_AVISOS`
  en `true` con la URL y el token de SU base: no baja fuentes, solo corre
  los chequeos de esa base y abre sus avisos. Además, RRHH → Nómina muestra
  a cada negocio los valores legales que faltan.

**Lo que hay que configurar una vez** (el desarrollador, nunca por el chat):

| Dónde | Nombre | Qué es |
| --- | --- | --- |
| GitHub → Secrets | `VIGILANTE_TOKEN` | el token del vigilante (`openssl rand -hex 32`) |
| GitHub → Variables | `VIGILANTE_URL` | `https://<ref>.supabase.co/functions/v1/legal-watch` |
| GitHub → Variables | `VIGILANTE_ACTIVO` | `true` solo en el repositorio plantilla (baja las fuentes) |
| GitHub → Variables | `VIGILANTE_SOLO_AVISOS` | `true` en cada copia de un restaurante (solo chequeos y avisos de su base) |
| GitHub → Variables | `VIGILANTE_ASIGNADO` | el usuario de GitHub que recibe los avisos: tiene que ser colaborador del repositorio (si no, el aviso sale sin asignar y la corrida lo dice); puede quedar vacío |
| Supabase → Vault | `legal_watch_token` | el mismo token: `select vault.create_secret('<token>', 'legal_watch_token', 'Token del vigilante normativo (G08)');` |

- **Rotar el token:** `vault.update_secret` sobre ese id y `gh secret set
  VIGILANTE_TOKEN` con el nuevo.
- **Publicar la función:** `npx supabase functions deploy legal-watch
  --project-ref <ref> --use-api` (con las demás, arriba).
- **Probar el aviso:** Actions → «Vigilante normativo» → Run workflow con
  `modo = prueba`: abre un issue «[PRUEBA] …» con las seis partes y no toca
  la base. Ciérralo después.
- **Probar la conexión:** después, una corrida manual con `modo = diario`:
  si la URL, el token, el secreto de Vault o la publicación de `legal-watch`
  (con `verify_jwt = false`) están mal, falla ahí y no en la primera
  corrida programada. Con `forzar` revisa todo de nuevo.
- **En local, sin red:** `npm run vigilante -- --fixture tests/fixtures/vigilante
  --sin-issues --hoy 2098-12-20` contra `supabase start` y `supabase
  functions serve`, con `VIGILANTE_URL=http://127.0.0.1:54321/functions/v1/legal-watch`
  y el token en Vault. `--fixture` y `--hoy` solo funcionan contra la base
  local (escribirían datos de prueba); para otra base hay que agregar
  `--remoto`.
- **Apagarlo:** `VIGILANTE_ACTIVO` en `false`, `cron.unschedule` de
  `legal-watch-checks-daily` y `legal-watch-purge-monthly`, y borrar el
  token de Vault (la función responde 401). Las tablas se quedan.
- **Lo que nunca hace:** no tiene la clave secreta de Supabase ni la
  dirección de la base (solo la Edge Function con su token, S14); no aprueba
  ni teclea valores; no usa IA.
- **Minutos de Actions:** unos 150 a 450 al mes (más en diciembre), además
  de la CI y el respaldo (la cuenta completa, en «Calidad y CI»). Si el mes
  se queda sin minutos, las corridas fallan hasta el día 1 y después vuelven
  solas.

## Automatizaciones (fila 2.5 del plan de la fase 2)

Todas las tareas automáticas se ven en **Configuración → Automatizaciones**
(solo el dueño): qué hacen, cuándo corren en hora de Quito, la próxima vez y
cómo les fue la última (✓ o ✗, la hora y, si falló, el mensaje de la base).
El detalle de la base está en `docs/02`, «Automatizaciones y
reautenticación fuerte».

- **En la base (pg_cron, 14 tareas).** pg_cron trabaja en UTC; Quito es
  UTC − 5 todo el año. Las legales (conservación de datos, coordenadas,
  clientes frecuentes, motorizados, archivos vencidos, bitácora, copias del
  vigilante y el envío al SRI) **no se pausan**; se les puede cambiar la
  hora, salvo a `sri-dispatch`, que desde la fila 3.1 corre cada minuto de
  respaldo (cada cobro ya envía su factura en el acto) porque el SRI pide
  enviar sin demora. Las del negocio (asientos contables, calendario de
  obligaciones y valores legales por vencer) y las de marketing (ventas por
  sector, fuentes oficiales y el lote semanal de la IA) se pausan o cambian
  de hora. Un horario mensual va del día 1 al 28 (todos los meses lo
  tienen).
- **Cada cambio pide** un motivo (de 3 a 300 caracteres), la contraseña y
  el código de la app autenticadora; vale 5 minutos y queda en Gerencia →
  Bitácora («Cambió una automatización», con la hora de antes y la de
  ahora). Sin la app registrada (Configuración → Seguridad) no se puede
  cambiar nada. Lo mismo pide desde 2.5 agregar o borrar una tarifa de IVA
  (Configuración → Facturación), cambiar la categoría de IVA de un plato o
  el catastro turístico del emisor (ahí mismo) o el régimen de una entidad
  legal (Gerencia → Sucursales), y aprobar o rechazar un valor legal en la
  consola de la plataforma. Guardar lo demás de esas pantallas no pide nada.
- **Una app recién registrada espera 24 horas** antes de servir para estos
  cambios (la base acepta solo la app más vieja de la cuenta y con más de un
  día: así, una app que registre un intruso con una sesión robada no sirve;
  `docs/30` §8.1). El cuadro lo avisa con la fecha y la hora desde la que
  sirve. Por eso **no conviene quitar y volver a registrar la app** sin
  necesidad. Si de verdad hay que cambiar algo antes (el dueño perdió el
  teléfono y registró otra app hoy), queda el SQL Editor, como abajo, y se
  anota a mano.
- **Si el panel avisa «tu cuenta tiene N apps autenticadoras»** (en todas las
  pantallas): el panel registra una sola, así que una segunda la agregó
  alguien con la sesión del dueño (o quedó de una prueba). En Configuración →
  Seguridad aparece con su fecha y el botón «Quitar esta app»; la de arriba,
  la más vieja, es la que la base acepta. Después conviene cambiar la
  contraseña y cerrar las otras sesiones.
- **Facturación no se apaga con comprobantes en cola:** `sri-dispatch` no se
  pausa, y apagar el módulo lo dejaría sin enviar nada; mientras haya
  comprobantes de producción pendientes, firmados o recibidos por el SRI,
  Configuración → Módulos responde que se apague cuando se hayan enviado.
- **Fuera de la base (solo informativas, se cambian donde viven):**
  - el respaldo nocturno de GitHub (`.github/workflows/respaldo.yml`, 03:00
    de Quito; sin minutos de GitHub hasta el 1-nov-2026, la pantalla lo
    dice);
  - el respaldo nocturno en la laptop del dueño (Programador de tareas de
    Windows, 03:00; arriba, «Respaldo nocturno de la base»);
  - el vigilante normativo (`.github/workflows/vigilante.yml`; arriba).
- **Sin el panel (el dueño perdió la app o hay que actuar ya):** desde el SQL
  Editor (entra como `postgres`, dueño de las tareas). Ver una:
  `select jobid, jobname, schedule, active from cron.job order by jobname;`.
  Pausar o reanudar:
  `select cron.alter_job(job_id := <jobid>, active := false);` (o `true`).
  Cambiar la hora (en UTC, con la misma forma que acepta el panel):
  `select cron.alter_job(job_id := <jobid>, schedule := '15 9 * * *');`.
  Eso no deja fila en la bitácora: anótalo en `docs/10` o en la bitácora del
  dueño. Una legal pausada se reanuda igual desde el panel. La categoría de
  IVA de un plato también se cambia ahí si hace falta (el trigger de
  `menu_items` deja pasar al SQL Editor, que no lleva la sesión de la API):
  `update public.menu_items set tax_category = 'zero' where id = '<id>';`.
- **Al escribir una migración que vuelve a programar una tarea**
  (`cron.unschedule` + `cron.schedule`, el patrón de hoy): pisa la hora o la
  pausa que eligió el dueño. Conserva `schedule` y `active` de `cron.job` o
  avísale. Toda tarea nueva entra al catálogo (`automation_catalog()`) y a
  `messages` en la misma migración; `tests/unit/automatizaciones.test.ts`
  falla si falta.
- **El historial de corridas** (`cron.job_run_details`) crece sin límite: con
  `sri-dispatch` cada minuto (desde 3.1) son unas 525 000 filas al año (antes,
  cada 5 minutos, unas 105 000). La pantalla lo lee de un solo recorrido,
  pero ahora purgarlo es más urgente (pendiente en `docs/10`, filas 2.5 y
  3.1).

## Configuración pendiente en Supabase

| Qué | Dónde | Por qué importa |
| --- | --- | --- |
| **Contraseña mínima de 10 caracteres** (el sistema ya la exige en la interfaz: `MIN_PASSWORD_LENGTH`) | Authentication → Sign In / Providers → Email (o Authentication → Providers → Email, según la versión del panel) | Sin esto, alguien podría crear una cuenta con una contraseña corta llamando directo a la API de Auth. El Supabase local ya lo tiene en `supabase/config.toml` |
| **"Confirm email"**: se decide en DR21 de `docs/21` | Authentication → Providers → Email | Hoy está activo: quien se registra no entra hasta confirmar por correo. Recomendación de DR21: dejarlo activo, con un SMTP propio (se configura en H04), en vez de desactivarlo |
| **Pedir la contraseña actual al cambiarla** y **«Secure password change»** (fila 2.5, revisión SA-1) | Authentication → Sign In / Providers → Email (sin verificar el nombre exacto del ajuste en el panel de hoy) | Hoy una sesión abierta cambia la contraseña sin la de antes (ASVS 6.2.3, `docs/30` §13 punto 21). La reautenticación fuerte ya no depende de esto (exige la app del dueño con más de 24 horas), pero cierra el paso que la revisión usó para fabricar una sesión fuerte. «Secure password change» solo pide reautenticar si la sesión tiene más de 24 horas: no basta solo |
| **Avisos de seguridad por correo:** contraseña cambiada, app autenticadora agregada y quitada (fila 2.5) | Authentication → Emails (avisos de seguridad; sin verificar el nombre exacto en el panel de hoy) | Que el dueño se entere si alguien con su sesión quita su app y registra otra (el único camino que queda contra la reautenticación fuerte, y tarda 24 horas). En el Supabase local no se encendieron: el límite de correos de la pila local (`email_sent`) podría frenar otras e2e (`docs/10`, fila 2.5) |

Es configuración de plataforma: **no se puede cambiar por SQL**. En
`pbfzrteqrbbbzzordvgp` (D122) va toda otra vez, junto con la Site URL, las
Redirect URLs, el SMTP propio y el TOTP: paso 6 de «Publicar en un proyecto
nuevo».

## Invariantes

1. **`.env.local` nunca va a git.** Verificar antes de cada push que no
   aparezca en `git status`.
2. **Dos variables bastan para la web.** Si aparece una tercera obligatoria,
   se agrega a `lib/env.ts` y se documenta aquí.
3. **`NEXT_PUBLIC_SUPABASE_URL` debe ser el proyecto activo:** `next.config.ts`
   deriva de ahí el host de imágenes y la CSP (desde H05b/H06); no se edita a
   mano.
4. **Los `.sql` se mantienen idempotentes.** Nunca un `DROP TABLE` ni un
   `TRUNCATE` sin guarda en un archivo que pueda correrse dos veces.
