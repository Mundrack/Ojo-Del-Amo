# Revisar los paneles de tus cuentas · El Ojo del Amo

Lo que solo tú puedes revisar, porque vive en tus cuentas y no en el código:
Supabase, Vercel, GitHub y las consolas de la IA. Es la parte B11.6 del plan
de cierre y la lista de las auditorías finales (partes 4, 5, 7 y 8). Marca
cada casilla al terminar; si algo no está como dice aquí, no lo cambies a
ciegas: escríbeme qué ves.

Nada de esta lista pide copiar una clave al chat. Si en algún paso ves una
clave o un secreto, no la pegues en ningún lado.

## 1. Supabase (supabase.com → tu proyecto)

### Inicio de sesión (Authentication)

- [ ] **Sign In / Providers → Email:** «Confirm email» encendido; contraseña
      mínima de **10** caracteres, con letras y números.
- [ ] **Al cambiar la contraseña, pedir la actual** («Secure password
      change» o «Require reauthentication»): encendido.
- [ ] **Contraseñas filtradas** («Leaked password protection»): encendido,
      si tu plan lo tiene.
- [ ] **CAPTCHA: no lo enciendas todavía.** La app tendría que mandar el
      captcha en cada registro y en cada ingreso; sin eso nadie podría
      entrar. Queda como trabajo futuro.
- [ ] **URL Configuration:** «Site URL» es tu dominio de producción. En
      «Redirect URLs» solo tu dominio: sin `localhost` ni comodines (`*`).
- [ ] **Multi-Factor:** TOTP (la app autenticadora) encendido.
- [ ] **Emails → avisos de seguridad:** encendidos los avisos de contraseña
      cambiada, correo cambiado y segundo factor agregado o quitado.
- [ ] **SMTP Settings:** tu correo propio (DR21 y DR25), para que los
      correos de la cuenta no salgan del servidor de prueba de Supabase.

### Base de datos y almacenamiento

- [ ] **Database → Settings → «Enforce SSL»:** encendido.
- [ ] **Network Restrictions: no las cambies sin hablarlo.** El respaldo
      nocturno de GitHub y las migraciones desde la laptop se conectan
      directo a la base: con la red restringida dejarían de funcionar.
- [ ] **GraphQL (pg_graphql):** la app no lo usa. Si aparece encendido en
      «Integrations» o «Data API», apágalo.
- [ ] **Advisors → Security Advisor y Performance Advisor:** córrelos y
      mándame lo que digan (una captura sirve).
- [ ] **Billing → Usage:** el plan, cuánto ocupa el Storage (el plan gratis
      trae 1 GB) y el **tope de gasto** («Spend cap») encendido.
- [ ] **Vault → Secrets:** que existan `jobs_dispatch_token` y
      `jobs_base_url`. Solo mira los nombres, sin abrir los valores: sin
      ellos, la limpieza diaria y la cola de facturas no hacen nada.
- [ ] **El proyecto viejo `vqxcjiuhyldmbonpxvrd`** (R16) ya no está en tu
      lista de proyectos. Si sigue ahí, avísame: hay que cambiar su clave
      secreta antes de borrarlo.

## 2. Vercel (vercel.com → el proyecto)

- [ ] **Settings → Deployment Protection:** «Vercel Authentication» para
      las vistas previas (Preview). Hoy usan la base de producción (R09):
      sin esto, cualquiera con el enlace de una vista previa la abre.
- [ ] **Settings → Environment Variables:** que **no** esté la clave
      `service_role` (`SUPABASE_SERVICE_ROLE_KEY` o una que empiece con
      `sb_secret_`). La app no la necesita.
- [ ] **HSTS preload: déjalo como está.** Es difícil de deshacer; se decide
      con el dominio definitivo.

## 3. GitHub (el repositorio)

- [ ] **Settings → Environments → New environment «produccion»:** en
      «Deployment branches», solo `main`. Después pasa el secreto
      `SUPABASE_DB_URL` de los secretos del repositorio a los de ese
      environment (y bórralo de los del repositorio). Hoy cualquier rama con
      permiso de escritura puede leerlo con «Run workflow». El respaldo
      nocturno ya está preparado para usar «produccion».
- [ ] **Settings → Code security:** Dependabot alerts encendido y «Push
      protection» del escaneo de secretos encendido.
- [ ] **Settings → Branches:** protección de `main` (que pida un PR y la CI
      en verde).
- [ ] **El token del bot de Jenkins y Telegram:** se expuso; revócalo (en
      Telegram, con @BotFather → `/revoke`) y genera otro solo si vuelves a
      usar las notificaciones.

## 4. Las consolas de la IA

- [ ] **Anthropic (console.anthropic.com → Limits):** un tope mensual de
      gasto. La app ya frena en 1 USD por semana y 6 por mes, pero el tope de
      la consola es la red de seguridad.
- [ ] **Google (Gemini, si lo activas):** lo mismo, en la consola de Google
      Cloud → Billing → Budgets.

## 5. Cuando termines

Escríbeme «revisé los paneles» con lo que encontraste distinto. Lo anoto en
la bitácora y en `docs/30` (los riesgos R09, R11, R15 y R16).
