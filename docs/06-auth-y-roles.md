# 06 · Autenticación y roles

Supabase Auth con email + contraseña. Sesión en cookies vía `@supabase/ssr`.

## Los tres tipos de cuenta

| Rol | Quién | Puede |
| --- | --- | --- |
| `cliente` | Cualquiera que se registre | Pedir, ver sus pedidos, editar su perfil |
| `personal` | Cuentas del personal (G03) | Lo que digan sus roles, en su sucursal |
| `admin` | Solo la cuenta del dueño (su correo vive fuera del repositorio) | Todo el panel `/admin` |

**El rol vive en `profiles.role`, no en `auth.users`.** El trigger
`handle_new_user` crea **siempre** el perfil como `cliente`; el admin se
promueve con un `UPDATE` explícito desde el SQL Editor (procedimiento en
`supabase/README.md`). Es deliberado: si el trigger ascendiera por correo,
cualquiera que se registrara con ese correo antes que el dueño entraría al
panel con toda la contabilidad.

## Cómo se protege `/admin`

`proxy.ts` (raíz; era `middleware.ts` hasta Next 16, H06) corre en cada petición que no sea asset estático, ni metadata (sitemap, robots, íconos), ni prefetch del router:

1. Refresca la sesión (`updateSession` en `lib/supabase/middleware.ts`).
2. Si la ruta empieza por `/admin` y **no** es `/admin/login`:
   - sin sesión → redirige al **login único** `/login?next=<la ruta pedida>` (G01);
   - con sesión pero un rol que no es `admin` ni `personal` → redirige a `/`.
3. `/admin/login` ya no tiene pantalla: redirige a `/login?next=%2Fadmin`.

**Login único (G01, R18).** Todos entran por `/login`. Después de entrar, la
página `/ingreso` lee el rol en la base y redirige:
- el personal va al panel, o a la pantalla del panel que pidió;
- el cliente vuelve a donde estaba (`next`, solo rutas internas), nunca al
  panel.

El navegador no decide el destino. Las reglas están en `lib/login-pure.ts`
(`destinationAfterLogin`) y se prueban en `tests/unit/login-unico.test.ts` y
en la e2e `login-unico.spec.ts`. Escribir «Admin» sin arroba equivale al correo
del admin de la marca (`BRAND.adminEmailDomain`). El pie de página ya no tiene
«Acceso administración» (DR6).

Las páginas del panel viven en el grupo de rutas `app/admin/(panel)/`, cuyo
layout vuelve a comprobar sesión y rol en el servidor. `/admin/login` queda
fuera del grupo, así que ninguna decisión de autorización depende de
cabeceras que el cliente pueda enviar (antes se usaba `x-pathname`, hallazgo
SEC-02 de la auditoría).

> ⚠️ **El middleware es conveniencia de navegación, no la seguridad real.**
> Aunque alguien lo saltara, RLS no le dejaría leer ni escribir nada:
> las tablas del panel exigen `public.is_admin()` a nivel de base de datos.
> Nunca dependas solo del middleware.

## Roles y permisos del personal (G03)

Una cuenta `personal` entra al panel, pero **lo que ve y hace lo deciden sus
permisos**, guardados y evaluados en Postgres (`docs/02`, «Roles y
permisos»):

- **Roles del sistema:** RRHH, Contabilidad, Encargado de caja y Empleado.
  Cada negocio arma los suyos en **Gerencia → Roles** (R30).
- **Alcance:** cada rol se asigna para todas las sucursales, una sucursal o
  un nodo del árbol (por ejemplo, «todo Quito»), con vigencia.
- **Permiso temporal de caja:** con inicio, fin y motivo; vence solo.
- **Nadie da de más:** quien asigna un rol o da un permiso debe tenerlo, y
  nadie se asigna nada a sí mismo. Convertir una cuenta de cliente en cuenta
  del personal lo hace solo el dueño.
- **MFA del personal (R21):** con `staff_mfa_required` encendido, ningún
  permiso vale sin sesión `aal2`. Nace apagado, como el del admin.
- **Autorizar en la misma caja (3.4, D45):** revertir un cobro (y, desde la
  pieza P4, cancelar cobrado, anular, rehacer, dar cortesía o quitar un plato)
  lo autoriza el dueño o quien tiene el permiso, con **su** correo y su
  contraseña de los últimos 5 minutos, más el código si su cuenta tiene app
  autenticadora. Vale para todos, también el dueño. El panel entra en un
  cliente aparte, en memoria (`lib/services/authorize.ts`), así que la sesión
  del cajero no se toca; la base revisa el permiso de quien autoriza
  (`payments.refund`, «Revertir cobros y devolver dinero», que no trae ningún
  rol del sistema) y `recent_password_auth`. No es la reautenticación fuerte
  de 2.5 (S15): no pide una app con más de 24 horas.

**En el panel** (comodidad; la base vuelve a validar todo):
- el layout pide `my_permissions()` una vez por petición
  (`loadPanelAccess`) y lo pasa a los componentes (`usePanelAccess`);
- el menú muestra solo las secciones de `PANEL_SECTIONS`
  (`lib/panel-sections-pure.ts`) que abren esos permisos. Por ahora el
  personal usa **Órdenes** y **Gerencia** (Bitácora con `audit.view` y Roles
  con `staff.manage`, entre otras pestañas; desde 2.3, el historial de
  órdenes con `orders.history`: sin él, Órdenes y la base le dan solo lo de
  hoy, lo abierto y las reservas que vienen); las demás secciones siguen
  siendo del dueño porque sus funciones validan `is_admin()` y pasan a
  permisos módulo por módulo;
- cada sección pasa por `SectionGate` (y cada pestaña de Gerencia por
  `GerenciaTabGate`): sin permiso, muestra «sin permiso» y no carga nada;
- el inicio del panel (las cifras del negocio) es del dueño; el personal
  entra a su primera sección.

Las cuentas del personal se crean en **Gerencia → Personal** (G04, abajo).
También se puede asignar un rol al correo de una cuenta que ya existe
(Gerencia → Roles).

## Cuentas del personal (G04, DR33)

Crear una cuenta de Auth necesita la **clave secreta** de Supabase. Esa clave
vive solo en la Edge Function `staff-accounts`
(`supabase/functions/staff-accounts`), que Supabase ejecuta con la clave
inyectada como `SUPABASE_SERVICE_ROLE_KEY`. Nunca está en Vercel, ni en el
repo, ni en el navegador.

**Orden fijo de cada acción:**
1. La función llama a `staff_account_authorize` **con el JWT de quien pide**.
   La base valida el permiso y la entrada; si dice que no, la clave secreta
   ni se usa.
2. Con la clave, la función toca Auth: crea la cuenta (con el correo ya
   confirmado), cambia la contraseña o bloquea y desbloquea el ingreso.
3. `staff_account_complete` (solo `service_role`) cierra la acción y deja la
   bitácora.

**Las acciones:**
- **Alta:** nombre, cédula, correo, teléfono, rol y alcance. La contraseña
  temporal se genera al azar (cuatro grupos de cuatro, sin caracteres que se
  confunden) y se muestra **una sola vez** a quien da de alta. No se guarda
  en ninguna tabla ni log.
- **Primer ingreso:** con `must_change_password`, el panel muestra solo
  «Elige tu contraseña» y la base no da ningún permiso. El cambio pasa por la
  función, que es la única que baja la marca. Auth cierra las sesiones al
  cambiar la contraseña, así que la pantalla vuelve a entrar con la nueva.
- **Restablecer:** otra contraseña temporal, también visible una sola vez, y
  la persona vuelve a cambiarla al entrar. Pueden hacerlo `staff.manage` (el
  dueño y RRHH) y contabilidad, pero esta solo a los encargados de caja.
- **Suspender o dar de baja:** la base corta el acceso al instante y Auth
  bloquea el ingreso. La baja además termina los roles y los permisos
  temporales. Reactivar desbloquea.
- Nadie se cambia su propia cuenta desde aquí.

**El segundo factor del personal (R21)** sigue apagado, por decisión del
dueño. Con `staff_mfa_required` encendido, ningún permiso vale sin `aal2`.

## Segundo factor del admin (MFA, H09)

Desde H09 el admin puede registrar una app autenticadora (TOTP: Google
Authenticator, Microsoft Authenticator, Authy) en Configuración → Seguridad.
Supabase Auth guarda el factor (`enroll`, `challenge`, `verify`); el esquema
no cambia. Dos capas:

1. **Panel:** si la cuenta tiene una app registrada y la sesión entró solo con
   contraseña (`aal1`), `app/admin/(panel)/layout.tsx` muestra la pantalla del
   código (`MfaChallenge`) antes de cualquier pantalla. Al verificar, la
   sesión sube a `aal2` y el panel carga.
2. **Base:** con el interruptor `admin_mfa_required` encendido, `is_admin()`
   exige `aal2`: RLS y RPC rechazan a un admin sin código aunque tenga la
   contraseña. Nace apagado; solo se enciende con una app verificada.

Desde 2.5 la app también sirve para la **reautenticación fuerte** de los
cambios críticos (`docs/30` §8.1): solo cuenta la app más vieja de la cuenta
y desde 24 horas después de registrarla. El panel registra una sola app; si
la cuenta llega a tener más de una (lo que haría un intruso con una sesión
robada), todas las pantallas lo avisan (`ExtraFactorsBanner`) y Seguridad
lista las demás con su fecha y las deja quitar (`MfaExtraFactors`).

Recuperación si se pierde el celular: `docs/08` («Si el admin pierde el
segundo factor»). Pruebas: `verify:schema` §7f (sesiones `aal1`/`aal2`
firmadas con el secreto del Supabase local) y `tests/e2e/mfa.spec.ts`
(registro real con un código TOTP calculado en la prueba).

## Registro de clientes

`/registro` pide nombre completo, correo y contraseña (mínimo 10
caracteres). **Teléfono y cédula son opcionales** (minimización): el teléfono
se pide en cada pedido y la cédula solo hace falta para la factura; si se
escriben, el teléfono debe tener de 7 a 15 dígitos y la cédula debe pasar el
algoritmo oficial (`lib/validation.ts`, misma regla que la base). Desde la
Fase 4 el registro exige una **casilla sin marcar** de mayoría de edad y
aceptación de la política de privacidad y los términos; la versión aceptada
viaja en los metadatos y `handle_new_user` la copia a `profiles`, junto con
la hora del servidor. Después retira teléfono y cédula de los metadatos de
Auth, que viajan en el token de sesión: solo viven en `profiles`.

El trigger `handle_new_user` crea el `profile` leyendo
`raw_user_meta_data` (`full_name`, `phone`, `cedula`); el formulario ya no
hace ningún `update` de refuerzo (el reintento "sin cédula" era de un esquema
anterior y se eliminó en la Fase 2 del plan).

El trigger va envuelto en su propio `BEGIN/EXCEPTION`: si crear el perfil
falla, el registro en `auth.users` **igual se completa**. Mejor un usuario sin
perfil (reparable) que un registro roto. Desde la migración `20261028016000`
(F-238, ARQ-15 de `docs/11`) la reparación existe: `ensure_my_profile()` crea
el perfil que le falta a la propia cuenta (como `cliente`, con el correo de
Auth y sin consentimiento, que la persona da en «Mi cuenta» o al pedir) y
`/mis-pedidos` la llama una vez cuando no encuentra el perfil. El trigger
crea el perfil con `on conflict (id) do nothing`: solo «el perfil ya existe»
pasa en silencio y cualquier otro error deja su `WARNING`.

No todo se repara: si el correo de Auth ya está en otro perfil (por ejemplo,
el viejo de una cuenta que lo cambió en Auth, porque nada copia ese cambio al
perfil) o pasa de 254 caracteres, `ensure_my_profile` choca igual, responde
`internal_error` y deja su `WARNING`. Esa cuenta sigue sin perfil (falla
cerrado) hasta que alguien lo revise a mano. Un alta del personal sin perfil
no termina: `staff_account_complete` lanza y la Edge Function
`staff-accounts` intenta borrar la cuenta de Auth. Todavía no revisa si lo
logró: si Auth falla justo ahí, la cuenta queda sin perfil ni ficha y se borra
a mano en Supabase → Authentication.

## Mi cuenta (derechos del titular)

En `/mis-pedidos`, con sesión, el bloque **Mi cuenta** (`AccountPanel`)
permite: corregir nombre, teléfono y cédula (rectificación; `guard_profile`
valida la cédula), ver qué versión de la política se aceptó y aceptarla si
cambió, **descargar mis datos** (`export_my_data`, archivo JSON) y
**eliminar mi cuenta** (`delete_my_account`, con confirmación). Los invitados
ejercen sus derechos por WhatsApp o correo con el código del pedido y el
teléfono, según la política de privacidad (`/privacidad`).

## Clientes y requerimientos de autoridad (G06)

Gerencia → Clientes (`/admin/gerencia/clientes`) se abre con `customers.view`
(G03). `customers.export` suma registrar, decidir, exportar y entregar sobre
lo que se ve: solo, la base no le lista los requerimientos
(`authority_requests_list` pide `customers.view`), así que desde la revisión
de 2.3 no abre la pestaña ni Gerencia. Reglas, todas en la base (`docs/02`
G06):

- **La ficha sale de lo que ya existe por el contrato** (los pedidos del
  propio cliente). Abrirla pide un motivo y deja la huella
  `customers.record_opened`. Lo por persona (platos favoritos, patrones)
  solo existe con el consentimiento de cliente frecuente vigente (H16,
  H18) y dentro de la ventana de DR23; sin él, la ficha no lo muestra.
  «Guardarlo por si lo pide una autoridad» no es una finalidad (`docs/25`
  §5.1).
- **Un requerimiento se atiende solo ante un oficio** con competencia legal
  (LOPDP art. 36.3) y se entrega solo lo pedido (art. 11): la exportación
  se limita a los titulares y al periodo del oficio y nunca incluye lo
  interno del negocio ni datos de terceros. Registrar el oficio pide
  `customers.export`; aprobarlo, exportar y registrar la entrega piden
  además el **segundo factor** (`aal2`, `customers_guard`). El archivo
  exportado lleva su huella SHA-256, que se guarda y se vuelve a exigir al
  registrar la entrega.
- **Registro de comunicaciones** (`data_disclosures`, reglamento LOPDP
  art. 23): a quién se entregó qué, cuándo y con qué huella; solo se agregan
  filas. Cada paso queda en la bitácora (`authority.*`).
- **No se avisa al titular de forma automática:** lo decide el responsable
  según el caso (y la ley puede prohibirlo en una investigación).
- El PDF del oficio vive en el bucket privado `authority-requests` por la
  Edge Function `authority-requests` (el camino de G10: tipo real por los
  primeros bytes, sin metadatos, «en revisión» hasta que el dueño lo libera
  mientras no haya antivirus, DR37; abrirlo pide motivo y deja huella).

## Pedidos de invitado

Un invitado (sin cuenta) **puede pedir**. `orders.customer_id` queda `NULL`.

Pero **no puede leer la tabla `orders`** — RLS solo deja ver las propias, y
un invitado no tiene `auth.uid()`. El seguimiento funciona por otra vía:
la RPC `track_orders_v2(uuid[])`, que es `SECURITY DEFINER` y devuelve solo
campos seguros a quien tenga el uuid del pedido (la v1, `track_orders`, salió
de la API en la revisión de 2.3). Ver [03 · Pedidos](03-pedidos.md).

`create_order` ignora cualquier `customer_id` que mande el cliente y usa
`auth.uid()`. **Nadie puede crear un pedido a nombre de otro.**

## Recuperación de contraseña

`/recuperar-contrasena` envía el enlace con `resetPasswordForEmail`.
`/actualizar-contrasena` recibe el enlace y actualiza. Todo lo maneja
Supabase Auth — no hay tokens propios.

## Contraseñas: ya están hasheadas

No hay que hacer nada al respecto. Supabase Auth guarda las contraseñas con
**bcrypt** en `auth.users.encrypted_password`. La aplicación nunca las ve,
ni en texto plano ni hasheadas.

## El rol está protegido por trigger, no por RLS

**RLS filtra filas, no columnas.** La policy de `profiles` deja a un usuario
editar *su* fila — y eso incluía el campo `role`. Verificado en producción:

```
PATCH /rest/v1/profiles?id=eq.<su-uuid>   {"role":"admin"}
→ HTTP 200, rol = admin
```

Cualquiera que se registrara en la web podía volverse admin con una petición,
y desde ahí leer toda la contabilidad y los datos de todos los clientes.

Cerrado con el trigger `guard_profile` (`BEFORE INSERT OR UPDATE`, en
`supabase/migrations/20261007100200_funciones.sql`): rechaza crear un perfil
con rol distinto de `cliente`, cambiar `role`, cambiar `email` (correo que el
esquema anterior usaba para ascender a admin) o cambiar `id`, salvo que quien
lo haga sea admin. El trigger de registro y `ensure_my_profile` pasan con un
permiso temporal de sesión (`ojo.bypass_profile_guard`).

La excepción es la conexión directa a la base (SQL Editor, psql), detectada
por **`session_user`** y no por `current_user` — la función es
`SECURITY DEFINER`, así que `current_user` siempre sería su dueño. PostgREST
entra como `authenticator`, de modo que nunca cae en esa excepción.

Desde la Fase 4 el trigger además valida la cédula por algoritmo y fija
`consent_at` con la hora del servidor cuando cambia `consent_version` (el
navegador no puede fechar un consentimiento).

Al crear un perfil, el trigger mira el rol y la cédula, no el correo. Hasta
F-238 una cuenta sin perfil podía crearse uno por REST con un correo ajeno
libre, y Gerencia → Roles asigna por correo. Desde la migración
`20261028016000` nadie crea perfiles por la API, tampoco el dueño: no hay
policy de INSERT ni el privilegio para `anon` y `authenticated`, como con los
pedidos. Los crean solo `handle_new_user` y `ensure_my_profile`, siempre con
el correo de Auth.

> **Si agregas columnas sensibles a `profiles`, protégelas en este trigger.**
> La policy de RLS no lo va a hacer por ti.

## ⚠️ Pendientes de seguridad conocidos

1. **"Confirm email" está ACTIVO** (`mailer_autoconfirm: false`) y **se queda
   así** (DR21 de `docs/21`): comprueba que el correo es de quien se registra y
   el registro ya muestra «revisa tu correo». Lo que falta es el SMTP propio
   (DR25), porque el correo por defecto de Supabase tiene un límite bajo de
   envíos. **Es config de plataforma, no se puede cambiar por SQL.**
2. ~~La contraseña del admin está en texto plano en el README~~. Resuelto:
   se retiró del texto y el proyecto Supabase original fue eliminado
   (docs/10).
3. **Límites de intentos:** `create_order`, `track_orders_v2` y
   `discard_receipt` tienen límites propios en Postgres desde las Fases 1 y 2; el
   login y el registro usan los límites de Supabase Auth.
4. **La cédula se guarda en claro** en `profiles.cedula` y en
   `orders.billing_id`. Protegida por RLS, pero sin cifrar en reposo.

## Invariantes

1. **El rol se lee de `profiles.role`**, nunca de metadatos del token.
2. **Toda ruta de `/admin` asume sesión del dueño o del personal**, pero la
   verdad la imponen RLS y `has_permission`, no el middleware ni el menú.
3. **`create_order` fija `customer_id` desde `auth.uid()`.** Nunca aceptar el
   que mande el cliente.
4. **`is_admin()` es `SECURITY DEFINER` a propósito** — evita la recursión de
   RLS en `profiles`. No la conviertas en un subquery normal.
