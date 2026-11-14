# OWASP y líneas base técnicas para El Ojo del Amo (Next.js 16 + Supabase + Vercel)

> **Nota de investigación** (asistente de IA, verificada contra fuentes primarias el 2026-10-09). No es asesoría legal. ISO cobra por sus textos: aquí solo van números y títulos de los controles y explicaciones propias. Resumen y diseño en `docs/27` y `docs/30`.

> **Nota de investigación** (asistente de IA, 2026-10-09). Alineación honesta con OWASP y con
> las guías oficiales de cada proveedor; **no** es una certificación ni una auditoría externa.
> Todas las fuentes se consultaron el **2026-10-09**. Los números `[Fn]` remiten a la sección
> «Fuentes», donde está la URL de cada una. Los `[Rn]` son archivos del propio repositorio.

**Leyenda.**
CONFIRMADO = lo leí en la fuente primaria (owasp.org / github.com/OWASP, supabase.com/docs,
vercel.com/docs, nextjs.org/docs, docs.github.com o el repositorio oficial de la herramienta).
PROBABLE = fuente secundaria seria, o la fuente primaria lo dice de forma indirecta.
DUDOSO = no encontré fuente, las fuentes chocan o es mi interpretación. Se listan al final.

Estado en el repo: ✅ ya está · 🟡 a medias · ⬜ falta · ❓ hay que comprobarlo.

---

## 0. Lo esencial en 12 líneas

1. **OWASP ASVS está en la versión 5.0.0 (mayo de 2025)**: 17 capítulos (V1–V17), unas 350
   exigencias, tres niveles acumulativos L1 (~20 %), L2 (~50 %), L3 (~30 %). CONFIRMADO [F2][F3].
2. Para este sistema (dinero, datos personales, datos de salud por alergias) el nivel razonable es
   **L2 como meta y L1 como piso verificable hoy**. Así lo recomienda el propio ASVS para «la mayoría
   de las aplicaciones» [F3]. Se cita cada exigencia como `v5.0.0-x.y.z` [F3].
3. **OWASP Top 10:2025 ya es final** (no RC) [F23]: A01 Broken Access Control, A02 Security
   Misconfiguration, A03 Software Supply Chain Failures (nueva), A04 Cryptographic Failures,
   A05 Injection, A06 Insecure Design, A07 Authentication Failures, A08 Software or Data Integrity
   Failures, A09 Security Logging & Alerting Failures, A10 Mishandling of Exceptional Conditions
   (nueva). SSRF se absorbió en A01. CONFIRMADO [F20][F21].
4. El repo ya cubre bien A01, A05 y buena parte de A07: RLS en todo, precios y estados en Postgres,
   rate limiting en SQL, cabeceras, redirección segura, escaneo de secretos y auditoría de
   dependencias en CI [R5][R7][R8].
5. Lo que más pesa por cerrar: **MFA del admin** (ASVS 6.3.3 L2, H09), **CSP sin `unsafe-inline`**
   (3.4.3 L2, H32), **bucket de comprobantes privado con URL firmada** (Supabase lo recomienda para
   archivos sensibles [F36]), **cambiar a las claves `sb_publishable_`/`sb_secret_`** antes de fin de
   2026 [F46] y **registro de eventos de seguridad fuera de la app** (16.4.3 L2).
6. Hallazgos nuevos de esta revisión: `client_ip()` toma el **primer** valor de `x-forwarded-for`,
   que el cliente puede falsificar (ASVS 15.3.4 L2) ❓; `track_orders` usa el UUID del pedido como
   «llave» del enlace y ASVS 11.5.1 L2 dice que un UUID no cuenta como token (riesgo bajo, pero se
   documenta); el cambio de contraseña no pide la contraseña actual (6.2.3 L1) ❓.
7. **Supabase**: TOTP «MFA básico» incluido en todos los planes; protección de contraseñas filtradas,
   límites de sesión (tiempo máximo, inactividad), copias diarias y retención de logs de 7 días
   requieren **Pro**; en Free no hay copias y el proyecto se pausa tras 1 semana sin uso. CONFIRMADO [F51].
8. **Vercel**: DDoS, WAF (3 reglas, 1 de rate limit), Attack Mode y protección de previews con
   «Vercel Authentication» son gratis en todos los planes; el ruleset OWASP del WAF es solo Enterprise;
   **el plan Hobby prohíbe uso comercial**: vender el sistema exige Pro. CONFIRMADO [F61][F62][F63][F74].
9. **Next.js 16** (21-oct-2025): `proxy.ts` reemplaza a `middleware.ts` y corre en Node; las Server
   Actions se llaman por POST a la ruta donde se usan y **deben re-verificar sesión y permiso por dentro**
   [F80][F82]. Con nonces, todas las páginas pasan a renderizado dinámico [F81].
10. En CI, para un **repo privado** CodeQL, dependency review y secret scanning de GitHub **no son
    gratis** (piden GitHub Code Security / Secret Protection en plan Team o Enterprise) [F91][F92][F93][F95].
    Lo que sí es gratis y suma: Dependabot (alertas y actualizaciones), **Semgrep CE**, **secretlint**
    o **gitleaks**, **ZAP baseline**, **Lighthouse CI** y fijar las actions por SHA [F94][F96]–[F106].
11. Lista de verificación por PR en la sección 4 (26 puntos, cada uno con su ID de ASVS).
12. Los puntos DUDOSOS están en la sección 6; ninguno bloquea empezar.

---

## 1. OWASP ASVS 5.0

### 1.1 Versión, estructura y niveles

| Dato | Valor | Estado |
| --- | --- | --- |
| Versión vigente | **5.0.0**, «Version 5.0.0, May 2025», licencia CC BY-SA 4.0 | CONFIRMADO [F1][F2] |
| Tamaño | «approximately 350 requirements across 17 chapters» | CONFIRMADO [F3] |
| Niveles | L1 ≈ 20 % (piso mínimo, defensas de primera capa); L2 ≈ 50 % (lo que «la mayoría» debe cumplir); L3 ≈ 30 % restante (defensa en profundidad, banca). Acumulativos: L2 incluye L1 | CONFIRMADO [F3] |
| Formato de cita | `<capítulo>.<sección>.<requisito>`; se recomienda anteponer la versión: `v5.0.0-6.2.1` | CONFIRMADO [F3] |
| Cambios frente a 4.0.3 | Reorganización completa y nueva numeración (los major pueden renumerar); mapeo bidireccional 4.x ↔ 5.0 | CONFIRMADO [F3]; PROBABLE el detalle del mapeo [F26] |
| Fecha exacta de publicación | 30 de mayo de 2025 en Global AppSec EU (Barcelona) | PROBABLE (fuentes secundarias; el frontispicio solo dice «May 2025») [F2][F26] |

**Capítulos V1–V17** (CONFIRMADO por los archivos del repositorio oficial, rama `5.0/en` [F4]):
V1 Encoding and Sanitization · V2 Validation and Business Logic · V3 Web Frontend Security ·
V4 API and Web Service · V5 File Handling · V6 Authentication · V7 Session Management ·
V8 Authorization · V9 Self-contained Tokens · V10 OAuth and OIDC · V11 Cryptography ·
V12 Secure Communication · V13 Configuration · V14 Data Protection · V15 Secure Coding and
Architecture · V16 Security Logging and Error Handling · V17 WebRTC.

Para este proyecto no aplican V10 (no hay OAuth/OIDC propio: Supabase Auth lo gestiona) ni V17.

### 1.2 Nivel objetivo y cómo defenderlo ante el jurado

- **L1 completo** es alcanzable con lo que ya existe más las correcciones ❓ de abajo.
- **L2** es la meta: ASVS lo describe como el nivel para «la mayoría de las aplicaciones» y pide,
  entre otras cosas, MFA (6.3.3), CSP con nonces o hashes (3.4.3), límites de sesión documentados
  (7.1.1, 7.3.x), clasificación de datos (14.1.1) y logs fuera de la app (16.4.3) [F3][F7][F10][F11][F17][F19].
- ASVS 5.0 exige **decisiones de seguridad documentadas** (requisitos `x.1.x` de cada capítulo). Eso
  ya se hace en `docs/00`, `docs/06` y `docs/09`; conviene una tabla «requisito ASVS → dónde está →
  qué prueba lo verifica» en `docs/23` (matriz de trazabilidad).

### 1.3 Selección de exigencias L1/L2 y su estado en el repo

Paráfrasis propia (el texto oficial está en los archivos `[F5]`–`[F19]`). «Estado» es lo que vi en
el código el 2026-10-09.

#### Autenticación (V6) [F10]

| ID | Nivel | Qué pide (resumen) | Estado | Dónde / qué hacer |
| --- | --- | --- | --- | --- |
| 6.2.1 | L1 | Contraseña de 8+ caracteres (15 recomendados) | 🟡 | Formularios exigen 10 ✅; `supabase/config.toml` ya fija `minimum_password_length = 10` para el Supabase local y la CI ✅ [R15]; lo que falta es el mismo ajuste en el **proyecto alojado** (Authentication → Policies, dashboard), pendiente desde `docs/12` (*precisión 2026-10-09*) |
| 6.2.2 / 6.2.3 | L1 | El usuario puede cambiarla y el cambio exige la **actual** | ❓ | `actualizar-contrasena` llama `updateUser({password})` sin pedir la actual [R14]. Vale para el flujo de recuperación; para un cambio voluntario hay que pedir la actual o reautenticar (ver DUDOSO 1) |
| 6.2.4 / 6.2.12 | L1 / L2 | Rechazar contraseñas comunes (3 000) y filtradas | ⬜ | Supabase «Leaked password protection» (HaveIBeenPwned) **requiere Pro** [F47][F51] |
| 6.2.5 / 6.2.7 / 6.2.8 | L1 | No forzar clases de caracteres; permitir pegar y gestores; verificar tal cual se escribió | ❓ | Revisar que ningún `onPaste` bloquee y que no haya `trim()` sobre la contraseña |
| 6.3.1 | L1 | Anti fuerza bruta y credential stuffing, documentado (6.1.1) | ✅ | Límites de Supabase Auth (30 req/5 min por IP en signup/recover, 150/5 min en token) [F38] + S8 en Postgres [R8]. Falta escribir el **documento** 6.1.1 |
| 6.3.2 | L1 | Sin cuentas por defecto | ✅ | El admin se crea a mano; no hay seed de usuarios |
| 6.3.3 | L2 | MFA | ⬜ | H09: TOTP incluido en todos los planes [F51]; `enroll` → `challenge` → `verify` y policy restrictiva `aal2` [F32][F33] |
| 6.4.1 | L1 | Secretos iniciales aleatorios, de un solo uso, que no puedan quedarse como contraseña | ⬜ | G04 (cuentas del personal): contraseña temporal + cambio obligatorio al primer ingreso |
| 6.4.2 | L1 | Sin pistas ni preguntas secretas | ✅ | No existen |
| 6.4.3 | L2 | El reset de contraseña no puede saltarse la MFA | 🟡 | El enlace de recuperación crea sesión `aal1`; si las policies del panel exigen `aal2` [F32], los datos siguen protegidos. Probarlo en `verify:schema` cuando exista H09 |
| 6.5.1–6.5.5 | L2 | TOTP de un solo uso, semilla con CSPRNG, 30 s de vida | ✅ (delegado) | Lo implementa Supabase Auth; se documenta como control heredado [F32] |

#### Sesión (V7) [F11]

| ID | Nivel | Qué pide | Estado | Dónde / qué hacer |
| --- | --- | --- | --- | --- |
| 7.2.1 | L1 | Toda sesión se valida en el backend | ✅ | `proxy.ts` usa `auth.getUser()` [R4]. Supabase dice: «Never trust `supabase.auth.getSession()` inside server code» y hoy recomienda `getClaims()` [F49] |
| 7.2.2 / 7.2.3 | L1 | Tokens dinámicos, únicos, 128 bits de entropía | ✅ (delegado) | JWT + refresh token de Supabase; refresh de un solo uso con ventana de reuso de 10 s [F50] |
| 7.2.4 | L1 | Token nuevo en cada autenticación | ✅ (delegado) | Supabase Auth |
| 7.1.1 / 7.3.1 / 7.3.2 | L2 | Documentar y aplicar tiempo de inactividad y vida máxima | ⬜ | JWT de 1 h por defecto [F50]. «Time-box», «Inactivity timeout» y «Single session per user» **requieren Pro** [F50]. En Free: documentar la decisión y mitigar con MFA |
| 7.4.1 | L1 | Tras cerrar sesión el token no sirve más | 🟡 | `signOut` revoca el refresh; el JWT sigue válido hasta 1 h (token autocontenido). ASVS admite mitigaciones; documentarlo y, si se quiere, bajar el JWT a 10–15 min (no menos de 5, dice Supabase [F50]) |
| 7.4.2 | L1 | Al borrar la cuenta mueren sus sesiones | ✅ | `delete_my_account()` borra el usuario de Auth (la suite lo prueba) [R7] |
| 7.4.4 | L2 | «Cerrar sesión» visible en toda página autenticada | ❓ | Revisar panel y «Mi cuenta» |
| 7.5.1 | L2 | Reautenticar antes de cambiar correo, teléfono o MFA | ❓ | Supabase pide confirmar el cambio de correo en ambas direcciones (`double_confirm_changes`) [R15]; la reautenticación para MFA se diseña en H09 |

#### Control de acceso (V8) [F12]

| ID | Nivel | Qué pide | Estado | Dónde / qué hacer |
| --- | --- | --- | --- | --- |
| 8.1.1 | L1 | Reglas de acceso por función y por dato, documentadas | ✅ | `docs/06-auth-y-roles.md` |
| 8.2.1 | L1 | Acceso por función solo con permiso explícito | ✅ | RLS + `is_admin()`; funciones internas con `revoke … from anon, authenticated` [R7][R8 S4] |
| 8.2.2 | L1 | Acceso por objeto (anti IDOR / BOLA) | ✅ | `customer_id = (select auth.uid())` en `orders`/`order_items` [R7]. `track_orders` es el caso aparte (ver 11.5.1) |
| 8.2.3 | L2 | Acceso por campo (anti BOPLA) | ✅ | `guard_profile` impide cambiar `role`/correo [R8 S3]. Para tablas nuevas: `grant update (col1, col2)` por columna además del trigger |
| 8.3.1 | L1 | Decidir en una capa confiable, nunca en el cliente | ✅ | Regla «la seguridad vive en Postgres» [R8] |
| 8.4.1 | L2 | Multi-tenant: nadie toca datos de otro tenant | ⬜ | Bloque 11: `tenant_id` en toda tabla + policy por tenant + prueba cruzada en `verify:schema` |
| 8.4.2 | L3 | Interfaz admin con varias capas | ⬜ | H09 (MFA) + G03 (permisos) acercan; no es meta L2 |

#### Validación y lógica de negocio (V2) [F6]

| ID | Nivel | Qué pide | Estado | Dónde |
| --- | --- | --- | --- | --- |
| 2.2.1 / 2.2.2 | L1 | Validar por lista blanca/rango en capa confiable; la del navegador no cuenta | ✅ | `CHECK` + `create_order` [R8 S6] |
| 2.3.1 | L1 | Los flujos solo avanzan en el orden esperado | ✅ | Precondiciones de estado (Fase 2) |
| 2.3.3 | L2 | Operaciones transaccionales | 🟡 | RPC para compras y recetas ✅; `MenuItemForm` aún hace dos llamadas [R8 B8] |
| 2.3.4 | L2 | Bloqueo de negocio contra doble reserva | ✅ | Prueba de 20 pedidos vs 10 de stock [R8] |
| 2.4.1 | L2 | Anti automatización | 🟡 | Límites por IP/teléfono ✅; falta CAPTCHA en registro/login/reset (hCaptcha o Turnstile, `captchaToken`) [F48] |
| 2.1.3 | L2 | Documentar límites de negocio | 🟡 | Están en `docs/03`; falta una tabla única «límite → constraint → prueba» |

#### Codificación e inyección (V1) [F5]

| ID | Nivel | Qué pide | Estado | Dónde |
| --- | --- | --- | --- | --- |
| 1.2.1 | L1 | Codificar la salida según el contexto | ✅ | React escapa; los dos `dangerouslySetInnerHTML` son un script constante y JSON-LD con `<` escapado [R12] |
| 1.2.2 | L1 | URLs construidas con esquemas seguros | ✅ | `safe-redirect.ts` rechaza `//`, esquemas y control chars [R11] |
| 1.2.4 | L1 | Consultas parametrizadas | ✅ | PostgREST + RPC; regla para PL/pgSQL: nunca `EXECUTE` con concatenación (checklist) |
| 1.3.2 | L1 | Sin `eval` | ✅ | CSP de producción sin `unsafe-eval` [R2] |
| 1.3.6 | L2 | Anti SSRF por lista blanca | ✅ | No hay fetch de URLs del usuario; `remotePatterns` cerrado [R1]. Mantenerlo en H15 (mapas) y H10 |
| 1.5.1 | L1 | Parsers XML sin entidades externas (XXE) | ⬜ | Aplica cuando llegue el XML del SRI (H25): parser con entidades externas apagadas |
| 1.2.10 | L3 | Anti inyección CSV/fórmulas | ⬜ opcional | Exportaciones (finanzas, `export_my_data`): anteponer `'` a celdas que empiecen por `= + - @` |

#### Frontend web (V3) [F7]

| ID | Nivel | Qué pide | Estado | Dónde |
| --- | --- | --- | --- | --- |
| 3.2.1 / 3.4.4 | L1 / L2 | `X-Content-Type-Options: nosniff` | ✅ | [R1]; e2e lo comprueba [R10] |
| 3.3.1 | L1 | Cookies con `Secure` | 🟡 | Cookie de idioma: `secure` solo en producción ✅ [R-app/actions/locale.ts]; cookies `sb-*` de `@supabase/ssr`: comprobar en DevTools (DUDOSO 3) |
| 3.3.2 | L2 | `SameSite` según uso | ✅ | `sameSite: "lax"` en idioma; comprobar `sb-*` |
| 3.3.3 / 3.3.4 | L2 | Prefijo `__Host-` y `HttpOnly` en cookies de sesión | ⬜ (desviación) | `@supabase/ssr` nombra las cookies `sb-<ref>-auth-token` y el cliente del navegador las lee: no puede ser `HttpOnly` ni `__Host-`. **Documentar la desviación** y compensar con CSP estricta (ver DUDOSO 3) |
| 3.4.1 | L1 | HSTS ≥ 1 año (L2: subdominios) | ✅ | `max-age=63072000; includeSubDomains; preload` [R1]. Vercel ya lo manda por defecto en `*.vercel.app`; en dominio propio solo `max-age` [F71] |
| 3.4.2 | L1 | CORS fijo o por lista blanca | ✅ (n/a) | La app no sirve API propia; la API de Supabase usa clave pública + RLS |
| 3.4.3 | L2 | CSP con `object-src 'none'`, `base-uri 'none'` y nonces/hashes | 🟡 | Hoy `base-uri 'self'` y `unsafe-inline` [R2]. H32 pasa a nonces (ver 3.3 Next.js) |
| 3.4.5 | L2 | Referrer-Policy | ✅ | `strict-origin-when-cross-origin` [R1] |
| 3.4.6 | L2 | `frame-ancestors` (no fiarse solo de X-Frame-Options) | ✅ | Ambas [R2] |
| 3.4.8 | L3 | `Cross-Origin-Opener-Policy` | ⬜ barato | Añadir `same-origin` a `securityHeaders` y a la e2e |
| 3.5.1–3.5.3 | L1 | Anti CSRF: tokens o métodos no seguros + validación de origen | ✅ | PostgREST se llama con `Authorization: Bearer` desde JS (no con cookie), así que un sitio ajeno no puede forjar la llamada; la única Server Action (`setLocale`) la protege la comparación Origin/Host de Next [F82] |
| 3.7.2 | L2 | Redirigir solo a dominios de lista blanca | ✅ | `safeInternalPath` solo acepta rutas internas [R11]; la 404 lleva al inicio y a la carta [R-app/not-found.tsx] |

#### API y servicios (V4) [F8]

| ID | Nivel | Qué pide | Estado | Dónde |
| --- | --- | --- | --- | --- |
| 4.1.1 | L1 | `Content-Type` correcto con charset | ✅ | Next lo pone; e2e comprueba sitemap y robots [R10] |
| 4.1.3 | L2 | Cabeceras que pone un intermediario no las puede sobrescribir el cliente | ✅ | Se quitó `x-pathname` en Fase 1 [R4]. Ver también 15.3.4 (IP) |
| 4.4.1 | L1 | WebSocket solo por WSS | ✅ | `connect-src wss://…` [R2] |

#### Archivos (V5) [F9]

| ID | Nivel | Qué pide | Estado | Dónde |
| --- | --- | --- | --- | --- |
| 5.2.1 | L1 | Tamaño máximo | ✅ | 5 MB en el bucket [R8 S6] |
| 5.2.2 | L1 | Extensión **y contenido** coinciden con el tipo esperado | 🟡 | `allowed_mime_types` del bucket valida la cabecera que declara el cliente; no inspecciona bytes (DUDOSO 4). Mitigación: tipos cerrados (jpeg/png/webp/pdf), servir con `Content-Disposition: attachment`, y en H25/H26 validar magic bytes en una capa de servidor |
| 5.3.1 / 5.3.2 | L1 | Lo subido nunca se ejecuta; la ruta la construye el servidor | ✅ | Storage sirve estáticos; patrón de ruta en la policy [R7] |
| 5.1.1 | L2 | Documentar tipos, tamaños y qué pasa con un archivo malicioso | ⬜ | Párrafo en `docs/02` (bucket) |
| 5.4.1 | L2 | Nombre de descarga fijado por el servidor | ⬜ | Usar `?download=<nombre>` (documentado para URL públicas [F37]); para URL firmadas la referencia JS de `createSignedUrl` muestra la opción `download: true` y no confirma el nombre personalizado → PROBABLE (*precisión 2026-10-09*) |
| 5.4.3 | L2 | Antivirus para archivos de origen no confiable | ⬜ (desviación) | Supabase no lo ofrece; documentar: solo el admin abre los comprobantes y se sirven como descarga, no inline |

#### Criptografía (V11) [F14]

| ID | Nivel | Qué pide | Estado | Dónde |
| --- | --- | --- | --- | --- |
| 11.3.2 / 11.3.3 | L1 / L2 | Cifrado aprobado y autenticado (AES-GCM o equivalente) | ✅ (delegado) | Supabase Vault usa AEAD de libsodium con la llave fuera de la base [F34]; disco AES-256 [R8] |
| 11.4.2 | L2 | Contraseñas con hash lento aprobado | ✅ (delegado) | bcrypt con sal en `auth.users` [F47] |
| 11.5.1 | L2 | Valores no adivinables: CSPRNG, ≥128 bits; **un UUID no cuenta** | 🟡 | El enlace de seguimiento usa el `id` del pedido (`gen_random_uuid()`, 122 bits aleatorios) [R7]. Riesgo bajo (60/min por IP, solo lectura de estado), pero es una **desviación documentable**: token de seguimiento aparte, 32 bytes de `gen_random_bytes`, si se quiere L2 estricto |
| 11.1.1 / 11.1.2 | L2 | Política e inventario de llaves | ⬜ | Tabla en `docs/08`: llave publicable, secreta, llave raíz de Vault, firma `.p12` del SRI, secretos de Vercel; quién las ve, cuándo rotan |

#### Comunicación (V12) [F15]

| ID | Nivel | Qué pide | Estado | Dónde |
| --- | --- | --- | --- | --- |
| 12.1.1 / 12.2.1 / 12.2.2 | L1 | Solo TLS 1.2/1.3, certificados públicos, sin volver a HTTP | ✅ (delegado) | Vercel: TLS 1.2 y 1.3, redirección 308 obligatoria, Let's Encrypt, OCSP stapling [F71] |
| 12.3.1 / 12.3.2 | L2 | Conexiones internas (base de datos) cifradas | 🟡 | Las APIs HTTP de Supabase ya exigen TLS; «Enforce SSL» para conexiones directas a Postgres se activa en el panel y reinicia la base [F56] |

#### Configuración (V13) [F16]

| ID | Nivel | Qué pide | Estado | Dónde |
| --- | --- | --- | --- | --- |
| 13.3.1 | L2 | Secretos en un gestor, nunca en código ni artefactos | 🟡 | Vercel: variables tipo **Secret** (solo escritura, cifradas) [F67]; `.p12` en Vault (H25) [R9]; `.env.local` ignorado ✅ |
| 13.3.2 | L2 | Mínimo privilegio sobre secretos | ✅ | `service_role` nunca va al navegador (Supabase devuelve 401 si lo ve [F46]) |
| 13.4.1 | L1 | Sin `.git` desplegado | ✅ (delegado) | Vercel despliega el build, no el repo |
| 13.4.2 | L2 | Sin modo debug en producción | ✅ | `NODE_ENV=production`; `/_src` y `/_logs` protegidos por defecto en Vercel [F75] |
| 13.4.5 | L2 | Sin documentación de API ni endpoints de monitoreo expuestos | ❓ | PostgREST publica un OpenAPI en la raíz de `/rest/v1/` (DUDOSO 5) |
| 13.2.4 / 13.2.5 | L2 | Lista blanca de destinos salientes | ✅ | `connect-src` y `img-src` en CSP, `remotePatterns` [R1][R2] |
| 13.1.4 | L3 | Calendario de rotación | ⬜ | Va con el inventario de 11.1.2 |

#### Protección de datos (V14) [F17]

| ID | Nivel | Qué pide | Estado | Dónde |
| --- | --- | --- | --- | --- |
| 14.1.1 / 14.1.2 | L2 | Clasificar los datos y decir qué protección lleva cada clase | 🟡 | `docs/00 §5` tiene la tabla de cifrado; falta la clasificación (público / interno / personal / sensible-salud / financiero) con retención por clase, que la LOPDP también pide (Art. 12.4, ver `proteccion-de-datos.md`) |
| 14.2.1 | L1 | Nada sensible en la URL | ✅ | Solo ids de pedido; teléfono y cédula van en cuerpo |
| 14.2.3 | L2 | Nada sensible a terceros (trackers) | ✅ hoy / ⬜ Sentry | No hay analítica externa. Al conectar Sentry (DR8): `sendDefaultPii: false` y filtrar antes de enviar |
| 14.3.1 | L1 | Limpiar datos del cliente al cerrar sesión | 🟡 | Carrito e ids de pedidos quedan en `localStorage` por diseño (D5); para el **panel** añadir `Clear-Site-Data: "storage"` al cerrar sesión |
| 14.3.2 | L2 | `Cache-Control: no-store` en respuestas sensibles | PROBABLE ✅ | Las páginas dinámicas de Next se sirven sin caché; comprobar la cabecera de `/admin/*` en la e2e |
| 14.3.3 | L2 | Nada sensible en `localStorage` | ✅ | D5 [R8] |

#### Registro y errores (V16) [F19] — todo el capítulo es L2 salvo 16.5.4 (L3)

| ID | Qué pide | Estado | Dónde |
| --- | --- | --- | --- |
| 16.1.1 | Inventario de qué se registra, dónde, cuánto tiempo | ⬜ | Tabla en `docs/08`: logs de Vercel (1 h Hobby / 1 día Pro) [F68], de Supabase (1 día Free / 7 Pro) [F51], `order_events`, futuro `audit_log` (G01) |
| 16.2.5 | Sin credenciales ni datos personales en logs | ✅ | `lib/log.ts` guarda ámbito, tipo, `digest` y lista blanca [R13] |
| 16.3.1 | Registrar intentos de login (éxito y fallo) | 🟡 | Supabase Auth los registra, pero en Free duran 1 día [F51]. G01 (`audit_log`) cubre acciones del panel |
| 16.3.2 | Registrar fallos de autorización | 🟡 | `order_events` cubre estados; `audit_log` insert-only (G01) para el resto |
| 16.4.2 | Logs a prueba de manipulación | ✅ diseño | `audit_log` sin UPDATE/DELETE para nadie [R9 regla 20] |
| 16.4.3 | Logs en un sistema aparte | ⬜ | Sentry (plan gratuito, DR8) para errores; Log Drains de Supabase y de Vercel cuestan (Pro) [F53][F69] |
| 16.5.1 | Mensajes genéricos al usuario | 🟡 | C6: quedan `toast.error(error.message)` en el panel [R8] |
| 16.5.3 | Fallar cerrado | ✅ | RPC `{ok:false}`; `audit:deps` sale con código 2 si no puede auditar [R6] |
| 16.5.4 | Manejador de último recurso | ✅ | `app/global-error.tsx` y `app/error.tsx` |

#### Dependencias y código defensivo (V15) [F18]

| ID | Nivel | Qué pide | Estado | Dónde |
| --- | --- | --- | --- | --- |
| 15.1.1 | L1 | Plazos documentados para corregir componentes vulnerables | 🟡 | Las excepciones de `audit:deps` llevan fecha [R6]; falta la regla general (p. ej. crítico 7 días, alto 30, medio 90) en `docs/00` |
| 15.2.1 | L1 | Ningún componente fuera de plazo | ✅ | La CI falla con alto/crítico sin excepción vigente [R5] |
| 15.1.2 | L2 | Inventario de terceros (SBOM) de fuentes confiables | 🟡 | `package-lock.json` es el inventario; un SBOM CycloneDX/SPDX se puede generar con npm (PROBABLE: `npm sbom`) |
| 15.2.3 | L2 | Sin código de prueba ni ejemplos en producción | ✅ | `knip` sin hallazgos; `tests/` fuera del build |
| 15.3.1 | L1 | Devolver solo los campos necesarios | ✅ patrón | `.select("role")` en el proxy [R4]; `track_orders` arma el JSON a mano [R7] |
| 15.3.3 | L2 | Anti asignación masiva | ✅ | Trigger `guard_profile`; para tablas nuevas, grants por columna |
| 15.3.4 | L2 | IP real del cliente desde un campo **confiable** | ❓ | `client_ip()` toma el **primer** valor de `x-forwarded-for` y, si no hay, `cf-connecting-ip` / `x-real-ip` [R7]. El primer valor lo puede mandar el propio cliente. Ver DUDOSO 2 |
| 15.3.5 / 15.3.6 | L2 | Tipos estrictos; anti prototype pollution | ✅ | TS strict, sin `any`; `cart-store` sanea lo que lee de `localStorage` |

---

## 2. OWASP Top 10:2025 aplicado al proyecto

**Estado de la edición.** La página oficial la presenta como «OWASP Top 10:2025 Release» y el
proyecto dice «The most current released version is the OWASP Top 10 2025»; el README del
repositorio dice «We have released the OWASP Top10:2025 (Final)». CONFIRMADO [F20][F22][F23].
Fecha: noviembre de 2025 (PROBABLE, fuentes secundarias: 6 de noviembre según una, en Global
AppSec DC según otra) [F24][F25]. El RC estuvo abierto a comentarios hasta el 20-nov-2025 (PROBABLE) [F24].

**Cambios frente a 2021** (CONFIRMADO [F21]): A03 «Software Supply Chain Failures» es nueva y
absorbe «Vulnerable and Outdated Components»; A10 «Mishandling of Exceptional Conditions» es nueva;
SSRF se fusionó en A01; A07 pasa a llamarse «Authentication Failures» y A09 «Security Logging &
Alerting Failures» (énfasis en alertar); A02 sube del 5.º al 2.º puesto.

| # | Categoría 2025 | Cómo aplica aquí | Qué ya hay | Qué falta |
| --- | --- | --- | --- | --- |
| A01 | Broken Access Control (incluye SSRF) | Un cliente lee o cambia pedidos ajenos, se asciende a admin, lista el bucket; la app pide URLs externas | RLS por fila y rol, `guard_profile`, funciones internas revocadas, bucket sin `SELECT` para anon, `remotePatterns` cerrado, `safe-redirect` | Multi-tenant por `tenant_id` (bloque 11); prueba cruzada entre tenants; `audit_log` de fallos de autorización |
| A02 | Security Misconfiguration | CSP laxa, bucket público, claves legadas, previews contra producción, ajustes del panel de Supabase | Cabeceras, `X-Robots-Tag` en `/admin`, previews con `noindex` (Vercel) [F73], Security Advisor disponible | H32 (nonces), bucket privado, migrar a `sb_publishable_`/`sb_secret_` [F46], Enforce SSL, mínimo de contraseña y OTP ≤ 1 h en Supabase [F40], Vercel Authentication en previews [F65] |
| A03 | Software Supply Chain Failures | Dependencia npm envenenada, action de GitHub secuestrada, CLI de Supabase sin fijar | `audit:deps` falla cerrado, CLI fijada 2.120.0, `permissions: contents: read` [R5] | Dependabot, actions fijadas por **SHA** (hoy por tag `@v7`) [F106], `npm ci` ya usa el lockfile ✅, plazos de corrección (15.1.1) |
| A04 | Cryptographic Failures | Cédulas y teléfonos en claro, firma `.p12` mal guardada, cookies sin `Secure` | TLS en todo, bcrypt, disco cifrado, minimización (Fase 4) | Vault para el `.p12` (H25), inventario de llaves, decidir cifrado por columna (`docs/00` lo deja ⬜) |
| A05 | Injection | SQL en PL/pgSQL dinámico, XSS por `dangerouslySetInnerHTML`, XXE en el XML del SRI | PostgREST parametriza; React escapa; JSON-LD escapa `<`; CSP | Regla de PR: nada de `EXECUTE` concatenado; parser XML sin entidades externas (H25); Semgrep en CI |
| A06 | Insecure Design | Reglas de dinero en el navegador, flujos que se pueden saltar, falta de límites | Precios y estados en SQL, precondiciones, tope de pedidos sin pagar, rate limiting | Modelo de amenazas escrito (una página por flujo: pedido, pago, panel, SRI) y tabla de límites (2.1.3) |
| A07 | Authentication Failures | Fuerza bruta, contraseñas filtradas, sin MFA, sesiones eternas | Límites de Auth, mínimo 10 en formularios | MFA (H09), HIBP y límites de sesión (Pro), CAPTCHA, cambio de contraseña con la actual |
| A08 | Software or Data Integrity Failures | Build o deploy manipulado, `localStorage` alterado, datos congelados que cambian | Precios congelados en `order_items`, `cart-store` sanea, Git fork protection en Vercel por defecto [F75] | Actions por SHA; SRI experimental de Next como alternativa a nonces [F81]; firma de commits (opcional) |
| A09 | Security Logging & Alerting Failures | Nadie se entera de un ataque; logs de 1 h/1 día | `order_events`, `lib/log.ts` sin PII | Sentry con alertas (DR8), `audit_log` (G01), alertas del Firewall de Vercel [F60], inventario 16.1.1 |
| A10 | Mishandling of Exceptional Conditions | Fallar abierto cuando la base no responde, mensajes técnicos, excepciones sin manejar | RPC `{ok:false}`, `error.tsx`/`global-error.tsx`, finanzas avisan cuando la base falla (Fase 2) | Cerrar C6 en el panel; prueba e2e de «Supabase caído → la web no promete lo que no puede» |

---

## 3. Líneas base oficiales del stack

### 3.1 Supabase

| Tema | Línea base oficial | Estado en el repo | Fuente |
| --- | --- | --- | --- |
| RLS | RLS en **toda** tabla del esquema expuesto; una policy por comando (nada de `for all`); `update` necesita también `select`; envolver `auth.uid()` en `(select …)` para evaluarlo una vez por sentencia; indicar `to authenticated`; indexar las columnas que usan las policies; vistas con `security_invoker = true` (Postgres 15+) porque si no saltan la RLS | ✅ patrón `(select auth.uid())` y `(select public.is_admin())` [R7]; revisar `to` y vistas cuando lleguen (G01+) | CONFIRMADO [F30] |
| `auth.jwt()` | Para autorizar usar `raw_app_meta_data`, nunca `raw_user_meta_data` (lo edita el usuario); el JWT puede estar desactualizado hasta que se refresca | n/a hoy (rol en `profiles`); aplica a G03 si se usa el hook de claims | CONFIRMADO [F30] |
| Funciones | Preferir `security invoker`; si es `definer`, `set search_path = ''` y nombrar el esquema en cada tabla; las funciones creadas por migración son de `postgres` y **saltan la RLS**; por defecto cualquier rol, incluso `anon`, puede ejecutarlas: revocar de `public` y `anon` y dar solo a quien corresponde | 🟡 `set search_path = public` en vez de `''` [R7]; revocaciones ✅ (S4). El Advisor solo marca el `search_path` **sin fijar** (lint 0011); `public` pasa, `''` es lo recomendado | CONFIRMADO [F31][F45] |
| MFA / AAL2 | Factores TOTP y teléfono; `aal1` = un factor, `aal2` = dos; sin claim `aal` se trata como `aal1`. Para exigirla en datos: policy `as restrictive to authenticated using ((select auth.jwt()->>'aal') = 'aal2')`. API: `mfa.enroll({factorType:'totp'})` → `mfa.challenge({factorId})` → `mfa.verify({factorId, challengeId, code})`; `getAuthenticatorAssuranceLevel()` para saber si falta el segundo paso | ⬜ H09; «MFA básico» incluido en todos los planes; MFA por teléfono es add-on de 75 USD/mes | CONFIRMADO [F32][F33][F51] |
| Vault | Secretos en `vault.secrets` con AEAD (libsodium); la llave raíz vive fuera de la base y la gestiona Supabase por proyecto; `vault.create_secret(secret, name, description)`; la vista `vault.decrypted_secrets` descifra al vuelo y **quien pueda consultarla lee todo**: restringir sus privilegios; al migrar con `pg_dump` a otro proyecto hay que copiar la llave raíz | ⬜ para el `.p12` (H25/H26) | CONFIRMADO [F34] |
| Storage | Buckets privados por defecto; en un bucket **público cualquiera con la URL lee el archivo sin autorización**; listar sí pasa por RLS (lint 0025 avisa de buckets públicos listables); para datos sensibles: bucket privado + `createSignedUrl(ruta, segundos)` desde el servidor, o GET autenticado a `/object/authenticated/…`; una URL firmada sigue válida aunque se roten las llaves de Auth; `?download=<nombre>` fuerza descarga; la `service key` salta toda RLS | 🟡 `payment-receipts` público con ruta restringida («riesgo aceptado temporalmente») [R7]; pasar a privado + URL firmada para el admin, que `docs/00` ya marca 🟡 | CONFIRMADO [F35][F36][F37][F45] |
| Límites de Auth | Correos: 2/h con el proveedor integrado (solo sube con SMTP propio); signup/recover/resend/magiclink/otp/user: 30 por 5 min por IP; otp, confirmación y reset: 1 por 60 s por usuario; `/verify`: 30 por 5 min; `/token`: 150 por 5 min; MFA challenge/verify: 15 por min por IP (no configurable) | ✅ se usan (S8 los cita); SMTP propio pendiente (H04/H07) | CONFIRMADO [F38] |
| Contraseñas | bcrypt con sal; mínimo configurable (no se recomienda < 8) y clases de caracteres opcionales; «Leaked password protection» (HaveIBeenPwned) solo Pro | 🟡 mínimo 10 en formularios; fijarlo en el panel | CONFIRMADO [F47][F51] |
| CAPTCHA | hCaptcha o Cloudflare Turnstile en registro, inicio de sesión y recuperación; el token va en `options: { captchaToken }` | ⬜ | CONFIRMADO [F48] |
| Sesiones | JWT 1 h por defecto (no más de 1 h ni menos de 5 min); refresh de un solo uso con 10 s de reuso; «Time-box», «Inactivity timeout» y «Single session» requieren Pro y se aplican en el siguiente refresh | ⬜ decidir y documentar (7.1.1) | CONFIRMADO [F50] |
| Lado servidor en Next | `@supabase/ssr` guarda la sesión en cookies `sb-<ref>-auth-token`; el `proxy.ts` refresca tokens; «Never trust `supabase.auth.getSession()` inside server code»; usar `getClaims()` (verifica firma; con llaves asimétricas lo hace localmente) | ✅ usa `getUser()` (también verifica en el servidor); valorar `getClaims()` al tocar `lib/supabase/middleware.ts` | CONFIRMADO [F49] |
| Claves de API | `sb_publishable_…` (navegador, limitada por RLS) y `sb_secret_…` (solo backend, salta RLS; si llega desde un navegador Supabase responde 401); las legadas `anon`/`service_role` (JWT `eyJ…`) se deprecarán **a fines de 2026**; crear las nuevas no apaga las viejas | ⬜ el repo usa `NEXT_PUBLIC_SUPABASE_ANON_KEY`; planificar la migración y actualizar `escanear-secretos.mjs` (ya detecta `sb_secret_`) | CONFIRMADO [F46] |
| Copias y PITR | Free: sin copias (usar `supabase db dump` y guardarlas fuera); Pro: diarias, 7 días; Team: 14; PITR add-on ≈ 100 USD/mes por cada 7 días de retención (RPO hasta 2 min; apaga las diarias); **los objetos de Storage no entran en las copias** | ⬜ en Free: script de `db dump` periódico + copia del bucket; documentar RPO/RTO en `docs/08` | CONFIRMADO [F39][F51] |
| Pausa en Free | «Free projects are paused after 1 week of inactivity» | ⚠ relevante para la demo de tesis | CONFIRMADO [F51] |
| Cumplimiento y región | SOC 2 Type 2 (informe para Team/Enterprise, auditoría anual 1-mar → 28-feb); **ISO 27001 certificado** (certificado para Team/Enterprise); HIPAA solo con add-on + BAA (no aplica); DPA para GDPR; regiones: `ca-central-1` (actual) y `sa-east-1` São Paulo entre otras; cambiar de región tras crear no está documentado | Para la LOPDP, la transferencia internacional se trata en `proteccion-de-datos.md`; aquí solo consta dónde está la base | CONFIRMADO [F41][F42][F43][F44][F51] |
| Security Advisor | Lints de seguridad: 0002 auth.users expuesto, 0010 vista `security definer`, 0011 `search_path` sin fijar, 0013 tabla pública sin RLS, 0015 policy que usa `user_metadata`, 0023 columnas sensibles expuestas, 0024 policy siempre verdadera, 0025 bucket público listable, 0028/0029 función `security definer` ejecutable por anon/authenticated… Se corre en Studio, por MCP (`get_advisors`) o CLI (`supabase db advisors`) | ⬜ correrlo contra el Supabase local en la CI (ver 5) | CONFIRMADO lista; PROBABLE que el comando exista en la CLI 2.120.0 fijada [F45] |
| Lista de producción | RLS en todo, Enforce SSL, Network Restrictions (solo conexiones directas a Postgres, no la API), MFA en la cuenta de Supabase y en la organización, varios dueños, confirmación de correo, OTP ≤ 3600 s, SMTP propio, CAPTCHA, revisar Security Advisor | 🟡 varios son ajustes del panel (permiso explícito) | CONFIRMADO [F40][F55][F56] |
| Realtime | Postgres Changes respeta RLS **salvo en DELETE**; cada cambio se autoriza por suscriptor (100 suscriptores = 100 comprobaciones); `replica identity full` para filtrar DELETE | ✅ `orders`/`order_items` publicadas; confirmar que ningún DELETE revele datos y que las policies estén indexadas | CONFIRMADO [F54] |
| Logs y auditoría | Retención: Free 1 día, Pro 7, Team 28, Enterprise 90 (tabla de precios); Log Drains solo Pro+ (60 USD/mes por drain + 0,20 USD/M eventos, en la página de uso [F53b]; la guía [F53] solo da la disponibilidad); pgAudit disponible (clases read/write/function/role/ddl/misc), Supabase no permite configurar `log_parameter` porque podría volcar secretos de Vault | ⬜ inventario 16.1.1 | CONFIRMADO [F51][F52][F53][F53b][F59] |
| Roles y permisos (G03) | Patrón oficial: tablas `user_roles` y `role_permissions`, hook `custom_access_token_hook` que añade el claim `user_role`, función `authorize(permiso)` `security definer` con `search_path=''` usada en policies; grants a `supabase_auth_admin` y revocaciones a anon/authenticated/public | ⬜ `docs/21` ya lo prevé (H38) | CONFIRMADO [F57] |
| Cron | Supabase Cron (pg_cron) programa SQL o funciones; recomienda ≤ 8 trabajos concurrentes y ≤ 10 min por corrida; la disponibilidad en Free no está dicha | ⬜ para `anonymize_old_orders` (DUDOSO 6) | CONFIRMADO limitaciones [F58] |

### 3.2 Vercel

| Tema | Línea base oficial | Estado | Fuente |
| --- | --- | --- | --- |
| TLS y HSTS | HTTPS obligatorio (308, no se puede apagar); TLS 1.2 y 1.3; cifrados con forward secrecy; HSTS automático en `*.vercel.app` (`max-age=63072000; includeSubDomains; preload`); en dominio propio solo `max-age=63072000` y se puede sobrescribir con cabeceras propias | ✅ la app manda su HSTS con `includeSubDomains; preload` [R1] | CONFIRMADO [F71] |
| Cabeceras | Vercel documenta CSP: empezar con `Content-Security-Policy-Report-Only`, evitar `unsafe-inline`/`unsafe-eval`, usar nonces o hashes, no usar `*` | 🟡 H32 | CONFIRMADO [F72] |
| Firewall | DDoS mitigation gratis en todos los planes sin configurar; WAF en todos los planes: Hobby 3 reglas personalizadas y 3 bloqueos de IP, Pro 40/100; **rate limiting en todos los planes** (Hobby: 1 regla, ventana 10 s–10 min, 1 M de peticiones incluidas); **ruleset OWASP solo Enterprise**; Bot Protection y AI Bots rulesets en todos los planes (apagados por defecto); Attack Mode gratis (desafío JS a visitantes, deja pasar bots verificados y cron propios) | ⬜ una regla de rate limit para `/admin/login` y `/registro` y Bot Protection en modo Log → Challenge | CONFIRMADO [F60][F61][F62][F63][F64] |
| Deployment Protection | «Standard Protection» (todo menos producción) con **Vercel Authentication** en todos los planes; Password Protection 20 USD/mes/proyecto en Pro; Trusted IPs solo Enterprise; los previews llevan `X-Robots-Tag: noindex` salvo en dominio propio de rama; Protected Source Maps | ⬜ activar Vercel Authentication en previews: hoy **los previews apuntan a la base de producción** [R9 regla 10], así que un preview abierto al público es producción abierta | CONFIRMADO [F65][F73] |
| Variables de entorno | Cifradas en reposo; tipo **Config** (legible) o **Secret** (solo escritura; valores ≥ 32 caracteres se redactan en los logs de build); por entorno (Production/Preview/Development) y por rama; `NEXT_PUBLIC_` se incrusta en el navegador; política opcional «Separate Production Secret Values» | 🟡 revisar que las claves estén como Secret; ninguna `NEXT_PUBLIC_` con secreto ✅ | CONFIRMADO [F66][F67] |
| Logs | Runtime logs: Hobby 1 h, Pro 1 día, Pro + Observability Plus 30 días; Drains (logs, trazas, firewall) solo Pro/Enterprise, 0,50 USD/GB; Firewall con alertas y «Query» | ⬜ inventario 16.1.1; en Hobby la única memoria durable de errores sería Sentry | CONFIRMADO [F68][F69] |
| Cumplimiento | SOC 2 Type 2 (Security, Confidentiality, Availability); **ISO 27001:2022 certificado**; GDPR con DPA y cláusulas contractuales; PCI DSS AOC (SAQ-D proveedor / SAQ-A comerciante); HIPAA BAA (add-on Pro); EU-U.S. DPF; datos cifrados AES-256 en reposo y TLS 1.3 en tránsito; funciones por defecto en EE. UU. y «Vercel may transfer data to … the United States»; copias internas cada 2 h, 30 días, no disponibles al cliente | Para la LOPDP: Vercel procesa datos personales al servir la app (cookies de sesión pasan por sus funciones); listarlo como encargado y revisar transferencia internacional en `proteccion-de-datos.md` | CONFIRMADO [F70] |
| Ajustes de seguridad del proyecto | `/_src` y `/_logs` solo para el equipo (por defecto); Git fork protection por defecto (un PR de un fork no se despliega sin autorización); OIDC para backend | ✅ por defecto; no tocar | CONFIRMADO [F75] |
| Plan | **Hobby = uso personal, no comercial** («restricts users to non-commercial, personal use only»); Pro desde 20 USD por usuario/mes | ⚠ para vender el sistema (DR31) hace falta Pro | CONFIRMADO [F74] |

### 3.3 Next.js 16

| Tema | Línea base oficial | Estado | Fuente |
| --- | --- | --- | --- |
| Versión | Next.js 16 publicado el 21-oct-2025; Node ≥ 20.9; `middleware.ts` deprecado y renombrado a `proxy.ts` (corre en Node); `images.domains` deprecado a favor de `remotePatterns`; `images.maximumRedirects` pasa de ilimitado a 3; `images.dangerouslyAllowLocalIP` bloquea IPs locales por defecto; `localPatterns` obligatorio para `src` locales con query | ✅ 16.3.8 con `proxy.ts` [R3][R6] | CONFIRMADO [F85] |
| `proxy.ts` | Se ejecuta antes de las rutas; sin `matcher` corre en **todo**, incluidos estáticos; las **Server Functions se manejan como POST a la ruta donde se usan: un matcher que excluye esa ruta también excluye sus actions**; «Always verify authentication and authorization inside each Server Function rather than relying on Proxy alone»; `_next/data` siempre pasa por el proxy aunque se excluya; pasar datos a la app solo por headers, cookies, rewrites o URL | ✅ matcher excluye estáticos y prefetch [R3]; la única action (`setLocale`) no necesita sesión | CONFIRMADO [F80] |
| Autenticación | El proxy hace comprobaciones **optimistas** (leer la cookie, redirigir); la comprobación segura va en una Data Access Layer (`verifySession()` con `server-only` y `cache`) lo más cerca posible del dato; los layouts no se vuelven a renderizar en cada navegación, así que no sirven como única barrera; `return null` en un layout no protege acciones ni segmentos anidados | ✅ defensa en profundidad: proxy + `app/admin/(panel)/layout.tsx` + RLS (la barrera real) [R4] | CONFIRMADO [F86] |
| Server Actions | IDs cifrados y no deterministas (se regeneran por build, caché ≤ 14 días); las no usadas se eliminan del bundle; solo POST; se compara `Origin` con `Host`/`X-Forwarded-Host` (anti CSRF) y `serverActions.allowedOrigins` para proxies; validar siempre `formData`, `searchParams`, headers; **re-autenticar y autorizar dentro de cada action** (IDOR); devolver solo lo que la UI necesita; `experimental.taint` y `server-only` como capas extra; nunca mutar durante el render | ✅ `setLocale` valida con `isLocale` [R-app/actions/locale.ts]; el patrón queda escrito para H13 y G01+ | CONFIRMADO [F82] |
| Auditoría (lista oficial) | Revisar: DAL aislada (¿`process.env` solo ahí?), props de `"use client"` demasiado anchas, `"use server"` sin validación/autorización, carpetas `[param]` son entrada del usuario, `proxy.ts` y `route.ts` «tienen mucho poder» | Base de la checklist de la sección 4 | CONFIRMADO [F82] |
| CSP con nonces | Generar el nonce en `proxy.ts` (`crypto.randomUUID()` en base64), ponerlo en `Content-Security-Policy` **y** en un header `x-nonce` de la petición; Next lo aplica solo a sus scripts y a `<Script nonce>`; `script-src 'self' 'nonce-…' 'strict-dynamic'`; **obliga a renderizado dinámico en todas las páginas** (sin estático, ISR, CDN ni PPR); alternativa experimental: SRI por hashes (`experimental.sri`) que mantiene el estático; en desarrollo hace falta `'unsafe-eval'`; WASM necesita `'wasm-unsafe-eval'` | 🟡 H32. Decisión a tomar: nonces solo en `/admin/*` (ya dinámico) y hashes/SRI en la web pública, o todo dinámico asumiendo el costo | CONFIRMADO [F81] |
| Imágenes | `remotePatterns` con `protocol`, `hostname`, `port`, `pathname`, `search`; omitir campos implica comodín («not recommended because it may allow malicious actors to optimize urls you did not intend»); las redirecciones del origen remoto **no se revalidan** contra `remotePatterns` (`maximumRedirects`); `dangerouslyAllowSVG` apagado por defecto y, si se enciende, `contentDispositionType: 'attachment'` + `contentSecurityPolicy` para la imagen | ✅ patrón cerrado a `/storage/v1/object/public/**` y a `images.unsplash.com` [R1]; SVG apagado ✅ | CONFIRMADO [F83] |
| Metadata | `metadataBase` en el layout raíz; una ruta relativa sin `metadataBase` rompe el build; `robots` por página | ✅ `metadataBase: new URL(SITE_URL)` [R-app/layout.tsx]; `/admin` con `X-Robots-Tag` [R1] | CONFIRMADO [F84] |

---

## 4. Lista de verificación de seguridad por PR

Para `CONTRIBUTING.md` / plantilla de PR (regla G6 de `docs/00`). Cada punto cita el ID de ASVS
5.0 o la línea base que lo sostiene. Marcar «n/a» explica por qué.

**Datos y acceso (Postgres)**
1. Toda tabla nueva nace con `enable row level security`, una policy por comando y `to authenticated`/`to anon` explícito; nada de `for all` ni `using (true)` (lint 0024). — ASVS 8.2.1, 8.2.2 [F30][F45]
2. Las policies usan `(select auth.uid())` / `(select public.is_admin())` y las columnas que filtran tienen índice. — [F30]
3. Si hay una vista, lleva `security_invoker = true`; si es materializada o externa, no es visible para `anon`/`authenticated` (lints 0010, 0016, 0017). — [F30][F45]
4. Toda función `security definer` fija `search_path` (preferible `''` con esquemas explícitos), valida antes de castear, hace `revoke all … from public, anon, authenticated` y da `grant execute` solo a quien la llama. — ASVS 8.3.1; [F31]
5. Ningún `EXECUTE` con concatenación de texto en PL/pgSQL; parámetros siempre. — ASVS 1.2.4
6. Columnas que el usuario no debe cambiar están protegidas por trigger o por `grant update (columnas)`. — ASVS 8.2.3, 15.3.3
7. Toda entrada pública tiene `CHECK` de rango/longitud y los límites están en `lib/types.ts` (sin números mágicos). — ASVS 2.2.1, 2.2.2
8. Las operaciones de varios pasos van en **una** RPC transaccional que devuelve `{ok, error, message}`. — ASVS 2.3.3, 16.5.3
9. La migración es idempotente, no destructiva, con nombre `YYYYMMDDHHMMSS_…`, y `docs/02` cambia en el mismo commit. — regla B1/B2
10. `verify:schema` tiene una prueba nueva por cada invariante nueva (anon y cliente reciben 0 filas o error de permiso). — ASVS 8.2.2; regla B11
11. Si se tocan `realtime`, ningún evento (incluido DELETE, que no pasa por RLS) expone datos personales. — [F54]

**Next.js y navegador**
12. Las comprobaciones de sesión del `proxy.ts` o de un layout **no** son la única barrera: la RLS o la DAL deciden. — [F80][F86]
13. Toda Server Action nueva valida sus argumentos, re-verifica sesión **y** permiso sobre el recurso, y devuelve solo lo que la UI necesita. — ASVS 8.2.2, 15.3.1; [F82]
14. Ningún `"use client"` recibe por props más de lo que pinta (nada de pasar la fila entera). — [F82]
15. Nada de `dangerouslySetInnerHTML` con datos del usuario; si es JSON-LD, pasa por `serializeJsonLd`. — ASVS 1.2.1, 1.2.3
16. Toda redirección a partir de `?next=` u otra entrada pasa por `safeInternalPath`. — ASVS 3.7.2
17. Un dominio nuevo (imágenes, fetch, WASM, worker) se agrega en `lib/csp.ts` y en `images.remotePatterns` con `protocol`, `hostname` y `pathname` completos, y la e2e de cabeceras se actualiza. — ASVS 13.2.5; [F81][F83]
18. Ninguna cookie nueva sin `Secure` (en producción), `SameSite` y `HttpOnly` cuando el navegador no la necesita. — ASVS 3.3.1, 3.3.2, 3.3.4
19. Ningún dato personal nuevo en `localStorage`, en la URL ni en un log (`lib/log.ts` con lista blanca). — ASVS 14.2.1, 14.3.3, 16.2.5
20. Todo texto nuevo de error que ve el usuario es genérico y viene de `messages/*.json` o del `message` de la RPC; nunca `error.message` de Postgres. — ASVS 16.5.1; regla C6/C7

**Secretos, dependencias y despliegue**
21. Cero secretos en el diff (`scan:secrets` pasa) y ninguna variable `NEXT_PUBLIC_` con un valor secreto. — ASVS 13.3.1; [F66]
22. Dependencia nueva: justificada en el PR, con versión fijada en `package-lock.json`, sin avisos altos/críticos (`audit:deps`) y con licencia compatible. — ASVS 15.1.2, 15.2.1
23. Action de GitHub nueva o actualizada: fijada por SHA completo y con `permissions` mínimos. — [F106]
24. Si se sube un archivo: tipo y tamaño limitados en el bucket, ruta generada por el servidor, bucket privado + URL firmada si el contenido es personal. — ASVS 5.2.1, 5.3.2; [F36][F37]
25. Si se toca Auth (contraseña, MFA, sesión): la decisión queda escrita en `docs/06` (ASVS 6.1.x / 7.1.x) y, si es un ajuste del panel de Supabase, se anota en `docs/08` como paso manual con permiso. — ASVS 6.1.3, 7.1.1
26. `npm run check`, `npm run build` y la CI (incluida la suite contra Supabase local) pasan; `docs/10` refleja el estado. — regla «Definición de hecho»

---

## 5. Herramientas gratuitas para la CI

**Lo que ya existe** (no proponer de nuevo) [R5][R6]: `tsc`, ESLint 9 (`no-explicit-any`,
`max-lines`), Prettier, Vitest, Playwright (humo + cabeceras), `verificar-esquema.mjs` contra
Supabase local en Docker, `escanear-secretos.mjs` (claves Supabase/JWT/privadas/Anthropic, URLs con
contraseña, `.p12`, cédulas), `auditar-dependencias.mjs` (`npm audit --omit=dev`, falla cerrado),
`verificar-i18n.mjs`, `knip` (manual), Husky + lint-staged, `permissions: contents: read`,
`concurrency`, CLI de Supabase fijada.

**Restricción clave: el repo es privado** (`github.com/ojodelamo/Ojo-Del-Amo`, `docs/10`). En GitHub,
code scanning con CodeQL, dependency review, secret scanning y push protection son gratis **solo en
repos públicos**; en privados exigen GitHub Code Security o Secret Protection, que a su vez piden
plan Team o Enterprise (de organización). CONFIRMADO [F91][F93][F95]. La licencia del CodeQL CLI
prohíbe usarlo «in connection with any codebase that is not an Open Source Codebase» sin licencia de
GHAS. CONFIRMADO [F92]. **Decisión para el autor:** si la tesis se publica como código abierto (y
el multi-tenant comercial va en otro repo), CodeQL, dependency review y secret scanning se activan
gratis; si sigue privado, se usan las alternativas de abajo.

| Herramienta | Qué detecta | Costo / licencia | Cómo entra | Estado de la fuente |
| --- | --- | --- | --- | --- |
| **Dependabot** (alertas + `dependabot.yml` para `npm` y `github-actions`) | Dependencias con CVE en el GitHub Advisory Database; PRs automáticos de actualización | Alertas y dependency graph incluidos «in all plans» | `.github/dependabot.yml` con `package-ecosystem: npm` y `github-actions`, semanal, agrupado | CONFIRMADO alertas [F91][F94]; PROBABLE el detalle de version updates (no lo leí en primaria) |
| **CodeQL** (`github/codeql-action`) | Taint tracking en JS/TS: XSS, inyección, redirecciones abiertas, secretos en código, prototype pollution; suites `security-extended` | Gratis solo en público; privado = Code Security (Team/Enterprise) | Solo si el repo se hace público | CONFIRMADO disponibilidad [F90][F91][F92]; PROBABLE nombres de suites |
| **Dependency review** (`actions/dependency-review-action`) | En cada PR: dependencias añadidas con vulnerabilidades y licencias; puede bloquear el merge por severidad | Mismo límite que CodeQL | Solo si público; en privado lo cubre `audit:deps` en el job `check` | CONFIRMADO [F93] |
| **Semgrep CE** | Reglas sintácticas/semánticas para JS/TS/React: `eval`, `dangerouslySetInnerHTML`, regex peligrosas, SQL concatenado, secretos hardcodeados; salida SARIF/JSON | Motor LGPL 2.1 («You can use it at work, on private and proprietary code»); reglas del Registry bajo Semgrep Rules License 1.0, «internal business purposes» permitido | Paso en el job `check`: `semgrep scan --config p/default --config p/owasp-top-ten --metrics=off --error` (o la imagen Docker `semgrep/semgrep`) | CONFIRMADO licencia y `--metrics=off` [F98][F99]; PROBABLE `p/default`, `p/owasp-top-ten`, `--error`; DUDOSO que exista `p/nextjs` (ver 6) |
| **secretlint** | Claves de AWS/GCP/Azure/GitHub/npm/Slack/Stripe/OpenAI/Anthropic/Vercel, claves privadas, basic auth, cadenas de conexión; `--format github` anota el PR | MIT, Node | `npx secretlint "**/*"` en CI y `secretlint --no-glob` en lint-staged, **junto** al escáner propio (que cubre cédulas y `.p12`, cosas que secretlint no sabe) | CONFIRMADO [F97] |
| **gitleaks** | Igual que arriba pero también **todo el historial de git** (`gitleaks git`), `gitleaks dir`, `stdin` | MIT; el proyecto se declara «feature complete» (solo parches de seguridad; sucesor Betterleaks) | Una corrida única sobre el historial (hubo credenciales en commits viejos, `docs/10 §3`) y, si se quiere, `gitleaks-action` | CONFIRMADO [F96]; DUDOSO si la action pide licencia a organizaciones (ver 6) |
| **ZAP baseline** (`zaproxy/action-baseline`) | Escaneo **pasivo** (sin atacar) tras 1 min de spider: cabeceras faltantes o débiles, CSP con `unsafe-inline`/comodines (regla 10055), CSP ausente (10038), cookies sin `HttpOnly`/`Secure`, fugas de información, ids de sesión en URL | Apache 2.0; imagen `ghcr.io/zaproxy/zaproxy:stable` | Job aparte en la CI contra `next start` (ya levanta Playwright), con `rules_file_name: .zap/rules.tsv` para aceptar lo conocido (p. ej. `unsafe-inline` hasta H32) y `fail_action: true`; o contra producción con permiso | CONFIRMADO [F100]–[F103]; PROBABLE que las reglas 10038/10055 corran dentro del baseline |
| **Lighthouse CI** (`@lhci/cli autorun`) | Regresiones de accesibilidad, SEO, buenas prácticas y rendimiento con umbrales (`lighthouse:recommended`, `categories:*` con `minScore`); H02 ya exige SEO ≥ 90 | Apache 2.0; `treosh/lighthouse-ci-action` es de la comunidad | `lighthouserc.json` con `startServerCommand: npm run start`, `assert` y `upload.target: "filesystem"` + artifact (el `temporary-public-storage` publica el informe en un enlace público varios días: evitarlo) | CONFIRMADO [F104][F105]; PROBABLE que «best practices» incluya auditorías de CSP/HTTPS |
| **eslint-plugin-security** | 14 reglas: `eval` con expresión, `RegExp` no literal, `child_process`, timing attacks, `object injection`… | Apache 2.0; «finds a lot of false positives» | Opcional, como `warn` dentro del `--max-warnings` actual | CONFIRMADO [F107] |
| **Endurecer Actions** | Fijar `actions/checkout`, `setup-node`, `supabase/setup-cli`, `upload-artifact` por **SHA** («the only way to use an action as an immutable release»); no usar `pull_request_target`; nada de `${{ github.event.* }}` dentro de `run:` | — | Cambio en `ci.yml` + Dependabot `github-actions` para mantener los SHA al día | CONFIRMADO [F106] |
| **Supabase Security Advisor en CI** | Los lints 0010–0029 (RLS, `search_path`, buckets listables, funciones ejecutables por anon…) | Incluido en la CLI | Paso en el job `schema`: `supabase db advisors` (o `supabase inspect`) contra el Supabase local y fallar si hay ERROR | CONFIRMADO lints [F45]; PROBABLE el comando en la 2.120.0 |

Orden sugerido (barato → caro): (1) Dependabot + SHA pinning, (2) secretlint en lint-staged y CI,
(3) corrida única de gitleaks sobre el historial, (4) Semgrep CE en `check`, (5) ZAP baseline y
Lighthouse CI en el job `schema` (ya hay servidor levantado), (6) Advisor de Supabase en `schema`,
(7) si el repo pasa a público: CodeQL + dependency review + secret scanning.

---

## 6. Puntos DUDOSOS (no inventados; hay que comprobarlos)

1. **Cambio de contraseña sin la actual (ASVS 6.2.3 L1).** `updateUser({password})` no pide la
   contraseña vigente. Supabase tiene un ajuste de «cambio seguro de contraseña» que exige sesión
   reciente, pero **no lo verifiqué en la documentación**. Comprobar en Authentication → Settings y,
   si existe, activarlo; si no, pedir reautenticación (`signInWithPassword`) antes de cambiarla.
2. **IP confiable para el rate limiting (ASVS 15.3.4 L2).** `client_ip()` toma el primer valor de
   `x-forwarded-for`. No encontré en la documentación de Supabase qué cabecera pone su gateway de
   forma autoritativa ni si descarta la que manda el cliente. Si el primer valor es falsificable, los
   límites por IP de `create_order` y `track_orders` se saltan cambiando una cabecera. Verificar con
   una petición que envíe `X-Forwarded-For: 1.2.3.4` contra el Supabase local y leer qué llega a
   `request.headers`; preferir `cf-connecting-ip` si Supabase confirma que viene de Cloudflare.
3. **Cookies `sb-*` de `@supabase/ssr`.** Asumo (PROBABLE por diseño de la librería) que no son
   `HttpOnly` porque el cliente del navegador las lee, y que llevan `Secure` en HTTPS. No leí la
   fuente. Comprobar atributos en DevTools y documentar la desviación de ASVS 3.3.3/3.3.4.
4. **Validación del contenido de archivos subidos (ASVS 5.2.2).** Creo que `allowed_mime_types` del
   bucket solo compara la cabecera `Content-Type` que declara el cliente y no inspecciona los bytes.
   La documentación consultada no lo aclara. Probar subiendo un `.html` renombrado a `.jpg` con
   `Content-Type: image/jpeg` al Supabase local.
5. **OpenAPI de PostgREST (ASVS 13.4.5).** PostgREST expone un documento OpenAPI en la raíz de
   `/rest/v1/` con la clave pública; no verifiqué si Supabase permite apagarlo ni si revela más de lo
   que la RLS ya protege (nombres de tablas y columnas). Comprobar con `curl` y decidir.
6. **Cron en el plan Free.** La página de Supabase Cron no dice si está disponible en Free ni qué
   pasa con los trabajos cuando el proyecto se pausa por inactividad. Comprobar antes de mover
   `anonymize_old_orders` a `pg_cron`.
7. **`supabase db advisors` en la CLI 2.120.0.** La página de Database Advisors [F45] **sí** nombra el
   comando `supabase db advisors` (CONFIRMADO el 2026-10-09 que está documentado); sigue sin
   confirmarse que exista en la versión 2.120.0 fijada en la CI (la CLI no está instalada en el
   equipo de verificación). Probar `supabase db advisors --help` con esa versión.
8. **Fecha de publicación del Top 10:2025.** Final confirmado en primaria; la fecha (noviembre de
   2025, 6-nov según una fuente) solo en secundarias.
9. **Rulesets de Semgrep.** `p/default` y `p/owasp-top-ten` son nombres habituales (PROBABLE);
   `p/nextjs` no lo confirmé. Listar con `semgrep --config` o en el Registry antes de citarlos.
10. **`gitleaks-action` y licencia para organizaciones.** El README no lo aclara; si el repo pasa a
    una organización, revisar las condiciones de la action (no del binario, que es MIT).
11. **`Cache-Control` de las páginas del panel (ASVS 14.3.2).** Doy por PROBABLE que Next sirve las
    rutas dinámicas con `no-store`; añadir la aserción a la e2e de cabeceras para no suponerlo.
12. ~~**`npm sbom`.**~~ **Resuelto el 2026-10-09:** `npm sbom --help` en el npm del Node 22.19.0
    del equipo responde «Generate a Software Bill of Materials (SBOM)». Existe; CONFIRMADO
    (comprobación local). Falta elegir el formato (`--sbom-format cyclonedx|spdx`) al usarlo.

---

## Fuentes

Todas consultadas el **2026-10-09**.

**OWASP (primarias)**
- [F1] ASVS, página del proyecto — https://owasp.org/www-project-application-security-verification-standard/
- [F2] ASVS 5.0.0, frontispicio (versión, fecha, licencia) — https://raw.githubusercontent.com/OWASP/ASVS/v5.0.0/5.0/en/0x01-Frontispiece.md
- [F3] ASVS 5.0.0, «What is the ASVS» (niveles, formato de IDs) — https://raw.githubusercontent.com/OWASP/ASVS/v5.0.0/5.0/en/0x03-What-is-the-ASVS.md
- [F4] ASVS 5.0, lista de capítulos (archivos `0x10`–`0x26`) — https://github.com/OWASP/ASVS/tree/master/5.0/en
- [F5] V1 Encoding and Sanitization — https://raw.githubusercontent.com/OWASP/ASVS/v5.0.0/5.0/en/0x10-V1-Encoding-and-Sanitization.md
- [F6] V2 Validation and Business Logic — https://raw.githubusercontent.com/OWASP/ASVS/v5.0.0/5.0/en/0x11-V2-Validation-and-Business-Logic.md
- [F7] V3 Web Frontend Security — https://raw.githubusercontent.com/OWASP/ASVS/v5.0.0/5.0/en/0x12-V3-Web-Frontend-Security.md
- [F8] V4 API and Web Service — https://raw.githubusercontent.com/OWASP/ASVS/v5.0.0/5.0/en/0x13-V4-API-and-Web-Service.md
- [F9] V5 File Handling — https://raw.githubusercontent.com/OWASP/ASVS/v5.0.0/5.0/en/0x14-V5-File-Handling.md
- [F10] V6 Authentication — https://raw.githubusercontent.com/OWASP/ASVS/v5.0.0/5.0/en/0x15-V6-Authentication.md
- [F11] V7 Session Management — https://raw.githubusercontent.com/OWASP/ASVS/v5.0.0/5.0/en/0x16-V7-Session-Management.md
- [F12] V8 Authorization — https://raw.githubusercontent.com/OWASP/ASVS/v5.0.0/5.0/en/0x17-V8-Authorization.md
- [F13] V9 Self-contained Tokens — https://raw.githubusercontent.com/OWASP/ASVS/v5.0.0/5.0/en/0x18-V9-Self-contained-Tokens.md
- [F14] V11 Cryptography — https://raw.githubusercontent.com/OWASP/ASVS/v5.0.0/5.0/en/0x20-V11-Cryptography.md
- [F15] V12 Secure Communication — https://raw.githubusercontent.com/OWASP/ASVS/v5.0.0/5.0/en/0x21-V12-Secure-Communication.md
- [F16] V13 Configuration — https://raw.githubusercontent.com/OWASP/ASVS/v5.0.0/5.0/en/0x22-V13-Configuration.md
- [F17] V14 Data Protection — https://raw.githubusercontent.com/OWASP/ASVS/v5.0.0/5.0/en/0x23-V14-Data-Protection.md
- [F18] V15 Secure Coding and Architecture — https://raw.githubusercontent.com/OWASP/ASVS/v5.0.0/5.0/en/0x24-V15-Secure-Coding-and-Architecture.md
- [F19] V16 Security Logging and Error Handling — https://raw.githubusercontent.com/OWASP/ASVS/v5.0.0/5.0/en/0x25-V16-Security-Logging-and-Error-Handling.md
- [F20] OWASP Top 10:2025 (lista de categorías) — https://top10.owasp.org/2025 (redirección desde https://owasp.org/Top10/2025/)
- [F21] OWASP Top 10:2025, Introducción (cambios frente a 2021) — https://top10.owasp.org/2025/0x00_2025-Introduction/
- [F22] OWASP Top 10, página del proyecto — https://owasp.org/www-project-top-ten/
- [F23] OWASP Top 10, README del repositorio («Final») — https://github.com/OWASP/Top10

**OWASP (secundarias)**
- [F24] SecurityWeek, «Two New Web Application Risk Categories Added to OWASP Top 10» — https://www.securityweek.com/two-new-web-application-risk-categories-added-to-owasp-top-10/
- [F25] SD Times, «OWASP Top 10 updated after four years…» — https://sdtimes.com/security/owasp-top-10-updated-after-four-years-with-many-of-the-same-concerns-still-impacting-applications/
- [F26] SoftwareMill, «What's new in ASVS 5.0» — https://softwaremill.com/whats-new-in-asvs-5-0/

**Supabase (primarias)**
- [F30] Row Level Security — https://supabase.com/docs/guides/database/postgres/row-level-security
- [F31] Database Functions (security definer, search_path) — https://supabase.com/docs/guides/database/functions
- [F32] Multi-Factor Authentication — https://supabase.com/docs/guides/auth/auth-mfa
- [F33] MFA con TOTP (API) — https://supabase.com/docs/guides/auth/auth-mfa/totp
- [F34] Vault — https://supabase.com/docs/guides/database/vault
- [F35] Storage: Access Control — https://supabase.com/docs/guides/storage/security/access-control
- [F36] Storage: Buckets fundamentals — https://supabase.com/docs/guides/storage/buckets/fundamentals
- [F37] Storage: Serving/Downloads (URL firmadas) — https://supabase.com/docs/guides/storage/serving/downloads
- [F38] Auth rate limits — https://supabase.com/docs/guides/auth/rate-limits
- [F39] Backups y PITR — https://supabase.com/docs/guides/platform/backups
- [F40] Production checklist — https://supabase.com/docs/guides/deployment/going-into-prod
- [F41] SOC 2 — https://supabase.com/docs/guides/security/soc-2-compliance
- [F42] HIPAA — https://supabase.com/docs/guides/security/hipaa-compliance
- [F43] Security overview (ISO 27001) — https://supabase.com/docs/guides/security
- [F44] Regiones — https://supabase.com/docs/guides/platform/regions
- [F45] Database Advisors (lints de seguridad) — https://supabase.com/docs/guides/database/database-advisors
- [F46] API keys (publishable/secret, deprecación de legadas) — https://supabase.com/docs/guides/api/api-keys
- [F47] Password security — https://supabase.com/docs/guides/auth/password-security
- [F48] CAPTCHA — https://supabase.com/docs/guides/auth/auth-captcha
- [F49] Server-Side Auth con Next.js — https://supabase.com/docs/guides/auth/server-side/nextjs
- [F50] Sessions — https://supabase.com/docs/guides/auth/sessions
- [F51] Pricing (comparativa de planes) — https://supabase.com/pricing
- [F52] pgAudit — https://supabase.com/docs/guides/database/extensions/pgaudit
- [F53] Log Drains — https://supabase.com/docs/guides/platform/log-drains
- [F53b] Log Drains, uso y precios (60 USD/mes por drain, 0,20 USD por millón de eventos) — https://supabase.com/docs/guides/platform/manage-your-usage/log-drains (añadida en la verificación del 2026-10-09)
- [F54] Realtime: Postgres Changes — https://supabase.com/docs/guides/realtime/postgres-changes
- [F55] Network Restrictions — https://supabase.com/docs/guides/platform/network-restrictions
- [F56] SSL Enforcement — https://supabase.com/docs/guides/platform/ssl-enforcement
- [F57] Custom Claims & RBAC — https://supabase.com/docs/guides/database/postgres/custom-claims-and-role-based-access-control-rbac
- [F58] Cron — https://supabase.com/docs/guides/cron
- [F59] Logs — https://supabase.com/docs/guides/platform/logs

**Vercel (primarias)**
- [F60] Vercel Firewall — https://vercel.com/docs/vercel-firewall
- [F61] Vercel WAF (límites por plan) — https://vercel.com/docs/vercel-firewall/vercel-waf
- [F62] WAF Rate Limiting — https://vercel.com/docs/vercel-firewall/vercel-waf/rate-limiting
- [F63] WAF Managed Rulesets (OWASP solo Enterprise) — https://vercel.com/docs/vercel-firewall/vercel-waf/managed-rulesets
- [F64] Attack Mode — https://vercel.com/docs/vercel-firewall/attack-mode
- [F65] Deployment Protection — https://vercel.com/docs/deployment-protection
- [F66] Environment variables — https://vercel.com/docs/environment-variables
- [F67] Config y Secret environment variables — https://vercel.com/docs/environment-variables/sensitive-environment-variables
- [F68] Runtime Logs (retención) — https://vercel.com/docs/runtime-logs
- [F69] Drains — https://vercel.com/docs/drains
- [F70] Security & Compliance (SOC 2, ISO 27001:2022, GDPR, PCI, HIPAA, DPF) — https://vercel.com/docs/security/compliance
- [F71] Encryption and TLS (HSTS por defecto) — https://vercel.com/docs/cdn-security/encryption
- [F72] Content Security Policy — https://vercel.com/docs/headers/security-headers
- [F73] ¿Los previews se indexan? (`X-Robots-Tag: noindex`) — https://vercel.com/kb/guide/are-vercel-preview-deployment-indexed-by-search-engines
- [F74] Hobby plan (uso no comercial) — https://vercel.com/docs/plans/hobby
- [F75] Project security settings — https://vercel.com/docs/project-configuration/security-settings

**Next.js (primarias)**
- [F80] `proxy.js` — https://nextjs.org/docs/app/api-reference/file-conventions/proxy
- [F81] Content Security Policy (nonces, SRI) — https://nextjs.org/docs/app/guides/content-security-policy
- [F82] Data Security (Server Actions, DAL, auditoría) — https://nextjs.org/docs/app/guides/data-security
- [F83] `<Image>` (`remotePatterns`, SVG) — https://nextjs.org/docs/app/api-reference/components/image
- [F84] `generateMetadata` — https://nextjs.org/docs/app/api-reference/functions/generate-metadata
- [F85] Next.js 16 (anuncio, 21-oct-2025) — https://nextjs.org/blog/next-16
- [F86] Authentication — https://nextjs.org/docs/app/guides/authentication

**CI y herramientas (primarias)**
- [F90] About code scanning with CodeQL — https://docs.github.com/en/code-security/code-scanning/introduction-to-code-scanning/about-code-scanning-with-codeql
- [F91] About GitHub Advanced Security (qué es gratis y dónde) — https://docs.github.com/en/get-started/learning-about-github/about-github-advanced-security
- [F92] CodeQL CLI, licencia — https://github.com/github/codeql-cli-binaries/blob/main/LICENSE.md
- [F93] About dependency review — https://docs.github.com/en/code-security/supply-chain-security/understanding-your-software-supply-chain/about-dependency-review
- [F94] About Dependabot alerts — https://docs.github.com/en/code-security/dependabot/dependabot-alerts/about-dependabot-alerts
- [F95] About secret scanning — https://docs.github.com/en/code-security/secret-scanning/introduction/about-secret-scanning
- [F96] gitleaks — https://github.com/gitleaks/gitleaks
- [F97] secretlint — https://github.com/secretlint/secretlint
- [F98] Semgrep (repositorio, licencia LGPL 2.1, métricas) — https://github.com/semgrep/semgrep
- [F99] Semgrep FAQ (licencias de motor y reglas) — https://docs.semgrep.dev/faq/overview
- [F100] ZAP Baseline Scan — https://www.zaproxy.org/docs/docker/baseline-scan/
- [F101] ZAP action-baseline — https://github.com/zaproxy/action-baseline
- [F102] ZAP alerta 10038 (CSP ausente) — https://www.zaproxy.org/docs/alerts/10038/
- [F103] ZAP alerta 10055 (CSP débil) — https://www.zaproxy.org/docs/alerts/10055/
- [F104] Lighthouse CI — https://github.com/GoogleChrome/lighthouse-ci
- [F105] Lighthouse CI, configuración — https://github.com/GoogleChrome/lighthouse-ci/blob/main/docs/configuration.md
- [F106] Security hardening for GitHub Actions — https://docs.github.com/en/actions/security-for-github-actions/security-guides/security-hardening-for-github-actions
- [F107] eslint-plugin-security — https://github.com/eslint-community/eslint-plugin-security

**Repositorio (solo lectura, estado del 2026-10-09)**
- [R1] `next.config.ts` · [R2] `lib/csp.ts` · [R3] `proxy.ts` · [R4] `lib/supabase/middleware.ts` ·
  [R5] `.github/workflows/ci.yml` · [R6] `package.json`, `scripts/*.mjs` · [R7] `supabase/migrations/*.sql` ·
  [R8] `docs/00-estandares-de-desarrollo.md` · [R9] `docs/21-hoja-de-ruta.md` · [R10] `tests/e2e/smoke.spec.ts` ·
  [R11] `lib/safe-redirect.ts` · [R12] `lib/seo.ts` · [R13] `lib/log.ts` ·
  [R14] `app/(public)/actualizar-contrasena/page.tsx` · [R15] `supabase/config.toml` ·
  `docs/investigacion/gerencia/proteccion-de-datos.md` (LOPDP, no se repite aquí).

---

## Verificación (2026-10-09)

Revisión adversarial hecha por un segundo agente el mismo día: se abrieron los archivos oficiales de ASVS 5.0.0 en GitHub, las páginas de OWASP, Supabase, Vercel, Next.js y GitHub citadas, y los archivos del repositorio.

**Qué se revisó.** (1) **Versiones y fechas**: ASVS «Version 5.0.0, May 2025», CC BY-SA 4.0, «around 350 requirements … 17 chapters», L1 ≈ 20 % / L2 ≈ 50 % / L3 ≈ 30 %, «Most applications should be striving to achieve this level» (L2), formato `v5.0.0-1.2.5` → CONFIRMADO. OWASP Top 10:2025: el README del repositorio dice «We have released the OWASP Top10:2025 (Final)» y la lista A01–A10 coincide; la fecha no aparece en las fuentes primarias → sigue PROBABLE. (2) **Los 92 IDs de ASVS citados** en la sección 1.3 y en la checklist (V1, V2, V3, V4, V5, V6, V7, V8, V11, V12, V13, V14, V15, V16) se buscaron uno a uno en los archivos `0x10`–`0x25` de la rama `v5.0.0`: **todos existen y el nivel (L1/L2/L3) coincide** con el que da la nota, incluidos 11.5.1 («Note that UUIDs do not respect this condition»), 15.3.4 (IP desde campos confiables), 3.4.1 (L1, «for L2 and up, the policy must apply to all subdomains as well»), 16.5.4 (único L3 del capítulo) y 8.4.2 (L3). (3) 38 afirmaciones de proveedores y herramientas con URL (lista en «Confirmado»). (4) **Repo**: `next.config.ts` (HSTS `max-age=63072000; includeSubDomains; preload`, `nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy`, `remotePatterns` cerrado a Unsplash y `/storage/v1/object/public/**`, `X-Robots-Tag` en `/admin`), `lib/csp.ts` (`'unsafe-inline'`, `'unsafe-eval'` solo en dev, `base-uri 'self'`, `frame-ancestors 'none'`, `object-src 'none'`, `wss://`), `proxy.ts` (matcher que excluye estáticos y prefetch), `lib/supabase/middleware.ts` (`getUser()`, `.select("role")`), `app/actions/locale.ts` (`secure` solo en producción, `sameSite: "lax"`), `lib/safe-redirect.ts` (500, `//`, `/\`, control chars), `actualizar-contrasena` (`updateUser({ password })` sin la actual), `client_ip()` (primer valor de `x-forwarded-for`, luego `cf-connecting-ip`/`x-real-ip`), `track_orders` (`p_ids[1:20]`, 60/min por IP, admin exento), límites 10/min, 40/h, 10/h por teléfono, 5 sin pagar, `payment-receipts` público de 5 MB (jpeg/png/webp/pdf) y `menu-images` de 2 MB, `set search_path = public` (37 veces), dos `dangerouslySetInnerHTML` (script constante y JSON-LD con `<` escapado), `escanear-secretos.mjs` detecta `sb_secret_`, `auditar-dependencias.mjs` sale con código 2, `ci.yml` (`permissions: contents: read`, actions `@v7`, CLI 2.120.0), `config.toml` (`jwt_expiry = 3600`, `refresh_token_reuse_interval = 10`, `minimum_password_length = 10`, `double_confirm_changes = true`), `docs/10` («repositorio privado»), `.nvmrc` 22: **todo cierto**. (5) Datos personales o secretos: ninguno (`1.2.3.4` es un ejemplo).

| Dónde | Antes | Después |
|---|---|---|
| §1.3 V6, 6.2.1 | «falta fijar el mínimo en Supabase» | Se precisa: `config.toml` ya fija 10 para local/CI; lo pendiente es el ajuste del proyecto alojado (dashboard) |
| §1.3 V5, 5.4.1 | «`?download=<nombre>` en la URL firmada [F37]» como CONFIRMADO | PROBABLE: [F37] lo documenta para URL públicas; para firmadas la referencia JS solo muestra `download: true` |
| §3.1 «Logs y auditoría» | precios de Log Drains atribuidos a [F53] | Los precios (60 USD/mes y 0,20 USD/M eventos) están en la página de uso, añadida como [F53b]; pgAudit: Supabase **no permite** configurar `log_parameter` (riesgo Vault) |
| §6 DUDOSO 7 | «no confirmé que exista el comando» | La página de Advisors sí documenta `supabase db advisors`; lo que falta es probarlo en la CLI 2.120.0 |
| §6 DUDOSO 12 | `npm sbom` sin verificar | **Resuelto**: `npm sbom --help` responde «Generate a Software Bill of Materials (SBOM)» en el npm local |

**Confirmado sin cambios (muestra).** Supabase: claves `sb_publishable_`/`sb_secret_`, 401 si la secreta llega desde un navegador, legadas deprecadas «by the end of 2026»; JWT 1 h (5 min–1 h), refresh de un uso con 10 s, time-box/inactividad/sesión única solo Pro; límites de Auth (2 correos/h, 30/5 min, 150/5 min en `/token`, 30/5 min en `/verify`, 60 s por usuario, MFA 15/min no configurable); pricing (Free sin copias, 1 día de logs, pausa a la semana; Pro 7 días, HIBP, sesiones; Team 28 / Enterprise 90 días de logs; MFA básico incluido; MFA por teléfono 75 USD/mes; informes SOC 2/ISO solo Team); backups (Free ninguno, Pro 7, Team 14, Enterprise 30, Storage excluido, PITR ≈ 100 USD/mes, RPO 2 min); MFA (`aal2`, `as restrictive`); funciones (`security invoker` preferido, `search_path = ''`, las de `postgres` saltan RLS, revocar de `public`/`anon`/`authenticated`); RLS (`(select auth.uid())`, `to authenticated`, índices, UPDATE necesita SELECT, `security_invoker`, `raw_app_meta_data`, `42501`, cero filas sin error); Vault (libsodium AEAD, llave fuera de la base, `decrypted_secrets`, `pg_dump`); Storage (bucket público = cualquiera con la URL, privado por defecto, 50 MB en Free, tipo por extensión/`contentType`, `400 Asset Already Exists`, `?download`); SSL Enforcement (solo Postgres/pooler, reinicio); checklist de producción (OTP ≤ 3600 s, SMTP, CAPTCHA, Advisor); Realtime (DELETE sin RLS, autorización por suscriptor, `replica identity full`); Cron (≤ 8 trabajos, ≤ 10 min; nada sobre zona ni plan Free); RBAC (`user_roles`, `role_permissions`, `custom_access_token_hook`, `user_role`, `authorize()` con `search_path = ''`); SSR Next.js («Never trust `supabase.auth.getSession()`», `getClaims()`, cookie `sb-<ref>-auth-token`); lints del Advisor 0002/0010/0011/0013/0015/0016/0017/0023/0024/0025/0028/0029; SOC 2 (1-mar → 28-feb; Team/Enterprise); regiones `ca-central-1` y `sa-east-1`. Vercel: Hobby «non-commercial, personal use only», WAF 3 reglas / 3 IP (Pro 40/100), rate limiting en todos los planes (Hobby 1 regla, 10 s–10 min, 1 M incluidas, 429 por defecto), OWASP ruleset solo Enterprise, Bot Protection y AI Bots en todos los planes apagados por defecto, Vercel Authentication en todos los planes, Password Protection 20 USD/mes (Pro), Trusted IPs Enterprise, previews con `X-Robots-Tag: noindex` salvo dominio propio de rama, variables Secret de solo escritura con redacción ≥ 32 caracteres y política «Separate Production Secret Values», TLS 1.2/1.3, 308 obligatorio, HSTS por defecto (`*.vercel.app` con `includeSubDomains; preload`; dominio propio solo `max-age`), Let's Encrypt, OCSP, runtime logs 1 h / 1 día / 30 días con Observability Plus, Drains Pro/Enterprise a 0,50 USD/GB, `iad1` por defecto, funciones 300 s (Hobby máximo 300 s), ISO 27001:2022 certificado, SOC 2, PCI, DPF, AES-256, TLS 1.3. Next.js 16: 21-oct-2025, Node 20.9+, `proxy.ts` en Node, `images.domains` deprecado, `maximumRedirects` 3, `dangerouslyAllowLocalIP`, `localPatterns`; proxy: Server Functions como POST a su ruta, «Always verify authentication and authorization inside each Server Function», `_next/data` siempre pasa; CSP: nonce → renderizado dinámico, `x-nonce`, `strict-dynamic`, `experimental.sri`, `'unsafe-eval'` en dev, `'wasm-unsafe-eval'`; data-security: IDs cifrados con caché de 14 días, Origin vs Host/X-Forwarded-Host, `allowedOrigins`, lista de auditoría, `experimental.taint`, `server-only`. GitHub: CodeQL y secret scanning gratis en públicos, Code Security / Secret Protection en Team o Enterprise para privados; «The action is available for all public repositories» (dependency review); fijar por SHA «is currently the only way to use an action as an immutable release»; `pull_request_target`. gitleaks: «feature complete», solo parches de seguridad, Betterleaks, MIT. Semgrep: LGPL 2.1, «at work, on private and proprietary code», reglas «internal business purposes».

**Sigue DUDOSO.** 1 (cambio de contraseña sin la actual), 2 (IP confiable: Supabase no documenta qué cabecera pone su gateway), 3 (atributos de las cookies `sb-*`), 4 (inspección de bytes en Storage), 5 (OpenAPI de PostgREST), 6 (Cron en Free y zona horaria), 7 (solo la parte de la versión 2.120.0), 8 (fecha del Top 10:2025), 9 (rulesets de Semgrep), 10 (`gitleaks-action`), 11 (`Cache-Control` del panel). 12 queda resuelto.
