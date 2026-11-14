# Casos borde, errores y comportamientos esperados (web pública + panel)

> **Nota de investigación** (asistente de IA, verificada contra fuentes primarias el 2026-10-09). No es asesoría legal. ISO cobra por sus textos: aquí solo van números y títulos de los controles y explicaciones propias. Resumen y diseño en `docs/27` y `docs/30`.

**Nota de investigación · 2026-10-09.** Catálogo de lo que debe pasar cuando algo
sale de lo normal en El Ojo del Amo: una URL que no existe, un pedido ajeno, una
sesión que se vence, dos clics seguidos, la base caída, un archivo raro, etc.
Para cada caso: qué debe pasar, por qué (con fuente), dónde se decide
(navegador / servidor / base) y cómo se prueba.

**Leyenda de cada dato.**
CONFIRMADO = lo leí en la fuente primaria (documentación oficial de Next.js,
Supabase, Vercel, Postgres, Google, W3C/WCAG, OWASP, IETF, NN/g) o en el propio
código del repositorio.
PROBABLE = viene de una fuente secundaria seria, o es una inferencia directa de
una fuente primaria que no lo dice con esas palabras.
DUDOSO = no encontré fuente, las fuentes no lo dicen, o es una regla de diseño
propia que hay que decidir.

Las fuentes van numeradas `[F01]`… y están al final, con URL y fecha de consulta
(todas el 2026-10-09). Las referencias al repositorio se citan por ruta
(`lib/errors.ts`, `docs/03-pedidos.md`…) y son CONFIRMADO salvo que se diga lo
contrario. No reproduzco texto de normas ISO; solo números y títulos públicos.

---

## 0. Lo esencial en 12 líneas

1. **Una URL que no existe devuelve 404 de verdad**, con página propia, enlace al
   inicio y a la carta. Redirigir al inicio es un «soft 404»: Google lo trata
   como problema `[F01]`.
2. **Lo que no es tuyo se ve igual que lo que no existe** (404): RFC 9110 lo
   permite a propósito y OWASP lo recomienda cuando la existencia es sensible
   `[F05]` `[F09]`.
3. **Cada decisión de dinero, stock, estado o permiso se toma en Postgres**;
   el navegador solo avisa bonito. Ya es la regla del repo (`CLAUDE.md`) y de
   OWASP A01 `[F08]`.
4. **Crear pedido y pagar necesitan clave de idempotencia**: hoy el doble clic
   está cubierto, el reintento de red no `[F14]` `[F15]`.
5. **Stock y caja se protegen con `FOR UPDATE` ordenado y un índice único parcial**;
   el segundo que llega recibe un mensaje claro, no un error técnico `[F16]` `[F17]`.
6. **El servidor recalcula precios; el cliente debe ver el total real antes de
   confirmar** (WCAG 3.3.4) `[F23]`.
7. **La sesión no debe borrar lo escrito**: se conserva el formulario y se vuelve
   con `?next=` interno (WCAG 2.2.5, NN/g) `[F24]` `[F26]`.
8. **`?next=` solo acepta rutas internas** (`lib/safe-redirect.ts` ya lo hace) `[F10]`.
9. **Ningún mensaje muestra texto crudo de Postgres o Auth**; se mapea por código
   y se guarda el `digest` para soporte `[F03]` `[F11]`.
10. **Fechas y cierres de día en `America/Guayaquil` dentro de SQL**, nunca con
    la hora del navegador; Ecuador no tiene horario de verano desde 1993 `[F19]` `[F20]`.
11. **Los archivos se limitan por tamaño y tipo en el bucket, pero el tipo lo
    declara el cliente**: hace falta mirar los bytes y, para comprobantes, bucket
    privado `[F28]` `[F29]` `[F30]`.
12. **Toda espera avisa (role="status") y toda página de error tiene título,
    texto y botón real** (WCAG 4.1.3, 2.4.2, 3.3.1) `[F25]` `[F27]` `[F33]`.

---

## 1. Principios transversales (cada caso se apoya en alguno)

| # | Principio | Fuente | Estado |
| --- | --- | --- | --- |
| P1 | **Denegar por defecto y decidir en el servidor.** El control de acceso solo sirve en código de servidor confiable; se registran los fallos y se limita la tasa de la API. | OWASP Top 10 A01:2021 `[F08]`; OWASP Authorization Cheat Sheet («validar permisos en cada petición», «salir con seguridad cuando falla la autorización») `[F09]` | CONFIRMADO |
| P2 | **Mensajes genéricos al usuario, detalle en el registro del servidor.** Nada de stack traces, nombres de tablas ni versiones. | OWASP Error Handling Cheat Sheet `[F11]`; Next.js: en producción los errores de Server Components llegan al cliente con un mensaje genérico y un `digest` para cruzar con los logs `[F03]` | CONFIRMADO |
| P3 | **Códigos HTTP reales.** Google no usa el contenido de un 4xx, saca de su índice lo que devuelve 404 y trata 429 y 5xx como sobrecarga (baja la frecuencia de rastreo). | Google Search Central `[F02]`; Search Console Help `[F01]` | CONFIRMADO |
| P4 | **Nunca perder lo que la persona escribió.** Se conserva la entrada, se señala el campo, se da un siguiente paso. | NN/g «Error-Message Guidelines» (2023) `[F26]`; WCAG 2.2.5 `[F24]`; WCAG 3.3.1 `[F33]` | CONFIRMADO |
| P5 | **Avisar lo que pasa.** Más de 1 s: indicador; 2–10 s: animación; más de 10 s: porcentaje o estimación. Los cambios de estado se anuncian a lectores de pantalla sin mover el foco. | NN/g «Response Times» `[F35]` y «Progress Indicators» `[F36]`; WCAG 4.1.3 `[F25]` | CONFIRMADO |
| P6 | **Las operaciones de dinero son idempotentes.** Misma clave → misma respuesta; reintentar tras un fallo de red no duplica. | Stripe `[F14]`; borrador IETF Idempotency-Key `[F15]` | CONFIRMADO |
| P7 | **Validar en el servidor; el cliente solo ayuda.** Listas blancas, longitud, rango y tipo; texto libre se limita por longitud, no por caracteres; normalizar una sola vez. | OWASP Input Validation Cheat Sheet `[F12]` | CONFIRMADO |
| P8 | **Revisar `error` y `result.ok`.** Las RPC devuelven `{ok:false, error, message}` con HTTP 200; el mensaje del servidor no se reescribe. | `docs/03-pedidos.md`, `CLAUDE.md` | CONFIRMADO (repo) |

---

## 2. Catálogo de casos

Formato de cada caso: **Qué debe pasar · Por qué (fuente) · Dónde se decide ·
Hoy en el repo · Cómo se prueba.**

### A. Rutas y recursos

#### A1 · URL inexistente en la web pública (`/lo-que-sea`)

**Qué debe pasar.** El servidor responde **HTTP 404** con una página propia, en
el idioma del visitante, que dice claramente que la página no existe, con
enlaces al inicio y a la carta, el mismo diseño del sitio, `<title>` descriptivo
y `noindex`. **No se redirige al inicio.**

**Por qué.**
- Google (Search Console Help): devolver un código distinto de 404/410 para una
  página inexistente, «o redirigir a otra página, como la portada, en lugar de
  devolver 404», es problemático; a esas páginas las llama *soft 404* `[F01]`.
  CONFIRMADO.
- Google Search Central: si el contenido sugiere un error pero el código es 2xx,
  Search Console marca *soft 404*; Google no usa el contenido de los 4xx y saca
  del índice lo que ya estaba indexado `[F02]`. CONFIRMADO.
- Next.js: el `app/not-found.js` raíz atiende cualquier URL no reconocida de toda
  la app; devuelve **404 antes de que empiece el streaming** y 200 + `noindex`
  después `[F04]`. Por eso la web pública **no debe tener `loading.tsx` raíz**
  (el repo ya lo decidió en H02) `[F06]`. CONFIRMADO.
- NN/g (1998, vigente como guía): empezar con una frase simple y algo
  disculpada de que la URL no se encontró, lenguaje para no técnicos, ofrecer
  búsqueda o salidas `[F37]`. CONFIRMADO (fuente leída).
- WCAG 2.4.2: las páginas tienen títulos que describen su propósito `[F27]`. CONFIRMADO.

**Dónde se decide.** Servidor (Next decide el código y renderiza `not-found`).

**Hoy en el repo.** `app/not-found.tsx` existe (H02): texto traducido, botones a
`/` y `/menu`, `noindex` automático. **Falta** exportar `metadata` con el título
(«Página no encontrada»); hoy hereda el título del layout. CONFIRMADO.

**Cómo se prueba.** e2e (Playwright): `request.get('/esta-ruta-no-existe')` →
`status() === 404`, el HTML contiene `not_found.title` en español, `<meta
name="robots" content="noindex">` y un enlace `href="/"`. Manual: en Search
Console → Páginas, «Soft 404» debe ser 0.

#### A2 · URL inexistente o prohibida en `/admin`

Hay tres situaciones distintas:

| Quién | Hoy (`lib/supabase/middleware.ts` + `app/admin/(panel)/layout.tsx`) | Qué debe pasar |
| --- | --- | --- |
| Sin sesión, `/admin/cualquier-cosa` | Redirige a `/admin/login` (307) | Igual. No se revela si la ruta existe. Opcional: `?next=` interno validado para volver después |
| Con sesión de **cliente** (no admin) | Redirige a `/` sin explicación | **404** (la misma página pública) y una fila de auditoría. No se dice «aquí hay un panel» |
| **Admin** en `/admin/ruta-inexistente` | Cae en el `not-found` raíz, con estilo de la web pública | `not-found.tsx` propio en `app/admin/(panel)/`, con el menú lateral y enlace a `/admin` |

**Por qué.**
- RFC 9110 §15.5.4: un servidor que quiera «ocultar» la existencia de un recurso
  prohibido **puede** responder 404 en lugar de 403 `[F05]`. CONFIRMADO.
- OWASP IDOR: cuando la existencia es sensible, mapear «no existe» y «no es
  tuyo» a la misma respuesta, como 404 `[F09b]`. OWASP A01: denegar por
  defecto, **registrar los fallos de control de acceso** `[F08]`. CONFIRMADO.
- Next.js `forbidden()`/`unauthorized()` (403/401 con página propia) **siguen
  siendo experimentales** y «no recomendados para producción» `[F07]`, así que
  no conviene usarlos hoy; `notFound()` y `redirect()` sí son estables. CONFIRMADO.
- La seguridad real no depende de esto: aunque alguien saltara el proxy, RLS
  exige `is_admin()` en las tablas del panel (`docs/06-auth-y-roles.md`). CONFIRMADO.

**Dónde se decide.** Servidor (proxy + layout del panel). Base para la auditoría
(`audit_log`, G01).

**Cómo se prueba.** e2e: anónimo `GET /admin/xyz` → 307 a `/admin/login`;
cliente logueado → 404 y fila en `audit_log`; admin → 404 con `Sidebar`
visible. Integración (`verificar-esquema.mjs`): el cliente sigue sin poder leer
`expenses` aunque conozca la URL (ya existe).

#### A3 · Id de pedido inexistente, ajeno o malformado

**Qué debe pasar.**
- **Malformado** (`/pedido/abc`, `/pedido/123`): 404 real, sin llamar a la base.
- **Inexistente** y **ajeno** se tratan igual: «No encontramos ese pedido», con
  enlace a *Mis pedidos* y al inicio. Nunca «ese pedido es de otra persona».
- En el panel: lo mismo (404 dentro del layout del panel).

**Por qué.**
- Postgres: pasar un texto que no es uuid a un parámetro `uuid` lanza
  `22P02 invalid_text_representation` `[F18]`; hoy ese error llega al cliente
  como «error de red/genérico», no como «no encontrado». Además Postgres acepta
  formas alternativas de uuid (mayúsculas, llaves, sin guiones) `[F21]`, así
  que la app debe aceptar **solo la forma canónica** (8-4-4-4-12) y lo demás es
  404. CONFIRMADO.
- Supabase RLS: la policy actúa como un `WHERE` oculto: las filas que no te
  corresponden **no aparecen, sin error**; un `UPDATE` sobre fila ajena «no
  lanza nada, afecta cero filas» `[F13]`. Por eso «ajeno» y «no existe» se ven
  igual desde la API: el cliente no debe intentar distinguirlos. CONFIRMADO.
- OWASP IDOR: comprobar acceso en cada objeto; los ids aleatorios (uuid) son
  defensa en profundidad, **no sustituyen el control** `[F09b]`. CONFIRMADO.
- `track_orders(uuid[])` es `SECURITY DEFINER`, devuelve solo campos seguros,
  acepta máximo 20 ids y tiene límite de 60/min por IP (`docs/03`,
  migración `20261007100200`). Quien tiene el enlace ve el estado: es la
  decisión de diseño «el uuid es la llave» (`app/(public)/pedido/[id]/page.tsx`). CONFIRMADO.

**Dónde se decide.** Forma del id: servidor (la página, antes de llamar a la
RPC). Existencia y pertenencia: base (RLS / `track_orders`).

**Hoy en el repo.** `OrderTracker.tsx` distingue `not_found` (lista vacía) de
`error` (fallo de la RPC); un id malformado cae en `error` con el texto
`fetch_error`, que no es el mensaje correcto. **Falta** validar el uuid en
`page.tsx` y llamar a `notFound()`.

**Cómo se prueba.** e2e: `/pedido/abc` → 404; `/pedido/<uuid al azar>` → texto
`tracking.not_found` (y `noindex`, que ya tiene por ser privada). Integración:
cliente A lee por REST el pedido de B → `[]`; `track_orders` con 21 ids → solo
20; unitario: `isCanonicalUuid('{A0EE…}') === false`.

#### A4 · Enlaces `?next=` y redirecciones abiertas

**Qué debe pasar.** `?next=` solo se honra si es una ruta interna que empieza
por **una** barra; se rechazan `//evil.com`, `/\evil.com`, esquemas
(`https:`, `javascript:`), caracteres de control, espacios y longitudes
absurdas. Si no pasa, se va al destino por defecto. Un cliente nunca llega a
`/admin` por `?next=` aunque lo pida.

**Por qué.** OWASP Unvalidated Redirects: no aceptar URLs del usuario como
destino; si hay que redirigir, usar un ayudante que **rechace destinos no
locales**; no validar con prefijos crudos; comparar esquema, host y puerto
parseados contra una lista blanca `[F10]`. CONFIRMADO.

**Dónde se decide.** Navegador y servidor (la misma función pura en ambos:
`lib/safe-redirect.ts`).

**Hoy en el repo.** `safeInternalPath()` hace exactamente eso (límite 500,
rechazo de `//`, `/\`, control chars) y lo usan `/login` y `/registro`; hay
prueba unitaria y una e2e de `?next=` externo (`docs/00` §7). CONFIRMADO.
`/admin/login` no usa `?next=` (siempre va a `/admin`): correcto por ahora.

**Cómo se prueba.** Unitario (ampliar): `https:evil`, `%2F%2Fevil.com`
(decodificado), `/\evil.com`, `javascript:alert(1)`, `/ok?x=1` → solo el último
pasa. e2e: `/login?next=https://example.org` termina en `/pedido`.

### B. Sesión y cuentas

#### B1 · Sesión vencida en medio de un formulario

**Datos de partida.** El token de acceso dura 1 h (`supabase/config.toml`
`jwt_expiry = 3600`; Supabase recomienda ese valor) y los refresh tokens «no
expiran pero solo se usan una vez», con 10 s de gracia; las librerías refrescan
antes de que venza; los «time-box» y «tiempo de inactividad» solo existen en el
plan Pro o superior `[F31]`. CONFIRMADO. Con SSR la sesión vive en cookies y el
proxy la refresca en cada petición `[F32]`. CONFIRMADO. Es decir: una pestaña
activa normalmente **no** pierde la sesión; la pierde si se cerró sesión en
otro dispositivo, cambió la contraseña, se detectó reutilización del refresh
token, o hubo un corte de red justo cuando tocaba refrescar.

**Qué debe pasar.**
1. Lo escrito **no se pierde**: el formulario conserva su estado y, en el panel,
   se guarda un borrador por ruta en `sessionStorage`.
2. El error se mapea a `session_expired` y se muestra un aviso con botón
   «Volver a ingresar» que lleva a `/login?next=<ruta actual>` (validada por A4).
3. Al volver, el borrador se restaura y se puede reenviar.
4. El flujo público de pedido **no depende de la sesión** (los invitados piden
   como `anon`): un vencimiento jamás bloquea un checkout.
5. Si algún día se activa el tiempo de inactividad (Pro), se avisa al menos 20 s
   antes y se puede extender con una acción simple.

**Por qué.** WCAG 2.2.5: «cuando una sesión autenticada expira, el usuario puede
continuar la actividad sin pérdida de datos tras volver a autenticarse» `[F24]`
(AAA, pero es la práctica correcta). WCAG 2.2.1 (A): avisar antes de que
expire y dar ≥ 20 s para extender, al menos 10 veces `[F22]`. OWASP Session
Management: los tiempos se imponen en el servidor; el aviso en cliente «ayuda a
evitar pérdida de trabajo» pero no sustituye al servidor `[F39]`. NN/g:
preservar la entrada del usuario `[F26]`. Todos CONFIRMADO.

**Dónde se decide.** Base/Auth (vencimiento real), servidor (proxy refresca),
navegador (conservar el borrador y avisar).

**Hoy en el repo.** `lib/errors.ts` mapea `PGRST301`, `status 401` y mensajes
con «jwt/expired» a `session_expired`. No hay borrador de formularios ni
`?next=` desde el panel. CONFIRMADO.

**Cómo se prueba.** e2e: admin abre `NewOrderModal`, llena campos,
`context.clearCookies()`, envía → toast `errors.session_expired`, el modal
sigue con los datos; tras login vuelve a la misma ruta. Unitario:
`errorKey({status: 401}) === 'session_expired'`.

#### B2 · Cuenta bloqueada o correo sin confirmar

**Datos de partida.** Supabase Auth devuelve `email_not_confirmed` («no se
permite iniciar sesión… el correo no está confirmado») y `user_banned`
(«`banned_until` sigue activo… no se deben intentar más peticiones hasta que se
limpie») `[F34]`. El baneo se pone desde el servidor con
`auth.admin.updateUserById(id, { ban_duration: '…h' })` (solo `service_role`)
`[F40]`. CONFIRMADO. Límites de Auth: 30 peticiones / 5 min por IP a signup,
recover, resend…; 150 / 5 min al `/token`; 1 correo por minuto por usuario; y
**solo 2 correos por hora** con el remitente integrado `[F41]`. CONFIRMADO.
Supabase **no documenta un bloqueo de cuenta por intentos fallidos** `[F42]`:
protege con límites por IP y, en Pro, con contraseñas filtradas (HIBP). DUDOSO
(ausencia en la documentación leída).

**Qué debe pasar.**
- **Sin confirmar:** mensaje «Confirma tu correo para entrar» + botón
  «Reenviar» (respetando el límite de 60 s). Como el remitente integrado solo
  manda 2 correos/hora, el SMTP propio (DR25) es requisito para operar.
- **Baneada:** mensaje genérico «No puedes ingresar por ahora. Escríbenos a …»;
  **no** se explica el motivo. Si la sesión estaba abierta, la próxima petición
  devuelve `user_banned` → se cierra sesión en el navegador y se muestra el
  mismo mensaje. En G04 («baja el mismo día: cuenta bloqueada y sesiones
  cerradas», `docs/25`) el baneo va acompañado de `auth.admin.signOut` global
  (PROBABLE: método documentado en la referencia JS, no verificado en esta nota).
- **Credenciales malas:** un solo mensaje para «no existe» y «contraseña mala»
  (ya lo hace `app/(public)/login/page.tsx` con `invalid_credentials`).

**Por qué.** OWASP Authentication: mismo mensaje y mismo tiempo de respuesta
para usuario inexistente, contraseña incorrecta o cuenta bloqueada; el bloqueo
por intentos debe ir ligado a la **cuenta**, no a la IP, y se mitiga el DoS
dejando recuperar contraseña aunque esté bloqueada `[F38]`. CONFIRMADO.

**Tensión honesta.** `email_not_confirmed` revela que la cuenta existe. No
verifiqué si Supabase lo devuelve antes o después de comprobar la contraseña
(DUDOSO). Se acepta ese riesgo menor porque la alternativa (ocultarlo) deja al
usuario sin saber qué hacer; registro y recuperación ya no revelan existencia.

**Dónde se decide.** Auth (Supabase) y servidor (admin API). Navegador solo
traduce el código.

**Hoy en el repo.** El login ya distingue `email_not_confirmed` e
`invalid_credentials`. **Falta** el caso `user_banned` en `lib/errors.ts` y el
botón «Reenviar confirmación». CONFIRMADO.

**Cómo se prueba.** Unitario: `errorKey({code:'user_banned'}) ===
'account_blocked'`. e2e local: la CI corre con `enable_confirmations = false`
(`config.toml`); para probar el flujo de confirmación hace falta un
`config.toml` de prueba con `true` o probar manualmente en el proyecto de
pruebas. Integración (service role): banear al cliente de prueba y llamar a
`export_my_data()` con su JWT → `user_banned`.

#### B3 · Cambio de rol mientras hay sesión abierta

**Qué debe pasar.** El cambio es **inmediato en la base**: la primera consulta
después del cambio ya aplica los nuevos permisos. La pantalla abierta sigue
mostrando lo que ya tenía (es solo HTML en memoria) hasta la siguiente acción,
que devuelve `42501`/`forbidden` → mensaje «Tus permisos cambiaron» y
redirección. Al **ascender o degradar**, el servidor cierra las sesiones de esa
persona para que entre con permisos limpios.

**Por qué.**
- Supabase RLS: «la policy se ejecuta cada vez que se accede a la tabla»; el rol
  del repo vive en `profiles.role` y lo lee `is_admin()` en cada consulta
  (`docs/06`), **no** en un claim del JWT `[F13]`. CONFIRMADO.
- Supabase Realtime: Postgres Changes «autoriza cada evento contra cada
  suscriptor» `[F43]` → el degradado deja de recibir cambios en vivo.
  CONFIRMADO.
- El proxy relee `profiles.role` en cada petición al panel
  (`lib/supabase/middleware.ts`) → la siguiente navegación redirige. CONFIRMADO.
- OWASP Session Management: «el id de sesión debe renovarse… tras cualquier
  cambio de nivel de privilegio» (cambio de rol, contraseña) `[F39]`. CONFIRMADO.
- Si en el futuro se pusieran roles como *custom claims* en el JWT, el claim se
  fija al emitir el token y no cambia hasta el siguiente refresco `[F44]`
  (PROBABLE: la guía no lo dice con esas palabras). Es un motivo para **no**
  meter el rol en el token.

**Dónde se decide.** Base (RLS). Servidor (proxy, cierre de sesiones). Navegador
(mensaje).

**Cómo se prueba.** Integración: con el JWT del cliente de prueba, ascenderlo
por SQL → `select expenses` devuelve filas; degradarlo con el **mismo JWT** →
`[]`. Manual: pestaña del panel abierta, degradar, pulsar un botón → mensaje y
salida.

#### B4 · El admin se borra a sí mismo

**Qué debe pasar.** Un administrador **no puede** eliminar su propia cuenta ni
degradarse si es el último admin del negocio; borrar o degradar a **otro**
admin pide confirmación y, cuando exista (H09), MFA. La regla vive en un
trigger/función de Postgres y deja fila en `audit_log`.

**Por qué.** OWASP Authorization: mínimo privilegio y denegar por defecto
`[F09]`; ISO/IEC 27002:2022 8.2 *Privileged access rights* (título, PROBABLE
`[F45]` `[F46]`). La regla concreta («último admin») es diseño propio: DUDOSO
como norma externa, pero evita quedar sin acceso al negocio (riesgo de
disponibilidad).

**Dónde se decide.** Base (función/trigger).

**Hoy en el repo.** `delete_my_account()` responde `{ok:false, error:'forbidden',
message:'La cuenta de administrador no se elimina desde aquí.'}` si
`is_admin()` (migración `20261009160000`). CONFIRMADO. Falta la regla «último
admin» (tiene sentido en G03/G04, cuando haya varios).

**Cómo se prueba.** Integración: como admin, `rpc('delete_my_account')` →
`ok:false, forbidden` (añadir a la suite); futuro: `update profiles set
role='cliente'` sobre el único admin → excepción `P0001`.

#### B5 · Cookies bloqueadas

**Qué debe pasar.**
- **Pedir como invitado sigue funcionando**: no necesita sesión. Si el navegador
  bloquea también `localStorage` («bloquear todos los datos del sitio»), el
  carrito vive solo en memoria y se puede completar el pedido en una sola
  visita.
- **Iniciar sesión** muestra un aviso claro: «Tu navegador bloquea las cookies;
  actívalas para iniciar sesión» en vez de un bucle silencioso hacia el login.
- El selector de idioma avisa que no podrá recordar la elección (usa la cookie
  `NEXT_LOCALE`, `proxy.ts`).

**Por qué.** Supabase SSR: «el renderizado en servidor con Supabase requiere
sesión en cookies» (`sb-<ref>-auth-token`) `[F32]`. CONFIRMADO. MDN:
`navigator.cookieEnabled` solo dice si están habilitadas en general; el
navegador puede impedir ciertas cookies en ciertos escenarios `[F47]`, así que
la detección fiable es escribir una cookie de prueba y leerla (PROBABLE:
práctica común, MDN no la prescribe).

**Dónde se decide.** Navegador (detección y aviso). Servidor (sin cookie no hay
sesión: ya es así).

**Cómo se prueba.** Playwright: `context.route` que elimina las cabeceras
`Set-Cookie` de las respuestas → el login muestra el aviso y no entra en bucle;
pedido de invitado completo con cookies bloqueadas. Manual (P6): celular con
cookies bloqueadas.

### C. Dinero y stock

#### C1 · Doble clic, doble envío y reintento de red al crear pedido y pagar

**Qué debe pasar.**
1. **Doble clic en la misma pestaña**: el botón se deshabilita y muestra
   «Guardando…» (ya está).
2. **Reintento tras fallo de red** (la petición llegó, la respuesta se perdió):
   el cliente reenvía con la **misma clave** y recibe el **mismo** `order_id`;
   no se crea un segundo pedido ni se descuenta stock dos veces.
3. **Dos pestañas** con el mismo carrito: la segunda recibe el pedido ya creado.
4. **Pago** (subida de comprobante, y en G05 cobro en caja): misma idea, la
   clave viaja con el pago; registrar dos veces el mismo pago es imposible.

**Diseño propuesto.**
- El checkout genera `client_request_id = crypto.randomUUID()` **al abrirse**
  (no en cada clic) y lo manda en `p_order`.
- `create_order` empieza con `select id, total from orders where
  client_request_id = $1`; si existe, devuelve `{ok:true, order_id, replayed:true}`.
- Índice único parcial `orders (client_request_id) where client_request_id is
  not null`; la inserción usa `on conflict` para que dos peticiones
  simultáneas no creen dos filas.
- Si la misma clave llega con **otro carrito** → `{ok:false, error:'request_mismatch'}`.
- El comprobante se sube a una ruta que incluye la misma clave, sin `upsert`:
  «ya existe» (400 *Asset Already Exists* `[F30]`) se trata como éxito.

**Por qué.**
- Stripe: «si ocurre un error de conexión, puedes repetir la petición sin riesgo
  de crear un segundo objeto»; claves V4 UUID, hasta 255 caracteres, se purgan
  a las 24 h; «la capa compara los parámetros con los de la petición original y
  da error si no son iguales» `[F14]`. CONFIRMADO.
- Borrador IETF *Idempotency-Key* (draft-07): la clave «DEBE ser única y NO
  DEBE reutilizarse con otra carga»; ante repetición «DEBERÍA responder con el
  resultado de la operación previa»; misma clave con otra carga → 422;
  concurrente → 409; se recomienda UUID `[F15]`. CONFIRMADO (borrador
  expirado, sin fuerza normativa; sirve de referencia de diseño).
- Postgres: `ON CONFLICT DO UPDATE` «garantiza un resultado atómico INSERT o
  UPDATE… incluso bajo alta concurrencia»; el árbitro debe ser un índice único
  (parcial, con `index_predicate`) `[F17]`. CONFIRMADO.
- supabase-js no trae tiempo de espera ni reintento integrados `[F48]`
  (CONFIRMADO), así que el reintento lo decide la app, y solo es seguro si es
  idempotente.

**Dónde se decide.** Base (unicidad y repetición). Navegador (genera la clave y
deshabilita el botón).

**Hoy en el repo.** `CheckoutSheet.tsx` pasa a `step = "submitting"` y
deshabilita el botón y el cierre; no hay clave de idempotencia; `NewOrderModal`
igual. CONFIRMADO.

**Cómo se prueba.** Integración: dos llamadas seguidas con la misma clave →
mismo `order_id`, stock descontado una vez; 10 llamadas simultáneas → 1 pedido;
misma clave con otro carrito → `request_mismatch`. e2e: doble clic en «Confirmar
pedido» → una sola fila en `orders`.

#### C2 · Stock agotado entre armar el carrito y confirmar

**Qué debe pasar.** El servidor rechaza con `out_of_stock` y el nombre del
plato; el carrito **se conserva**, el ítem agotado queda marcado y hay un botón
«Quitar y continuar». El mensaje es el del servidor («Hace un momento alguien
pidió lo que tú querías…»), sin reescribir.

**Por qué.** Postgres: `FOR UPDATE` bloquea las filas «hasta que termine la
transacción»; «la mejor defensa contra deadlocks es… adquirir los bloqueos en
un orden consistente» `[F16]`. CONFIRMADO. El repo lo hace: bloquea inventario
`order by id for update`, verifica **todo** antes de escribir y probó 20
pedidos simultáneos contra 10 unidades (10 y 10, stock 0, 0 colgados,
`docs/03`). CONFIRMADO. WCAG 3.3.4: la entrada se comprueba y se da oportunidad
de corregir `[F23]`; NN/g: conservar lo escrito y dar un paso constructivo
`[F26]`. CONFIRMADO.

**Dónde se decide.** Base. Navegador solo muestra y ofrece quitar.

**Cómo se prueba.** Integración (existe): concurrencia 20 vs 10. e2e: con
service role poner a 0 un ingrediente del plato, pedirlo → mensaje `out_of_stock`
con el nombre, el resto del carrito intacto.

#### C3 · Precio cambiado mientras el cliente tenía el carrito abierto

**Qué debe pasar.** Antes de confirmar, la persona ve el **total que el servidor
va a cobrar**. Si difiere del que tenía en pantalla, se le avisa «El precio de
X cambió de A a B» y confirma de nuevo. Nunca se cobra un total distinto del
que aceptó.

**Diseño propuesto (atómico).** El checkout manda `expected_total`;
`create_order`, tras recalcular, compara: si no coincide devuelve
`{ok:false, error:'price_changed', expected, actual, items:[…]}`; el cliente
actualiza precios, muestra la diferencia y reenvía con el nuevo
`expected_total`. Alternativa: una RPC de solo lectura `quote_cart(items)`
antes de confirmar; es menos atómica (puede cambiar entre la cotización y el
envío).

**Por qué.** WCAG 3.3.4 (AA) para «transacciones financieras»: reversible,
comprobada o **confirmada** («un mecanismo para revisar, confirmar y corregir
antes de finalizar») `[F23]`. CONFIRMADO. `docs/03`: el servidor recalcula
desde `menu_items` e ignora los precios del cliente; `order_items` congela el
precio (B6 de `docs/00`). CONFIRMADO.

**Dónde se decide.** Base (recalcula y compara). Navegador (muestra la
diferencia).

**Hoy en el repo.** El carrito guarda `unit_price` solo para mostrar; no hay
`expected_total`, así que un cambio de precio se cobra sin aviso. CONFIRMADO.

**Cómo se prueba.** Integración: subir el precio, llamar con el total viejo →
`price_changed`; con el nuevo → `ok` y `order_items.unit_price` nuevo. e2e:
cambiar precio con service role entre carta y checkout → aviso visible.

#### C4 · Dos cajeros cerrando la misma caja (G05)

**Qué debe pasar.** Solo uno cierra; el otro recibe «La caja ya la cerró
<persona> a las HH:MM» y ve el resumen en solo lectura. No puede haber dos
turnos abiertos sobre la misma caja. Todo queda en `audit_log`.

**Diseño propuesto.** `close_cash_session(session_id, count)`: `select … from
cash_sessions where id = $1 for update`; si `status = 'closed'` →
`{ok:false, error:'already_closed', closed_by, closed_at}`; índice único
parcial `cash_sessions (cash_register_id) where status = 'open'`; permiso con
`has_permission()` en SQL (`docs/25`), no solo escondiendo botones. En la
interfaz, precondición de estado como ya hace `OrderCard`
(`.eq("status", estado_actual)`, `docs/03`).

**Por qué.** Postgres `FOR UPDATE` serializa a los que intentan tocar la misma
fila `[F16]`; índice único parcial como árbitro de `ON CONFLICT` `[F17]`.
CONFIRMADO. La investigación del repo ya lo propone («bloquea con select … for
update; dos cajas en el mismo punto se esperarían»,
`docs/investigacion/gerencia/sucursales-y-caja.md`) y recuerda que el arqueo es
control interno, no obligación legal (PROBABLE, ausencia de norma).

**Dónde se decide.** Base.

**Cómo se prueba.** Integración: dos RPC simultáneas de cierre → exactamente una
`ok:true`; la otra `already_closed`; intentar abrir segundo turno en la misma
caja → `23505 unique_violation` mapeado a `{ok:false, error:'already_open'}`.

### D. Red, plataforma y navegador

#### D1 · Cliente sin JavaScript

**Qué debe pasar.** Portada, carta con precios, horarios, `/privacidad`,
`/terminos` y los datos de contacto se **leen sin JavaScript** (vienen en el
HTML). El flujo de pedido necesita JS: un bloque `<noscript>` explica «Para
pedir en línea activa JavaScript, o escríbenos por WhatsApp / llámanos» con el
enlace a la carta. El panel es herramienta interna y exige JS; su login muestra
un `<noscript>` equivalente.

**Por qué.** Next.js: el HTML se usa «para mostrar de inmediato una vista previa
rápida, no interactiva»; el JS hidrata después `[F49]`. CONFIRMADO. Google: «no
todos los bots ejecutan JavaScript… el renderizado en servidor o el
pre-renderizado sigue siendo buena idea»; las páginas con 200 entran en una cola
de renderizado que puede tardar `[F50]`. CONFIRMADO. MDN: `<noscript>` «define
una sección de HTML que se inserta si… el scripting está desactivado» `[F51]`.
CONFIRMADO.

**Dónde se decide.** Servidor (SSR). Navegador (`<noscript>`).

**Hoy en el repo.** La carta se renderiza en servidor (H02 lo verificó para
SEO). No hay `<noscript>` (búsqueda en `app/` y `components/` sin resultados).
El botón de idioma es componente de cliente; sin JS no funciona (PROBABLE, no
lo probé).

**Cómo se prueba.** Playwright con `javaScriptEnabled: false`: `/menu` muestra
nombres y precios; `/pedido` muestra el texto del `<noscript>`. `curl` del HTML
de `/menu` contiene los platos.

#### D2 · Red lenta

**Qué debe pasar.** Toda acción de más de 1 s muestra un indicador con texto
(«Guardando…», «Subiendo comprobante…»); entre 2 y 10 s basta una animación;
más de 10 s, una estimación o porcentaje y la opción de cancelar. El botón de
envío queda deshabilitado hasta la respuesta. Las lecturas tienen tiempo de
espera en el cliente (p. ej. 15 s) y botón «Reintentar»; **crear pedido no se
aborta temprano** (el servidor pudo haberlo creado) y solo se reintenta con la
clave de C1.

**Por qué.** NN/g: 0,1 s / 1 s / 10 s; «para retrasos de más de 1 s indicar que
el computador está trabajando» `[F35]`; animación en bucle para 2–10 s,
porcentaje a partir de 10 s `[F36]`. CONFIRMADO. WCAG 4.1.3: el estado «ocupado»
se anuncia por `role="status"` sin mover el foco `[F25]`. CONFIRMADO. web.dev:
informar el estado de conexión, no bloquear el contenido, no hacer perder el
lugar `[F52]`. CONFIRMADO. Supabase: `statement_timeout` por defecto **3 s para
`anon` y 8 s para `authenticated`** `[F53]` → `create_order` (que llama el
invitado como `anon`) tiene que terminar en menos de 3 s incluso esperando
bloqueos; el repo midió 1,15 s para 20 pedidos simultáneos (`docs/03`). Se
puede fijar `set statement_timeout` **dentro de la función** `[F53]`.
CONFIRMADO.

**Dónde se decide.** Navegador (indicadores, tiempos de espera). Base
(`statement_timeout` de la función).

**Hoy en el repo.** `CheckoutSheet` muestra `uploading`/`saving` en el paso
`submitting`; no hay tiempo de espera en el cliente (supabase-js no lo trae
`[F48]`; se pone con `global.fetch` + `AbortSignal.timeout`).

**Cómo se prueba.** Playwright con CDP `Network.emulateNetworkConditions`
(3G lento): botón deshabilitado, `role="status"` visible, una sola fila en
`orders`. Unitario: el `fetch` envuelto aborta a los 15 s en lecturas y no en
`create_order`.

#### D3 · Supabase caído o lento (timeouts, reintentos, menú de respaldo)

**Qué debe pasar.**
- **Lecturas públicas (portada, carta):** siguen sirviéndose desde la caché
  aunque la base no responda; la carta cambia poco, así que ISR con
  `revalidate` de varios minutos (o `unstable_cache` sobre la consulta) y, como
  último recurso, el catálogo estático con un aviso «Pedidos en línea no
  disponibles por el momento; llámanos».
- **Escrituras (`create_order`, compras):** fallan rápido con mensaje claro y
  **sin reintento automático**; si el fallo fue tiempo de espera, el mensaje
  dice «Si ya enviaste el pedido, revisa *Mis pedidos* antes de repetirlo» (con
  C1 el reintento manual es seguro).
- **Panel:** aviso visible «Sin conexión con la base desde HH:MM» y «Sin
  actualización en vivo» si Realtime cae; nada se pierde porque la verdad está
  en Postgres.
- **Observabilidad:** `digest` en logs, Sentry cuando exista (DR8), y la página
  de estado de Supabase para distinguir incidente global de problema propio
  (PROBABLE: no consulté `status.supabase.com` en esta nota).

**Por qué.** Next.js ISR: «si se lanza un error al revalidar, se sigue sirviendo
desde la caché el último dato generado con éxito» `[F54]`. CONFIRMADO. Supabase:
tiempos de 3 s / 8 s por rol; máximo configurable de 60 s para la API; el corte
aparece en logs como `statement timeout` `[F53]`; el código SQLSTATE es `57014
query_canceled` `[F18]`. CONFIRMADO. Vercel: las funciones duran 300 s por
defecto (Hobby máximo 300 s) y al exceder devuelven **504
`FUNCTION_INVOCATION_TIMEOUT`** `[F55]` `[F56]`. CONFIRMADO. Google baja el
rastreo ante 5xx y 429 y, si persisten, saca las URL del índice `[F02]` → la
caché de la carta también protege el SEO. CONFIRMADO.

**Dónde se decide.** Servidor (caché, tiempos). Base (`statement_timeout`).
Navegador (mensajes y reintento manual).

**Hoy en el repo.** `lib/menu-loader.ts` cae al catálogo estático
(`menu-catalog.ts`) si falla la consulta, pero sus ids `local-…` no se pueden
pedir (`invalid_items`, `docs/03`) y no hay aviso al usuario; finanzas ya avisa
cuando la base falla (Fase 2). `lib/errors.ts` tiene `network` pero no un caso
para `57014`. CONFIRMADO.

**Cómo se prueba.** Local: `supabase stop` + `next start` → `/menu` sigue
mostrando la carta (caché o respaldo) con el aviso; enviar pedido → mensaje
amable. Unitario: `errorKey({code:'57014'}) === 'timeout'`. e2e: `route` que
responde 503 a `/rest/v1/rpc/create_order` → texto esperado, carrito intacto.

#### D4 · Rate limit alcanzado

**Qué debe pasar.** Mensaje con el tiempo de espera, el carrito se conserva, sin
reintento automático. Para Auth, «Demasiados intentos; espera unos minutos».
Las páginas públicas **nunca** devuelven 429 a Googlebot en condiciones
normales.

**Por qué.** RFC 6585: 429 «el usuario envió demasiadas peticiones en un tiempo
dado»; puede llevar `Retry-After`; «NO DEBE almacenarse en caché» `[F57]`.
CONFIRMADO. Supabase Auth devuelve 429 con `over_request_rate_limit` /
`over_email_send_rate_limit` `[F34]` `[F41]`. CONFIRMADO. Google trata 429 como
sobrecarga y reduce el rastreo `[F02]`. CONFIRMADO. Vercel WAF Rate Limiting
está «disponible en todos los planes» (Hobby: 1 regla, ventana 10 s–10 min,
acción por defecto 429) `[F58]`. CONFIRMADO.

**Dónde se decide.** Base (`rate_limit_hit` en `create_order`, `track_orders`,
`discard_receipt`: 10/min y 40/h por IP, 10/h por teléfono, 5 sin pagar;
`docs/00` S8). Auth (Supabase). Borde (WAF, opcional).

**Punto a vigilar.** El límite por IP castiga IPs compartidas: **todos los
clientes conectados al Wi-Fi del local salen por la misma IP** y 10 pedidos por
minuto puede quedarse corto en hora pico (el admin está exento). DUDOSO hasta
medir tráfico real; alternativa: contar por IP + teléfono para el límite del
minuto.

**Hoy en el repo.** `errors.rate_limited` y `errors.create_order.rate_limited`
existen; `errorKey` reconoce `status 429` y los textos «rate limit» / «too
many». La suite comprueba que el 11.º intento devuelve `rate_limited`.
CONFIRMADO.

**Cómo se prueba.** Integración (existe). e2e: `route` que devuelve 429 en
`/auth/v1/token` → toast `errors.rate_limited`. Manual en el local: 11 pedidos
en un minuto desde el Wi-Fi.

#### D5 · Navegador antiguo

**Qué debe pasar.** Se declara la política de soporte: la de Next.js por
defecto (**Chrome 111+, Edge 111+, Firefox 111+, Safari 16.4+**); fuera de
eso no se garantiza el flujo de pedido. Como el HTML llega renderizado, la
carta se lee igual; un aviso (script mínimo en ES5 que detecta una capacidad
moderna, o una regla `@supports`) dice «Tu navegador es antiguo: actualízalo o
pide por WhatsApp».

**Por qué.** Next.js inyecta polyfills de `fetch`, `URL` y `Object.assign` y
cualquier otro lo tiene que agregar la app (`instrumentation-client.js`) `[F59]`.
CONFIRMADO. La cuota real de navegadores viejos en Quito no la verifiqué
(DUDOSO); Playwright no puede probar navegadores antiguos, haría falta un
servicio externo o un dispositivo real (DUDOSO: herramienta).

**Dónde se decide.** Build (browserslist). Navegador (aviso).

**Cómo se prueba.** Manual (P6) en el celular más viejo disponible del dueño;
documentar la política en `docs/07`.

#### D6 · Impresora de comandas sin conexión

**Qué debe pasar.** El pedido **es** la fila en la base; imprimir es un efecto
secundario. La pantalla de cocina (Realtime) es el canal principal. Si existe
impresión, va por una cola `print_jobs (order_id, status, attempts,
last_error)` que un agente local consume; con la impresora caída, el panel
muestra «Impresora sin conexión desde HH:MM · N comandas pendientes» y permite
reimprimir; **ningún cambio de estado se bloquea por la impresora**.

**Por qué.** No encontré una fuente externa que fije esta regla: es diseño
propio (DUDOSO). El navegador no habla con impresoras térmicas salvo APIs
específicas de Chromium o `window.print()` (PROBABLE, no verificado en esta
nota). No vi una fase de impresión en `docs/21` (PROBABLE: revisé solo los
encabezados).

**Dónde se decide.** Base (cola) y agente local. Navegador (indicador).

**Cómo se prueba.** Unitario de la máquina de estados de la cola; manual:
desconectar la impresora y mover pedidos de estado.

### E. Datos y formato

#### E1 · Subida de archivo demasiado grande, tipo falso, malware

**Datos de partida.** Buckets del repo: `payment-receipts` 5 MB (jpeg, png,
webp, pdf) y `menu-images` 2 MB (webp, jpeg, png), con policy de forma de ruta
(carpeta + uuid) (migraciones `20261007100400` y `20261009220000`). CONFIRMADO.
Supabase: si la subida no cumple las restricciones del bucket «se rechaza»
`[F29]`; límite global 50 MB en plan Free `[F28]`; «por defecto Storage asume el
tipo de contenido **a partir de la extensión**» o del `contentType` que manda el
cliente `[F30]`. CONFIRMADO. No encontré en esa documentación que inspeccione el
contenido (*magic bytes*) ni que escanee malware (DUDOSO: ausencia). En una
discusión de GitHub, archivos JPEG quedaron guardados como `application/json`
porque el cliente mandaba esa cabecera global `[F60]`, lo que confirma que el
tipo guardado es el **declarado** (CONFIRMADO para esa observación).

**Qué debe pasar.**
1. **Tamaño:** se comprueba en el navegador antes de subir (mensaje con el
   límite) y lo impone el bucket.
2. **Tipo:** el navegador lee los primeros bytes (`FF D8 FF` jpeg, `89 50 4E 47`
   png, `RIFF…WEBP`, `%PDF`) y rechaza lo que no coincida; el bucket limita la
   lista; el nombre lo pone la app (uuid).
3. **Comprobantes:** bucket **privado** y URL firmada solo para el admin (hoy
   público con ruta restringida, `docs/00` 🟡); se abren como imagen, nunca se
   ejecuta nada. Valorar quitar PDF de los comprobantes (los bancos dan
   imágenes): DUDOSO, decisión del dueño.
4. **Imágenes de la carta:** se re-codifican a WebP y se **quitan los
   metadatos** (EXIF puede traer GPS: minimización LOPDP).
5. **Malware:** sin antivirus disponible en la plataforma, se reduce la
   superficie: solo el admin ve comprobantes, tipos acotados, sin servir
   contenido como HTML.

**Por qué.** OWASP File Upload: «el Content-Type lo proporciona el usuario… no
se puede confiar, es trivial falsificarlo»; verificar la firma del archivo
(«no debe usarse sola»); nombre aleatorio generado en el servidor; límite de
tamaño; «pasar el archivo por un antivirus o sandbox si está disponible»;
re-codificar imágenes quitando metadatos `[F61]`. OWASP Input Validation: los
metadatos del archivo son entrada no confiable `[F12]`. CONFIRMADO.

**Dónde se decide.** Base/Storage (límites, policy de ruta, privacidad).
Navegador (comprobación temprana). Servidor (URL firmada).

**Cómo se prueba.** Integración: subir 6 MB → rechazo; `contentType:
'text/html'` → rechazo; ruta fuera del patrón → rechazo (existe en la suite,
sección bucket); archivo `.png` con bytes de PDF y `contentType: image/png` →
**se acepta** (documenta la limitación). Unitario: detector de firmas.

#### E2 · Zona horaria de Ecuador en fechas y cierres de día

**Qué debe pasar.** Todo «día» (ventas del día, cierre de caja, retención de 90
días, tareas de `pg_cron` en H08) se calcula **en SQL con `America/Guayaquil`**;
el navegador solo formatea con `timeZone: EC_TZ`. Las fechas sin hora
(reservas, compras) se interpretan como hora de Ecuador; las columnas son
`timestamptz`. Si el producto se vende a un negocio en Galápagos (UTC-6), la
zona pasa a ser un dato del negocio (`tenants.timezone`).

**Por qué.** Base tz de IANA: `America/Guayaquil` está en `-5:00` con la regla
`Ecuador`, cuyas únicas líneas son el horario de verano de **1992-11-28 a
1993-02-05**; el comentario dice que «el experimento no se repitió» `[F19]`.
CONFIRMADO. Postgres: «todas las fechas y horas con zona se guardan en UTC» y
se convierten con `AT TIME ZONE`; los nombres completos de zona llevan reglas
de cambio de hora, los desplazamientos fijos no `[F20]`. CONFIRMADO. ISO/IEC
27002:2022 8.17 *Clock synchronization* (título, PROBABLE `[F45]` `[F46]`).
Que `pg_cron` programe en la zona del servidor (UTC en Supabase) es PROBABLE:
no lo verifiqué en esta nota (la página de Supabase Cron tampoco dice la zona).
Galápagos como `Pacific/Galapagos` UTC-6: CONFIRMADO en la verificación del
2026-10-09 (`[F19]`: `Zone Pacific/Galapagos … -6:00 Ecuador %z` desde 1986;
antes PROBABLE).

**Dónde se decide.** Base.

**Hoy en el repo.** `daily_points` usa `at time zone 'America/Guayaquil'`;
`lib/utils.ts` define `EC_TZ` y `toEcuadorDateKey`; hay pruebas unitarias de
fechas Ecuador. CONFIRMADO.

**Cómo se prueba.** Unitario: `2026-10-09T04:30:00Z` → día `2026-10-08`
(23:30 en Ecuador). Integración: dos pedidos a las 23:59:59 y 00:00:01 hora
Ecuador caen en días distintos de `daily_points`; una reserva «2026-10-10 20:00»
se guarda como `2026-10-11T01:00:00Z`.

#### E3 · Números con coma o punto

**Datos de partida.** En Node 22 (ICU 77, CLDR 47) `es-EC` formatea
`1.234,5` y `$1.234,50`; `en-US` → `1,234.5` (comprobado localmente el
2026-10-09, CONFIRMADO). La prueba `tests/unit/utils.test.ts` ya espera
`12,50`. CONFIRMADO. En la práctica ecuatoriana se ven ambas (precios con
punto en menús): el sistema debe **mostrar** con la convención del idioma y
**aceptar** ambas al escribir.

**Qué debe pasar.**
- Mostrar: `Intl.NumberFormat` por idioma (ya está).
- Escribir en el panel (precios, cantidades, montos): aceptar `2,50` y `2.50`;
  una función pura `parseDecimal()` normaliza (quita espacios; si hay coma y
  punto, el último es el decimal; si solo hay coma, es decimal) y envía un
  número; el rango y los dos decimales los impone la base (`CHECK`,
  `numeric(10,2)`, regla B4).
- Cédula, RUC y teléfono: `type="text" inputmode="numeric" pattern="\d*"`,
  nunca `type="number"` (perdería ceros iniciales y permite flechas).
- JSON/PostgREST siempre con punto (PROBABLE: RFC 8259, no lo consulté).

**Por qué.** MDN: en `type="number"` «algunos navegadores permiten caracteres
no válidos, otros no»; no es apropiado para códigos postales ni tarjetas; usar
`inputmode="numeric"` + `pattern` `[F62]`. CONFIRMADO.

**Dónde se decide.** Navegador (parseo y formato). Base (rango y escala).

**Cómo se prueba.** Unitario: `parseDecimal('2,50') === 2.5`,
`('2.50') === 2.5`, `('1.234,50') === 1234.5`, `('abc') === null`. e2e: compra
con «2,50» → `purchases.unit_cost = 2.50`.

#### E4 · Textos largos y emojis en nombres y notas

**Datos de partida.** Postgres `char_length` «devuelve el número de caracteres»
(`char_length('josé') → 4`) y `octet_length` el de bytes (`→ 5` en UTF8);
`normalize(text, NFC)` existe con UTF8 `[F63]`. CONFIRMADO. HTML `maxlength`
«se mide en unidades de código UTF-16, que a menudo pero no siempre coincide
con el número de caracteres», y solo se valida cuando lo cambia el usuario
`[F64]`; el estándar Infra define la longitud de una cadena como «el número de
unidades de código» `[F65]`. CONFIRMADO. Consecuencia: 😀 cuenta 1 en Postgres
y 2 en `maxlength`; 🇪🇨 cuenta 2 y 4. El límite del navegador es **igual o más
estricto** que el de la base, así que lo que pasa en el navegador pasa en SQL;
la validación real es la de SQL (`docs/03`: nombre 120, notas 500, etc.).

**Qué debe pasar.** Se aceptan emojis, tildes, ñ y alfabetos no latinos (texto
libre se limita por **longitud**, no por caracteres); se rechazan caracteres de
control (salvo salto de línea en notas) y los de control bidireccional
(U+202A–U+202E, U+2066–U+2069, que pueden invertir visualmente «pagado» /
«pendiente»); se normaliza a NFC **una sola vez** en `create_order`; se recorta y
se colapsan espacios; la interfaz corta con elipsis y muestra el texto completo
en `title`. Una misma constante (`MAX_NAME = 120`) alimenta `maxLength` y la
prueba del contrato con SQL (T7).

**Por qué.** OWASP Input Validation: lista blanca amplia para texto libre
limitando longitud; decidir una política de normalización y aplicarla antes de
validar; «la normalización no es saneamiento» `[F12]`. CONFIRMADO. El rechazo de
controles bidireccionales es regla propia (PROBABLE como buena práctica; no lo
cité de una fuente).

**Dónde se decide.** Base (longitud, normalización, control chars). Navegador
(`maxLength` y recorte visual).

**Hoy en el repo.** Límites `CHECK` y `char_length` en tablas y en
`create_order`; `cart-store.ts` sanea y recorta (`MAX_NAME`). No hay `normalize`
ni rechazo de caracteres de control (no lo encontré en las migraciones).

**Cómo se prueba.** Integración: nombre de 121 caracteres → `invalid_input`;
`"José 🇪🇨🍽️"` → aceptado y `char_length` correcto; notas con `\u0000` o
`‮` → `invalid_input`. Unitario: la constante `MAX_NAME` es la misma en
`cart-store`, el `maxLength` del formulario y la prueba T7.

#### E5 · Cambio de idioma a mitad del pedido

**Qué debe pasar.** Cambiar de idioma **no toca el carrito ni el paso** del
flujo: los ítems se identifican por id y los nombres se vuelven a resolver desde
la carta en el idioma nuevo (con el nombre guardado como respaldo); el total no
cambia (USD). Los errores del servidor se muestran por **código** traducido
(`errors.create_order.<code>`), con el `message` en español como respaldo.
Cocina y panel ven siempre el nombre en español.

**Por qué.** `docs/20`: «el pedido se guarda en español: `order_items.name` lo
escribe el servidor desde la base» y la web pública traduce los errores por
código (`useFriendlyError`, prueba T7). CONFIRMADO (repo). `cart-store.ts`
guarda `name` y `variant_label` como texto: al cambiar de idioma, si la
interfaz pinta ese `name`, verá el idioma viejo (PROBABLE: no revisé
`OrderFlow.tsx` línea por línea).

**Dónde se decide.** Navegador (resolver nombres por id). Base (nombre
congelado en español).

**Cómo se prueba.** e2e: agregar un plato en español, cambiar a inglés, ir al
checkout → nombre en inglés, misma cantidad y total; enviar → `order_items.name`
en español. Unitario (existe): paridad de claves `messages/es.json` ↔ `en.json`
y T7 para cada código de `create_order`.

### F. Mensajes y páginas

#### F1 · Mensaje de error que filtra detalles técnicos

**Qué debe pasar.** Nunca se muestra `error.message` de PostgREST, Auth o Next
al usuario; se mapea por **código** (`23505`, `42501`, `PGRST301`, `57014`,
`429`…) a textos de `messages/*.json`, y los mensajes de negocio `P0001` que
escribe nuestra SQL van redactados para personas (sin nombres de tablas ni
columnas). Las páginas de error muestran el `digest` como «código de
referencia» para soporte. El registro del servidor guarda el detalle sin datos
personales.

**Por qué.** OWASP Error Handling: respuesta genérica, sin «detalles de
implementación», registrar en el servidor; 4xx para errores del cliente y 5xx
para fallos del servidor `[F11]`. CONFIRMADO. Next.js: en producción los errores
de Server Components llegan «con un mensaje genérico y un identificador»
(`error.digest`) «para evitar filtrar detalles sensibles» `[F03]`. CONFIRMADO.
Postgres: «las aplicaciones deberían comprobar el código de error en lugar del
texto», que cambia con la versión y la localización `[F18]`. CONFIRMADO.

**Dónde se decide.** Navegador (mapeo). Servidor (Next sanea, `lib/log.ts`).
Base (redacción de `P0001`).

**Hoy en el repo.** `lib/errors.ts` + `friendlyError`/`useFriendlyError` hacen
el mapeo y solo dejan pasar `P0001`; `lib/log.ts` no guarda el mensaje; C6 está
🟡: quedan `toast.error(error.message)` en pantallas del panel que se corrigen
al partirlas (`docs/00`). CONFIRMADO.

**Cómo se prueba.** Unitario (ampliar): `friendlyError({code:'42P01',
message:'relation "public.secret" does not exist'})` no contiene «relation».
Prueba de repositorio (como `limite-lineas.test.ts`): falla si aparece
`toast.error(` con `.message` en `app/` o `components/`. e2e: forzar un 500 →
la página muestra `error_page.text` y ningún stack.

#### F2 · Páginas de error y de carga accesibles

**Qué debe pasar.** Cada estado de carga tiene `role="status"` y un texto
(visible o `sr-only`); cada página de error tiene `<title>` propio, `<h1>`,
texto que explica y un `<button>`/`<a>` real; al aparecer, el foco va al
encabezado para que el lector de pantalla lo anuncie; los errores de formulario
señalan el campo **en texto**, no solo con color; las animaciones respetan
`prefers-reduced-motion`; el contraste cumple AA (H33).

**Por qué.** WCAG 4.1.3 (AA): los mensajes de estado se determinan por rol o
propiedades y se presentan sin recibir el foco; `role="status"` para estado,
`role="alert"` solo para errores importantes `[F25]`. WCAG 3.3.1 (A): «el
elemento con error se identifica y el error se describe en texto» `[F33]`.
WCAG 2.4.2 (A): títulos que describen el propósito `[F27]`. CONFIRMADO. NN/g:
«nunca usar solo color o animación para indicar errores» `[F26]`. CONFIRMADO.
Next.js: `error.js` debe ser Client Component; `global-error` debe traer su
propio `<html>`, `<body>` y estilos, y no hereda el tema de la app `[F03]`;
`not-found` admite `metadata` `[F04]`. CONFIRMADO.

**Dónde se decide.** Navegador (Next renderiza las páginas).

**Hoy en el repo.** `app/error.tsx` (reintentar + inicio, traducido),
`app/global-error.tsx` (estilos en línea, `lang="es"` y párrafo `lang="en"`),
`app/admin/(panel)/loading.tsx` con `role="status"` y texto `sr-only`.
**Faltan:** `metadata` en `not-found.tsx`; el `Suspense` de
`app/(public)/pedido/[id]/page.tsx` es solo un spinner sin `role="status"`;
mover el foco al `<h1>` en las páginas de error; E7 (accesibilidad) sigue ⬜
hasta H33. CONFIRMADO.

**Cómo se prueba.** e2e con `@axe-core/playwright` sobre `/404`,
`/pedido/<id malo>` y la página de error forzada: 0 violaciones serias;
`page.locator('[role=status]')` visible durante la carga; Lighthouse
Accesibilidad ≥ 90 en esas páginas.

---

## 3. Tabla resumen: caso → comportamiento → dónde → fuente → prueba

| # | Caso | Comportamiento esperado | Dónde se decide | Fuente | Prueba |
| --- | --- | --- | --- | --- | --- |
| A1 | URL inexistente (pública) | 404 real, página propia con inicio y carta, título, `noindex`; nunca redirigir al inicio | Servidor | F01 F02 F04 F37 F27 | e2e `status 404` + texto + `noindex` |
| A2a | `/admin/*` sin sesión | 307 a `/admin/login` | Servidor | F08 F09 | e2e |
| A2b | `/admin/*` con sesión de cliente | 404 (no revela el panel) + fila de auditoría | Servidor + base | F05 F08 F09b | e2e + `audit_log` |
| A2c | `/admin/ruta-inexistente` siendo admin | 404 dentro del layout del panel | Servidor | F04 | e2e |
| A3a | Id de pedido malformado | 404 sin consultar la base; solo uuid canónico | Servidor | F18 F21 | e2e `/pedido/abc` |
| A3b | Id inexistente o ajeno | Mismo mensaje «no encontramos el pedido»; RLS devuelve vacío | Base | F13 F09b F05 | integración RLS |
| A4 | `?next=` externo | Solo rutas internas con una barra; si no, destino por defecto | Navegador + servidor (misma función) | F10 | unit + e2e (existen) |
| B1 | Sesión vencida en formulario | Conservar lo escrito, aviso, `?next=` interno, invitado nunca bloqueado | Auth + servidor + navegador | F31 F32 F24 F22 F39 F26 | e2e `clearCookies` |
| B2 | Correo sin confirmar / cuenta bloqueada | Mensajes claros sin revelar motivo del bloqueo; reenviar confirmación; SMTP propio | Auth + servidor | F34 F40 F41 F38 | unit mapeo + integración ban |
| B3 | Cambio de rol con sesión abierta | Efecto inmediato en la base; la pantalla avisa en la siguiente acción; cerrar sesiones al cambiar | Base + servidor | F13 F43 F39 F44 | integración mismo JWT |
| B4 | Admin se borra a sí mismo | Rechazado; regla «último admin» en trigger | Base | repo F09 F45 | integración `delete_my_account` |
| B5 | Cookies bloqueadas | Invitado puede pedir; login avisa; idioma avisa | Navegador | F32 F47 | e2e sin `Set-Cookie` |
| C1 | Doble clic / reintento de red | Clave de idempotencia: misma clave → mismo pedido; otra carga → error | Base + navegador | F14 F15 F17 F48 | integración concurrente + e2e doble clic |
| C2 | Stock agotado al confirmar | `out_of_stock` con el plato; carrito intacto; quitar y seguir | Base | F16 repo F23 F26 | integración 20 vs 10 (existe) |
| C3 | Precio cambiado con carrito abierto | `expected_total` → `price_changed` con diferencia; confirmar de nuevo | Base + navegador | F23 repo | integración + e2e |
| C4 | Dos cajeros cierran la misma caja | `FOR UPDATE` + índice único parcial; el segundo ve «ya cerrada por X» | Base | F16 F17 repo | integración concurrente |
| D1 | Sin JavaScript | Carta y textos legibles; `<noscript>` con alternativa para pedir | Servidor + navegador | F49 F50 F51 | Playwright `javaScriptEnabled:false` |
| D2 | Red lenta | Indicador con texto > 1 s; botón deshabilitado; timeouts en lecturas, no en crear | Navegador + base | F35 F36 F25 F52 F53 | CDP red lenta |
| D3 | Supabase caído o lento | Carta desde caché/respaldo con aviso; escrituras fallan claro sin reintento automático; `57014` mapeado | Servidor + base + navegador | F54 F53 F18 F55 F56 F02 | `supabase stop` + unit |
| D4 | Rate limit alcanzado | Mensaje con espera; carrito intacto; vigilar IP compartida del local | Base + Auth + borde | F57 F34 F41 F02 F58 | integración (existe) + e2e 429 |
| D5 | Navegador antiguo | Política Chrome/Edge/Firefox 111+, Safari 16.4+; carta legible; aviso | Build + navegador | F59 | manual P6 |
| D6 | Impresora sin conexión | Cola de impresión; nada bloquea el pedido; indicador y reimprimir | Base + agente | regla propia | unit cola + manual |
| E1 | Archivo grande / tipo falso / malware | Tamaño y tipo en bucket; firma de bytes en cliente; comprobantes privados; re-codificar imágenes sin EXIF | Storage + navegador + servidor | F28 F29 F30 F60 F61 F12 | integración bucket (parte existe) |
| E2 | Zona horaria Ecuador | Días y cierres en SQL con `America/Guayaquil`; sin DST; zona por negocio en multi-tenant | Base | F19 F20 F45 | unit + integración `daily_points` |
| E3 | Coma / punto | Mostrar por idioma; aceptar ambas al escribir; cédula y teléfono como texto numérico | Navegador + base | Node ICU F62 | unit `parseDecimal` + e2e |
| E4 | Textos largos y emojis | Longitud en SQL (caracteres); NFC una vez; sin control chars ni bidi; `maxLength` ≤ límite SQL | Base + navegador | F63 F64 F65 F12 | integración + unit constante única |
| E5 | Cambio de idioma a mitad del pedido | Carrito y paso intactos; nombres por id; errores por código; cocina en español | Navegador + base | repo docs/20 | e2e + T7 (existe) |
| F1 | Mensaje que filtra detalles | Mapeo por código; `digest` como referencia; `P0001` redactado | Navegador + servidor + base | F11 F03 F18 | unit + prueba de repo + e2e 500 |
| F2 | Páginas de error y carga accesibles | `role="status"`, título, `<h1>`, foco, errores en texto, reduced-motion | Navegador | F25 F33 F27 F26 F03 F04 | axe + Lighthouse |

---

## 4. Brechas detectadas en el repo (para la hoja de ruta)

Ordenadas por riesgo. Las fases son sugerencias para encajar en `docs/21`.

| # | Brecha | Caso | Fase sugerida |
| --- | --- | --- | --- |
| 1 | Sin clave de idempotencia en `create_order`, comprobante y futuros cobros | C1 | H13a/H13b (flujo en piezas) + migración |
| 2 | Sin `expected_total`: un cambio de precio se cobra sin aviso | C3 | H13a + migración |
| 3 | Id malformado en `/pedido/[id]` → error genérico en vez de 404; sin `metadata` en `not-found.tsx` | A3, A1, F2 | H13a |
| 4 | Cliente logueado en `/admin` → redirección silenciosa a `/`; no se registra | A2 | G01 (bitácora) |
| 5 | Sin tiempo de espera en el cliente ni mapeo de `57014`; respaldo de carta sin aviso y sin caché ISR | D2, D3 | H13a + H31b |
| 6 | Tipo de archivo solo declarado; comprobantes en bucket público | E1 | H14 (comprobantes privados) |
| 7 | Sin `normalize(NFC)` ni rechazo de caracteres de control/bidi | E4 | migración pequeña en H13a |
| 8 | Sin `<noscript>`; sin aviso de navegador antiguo ni de cookies bloqueadas | D1, D5, B5 | H33 |
| 9 | Falta `user_banned` en `lib/errors.ts` y botón «reenviar confirmación» | B2 | H07/H09 |
| 10 | `Suspense` público sin `role="status"`; foco en páginas de error | F2 | H33 |
| 11 | Regla «último admin» y cierre de sesiones al cambiar rol | B3, B4 | G03/G04 |
| 12 | Cierre de caja con `FOR UPDATE` + índice único parcial | C4 | G05 |
| 13 | Límite por IP vs. Wi-Fi del local (medir) | D4 | H07 (parámetro configurable) |
| 14 | Zona horaria por negocio y `pg_cron` en UTC | E2 | H08, H37a |
| 15 | Nota: la guía SSR de Supabase hoy recomienda `getClaims()` en el proxy y no fiarse de `getSession()`; el repo usa `getUser()` (válido, valida contra Auth); revisar al subir `@supabase/ssr` | B1 | H06 siguiente |

---

## 5. Relación con ISO/IEC 27002:2022 (solo números y títulos; PROBABLE)

No leí el texto de la norma en esta sesión; los títulos coinciden en dos fuentes
secundarias serias `[F45]` `[F46]`. La nota de ISO del mismo paquete debe
confirmarlos contra iso.org. *Verificación 2026-10-09:* los 13 números y títulos
usados abajo coinciden con las tablas de ISMS.online, DataGuard y CertPro (tres
fuentes independientes, cotejadas para la nota `iso-27001-27002.md`); iso.org
sigue sin leerse (403), así que se mantienen PROBABLE.

| Control | Título | Casos que lo tocan |
| --- | --- | --- |
| 5.15 / 5.18 / 8.3 | Access control · Access rights · Information access restriction | A2, A3, B3 |
| 8.2 | Privileged access rights | B4 |
| 8.5 | Secure authentication | B1, B2 |
| 8.6 | Capacity management | D4 |
| 8.7 | Protection against malware | E1 |
| 8.14 | Redundancy of information processing facilities | D3, D6 |
| 8.15 / 8.16 | Logging · Monitoring activities | F1, A2, D3 |
| 8.17 | Clock synchronization | E2 |
| 8.26 / 8.28 / 8.29 | Application security requirements · Secure coding · Security testing in development and acceptance | todos (este catálogo es el insumo de requisitos y pruebas) |
| 5.24 / 5.26 | Incident management planning · Response to incidents | D3 (Supabase caído), E1 (malware) |

---

## 6. Puntos DUDOSOS (pendientes de verificar o decidir)

1. **Supabase Storage no inspecciona el contenido de los archivos** (solo el tipo
   declarado o la extensión) y **no escanea malware**: es ausencia en la
   documentación leída, no una afirmación oficial.
2. **Supabase Auth no bloquea cuentas por intentos fallidos**: la guía de
   contraseñas no lo menciona; solo hay límites por IP.
3. **`email_not_confirmed` se devuelve antes o después de validar la
   contraseña** (revela existencia de la cuenta o no).
4. **`auth.admin.signOut(userId, 'global')`** para cerrar sesiones al cambiar el
   rol: no lo verifiqué en la referencia.
5. **Custom claims en el JWT se quedan viejos hasta el refresco**: inferencia de
   la guía RBAC, no afirmación literal.
6. **`pg_cron` programa en UTC en Supabase**: sigue sin fuente (la página de Supabase
   Cron no indica zona horaria). ~~Galápagos = `Pacific/Galapagos` UTC-6~~ resuelto el
   2026-10-09: CONFIRMADO en `[F19]`.
7. **Límite de 10 pedidos/min por IP vs. Wi-Fi compartido del local**: hace
   falta medir tráfico real.
8. **Quitar PDF de los comprobantes**: decisión del dueño.
9. **Regla «último admin no se degrada»** e **impresora de comandas con cola**:
   diseño propio sin fuente externa.
10. **Cuota de navegadores antiguos en Quito** y **herramienta para probarlos**.
11. **Rechazo de caracteres bidireccionales** como buena práctica: no cité fuente.
12. **Títulos de controles ISO/IEC 27002:2022**: dos fuentes secundarias, sin
    iso.org.
13. **JSON siempre con punto decimal (RFC 8259)**: no consultado.
14. **El selector de idioma no funciona sin JS** y **`OrderFlow` pinta el `name`
    guardado en el carrito**: no revisado línea por línea.

---

## Fuentes

Todas consultadas el **2026-10-09**. «Primaria» = documentación oficial del
fabricante, norma o autor de la guía; «secundaria» = resumen de terceros.

| Id | Fuente | Tipo | URL |
| --- | --- | --- | --- |
| F01 | Google Search Console Help, «404 (Page Not Found) errors» (soft 404; redirigir a la portada es problemático) | Primaria | https://support.google.com/webmasters/answer/2445990 |
| F02 | Google Search Central, «How HTTP status codes, and network and DNS errors affect Google Search» | Primaria | https://developers.google.com/search/docs/crawling-indexing/http-network-errors |
| F03 | Next.js 16.4 docs, `error.js` (digest, mensaje genérico en producción, `global-error`) | Primaria | https://nextjs.org/docs/app/api-reference/file-conventions/error |
| F04 | Next.js 16.4 docs, `not-found.js` (404 antes del streaming, `noindex`, `metadata`, URLs no reconocidas) | Primaria | https://nextjs.org/docs/app/api-reference/file-conventions/not-found |
| F05 | RFC 9110 «HTTP Semantics», §15.5.4 (403), §15.5.5 (404), §15.5.11 (410) | Primaria | https://www.rfc-editor.org/rfc/rfc9110.html |
| F06 | Next.js 16.4 docs, `loading.js` → «Status codes» (200 al empezar el streaming, `noindex`, comprobar antes de transmitir) | Primaria | https://nextjs.org/docs/app/api-reference/file-conventions/loading |
| F07 | Next.js 16.4 docs, `forbidden()` (experimental, `authInterrupts`, no recomendado en producción) | Primaria | https://nextjs.org/docs/app/api-reference/functions/forbidden |
| F08 | OWASP Top 10:2021, A01 Broken Access Control | Primaria | https://top10.owasp.org/2021/A01_2021-Broken_Access_Control |
| F09 | OWASP Authorization Cheat Sheet | Primaria | https://cheatsheetseries.owasp.org/cheatsheets/Authorization_Cheat_Sheet.html |
| F09b | OWASP Insecure Direct Object Reference Prevention Cheat Sheet | Primaria | https://cheatsheetseries.owasp.org/cheatsheets/Insecure_Direct_Object_Reference_Prevention_Cheat_Sheet.html |
| F10 | OWASP Unvalidated Redirects and Forwards Cheat Sheet | Primaria | https://cheatsheetseries.owasp.org/cheatsheets/Unvalidated_Redirects_and_Forwards_Cheat_Sheet.html |
| F11 | OWASP Error Handling Cheat Sheet | Primaria | https://cheatsheetseries.owasp.org/cheatsheets/Error_Handling_Cheat_Sheet.html |
| F12 | OWASP Input Validation Cheat Sheet | Primaria | https://cheatsheetseries.owasp.org/cheatsheets/Input_Validation_Cheat_Sheet.html |
| F13 | Supabase docs, Row Level Security (filas filtradas sin error, `42501`, policy en cada acceso) | Primaria | https://supabase.com/docs/guides/database/postgres/row-level-security |
| F14 | Stripe API docs, «Idempotent requests» | Primaria | https://docs.stripe.com/api/idempotent_requests |
| F15 | IETF, draft-ietf-httpapi-idempotency-key-header-07 (borrador expirado) | Primaria | https://www.ietf.org/archive/id/draft-ietf-httpapi-idempotency-key-header-07.html |
| F16 | PostgreSQL docs, «Explicit Locking» (`FOR UPDATE`, deadlocks, orden consistente, advisory locks) | Primaria | https://www.postgresql.org/docs/current/explicit-locking.html |
| F17 | PostgreSQL docs, `INSERT … ON CONFLICT` (atomicidad, índices únicos parciales) | Primaria | https://www.postgresql.org/docs/current/sql-insert.html |
| F18 | PostgreSQL docs, Appendix A «Error Codes» (`22P02`, `23505`, `42501`, `57014`, `40P01`, `P0001`) | Primaria | https://www.postgresql.org/docs/current/errcodes-appendix.html |
| F19 | IANA tz database, archivo `southamerica` (zona `America/Guayaquil`, regla `Ecuador` 1992–1993) | Primaria | https://data.iana.org/time-zones/tzdb/southamerica |
| F20 | PostgreSQL docs, «Date/Time Types» §8.5.3 Time Zones | Primaria | https://www.postgresql.org/docs/current/datatype-datetime.html |
| F21 | PostgreSQL docs, «UUID Type» (formas de entrada aceptadas) | Primaria | https://www.postgresql.org/docs/current/datatype-uuid.html |
| F22 | W3C, Understanding WCAG 2.2 SC 2.2.1 Timing Adjustable | Primaria | https://www.w3.org/WAI/WCAG22/Understanding/timing-adjustable.html |
| F23 | W3C, Understanding WCAG 2.2 SC 3.3.4 Error Prevention (Legal, Financial, Data) | Primaria | https://www.w3.org/WAI/WCAG22/Understanding/error-prevention-legal-financial-data.html |
| F24 | W3C, Understanding WCAG 2.2 SC 2.2.5 Re-authenticating | Primaria | https://www.w3.org/WAI/WCAG22/Understanding/re-authenticating.html |
| F25 | W3C, Understanding WCAG 2.2 SC 4.1.3 Status Messages | Primaria | https://www.w3.org/WAI/WCAG22/Understanding/status-messages.html |
| F26 | Nielsen Norman Group, «Error-Message Guidelines» (2023) | Primaria (guía) | https://www.nngroup.com/articles/error-message-guidelines/ |
| F27 | W3C, Understanding WCAG 2.2 SC 2.4.2 Page Titled | Primaria | https://www.w3.org/WAI/WCAG22/Understanding/page-titled.html |
| F28 | Supabase docs, Storage «File limits» (50 MB en Free; límite por bucket) | Primaria | https://supabase.com/docs/guides/storage/uploads/file-limits |
| F29 | Supabase docs, Storage «Creating buckets» (`allowedMimeTypes`, `fileSizeLimit`, rechazo) | Primaria | https://supabase.com/docs/guides/storage/buckets/creating-buckets |
| F30 | Supabase docs, Storage «Standard uploads» (tipo por extensión o `contentType`, 400 Asset Already Exists) | Primaria | https://supabase.com/docs/guides/storage/uploads/standard-uploads |
| F31 | Supabase docs, Auth «Sessions» (1 h, refresh tokens de un uso, 10 s de gracia, time-box en Pro) | Primaria | https://supabase.com/docs/guides/auth/sessions |
| F32 | Supabase docs, «Setting up Server-Side Auth for Next.js» (cookies, proxy refresca, no fiarse de `getSession`) | Primaria | https://supabase.com/docs/guides/auth/server-side/nextjs |
| F33 | W3C, Understanding WCAG 2.2 SC 3.3.1 Error Identification | Primaria | https://www.w3.org/WAI/WCAG22/Understanding/error-identification.html |
| F34 | Supabase docs, Auth «Error codes» (`email_not_confirmed`, `user_banned`, `over_request_rate_limit`, 429) | Primaria | https://supabase.com/docs/guides/auth/debugging/error-codes |
| F35 | Nielsen Norman Group, «Response Times: The 3 Important Limits» | Primaria (guía) | https://www.nngroup.com/articles/response-times-3-important-limits/ |
| F36 | Nielsen Norman Group, «Progress Indicators Make a Slow System Less Insufferable» (2014) | Primaria (guía) | https://www.nngroup.com/articles/progress-indicators/ |
| F37 | Nielsen Norman Group, «Improving the Dreaded 404 Error Message» (1998) | Primaria (guía) | https://www.nngroup.com/articles/improving-dreaded-404-error-message/ |
| F38 | OWASP Authentication Cheat Sheet (mensajes genéricos, bloqueo por cuenta, DoS) | Primaria | https://cheatsheetseries.owasp.org/cheatsheets/Authentication_Cheat_Sheet.html |
| F39 | OWASP Session Management Cheat Sheet (timeouts, renovar sesión al cambiar privilegios) | Primaria | https://cheatsheetseries.owasp.org/cheatsheets/Session_Management_Cheat_Sheet.html |
| F40 | Supabase JS reference, `auth.admin.updateUserById` (`ban_duration`, solo servidor) | Primaria | https://supabase.com/docs/reference/javascript/auth-admin-updateuserbyid |
| F41 | Supabase docs, Auth «Rate limits» (2 correos/h, 30/5 min por IP, 150/5 min en `/token`, 429) | Primaria | https://supabase.com/docs/guides/auth/rate-limits |
| F42 | Supabase docs, Auth «Password security» (longitud mínima, HIBP en Pro; sin bloqueo de cuenta documentado) | Primaria | https://supabase.com/docs/guides/auth/password-security |
| F43 | Supabase docs, Realtime «Postgres Changes» (autoriza cada evento por suscriptor; DELETE sin RLS) | Primaria | https://supabase.com/docs/guides/realtime/postgres-changes |
| F44 | Supabase docs, «Custom Claims & RBAC» (claim fijado al emitir el token) | Primaria | https://supabase.com/docs/guides/database/postgres/custom-claims-and-role-based-access-control-rbac |
| F45 | isms.online, lista de controles ISO/IEC 27002:2022 (títulos) | Secundaria | https://www.isms.online/iso-27002/ |
| F46 | DataGuard, ISO 27001:2022 Annex A (títulos) | Secundaria | https://www.dataguard.com/iso-27001/annex-a/ |
| F47 | MDN, `Navigator.cookieEnabled` | Secundaria seria | https://developer.mozilla.org/en-US/docs/Web/API/Navigator/cookieEnabled |
| F48 | Supabase JS reference, «Initializing» (`global.fetch`; sin timeout ni retry integrados) | Primaria | https://supabase.com/docs/reference/javascript/initializing |
| F49 | Next.js 16.4 docs, «Server and Client Components» (HTML no interactivo primero, hidratación) | Primaria | https://nextjs.org/docs/app/getting-started/server-and-client-components |
| F50 | Google Search Central, «JavaScript SEO basics» (cola de renderizado, SSR, soft 404 en SPA) | Primaria | https://developers.google.com/search/docs/crawling-indexing/javascript/javascript-seo-basics |
| F51 | MDN, `<noscript>` | Secundaria seria | https://developer.mozilla.org/en-US/docs/Web/HTML/Reference/Elements/noscript |
| F52 | web.dev (Google), «Offline UX design guidelines» | Primaria (guía) | https://web.dev/articles/offline-ux-design-guidelines |
| F53 | Supabase docs, «Timeouts» (3 s anon, 8 s authenticated, por función, 60 s máximo API) | Primaria | https://supabase.com/docs/guides/database/postgres/timeouts |
| F54 | Next.js 16.4 docs, «Incremental Static Regeneration» (si falla la revalidación se sirve lo último bueno) | Primaria | https://nextjs.org/docs/app/guides/incremental-static-regeneration |
| F55 | Vercel docs, «Configuring Maximum Duration» (300 s por defecto; Hobby máximo 300 s) | Primaria | https://vercel.com/docs/functions/configuring-functions/duration |
| F56 | Vercel docs, error `FUNCTION_INVOCATION_TIMEOUT` (504) | Primaria | https://vercel.com/docs/errors/FUNCTION_INVOCATION_TIMEOUT |
| F57 | RFC 6585, §4 «429 Too Many Requests» | Primaria | https://www.rfc-editor.org/rfc/rfc6585 |
| F58 | Vercel docs, «WAF Rate Limiting» (todos los planes; límites por plan) | Primaria | https://vercel.com/docs/vercel-firewall/vercel-waf/rate-limiting |
| F59 | Next.js 16.4 docs, «Supported Browsers» (Chrome/Edge/Firefox 111+, Safari 16.4+; polyfills) | Primaria | https://nextjs.org/docs/architecture/supported-browsers |
| F60 | GitHub, discusión supabase #34982 (tipo guardado = cabecera `Content-Type` del cliente) | Secundaria (hilo de usuarios) | https://github.com/orgs/supabase/discussions/34982 |
| F61 | OWASP File Upload Cheat Sheet | Primaria | https://cheatsheetseries.owasp.org/cheatsheets/File_Upload_Cheat_Sheet.html |
| F62 | MDN, `<input type="number">` (caracteres aceptados, `inputmode`/`pattern` para códigos) | Secundaria seria | https://developer.mozilla.org/en-US/docs/Web/HTML/Reference/Elements/input/number |
| F63 | PostgreSQL docs, «String Functions» (`char_length`, `octet_length`, `normalize`) | Primaria | https://www.postgresql.org/docs/current/functions-string.html |
| F64 | MDN, atributo `maxlength` (unidades de código UTF-16; solo valida entrada del usuario) | Secundaria seria | https://developer.mozilla.org/en-US/docs/Web/HTML/Reference/Attributes/maxlength |
| F65 | WHATWG Infra Standard, §4.7 Strings («length» = unidades de código) | Primaria | https://infra.spec.whatwg.org/ |
| — | Repositorio `Ojo-Del-Amo` (rama `main`, 2026-10-09): `CLAUDE.md`, `docs/00`, `docs/03`, `docs/06`, `docs/10`, `docs/20`, `docs/21`, `docs/25`, `docs/investigacion/gerencia/*`, `proxy.ts`, `lib/supabase/middleware.ts`, `lib/safe-redirect.ts`, `lib/errors.ts`, `lib/log.ts`, `lib/utils.ts`, `lib/cart-store.ts`, `lib/menu-loader.ts`, `app/not-found.tsx`, `app/error.tsx`, `app/global-error.tsx`, `app/admin/(panel)/loading.tsx`, `app/admin/(panel)/layout.tsx`, `app/(public)/pedido/[id]/page.tsx`, `components/public/CheckoutSheet.tsx`, `components/public/OrderTracker.tsx`, `components/RealtimeOrders.tsx`, `supabase/config.toml`, `supabase/migrations/*`, `messages/es.json`, `tests/unit/utils.test.ts` | Primaria (código) | — |
| — | Comprobación local: Node v22.19.0 (ICU 77.1, CLDR 47.0): `Intl.NumberFormat('es-EC')` → `1.234,5` / `$1.234,50`; `en-US` → `1,234.5` | Primaria (empírica) | — |

---

## Verificación (2026-10-09)

Revisión adversarial hecha por un segundo agente el mismo día: se abrieron las fuentes primarias citadas (Google, RFC, Next.js, Supabase, Vercel, Postgres, IANA, W3C, Stripe, IETF, MDN, OWASP) y se leyeron los archivos del repositorio que la nota cita.

**Qué se revisó.** (1) 31 afirmaciones con URL. (2) 26 afirmaciones sobre el repositorio: `app/not-found.tsx` (sin `metadata`, enlaces a `/` y `/menu`), `app/error.tsx`, `app/global-error.tsx` (`lang="es"` y párrafo `lang="en"`), `app/admin/(panel)/loading.tsx` (`role="status"` + `sr-only`), `app/(public)/pedido/[id]/page.tsx` (sin validar el uuid, `Suspense` con spinner sin `role`), `OrderTracker.tsx` (`not_found` vs `error` → `fetch_error`), `lib/errors.ts` (`PGRST301`, 401, «jwt»/«expired» → `session_expired`; 429 → `rate_limited`; sin `user_banned` ni `57014`; `P0001` pasa tal cual), `lib/safe-redirect.ts`, `lib/supabase/middleware.ts` (cliente no admin → `/`; sin sesión → `/admin/login`), `supabase/config.toml` (`jwt_expiry = 3600`, `enable_confirmations = false`), `track_orders` (20 ids, 60/min), `delete_my_account` (`forbidden`, «La cuenta de administrador no se elimina desde aquí.», migración `20261009160000`), buckets (5 MB y 2 MB, policy de ruta), `daily_points` con `at time zone 'America/Guayaquil'`, `lib/utils.ts` (`EC_TZ`, `toEcuadorDateKey`), `tests/unit/utils.test.ts` («12,50»), `lib/menu-loader.ts` → `FALLBACK_MENU` con ids `local-…`, `is_admin()` leyendo `profiles.role`, `order_events.order_id` sin FK, publicación Realtime de `orders` y `order_items`, login con `invalid_credentials` y `email_not_confirmed`, sin `<noscript>`, sin `normalize(` en migraciones, `docs/03` (20 vs 10, 1.15 s), `docs/investigacion/gerencia/sucursales-y-caja.md` (`for update`), `verificar-esquema.mjs` (11.º intento `rate_limited`; 20 vs 10): **todo cierto**. (3) Comprobación empírica repetida: Node v22.19.0 (ICU 77.1, CLDR 47.0) → `1.234,5`, `$1.234,50`, `1,234.5`. (4) Datos personales o secretos: ninguno.

| Dónde | Antes | Después |
|---|---|---|
| §E2 y §6 DUDOSO 6 | «Galápagos = `Pacific/Galapagos` UTC-6: PROBABLE (no lo cité)» | **CONFIRMADO** en `[F19]`: `Zone Pacific/Galapagos … -6:00 Ecuador %z` desde 1986 |
| §6 DUDOSO 6 | «`pg_cron` programa en UTC» | Sigue DUDOSO; se anota que la página de Supabase Cron no indica zona horaria |
| §5 | «títulos coinciden en dos fuentes secundarias» | Se añade que los 13 títulos usados coinciden además con las tablas de ISMS.online, DataGuard y CertPro (cotejo de la nota ISO); siguen PROBABLE por falta de iso.org |

**Confirmado sin cambios (muestra).** Google: «redirecting users to another page, such as the homepage, instead of returning a 404» es un soft 404; el contenido de los 4xx se ignora; 429 se trata como sobrecarga y 5xx/429 bajan el rastreo, con retirada del índice si persisten. RFC 9110 §15.5.4: «MAY … respond with a status code of 404» para ocultar un recurso prohibido. Next.js: `not-found` devuelve 404 antes del streaming y 200 + `noindex` después, acepta `metadata`, el raíz atiende toda URL no reconocida; `forbidden()` «experimental … not recommended for production» con `authInterrupts`; navegadores Chrome/Edge/Firefox 111+ y Safari 16.4+, polyfills `fetch`/`URL`/`Object.assign`, `instrumentation-client`. Supabase: `statement_timeout` 3 s `anon` / 8 s `authenticated`, 60 s máximo, `set statement_timeout` por función; códigos `email_not_confirmed`, `user_banned`, `over_request_rate_limit`, `over_email_send_rate_limit`, 429; límites de Auth (2 correos/h, 30/5 min, 150/5 min, 60 s por usuario); sesiones 1 h, refresh de un uso con 10 s, time-box/inactividad solo Pro; SSR con cookies `sb-<ref>-auth-token` y proxy que refresca; RLS: fila invisible = cero filas sin error, `42501` por grant o `with check`; Realtime autoriza cada evento por suscriptor y DELETE no pasa por RLS; Storage 50 MB en Free, tipo por extensión o `contentType`, `400 Asset Already Exists`; `?download`; `createSignedUrl` con `download: true`. Vercel: funciones 300 s por defecto y máximo en Hobby; WAF Rate Limiting en todos los planes (Hobby 1 regla, 10 s–10 min, 1 M incluidas, 429 por defecto). Stripe: «safely repeat the request without risk of creating a second object», V4 UUID, 255 caracteres, 24 h, error si cambian los parámetros. IETF draft-07: expira el 18-abr-2026 (ya expirado), «MUST be unique and MUST NOT be reused with another request with a different request payload», «SHOULD respond with the result of the previously completed operation», 422, 409, UUID recomendado. IANA: `Rule Ecuador 1992 only - Nov 28` / `1993 only - Feb 5`, «the experiment was not repeated». Postgres: formas alternativas de uuid (mayúsculas, llaves, sin guiones, guion tras cualquier grupo de cuatro). WCAG: 2.2.1 nivel A con aviso, ≥ 20 s y ≥ 10 extensiones; 2.2.5 nivel AAA. MDN: `maxlength` en unidades de código UTF-16 y solo valida lo que cambia el usuario.

**Sigue DUDOSO.** 1 (Storage no inspecciona bytes ni escanea malware: ausencia en la documentación), 2 (sin bloqueo de cuenta por intentos: ausencia), 3 (`email_not_confirmed` antes o después de la contraseña), 4 (`auth.admin.signOut` global), 5 (custom claims hasta el refresco: la guía RBAC no lo dice), 6 (solo `pg_cron` en UTC), 7, 8, 9, 10, 11, 12 (títulos 27002 sin iso.org), 13 (RFC 8259), 14.
