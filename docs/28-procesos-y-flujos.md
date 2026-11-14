# 28 · Procesos y flujos

> **Estado (2026-10-09):** describe los procesos del negocio y del sistema **tal como funcionan hoy** (verificados contra el código y las migraciones, con archivo y línea) y **tal como quedarán** según las fases ya aprobadas de `docs/21`, `docs/22` y `docs/25`. No agrega alcance: cada «planificado» cita la fase que lo define. Lo que el código no deja claro va en la sección 5 como DUDOSO. Complementa `docs/03` (pedidos), `docs/04` (inventario), `docs/06` (auth) y `docs/26` (auditoría 2). **Verificado línea por línea el 2026-10-10:** lo corregido está en la sección «Verificación», al final.

**Abreviaturas de las migraciones** (todas en `supabase/migrations/`): `tablas` = `20261007100100_tablas.sql` · `funciones` = `20261007100200_funciones.sql` · `rls` = `20261007100300_seguridad_rls.sql` · `storage` = `20261007100400_triggers_storage_realtime.sql` · `fase1` = `20261008190000_fase1_rate_limits_y_datos_de_pago.sql` · `fase2` = `20261008220000_fase2_descartar_comprobante.sql` · `fase4` = `20261009160000_fase4_lopdp_consentimiento_y_retencion.sql` · `privilegios` = `20261009170000_fase4_privilegios_de_funciones.sql` · `ruc` = `20261009200000_ruc_validado_solo_por_formato.sql` · `compras` = `20261009210000_compras_del_hogar.sql` · `verif` = `scripts/verificar-esquema.mjs` · `es.json` = `messages/es.json`.

**Marcas:** ✅ hoy (en el código) · 🟡 hoy a medias · ⬜ planificado (con su fase).

---

## 1. Actores

Hoy existen **dos roles** en la base: `cliente` y `admin` (`profile_role`, `20261007100000_extensiones_y_tipos.sql:20`). Los demás actores son personas reales que hoy usan uno de esos dos roles o que todavía no tienen cuenta. La tabla de permisos futura es la de `docs/25` §6.2 (propuesta para G03, la confirma el dueño en DR34).

| Actor | Qué puede hacer hoy | Qué podrá (fase) |
| --- | --- | --- |
| **Visitante** (sin sesión, rol `anon`) | Ver la carta de platos activos (`rls:63-65`), pedir por `create_order` (`fase4:612-613`), subir un comprobante al bucket (`storage:69-75`), seguir pedidos con el enlace (`fase1:581-582`), leer los datos para transferir (`fase1:168-169`), descartar un comprobante huérfano (`fase2:41-42`). No lee `orders` (sin policy para anon, `rls:99-102`) | Pedir con pin en el mapa (H15b), ver la tarifa de envío antes de pagar (H17, DR22) |
| **Invitado** (visitante que pidió) | Lo anterior; sus pedidos quedan con `customer_id` NULL (`fase4:561` con `auth.uid()` nulo); los recuerda su navegador (`lib/order-tracking.ts:78-84`) y los ve en `/mis-pedidos` sin cuenta (`app/(public)/mis-pedidos/page.tsx:28-31`). Ejerce derechos LOPDP por WhatsApp o correo (`docs/06` §Mi cuenta) | Pedido idempotente con `client_ref` (H06b, DR42); `track_orders` distingue «limitado» de «no existe» (H06b) |
| **Cliente registrado** (`cliente`) | Lo del invitado; además lee y edita **su** perfil salvo rol y correo (`rls:30-45`, `fase4:174-221`), lee **sus** pedidos (`rls:99-102`), descarga sus datos (`fase4:671-699`) y elimina su cuenta (`fase4:701-756`) | Consentimientos opcionales de cliente frecuente (H16, H18); ver su factura con URL firmada (H27); entrar por `/login` único (G01) |
| **Admin / dueño** (`admin`) | Todo el panel: pedidos, cobros, inventario, recetas, compras, gastos, finanzas, carta, datos personales (policies `is_admin()` en `rls` y `fase1`); crea pedidos con estado (`fase4:423-431`); único que lista y borra comprobantes (`storage:83-92`). Se promueve a mano (`supabase/README.md:101-120`) | MFA obligatoria (H09); Configuración (H07); Gerencia: sucursales, personal, caja, clientes, bitácora (G01–G06); firma `.p12` en Vault (H25) |
| **Encargado de caja** | No existe como rol: hoy lo hace el admin | Crea pedidos, confirma cobros, abre y cierra turnos de caja; responde por ellos (`docs/25` §4 y §6.2; G03, G05) |
| **Empleado** | No existe como rol | Solo ve los pedidos de su sucursal; permiso temporal de caja con inicio, fin y motivo (G03); cuenta creada por el admin con contraseña temporal y MFA (G04) |
| **RRHH** | No existe | Crea y da de baja cuentas, restablece contraseñas, ve fichas y documentos de salud, revisa la nómina (`docs/25` §6.2; G04, G09, G10, G12) |
| **Contabilidad** | No existe | Ve finanzas e inventario, aprueba nómina y declaraciones (quien revisa no aprueba), restablece contraseñas de encargados de caja (`docs/25` §6.2; G12, G14) |
| **Desarrollador / plataforma** | Aplica migraciones con permiso del dueño, nunca a mano en el dashboard (`CLAUDE.md`; `docs/21` §2 regla 4), conectado como `postgres` por el pooler (`supabase/README.md:73-82`); el dueño entra a la base por el SQL Editor del dashboard (`supabase/README.md:111-116`) | Consola `/plataforma` con los parámetros legales y el vigilante (G07, G08); interruptores de módulos por negocio (H14, H39a); contacto solo como secreto del servidor (R32, regla 21) |
| **Autoridad** (SRI, SPDP, jueces) | Sin acceso al sistema. El SRI recibe hoy facturas emitidas **fuera** del sistema con los datos de `orders.billing_*` (`docs/00` E1) | SRI: factura electrónica automática (H25–H27, `docs/22`); SPDP y jueces: requerimientos registrados con oficio, alcance y hash del archivo entregado (G06); SPDP en incidentes, plazos 2/5/3 días término (`docs/25` §5.1) |
| **Proveedor** | De insumos: no hay tabla; solo `purchases.item_name` y `notes` (`tablas:180-196`). De servicios (Supabase, Vercel): encargados del tratamiento, nombrados en la política | Destinatarios nuevos en la política v1.1: correo, Sentry, mosaicos del mapa, motorizados (H07, regla 8); motorizados de confianza en `delivery_drivers` (H17); contrato de encargo si el sistema se vende (H39c) |

---

## 2. Mapa de procesos

| # | Proceso | Actores | Estado hoy / fase | Sección |
| --- | --- | --- | --- | --- |
| 1 | Pedido web (invitado y cliente) | visitante, invitado, cliente, Postgres | ✅ `create_order`; 🟡 idempotencia (H06b) | 3.1 |
| 2 | Seguimiento del pedido | invitado, cliente | ✅ `track_orders`; 🟡 límite devuelve `[]` (H06b) | 3.2 |
| 3 | Pedido desde el panel | admin (→ encargado de caja) | ✅ `NewOrderModal`; ⬜ hooks comunes (H13b), permisos (G03) | 3.3 |
| 4 | Cobro y pagos | admin, invitado/cliente | ✅ efectivo, transferencia con comprobante, tarjeta en el local (datáfono, 1.7); 🟡 `paid_at` del navegador (H06b) | 3.4 |
| 5 | Estados de cocina y entrega | admin, cocina | ✅ trigger `order_status_guard` | 3.5 |
| 6 | Entrega a domicilio asistida | admin, motorizado | ⬜ H17 | 3.6 |
| 7 | Compra e inventario (hogar, borrado) | admin | ✅ `register_purchase`, `delete_purchase` | 3.7 |
| 8 | Receta y producción | admin | ✅ `set_recipe`; recetas vacías en producción (`docs/10` §Bloqueantes) | 3.8 |
| 9 | Registro, login, recuperación de contraseña | visitante, cliente, admin | ✅ Supabase Auth; ⬜ login único (G01) | 3.9 |
| 10 | Derechos LOPDP y conservación | cliente, admin | ✅ manual («Aplicar ahora»); ⬜ pg_cron (H08) | 3.10 |
| 11 | Alta y baja de personal con MFA | admin, RRHH, empleado | ⬜ H09, G01, G04 | 3.11 |
| 12 | Permisos y permiso temporal de caja | admin, RRHH, empleado | ⬜ G03 | 3.12 |
| 13 | Turno de caja | encargado de caja, admin | ⬜ G05 | 3.13 |
| 14 | Factura electrónica | admin, SRI, cliente | ⬜ H25–H27 (`docs/22`) | 3.14 |
| 15 | Requerimiento de autoridad | dueño, autoridad | ⬜ G06 | 3.15 |
| 16 | Cambio normativo y parámetros legales | desarrollador, RRHH, contabilidad | ⬜ G07, G08 | 3.16 |
| 17 | Nómina mensual y declaraciones | RRHH, contabilidad, empleado | ⬜ G12, G14 | 3.17 |
| 18 | Incidente de seguridad | desarrollador, dueño, SPDP, titulares | 🟡 procedimiento escrito (`docs/30` §7.2–7.5); sin registro ni simulacro; plazos verificados (`docs/25` §5.1) | 3.18 |
| 19 | Despliegue y migración | desarrollador, dueño, CI | ✅ CI con Supabase local; regla 4 de `docs/21` | 3.19 |

---

## 3. Procesos

### 3.1 Pedido web de invitado y de cliente

**Objetivo.** Que cualquier persona pida desde `/pedido` y que el precio, el estado y el stock los decida Postgres, nunca el navegador (`docs/03`).

**Precondiciones.** Carta con platos activos (`rls:63-65`). Carrito en `localStorage`, saneado al cargar (`lib/cart-store.ts`, `tests/unit/cart-store.test.ts:26-64`). Casilla de consentimiento marcada si no hay cuenta o si la cuenta no aceptó la versión vigente (`components/public/CheckoutSheet.tsx:177`). Para transferencia, un comprobante (`CheckoutSheet.tsx:205-207`).

**Pasos.**

```mermaid
sequenceDiagram
  autonumber
  participant N as Navegador (CheckoutSheet)
  participant S as Storage payment-receipts
  participant P as Postgres (create_order)
  N->>N: valida nombre, telefono, factura y consentimiento (goPayment)
  opt transferencia
    N->>S: sube el comprobante a AAAA-MM-DD/uuid.ext
    S-->>N: URL publica
  end
  N->>P: rpc create_order(p_order, p_items)
  P->>P: limite por IP y telefono (rate_limit_hit)
  P->>P: valida forma, consentimiento, cedula o RUC, reserva, mesa
  P->>P: recalcula precios desde menu_items
  P->>P: bloquea inventario por id y verifica stock
  alt ok
    P->>P: inserta orders y order_items, guarda stock_consumed
    P-->>N: ok true, order_id, total
    N->>N: rememberOrder, clearCart
    N->>N: router.push /pedido/id?nuevo=1
  else rechazo
    P-->>N: ok false, error, message
    N->>P: rpc discard_receipt(path) si habia comprobante
    N->>N: toast con el message del servidor
  end
```

Referencias: validación previa `CheckoutSheet.tsx:167-187`; subida `:216-237`; RPC `:248-281`; rechazo y descarte `:283-299`; éxito `:301-316`. Función: límites `fase4:264-274`; forma `:277-409`; consentimiento `:306-321`; tope de impagos `:411-421`; precios `:433-487`; stock `:489-545` (bloqueo ordenado `:507`); escritura `:547-601`; excepción `:605-609`.

**Dónde se decide cada regla.**

| Regla | Dónde | Cita |
| --- | --- | --- |
| Precio, subtotal, total | Postgres | `fase4:433-487` (lo que manda el cliente se ignora) |
| Estado inicial `nueva` / `pendiente` para el público | Postgres | `fase4:240-241`, `:423-431` (solo `is_admin()` cambia) |
| Dueño del pedido (`customer_id`) | Postgres | `fase4:234`, `:561` (`auth.uid()`, nunca el parámetro) |
| Consentimiento y fecha | Postgres | `fase4:306-314`, `:582-583` (`now()`) |
| Alergias solo con autorización | Postgres | `fase4:316-321` y constraint `orders_allergy_needs_consent` (`fase4:59-61`) |
| Cédula por módulo 10; RUC por formato | Navegador avisa (`lib/validation.ts:117-121`) y Postgres decide (`ruc:26-40`, `fase4:337-341`) |
| Stock y concurrencia | Postgres | `FOR UPDATE … order by id` (`fase4:507`) |
| Límites de intentos | Postgres | `fase1:105-123`, `client_ip()` `fase1:72-88` |
| Teléfono obligatorio, dirección en domicilio, formas de pago por tipo | **Solo navegador** al escribir esto; desde H06b el teléfono y la dirección, y desde 1.7 las formas de pago del público por tipo, los decide Postgres (`docs/03`, «Formas de pago del público»; D42) | `stepError` (`lib/guided-order-pure.ts`), `panelStepError` (`lib/panel-order-pure.ts`) y `allowedPayments` (`lib/order-flow-pure.ts`); los validadores del checkout viejo (`checkoutFormError`, `adminDetailsError`) se borraron el 4-nov (D107.1), sección 1b-quater de `create_order` en `20261015050000` (`docs/26` validacion-entradas-1, -2; clean-code-19, revertido en 1.7) |

**Validaciones y errores.** Códigos en `lib/types.ts:211-228`; mensajes en `es.json:522-539` (`errors.create_order.*`). En español se muestra el `message` del servidor; en otros idiomas, la clave por código (`CheckoutSheet.tsx:195-201`).

| `error` | Cuándo | Cita en `fase4` |
| --- | --- | --- |
| `rate_limited` | más de 10/min o 40/h por IP, o 10/h por teléfono; no al admin | `:266-274` |
| `invalid_input` | formato, textos largos, mesa fuera de 1–9, personas fuera de 1–50, URL de comprobante ajena, nota de ítem > 300 | `:277-280`, `:323-335`, `:343-347`, `:355-368`, `:403-409` |
| `invalid_order_type` / `invalid_payment_method` / `invalid_billing_type` | valor fuera del enum | `:282-298` |
| `missing_name` | sin nombre | `:300-304` |
| `missing_consent` | público sin versión de política, o alergia sin `health_consent` | `:311-321` |
| `invalid_billing_id` | factura con cédula o RUC inválidos | `:337-341` |
| `invalid_reservation` | reserva sin fecha o pasada (tolerancia 5 min) | `:349-354` |
| `empty_cart` / `too_many_items` | carrito vacío (salvo reserva del admin) / más de 50 líneas | `:370-382` |
| `invalid_items` / `invalid_quantity` | id no uuid, plato inactivo o sin precio / cantidad fuera de 1–99 | `:384-401`, `:479-482`, `:512-515` |
| `invalid_total` | total ≤ 0 | `:484-487` |
| `too_many_unpaid` | 5 pedidos sin pagar activos con el mismo teléfono en 24 h | `:411-421` |
| `out_of_stock` | un ingrediente no alcanza; trae `item`, `ingredient`, `available`, `needed` | `:517-533` |
| `internal_error` | cualquier excepción; todo se revierte | `:605-609` |

Lo que ve la persona: toast con el mensaje y, si se agotó algo, un toast más largo (`CheckoutSheet.tsx:296-298`). Fallo de red: `errors.network` (`es.json:513`) por `useFriendlyError` (`lib/i18n/use-errors.ts:11-19`).

**Eventos y bitácora.** `order_events` recibe `creado` con `to_status` y `to_payment` por el trigger `log_order_event` (`funciones:268-270`, `storage:49-52`). Desde G01 las acciones sensibles van además a `audit_log` (regla 20 de `docs/21`); un pedido normal no es acción sensible.

**Datos personales y plazo.** Nombre, teléfono, dirección, referencia, notas, alergias (dato de salud), datos de factura, comprobante, `consent_version` y `consent_at`. Contacto: 90 días contados desde `created_at`, solo en pedidos ya cerrados (`entregado` o `cancelada`, `fase4:794-798`); facturación: 7 años desde `created_at` (`:828-835`); montos sin límite (`docs/02` §Conservación; `lib/legal.ts:49-51`). Lo retira `anonymize_old_orders` (3.10).

**Pruebas que lo cubren hoy.** `verif` §5 (precios, variantes, combo, rechazos, `verif:263`), §5b (10/min por IP y `too_many_unpaid`, `verif:500-547`), §6 (20 pedidos contra 10 unidades, `verif:549-616`), §7b (consentimiento y alergia, `verif:669-693`); e2e `tests/e2e/pedidos.spec.ts:23-53` (invitado, mesa 3, efectivo); unitarias `tests/unit/errores-sql.test.ts:38-52` (T7) y `tests/unit/cart-store.test.ts:26-64`. Faltan: 40/h y 10/h por teléfono (`docs/26` pruebas-19) y carrito con basura (pruebas-14), que llegan en H06c; el camino del comprobante en CI (pruebas-2) llega en H14 (`docs/21`, tabla al final del bloque 2c).

**Casos borde.** Doble envío tras corte de red crea dos pedidos (rutas-errores-5 → `client_ref`, H06b, DR42). `X-Forwarded-For` inventado salta los topes por IP (seguridad-bd-1 → H06b). Teléfono «abc» pasa (validacion-entradas-1). Domicilio sin dirección pasa por la API (validacion-entradas-2). `?tipo=` inválido (rutas-errores-9 → H06d con `parseOrderType`; H13a lo reordena en `useMenuFilter`). Carta caída cae al catálogo con ids `local-…` y el rechazo llega al final (rutas-errores-8 → H06d). Reserva para el año 9999 (validacion-entradas-13). Correo de factura sin formato (validacion-entradas-18). `billing_email` guardado en consumidor final (seguridad-bd-14). La versión de la política la manda el navegador y el servidor no la contrasta (seguridad-bd-6 → `privacy_version` en `app_settings`, H06b/H07).

### 3.2 Seguimiento del pedido (`track_orders`)

**Objetivo.** Que un invitado vea su pedido sin abrir `orders` al público. La «llave» es el uuid del pedido (`app/(public)/pedido/[id]/page.tsx:14-18`).

**Pasos.** El navegador lee los ids recordados (`lib/order-tracking.ts:87-97`; máximo 20, 30 días, solo los de 3 días se consultan en segundo plano) y llama `track_orders(uuid[])` (`components/public/OrderTracker.tsx:109-144`, `GuestOrdersView.tsx:32-47`, `OrderNotifications.tsx:75-97`). Postgres aplica 60/min por IP (`fase1:553-556`), recorta a 20 ids (`fase1:577`) y devuelve solo campos seguros: sin teléfono, dirección, facturación ni comprobante (`fase1:562-575`). El tracker avisa cuando cambia el estado o se confirma el pago (`OrderTracker.tsx:127-140`) y deja de consultar al terminar (`:155-157`; `isFinalStatus`, `lib/order-tracking.ts:117-119`). Con cuenta, `/mis-pedidos` lee `orders` por RLS y escucha Realtime (`app/(public)/mis-pedidos/page.tsx:50-54`, `components/RealtimeOrders.tsx:30-51`).

**Errores.** Red o Postgres: `tracking` conserva el pedido si ya estaba cargado (`useTrackedOrder` en `lib/use-tracked-order.ts`, desde H31b). Id inexistente: `tracking.not_found` (`es.json:367`). Lista de invitado: `my_orders.load_failed` (`es.json:389`).

**Datos personales.** Devuelve `customer_name` y los ítems; nada más. Hasta que se anonimice, cualquiera con el enlace ve el nombre.

**Pruebas.** Ninguna directa hoy (`docs/26` pruebas-1): la e2e solo mira la URL (`pedidos.spec.ts:52`). H06c agrega `verif` §5c y la e2e que ve el plato y el código corto. Unitarias de las claves y del recuerdo local: `tests/unit/order-tracking.test.ts:25-70`.

**Casos borde.** El límite 60/min devuelve `[]` y se muestra como «no encontrado» (rutas-errores-1 → H06b). `/pedido/<no-uuid>` responde 200 y sigue consultando cada 10 s (rutas-errores-4, validacion-entradas-10 → H06d, `notFound()`). Ids corruptos en `localStorage` tumban toda la llamada (rutas-errores-14). Sin JavaScript, spinner infinito (rutas-errores-16). Nunca llamar `track_orders` desde el servidor de Next: todas las visitas compartirían una IP (`docs/26` §5.2).

### 3.3 Pedido desde el panel

**Objetivo.** Que el pedido del local pase por la misma función que el público, para que descuente stock y quede auditado (`docs/09` D4).

**Precondiciones.** Sesión de admin (`app/admin/(panel)/layout.tsx:18-29`).

**Pasos.**

```mermaid
sequenceDiagram
  autonumber
  participant A as Admin (NewOrderModal)
  participant P as Postgres (create_order)
  A->>A: valida nombre, platos, reserva, direccion, mesa
  A->>P: rpc create_order con status y payment_status
  P->>P: is_admin() true, sin limites ni consentimiento
  P->>P: acepta status permitido y payment_status
  P->>P: precios desde la base, stock, paid_at = now() si pagada
  P-->>A: ok true o ok false con message
  A->>A: toast y refresh de la lista
```

Referencias: desde el pedido guiado del panel (6.1 C), `NewOrderModal.tsx` solo envuelve «Nueva orden»; el `p_order` lo arma `buildAdminOrderPayload` (`lib/order-payload-pure.ts:203`), que desde F-246 (28-oct) manda `status: "preparando"` esté cobrada o no (`:217`; antes la cobrada nacía `entregado` y no pasaba por la cocina) y `payment_status` según se cobre (`:218`). En Postgres: exención de límites y consentimiento `fase4:266`, `:311`; estados admitidos `:423-431` (`cancelada` nunca al crear); `paid_at` `:566`.

**Dónde se decide.** Igual que 3.1; además el estado y el pago los acepta Postgres solo si `is_admin()`. La reserva sin platos solo la admite el admin (`fase4:370-377`).

**Validaciones y errores.** Mismos códigos de 3.1. El panel muestra `friendlyError` para fallos técnicos (`lib/errors.ts:96-104`) y el `message` del servidor para rechazos (`NewOrderModal.tsx:151`).

**Eventos.** `creado` con el estado real que fijó el admin (`funciones:268-270`). Hoy el pedido queda con `customer_id` del admin (`fase4:561`); H11 lo pasa a `created_by` y deja `customer_id` NULL.

**Datos personales.** Nombre y teléfono del cliente del local; sin consentimiento (`consent_version` NULL, `docs/02` §orders). Mismo plazo de 90 días.

**Pruebas.** e2e `tests/e2e/pedidos.spec.ts:55-80` (admin crea «para llevar»). `verif` §4 (`verif:201`) comprueba las escrituras del admin.

**Casos borde.** El total del modal suma `+2` por combo y la base usa `combo_extra_price` (clean-code-2 → H13b). Con G03, crear desde el panel exigirá `orders.create` y la sucursal del panel (G02, G03).

### 3.4 Cobro y pagos

**Objetivo.** Registrar cómo y cuándo se cobró, separado del estado de cocina (`payment_status` independiente de `status`, `tablas:212-214`).

**Métodos.** `efectivo`, `tarjeta`, `transferencia`, `pendiente` (`20261007100000_extensiones_y_tipos.sql:37`). Hasta 1.7 la web ofrecía efectivo solo para comer en el local y transferencia por defecto, y el panel aceptaba efectivo en todo tipo: era una preferencia de la web, no una regla de negocio (`docs/26` clean-code-19). **Desde 1.7 sí lo es para el público** (D42; `allowedPayments` en `lib/order-flow-pure.ts` es el espejo de la web, y el panel usa `useOrderDetails` sin opciones de pago, así que acepta cualquier forma): `create_order` acepta en la mesa efectivo, transferencia y tarjeta en el local; para llevar, transferencia y tarjeta (y efectivo si el dueño lo enciende); a domicilio, transferencia (y efectivo contra entrega si lo enciende); en reservas, solo transferencia; toda transferencia con comprobante. El panel sigue registrando cualquier forma (`docs/03`, «Formas de pago del público»).

**Estados del pago.**

```mermaid
stateDiagram-v2
  [*] --> pendiente: create_order (publico) o admin sin cobrar
  [*] --> pagada: admin crea cobrando (paid_at = now())
  pendiente --> pagada: OrderCard togglePayment (paid_at del navegador)
  pagada --> pendiente: OrderCard togglePayment (paid_at = null)
  pendiente --> reembolsada: solo por SQL o create_order del admin
  pagada --> reembolsada: solo por SQL o create_order del admin
```

**Pasos (transferencia).** 1) El cliente ve banco, cuenta y titular por `get_payment_settings()` (`fase1:153-169`; omite la cédula del titular si `show_holder_id = false`, `:163`). 2) Sube el comprobante antes de `create_order` (3.1). 3) El admin abre «Ver comprobante de transferencia» (`components/admin/OrderCard.tsx:446-453`, URL pública) y marca «Cobrada»: `UPDATE orders` con precondición `.eq("payment_status", actual)` (`OrderCard.tsx:195-222`; `paid_at` y `payment_verified_at` con la hora del navegador, `:199-206`). 4) Si otra pantalla ya cambió el pago, 0 filas → `STALE_MESSAGE` y recarga (`:171`, `:215-219`). El cliente recibe «¡Tu pago fue confirmado!» por `track_orders` o Realtime (`OrderTracker.tsx:135-138`; `es.json:359`).

**Pasos (efectivo).** El admin crea cobrando («Orden pagada creada») o marca «Cobrada» después. No hay turno de caja hoy (3.13).

**Dónde se decide.** Quién puede cambiar `payment_status`: solo el admin (`rls:109-112`); un cliente que lo intenta no cambia nada (`verif:1041-1050`). La URL del comprobante debe ser del bucket propio (`is_receipt_url`, `tablas:29-36`, constraint `tablas:245`). Un comprobante huérfano se encola con `discard_receipt` (`fase2:14-42`: patrón `:20-24`, 20/min por IP `:25-28`, `in_use` si algún pedido lo referencia `:29-35`).

**Validaciones y errores.** Subida fallida: `checkout.upload_failed` (`es.json:263`). Sin comprobante: `checkout.receipt_required` (`:262`). Cambio pisado: `STALE_MESSAGE` (`OrderCard.tsx:171`). Error técnico del panel: `friendlyError` (`lib/errors.ts:96-104`).

**Eventos.** `pago` con `from_payment` y `to_payment` (`funciones:276-279`). G03 agrega quién confirmó el cobro en el pedido; G05, `cash_session_id` en los cobros en efectivo.

**Datos personales.** El comprobante es una imagen bancaria del cliente: bucket público para leer por URL (riesgo aceptado, `docs/09` D17); pasa a privado con URL firmada en H14. Se borra por la cola a los 90 días (3.10).

**Pruebas.** `verif` §3 bucket (`verif:161`), §4 admin (`:201`), §8 «cliente NO marca su pedido como pagado» (`:1041-1050`). Faltan: cobrar desde la tarjeta (pruebas-10 → H17), `discard_receipt` (pruebas-3 → H06c), camino del comprobante en CI (pruebas-2 → H14).

**Casos borde.** `paid_at` sale del reloj del dispositivo y mueve «cobrado hoy» (seguridad-bd-13 → trigger en H06b). Subida sin tope ni vínculo con el pedido (seguridad-bd-2 → H14). Extensión por nombre de archivo y no por MIME (validacion-entradas-8, -9 → H06d, H14). Host del bucket fijo en una función `IMMUTABLE`: en CI ningún comprobante pasa (seguridad-bd-3 → H14). `discard_receipt` encola rutas inexistentes (seguridad-bd-12 → H06b). Badges «pagado / sin pagar» casi invisibles en tema claro (i18n-a11y-perf-1 → H06d).

### 3.5 Estados de cocina y entrega

**Objetivo.** Avanzar el pedido en cocina y devolver o volver a reservar el stock sin tocarlo a mano (`docs/03` §Stock al cancelar).

**Máquina de estados.** El trigger `order_status_guard` (`funciones:158-222`, `BEFORE UPDATE OF status`, `storage:39-42`) impone solo dos cosas: desde `cancelada` únicamente `nueva` o `preparando` (`:176-179`), y el stock. Entre estados activos el admin se mueve libre; el botón de la tarjeta sugiere el siguiente paso según el tipo (`OrderCard.tsx:115-125`).

```mermaid
stateDiagram-v2
  [*] --> nueva
  nueva --> preparando: Confirmar
  preparando --> motorizado: domicilio
  preparando --> retirada: para llevar
  preparando --> entregado: restaurante o reserva
  motorizado --> entregado
  retirada --> entregado
  nueva --> cancelada: devuelve stock una vez
  preparando --> cancelada: devuelve stock una vez
  motorizado --> cancelada: devuelve stock una vez
  retirada --> cancelada: devuelve stock una vez
  entregado --> cancelada: devuelve stock una vez
  cancelada --> nueva: re-reserva o rechaza
  cancelada --> preparando: re-reserva o rechaza
  entregado --> [*]
```

**Pasos.** El panel hace `UPDATE orders SET status` con `.eq("status", actual)` (`OrderCard.tsx:173-193`); si 0 filas, avisa y recarga. Cancelar es el mismo camino (`:224-227`). Eliminar es `DELETE` (`:229-239`).

**Dónde se decide.**

| Transición | Postgres | Cita |
| --- | --- | --- |
| → `cancelada` | devuelve `stock_consumed` si `stock_restored_at` es NULL y lo marca | `funciones:182-192` |
| `cancelada` → `nueva`/`preparando` | bloquea por id, verifica que alcance, re-descuenta, limpia `stock_restored_at`; si no alcanza, `P0001` con el ingrediente | `funciones:195-219` |
| `cancelada` → otro | rechazado con `P0001` | `funciones:176-179` |
| `DELETE` | `restore_stock_on_delete` devuelve el snapshot si seguía descontado | `funciones:227-242`, `storage:44-47` |
| Nacer `cancelada` | imposible: `create_order` no lo admite | `fase4:425` |

**Validaciones y errores.** Los `P0001` del trigger llegan ya redactados y se muestran tal cual (`lib/errors.ts:75-77`, `:87-91`); por ejemplo «No se puede reactivar el pedido: no alcanza el stock de …». Otros errores: `friendlyError`. Cambio pisado: `STALE_MESSAGE`.

**Eventos.** `estado` con `from_status`/`to_status` (`funciones:272-275`); `eliminado` con `total` y **nombre del cliente** en `note` (`funciones:253-255`; seguridad-bd-4 → H11 lo quita). Realtime recarga la lista del panel en cada cambio (`components/RealtimeOrders.tsx:30-51`).

**Datos personales.** No agrega datos. El borrado deja el nombre en `order_events.note` sin plazo (seguridad-bd-4).

**Pruebas.** `verif` §7 (`verif:618-667`): cancelar 10 devuelve 10, cancelar dos veces no duplica, reactivar 3 descuenta 3, reactivar sin stock se rechaza, `cancelada → entregado` se rechaza, borrar devuelve stock, pista `creado → estado → eliminado`. Falta la e2e de la tarjeta (pruebas-10 → H17).

**Casos borde.** Pedidos que nadie cierra conservan datos sin plazo (seguridad-bd-5, DR39 → H06b/H08). Lista del panel recortada a 200 sin aviso (`app/admin/(panel)/ordenes/page.tsx:35`; i18n-a11y-perf-11 → H33). El panel ignora `error` y muestra «No hay órdenes» (rutas-errores-7 → H06d). Con G03, cambiar el estado pedirá permiso dentro del alcance de sucursal (`docs/25` §6.2; qué marca cocina es DR34).

### 3.6 Entrega a domicilio asistida ⬜ H17

**Objetivo.** Que el restaurante siga llamando a su motorizado, con ayuda del sistema: abrir el pin en Maps o Waze, mandar el WhatsApp ya escrito y registrar quién entregó y cuánto costó (`docs/21` H17).

**Precondiciones.** `order_delivery` con pin y sector (H15a), política v1.1 publicada (H07 o H14) y `module_envios` encendido (H14).

**Pasos planificados.**

```mermaid
sequenceDiagram
  autonumber
  participant A as Admin (DispatchPanel)
  participant P as Postgres (dispatch_order)
  participant M as Motorizado (WhatsApp)
  participant C as Cliente (track_orders)
  A->>A: elige motorizado y costo
  A->>P: dispatch_order(order_id, driver_id, driver_cost)
  P->>P: exige el estado valido (misma precondicion de docs/03)
  P->>P: guarda driver_id, dispatched_at, driver_cost y pasa a motorizado
  P-->>A: ok true o ok false con message
  A->>M: wa.me con codigo corto, direccion, pin, monto y forma de pago
  C->>P: track_orders ve En camino
  A->>P: registra delivered_at y driver_paid_at
```

**Dónde se decidirá.** Estado y datos del despacho en `dispatch_order` (atómica, SQL); tarifa por sector en `create_order` si DR22 = sí; costo del motorizado a finanzas por `delivery_costs(from,to)` (H17). El mensaje de WhatsApp **no** lleva cédula, alergias ni datos de factura (H17, unitaria prevista).

**Errores previstos.** Despachar en estado inválido → `{ok:false}`; `module_disabled` si el módulo está apagado (H14).

**Eventos.** `estado` → `motorizado` por el trigger actual; G01 suma la bitácora si se considera acción sensible (dinero del motorizado).

**Datos personales y plazo.** Alias y teléfono del motorizado (tercero, con su permiso), borrados al desactivarlo según DR20; columnas del despacho cubiertas por `anonymize_old_orders`, `export_my_data` y `delete_my_account` (H17 «Terminado cuando»). Hoy `delivery_fee` existe pero no se calcula (`docs/03` §Gotchas).

**Pruebas que trae.** `verif`: despachar en estado inválido falla; anon no ve motorizados; plazo del motorizado con fechas simuladas; e2e que despacha y ve «En camino»; e2e que cobra, cancela y elimina (pruebas-10).

**Casos borde.** Si la tarifa entra al total cambia la definición de ingresos (`docs/05` §Definiciones; riesgo de H17). Sin pin se usa el texto de la dirección.

### 3.7 Compra e inventario, compras del hogar y borrado

**Objetivo.** Registrar el gasto y sumar al inventario en una transacción; borrar una compra devuelve lo que sumó (`docs/04`).

**Precondiciones.** Sesión de admin (`compras:53-55`, `:136-138`).

**Pasos.**

```mermaid
sequenceDiagram
  autonumber
  participant A as Admin (PurchaseForm / PurchaseRow)
  participant S as lib/services/purchases.ts
  participant P as Postgres
  A->>S: registerPurchase(input)
  S->>P: rpc register_purchase(p, p_apply_stock)
  P->>P: valida scope, nombre, cantidad, precio, notas
  P->>P: si hogar, nunca toca inventario
  P->>P: si aplica, suma relativa o crea el item en otros
  P->>P: inserta purchases con scope y stock_applied
  P-->>A: ok true o ok false con message
  A->>S: deletePurchase(id)
  S->>P: rpc delete_purchase(id)
  P->>P: bloquea la compra y el item, resta sin bajar de 0, borra
  P-->>A: ok true con message
```

Referencias: formulario `components/admin/PurchaseForm.tsx:80-107`; servicio `lib/services/purchases.ts:35-51`, `:54-60`; fila `components/admin/PurchaseRow.tsx:33-44`. Función: validaciones `compras:63-79`; hogar `:82-85`; stock `:87-103`; inserción `:105-108`. Borrado: `:143-160`; mensajes `:162-168`.

**Dónde se decide.** Todo en Postgres: `scope` (`compras:63-67`), suma relativa (`:92-94`, sin leer-modificar-escribir), `stock_applied` (`:82`, `:107`), `purchases.total` generada (`tablas:187`), `quantity >= 0` (`tablas:152`). La fecha la manda el navegador en hora de Ecuador (`PurchaseForm.tsx:93`). La edición manual del stock sigue siendo un `UPDATE` directo (`components/admin/InventoryRow.tsx:122-137`; H34 lo pasa a `adjust_stock`).

**Validaciones y errores.**

| `error` | Cuándo | Cita |
| --- | --- | --- |
| `forbidden` | sin `is_admin()` | `compras:53-55`, `:136-138` |
| `invalid_input` | scope raro, nombre vacío o > 120, precio negativo, notas > 500 | `:65-79` |
| `invalid_quantity` | cantidad ≤ 0 | `:71-73` |
| `invalid_items` | el ítem elegido ya no existe | `:95-97` |
| `not_found` | la compra ya no existe | `:144-146` |
| `internal_error` | excepción | `:111-114`, `:171-174` |

El panel muestra el `message` del servidor (`PurchaseRow.tsx:39-42`; «el stock quedó en 0», «revisa a mano el inventario», `compras:162-168`).

**Eventos.** Ninguno hoy: `order_events` solo audita pedidos. Desde G01, las acciones de dinero entran a `audit_log` (regla 20); H34 agrega movimientos de inventario con costo (`docs/17`).

**Datos personales.** Ninguno. Las compras del hogar son datos del dueño en la misma tabla, protegidos por la policy de admin (`docs/05` §Seguridad); se separan si entra personal con acceso parcial.

**Pruebas.** `verif` §7c (`verif:767`): hogar no toca inventario ni `daily_points`, borrado con stock; e2e `tests/e2e/compras.spec.ts:9`; `verif:1051-1060` «un cliente NO puede borrar compras».

**Casos borde.** Compra anterior a H05: `stock_applied` NULL, no se toca el stock y el mensaje lo dice (`docs/09` D24). Unidad sin tope, precio que desborda, fecha futura → `internal_error` sin causa (validacion-entradas-14: `docs/26` lo marca «nuevo» sin fase y `docs/21` H06b no lo lista; queda sin fase asignada). Campo de stock vacío lo deja en 0 (validacion-entradas-5 → H06d). Compra mixta del mercado se registra como dos compras (decisión del dueño, `docs/21` §7).

### 3.8 Receta y producción (`set_recipe`)

**Objetivo.** Fijar qué consume una unidad de cada plato y el objetivo de producción, en una transacción (`docs/04` §Recetas).

**Pasos.** `ProductionPanel` rechaza filas a medias (sin ingrediente o con cantidad ≤ 0) y llama `set_recipe(menu_item, target, rows)` por `saveRecipe` (`components/admin/inventory/ProductionPanel.tsx`, `lib/services/inventory.ts`; desde H31b). Postgres valida (`funciones:735-748`), actualiza `target_batch` (`:750-755`), borra los ingredientes ausentes (`:757-761`) y hace upsert de los enviados (`:763-767`).

```mermaid
flowchart LR
  A["Admin edita receta y objetivo"] --> B["rpc set_recipe"]
  B --> C{"is_admin y filas validas"}
  C -->|no| D["ok false: forbidden / invalid_input / invalid_items"]
  C -->|si| E["target_batch + delete ausentes + upsert"]
  E --> F["create_order descuenta por recipes"]
  F --> G["Minimo efectivo = max(min_quantity, objetivos)"]
```

**Dónde se decide.** Receta y objetivo en Postgres. El «mínimo efectivo» y los 5 niveles de alerta se calculan en el navegador, dos veces (`docs/04`; clean-code-11 → H31b).

**Errores.** `forbidden` (`funciones:735-737`), `invalid_input` (`:738-748`), `invalid_items` (`:753-755`), `internal_error` (`:771-774`). Ingrediente repetido cae en `internal_error` «No se pudo guardar la receta» (validacion-entradas-6 → H06b).

**Eventos.** Ninguno hoy.

**Datos personales.** Ninguno.

**Pruebas.** `verif:558-571` («set_recipe (RPC transaccional)») y la concurrencia que depende de ella (§6).

**Casos borde.** Un plato sin receta se vende sin límite (`docs/09` D3; `recipes` vacía en producción, `docs/10` §Bloqueantes). Borrar la cantidad quita el ingrediente en silencio (validacion-entradas-7 → H06d). `MenuItemRow` borra `recipes` a mano antes de borrar el plato aunque la FK es cascade (clean-code-4 → H28).

### 3.9 Registro, login y recuperación de contraseña

**Objetivo.** Cuenta de cliente con lo mínimo; el rol nace siempre `cliente` (`fase4:644`; `docs/09` D15).

**Registro.**

```mermaid
sequenceDiagram
  autonumber
  participant N as Navegador (/registro)
  participant A as Supabase Auth
  participant T as Trigger handle_new_user
  N->>N: nombre, correo, contrasena >= 10, telefono y cedula opcionales, casilla
  N->>A: signUp con metadatos y consent_version
  A->>T: after insert on auth.users
  T->>T: crea profiles como cliente con consent_at = now()
  T->>T: borra phone y cedula de raw_user_meta_data
  A-->>N: cuenta creada
  N->>A: signInWithPassword
  alt Confirm email activo
    A-->>N: error, pantalla Confirma tu email
  else
    A-->>N: sesion, redirige a next
  end
```

Referencias: validación `app/(public)/registro/page.tsx:47-68`; `signUp` `:77-90`; errores `:96-123`; intento de login `:126-136`. Trigger `fase4:622-666` (consentimiento `:628-632`, `:645-646`; cédula por algoritmo `:642-643`; minimización `:656-664`). `guard_profile` deja pasar el insert del trigger por `ojo.bypass_profile_guard` (`fase4:183-186`).

**Login.** `/login` (clientes): `signInWithPassword` (`app/(public)/login/page.tsx:42-46`), destino `?next=` saneado con `safeInternalPath` (`:29`). `/admin/login`: alias «Admin» → correo fijo en el bundle (`app/admin/login/page.tsx:26-28`; rutas-errores-10 → G01) y un solo mensaje para todo fallo (`:36-39`). Protección del panel: `proxy.ts:11-19` → `lib/supabase/middleware.ts:37-54` (sin sesión → `/admin/login`; sin rol admin → `/`) y de nuevo en `app/admin/(panel)/layout.tsx:18-29`. La verdad está en RLS (`docs/06` §Cómo se protege).

**Recuperación.** `/recuperar-contrasena` → `resetPasswordForEmail` con `redirectTo` a `/actualizar-contrasena` (`app/(public)/recuperar-contrasena/page.tsx:27-33`). Esa página espera la sesión del enlace (`actualizar-contrasena/page.tsx:23-32`) y llama `updateUser({password})` (`:46`). Todo lo hace Supabase Auth; no hay tokens propios (`docs/06` §Recuperación).

**Dónde se decide.** Rol y correo: trigger `guard_profile` (`fase4:188-208`, INSERT y UPDATE) porque RLS filtra filas, no columnas. Cédula: `is_valid_billing_id` (`fase4:192-194`, `:209-213`). Contraseña mínima 10: navegador (`lib/validation.ts:129`) y dashboard de Supabase (`docs/08` §Configuración pendiente; local `supabase/config.toml:189`). Límites de intentos del login y el registro: los de Supabase Auth (`docs/00` S8).

**Validaciones y errores.** Registro: `auth.register.*` (`es.json:449-483`): `already_registered` (`:455`), `email_rate_limited` (`:454`), `profile_failed` (`:456`), `consent_required` (`:482`), `pending_title` (`:462`). Login: `auth.login.invalid_credentials` (`:433`), `email_not_confirmed` (`:434`). Recuperación: `auth.recover.sent_toast` (`:487`); `auth.update.mismatch` (`:500`), `updated` (`:501`), `verifying` (`:504`). Errores técnicos por `errorKey` (`lib/errors.ts:57-85`).

**Eventos.** Supabase registra entradas y salidas en `auth.audit_log_entries` (`docs/21` G01). Cambios de rol: desde G01 en `audit_log`.

**Datos personales y plazo.** Correo, nombre, teléfono y cédula opcionales, `consent_version`/`consent_at`; viven mientras exista la cuenta (`docs/02` §Conservación). Teléfono y cédula no viajan en el token (`fase4:656-664`).

**Pruebas.** e2e `tests/e2e/smoke.spec.ts:98` (casilla del registro), `:58` (panel sin sesión → login), `:64` (`?next=` externo). `verif` §8: «cliente NO se asciende a admin», «NO cambia su correo», «solo ve su perfil» (`verif:981-1009`). Unitarias `tests/unit/validation-y-errores.test.ts:23-37` (`safeInternalPath`), `:39-87` (cédula, RUC, teléfono). **No** se prueba el `signUp` real con metadatos (pruebas-8 → H06c).

**Casos borde.** «Confirm email» activo: quien se registra no entra hasta confirmar (DR21: se mantiene con SMTP propio, DR25). Enlace de recuperación vencido: «Verificando enlace…» para siempre (rutas-errores-6 → H06d). Sesión vencida en `/admin/inventario` pierde el destino (rutas-errores-13 → G01). Un usuario sin fila puede crear su perfil con otro correo (seguridad-bd-10). Un cliente que entra a `/admin` ve `/` (sin e2e, pruebas-9 → G01).

### 3.10 Derechos LOPDP y conservación

**Objetivo.** Acceso y portabilidad, rectificación, eliminación y plazos de conservación sin escribirle a nadie (`docs/09` D20).

**Rectificación.** `AccountPanel.save` actualiza nombre, teléfono y cédula (por `updateMyProfile` de `lib/services/account.ts`, desde H31b); `guard_profile` valida la cédula y protege rol y correo (`fase4:199-219`). Aceptar la política vigente escribe solo `consent_version`; la fecha la pone el trigger (`AccountPanel.tsx:59-69`, `fase4:214-219`).

**Acceso (`export_my_data`).** Devuelve cuenta, perfil sin `role`, pedidos con ítems (sin `stock_consumed`) y eventos (`fase4:671-699`); el navegador descarga un JSON (`AccountPanel.tsx:71-85`). Grant solo a `authenticated` (`fase4:698-699`, `privilegios:34`).

**Eliminación (`delete_my_account`).**

```mermaid
sequenceDiagram
  autonumber
  participant N as Mi cuenta (AccountPanel)
  participant P as Postgres (delete_my_account)
  participant Q as receipt_cleanup_queue
  participant A as auth.users
  N->>N: window.confirm con account.delete_confirm
  N->>P: rpc delete_my_account
  P->>P: rechaza sin sesion o si es admin (forbidden)
  P->>Q: encola las rutas de sus comprobantes
  P->>P: anonimiza sus pedidos y notas por item, anonymized_at = now()
  P->>A: delete from auth.users (cascade a profiles)
  P-->>N: ok true, orders_anonymized, receipts_queued
  N->>N: signOut y vuelve al inicio
```

Referencias: `deleteMyAccount` en `lib/services/account.ts` (cierra la sesión si la base borró la cuenta); `fase4:711-716` (forbidden), `:725-731` (cola), `:733-744` (anonimiza 13 columnas), `:746` (borra la cuenta).

**Conservación (`anonymize_old_orders`).** Desde Panel → Datos personales, botón «Aplicar ahora» (`DataRetentionPanel` → `runRetentionNow` de `lib/services/retention.ts`, sin argumentos: desde H07 los plazos salen de `app_settings`). Postgres exige admin (`fase4:784-787`), mínimo 30 días y 1 año (`:788-791`), toma pedidos `entregado`/`cancelada` creados hace más de N días (`:794-798`), encola comprobantes (`:801-807`), retira contacto y alergias, deja `Cliente` si es consumidor final (`:810-818`), limpia notas de ítems (`:820-821`), escribe `anonimizado` (`:823-825`) y borra la facturación de más de 7 años (`:828-835`). Los archivos de la cola los borra el admin por la API de Storage y marca `processed_at` (`DataRetentionPanel.tsx:44-76`; Supabase no deja borrar objetos desde SQL, `tablas:313-317`). El contador «pedidos cerrados con contacto por retirar» usa la misma regla (`app/admin/(panel)/datos/page.tsx:31-36`). **Hoy (D63 y D64, migración `20261029240000`):** el contacto lo retira `anonymize_expired_contact`, que llaman la corrida mensual (`run_scheduled_retention` v15, también desde «Aplicar ahora») y la tarea diaria `contact-retention-daily`; toma los pedidos creados hace más de N días **cerrados o no** (la cuenta de una reserva abierta, también desde su fecha) y vacía además las alergias de las líneas. El contador es «pedidos con contacto por retirar», con la misma regla (`expiredContactOr` en `lib/retention-pure.ts`, que usa `lib/personal-data.ts`).

```mermaid
flowchart LR
  A["Aplicar ahora (admin)"] --> B["anonymize_old_orders(90, 7)"]
  B --> C["pedidos cerrados de mas de 90 dias: contacto, alergias y comprobante fuera"]
  B --> D["facturas de mas de 7 anios: billing_* fuera"]
  C --> E["receipt_cleanup_queue"]
  E --> F["Borrar de Storage (admin, API)"]
  B --> G["order_events: anonimizado"]
  H["H08: pg_cron mensual run_scheduled_retention"] -.-> B
```

**Dónde se decide.** Todo en Postgres. Los plazos los decide la base desde H07 (`app_settings`, Configuración → Datos); el navegador ya no los manda. La política vigente es una constante (`lib/legal.ts:46`); H06b/H07 la llevan a `app_settings`.

**Validaciones y errores.** `forbidden`, `invalid_input` (plazos mínimos), `internal_error` (`fase4:784-791`, `:840-844`); `delete_my_account`: `forbidden` para sesión nula o admin (`fase4:711-716`). Pantalla: `account.delete_confirm` (`es.json:427`), `deleted` (`:429`), `downloaded` (`:423`), `consent_saved` (`:419`).

**Eventos.** `anonimizado` con la nota del plazo (`fase4:823-825`). `delete_my_account` **no** deja evento propio (solo `anonymized_at`). Desde G01: descargas del panel y anonimizaciones manuales en `audit_log`.

**Datos personales y plazo.** Tabla completa en `docs/02` §Conservación. Huecos conocidos: `billing_email` sin finalidad en consumidor final, `order_events.note` con nombre, pedidos abandonados sin plazo, versión de la política sin contraste (`docs/26` P10; regla D10 de `docs/00`).

**Pruebas.** `verif` §7b (`verif:669-765`): consentimiento y alergia; el público no ejecuta `anonymize_old_orders`; pedido de 100 días queda sin nombre, teléfono, dirección ni alergia, con monto y rastro (solo en local, `verif:701`). `verif` §8: `export_my_data` por forma, `delete_my_account` anonimiza y la cuenta ya no entra (`verif:1061-1090`). Columna por columna, la rama de 7 años, `invalid_input` e idempotencia llegan en H06c (pruebas-5, -6, -7; regla T8).

**Casos borde.** Pedidos en `nueva`/`preparando` que nadie cerró nunca se anonimizan (seguridad-bd-5, DR39). «Aplicar ahora» es manual y mensual; bajo pg_cron `is_admin()` sería falso, por eso H08 crea `run_scheduled_retention()` sin `is_admin()` y `retention_runs` con la última ejecución. El cliente lee `stock_consumed` por REST y el export trae el uuid del admin como `actor` (seguridad-bd-11). Cédulas en claro en `profiles.cedula` y `orders.billing_id` (seguridad-bd-15, DR40).

### 3.11 Login único y alta o baja de personal con MFA ⬜ G01, G04, H09

**Objetivo.** Una sola pantalla para entrar; cuentas del personal creadas por el admin sin que nadie vea contraseñas; segundo factor obligatorio (`docs/25` §4 y §6.3).

**Hoy.** Dos logins (`/login` y `/admin/login`), un solo admin, TOTP apagado en el Supabase local (`supabase/config.toml:309-311`) y `is_admin()` sin exigir `aal2` (`funciones:55-66`; seguridad-bd-7).

**Pasos planificados.**

```mermaid
sequenceDiagram
  autonumber
  participant R as Admin o RRHH (Gerencia, Personal)
  participant E as Edge Function staff-accounts
  participant P as Postgres
  participant M as Empleado
  R->>E: alta con nombre, cedula, correo, telefono, rol y sucursal
  E->>P: comprueba has_permission('staff.manage') y aal2
  E->>E: crea el usuario con la API de administracion
  E->>P: staff_members + log_audit
  E-->>R: contrasena temporal, visible una sola vez
  M->>M: /login unico, el servidor lo manda al panel segun su rol
  M->>M: primer ingreso, cambia la contrasena (must_change_password) y registra TOTP
  R->>E: baja el mismo dia, bloquea en Auth y cierra sesiones
  E->>P: terminated_by + log_audit
```

Fuente: G01 (`/login` único con `app/ingreso/route.ts`; `/admin/login` redirige; `audit_log` solo inserción), H09 (`supabase.auth.mfa.enroll/challenge/verify`; `is_admin()` lee `auth.jwt()->>'aal'` detrás de `admin_mfa_required`), G03 (`staff_mfa_required` para todo el personal), G04 (`staff_members`, contraseña temporal, restablecer con huella, baja inmediata, DR33 para la clave `service_role`).

**Dónde se decidirá.** El destino tras el login lo decide una ruta del servidor leyendo el rol en la base (G01); el permiso para crear cuentas, `has_permission()` en Postgres y dentro de la Edge Function (G04); la exigencia de `aal2`, dentro de `is_admin()`/`has_permission()` (H09, G03). Quién restablece a quién: `docs/25` §4 (RRHH y admin para empleados; RRHH, contabilidad y admin para encargados de caja).

**Errores previstos.** Sin `staff.manage` o sin `aal2` → negado en la Edge Function; sesión `aal1` con interruptor encendido → el layout muestra la pantalla del código (H09).

**Bitácora.** Alta, baja, cambio de rol y cada restablecimiento con quién, a quién y cuándo (G01, G04); la contraseña temporal nunca se guarda.

**Datos personales y plazo.** Nombre, cédula, correo, teléfono del personal (`staff_members`); registro de quién tiene credenciales (`docs/25` §5.1); plazo de la bitácora 5 años (G01). Acuerdo de confidencialidad obligatorio antes de ver datos de clientes (LOPDP art. 47.10, `docs/25` §5.1; G09).

**Pruebas que traen.** G01: e2e del cliente que se queda en la web y del admin que llega al panel; `verif` sin UPDATE ni DELETE en `audit_log`. H09: `verif` con JWT simulados `aal1`/`aal2`. G04: contraseña temporal en ninguna tabla ni log; e2e del primer ingreso.

**Casos borde.** Dejar al dueño fuera del panel: por eso H09 va con interruptor apagado y plan de recuperación (segundo admin o SQL Editor). Helper `isAdmin` único en TS antes de exigir `aal2` (clean-code-12 → H09/G03).

### 3.12 Permisos y permiso temporal de caja ⬜ G03

**Objetivo.** Que la base, no el menú, decida qué puede cada persona del panel (`docs/25` §6.2, DR34).

**Hoy.** Un solo permiso: `is_admin()` en todas las policies del panel (`rls`, `fase1`). No hay alcance por sucursal.

**Diseño.**

```mermaid
flowchart LR
  A["staff_roles: persona, rol, sucursal o nodo, vigencia"] --> C["has_permission(key, branch_id)"]
  B["temporary_grants: permiso, sucursal, starts_at, ends_at, granted_by, reason"] --> C
  D["staff_mfa_required y aal2"] --> C
  C --> E["policies de orders, order_items, order_events"]
  C --> F["RPC create_order (orders.create) y confirmar cobro (payments.confirm)"]
  C --> G["my_permissions() arma el menu"]
```

Fuente: G03 (`roles`, `role_permissions`, `staff_roles`, `temporary_grants`; `has_permission` STABLE con EXECUTE para `authenticated` como `is_admin`; `SelectWithCreate` para roles propios, regla 19).

**Permiso temporal de caja.** Lo da el admin o RRHH a un empleado de una sucursal, con inicio, fin y motivo; vence solo y queda quién lo dio (`docs/25` §4; G03). Con él, el empleado crea pedidos, confirma cobros y abre turno (3.13).

**Errores previstos.** Sin permiso → RLS devuelve 0 filas o `forbidden` en la RPC; e2e «sin permiso» al entrar por URL.

**Bitácora.** Cambios de rol y permisos temporales en `audit_log` (regla 20).

**Pruebas que trae.** `verif` con JWT de cada rol: el empleado lee su sucursal y no otra; el encargado crea y cobra; con permiso temporal vigente sí y vencido no; nadie se da más permisos; con el interruptor y sin `aal2`, nada.

**Casos borde.** Rollback: volver a las policies con `is_admin()` (G03). `profiles.role` sigue diciendo si la cuenta es de cliente o del personal y `guard_profile` sigue impidiendo auto-ascensos.

### 3.13 Turno de caja ⬜ G05

**Objetivo.** Apertura con fondo, movimientos con motivo, conteo ciego y revisión de diferencias; los faltantes se registran y **no** se descuentan del sueldo (CT art. 44, `docs/25` §5.2).

```mermaid
stateDiagram-v2
  [*] --> abierta: open_cash_session con fondo inicial (permiso de caja)
  abierta --> abierta: register_cash_movement con motivo
  abierta --> contada: submit_cash_count (ciego, hasta 2 intentos)
  contada --> cerrada: close_cash_session (sin pedidos abiertos)
  cerrada --> revisada: review_cash_session si la diferencia pasa el umbral
  cerrada --> [*]
  revisada --> [*]
```

**Dónde se decidirá.** Esperado y diferencia en SQL; una sola sesión abierta por caja; umbral de revisión y autorización de retiros en Configuración (sin números fijos); `module_caja` apagado por defecto (G05; `docs/25` §6.7).

**Eventos.** Cobros en efectivo guardan `cash_session_id` (G05); `audit_log` para aperturas, cierres y revisiones (regla 20).

**Pruebas que trae.** `verif`: segunda sesión abierta → error; el esperado no sale antes del conteo; empleado sin permiso no abre. e2e de un turno completo.

**Alertas (G05b).**
- **Qué cuenta:** cada anulación en efectivo de una persona, es decir, el
  pedido cancelado, reembolsado, borrado o pasado a otra forma de pago, o la
  devolución en caja. También cada cierre suyo con faltante.
- **Cuándo salta:** con N casos en D días se abre una alerta, que quien ve
  las finanzas revisa con una nota.
- **Qué no ve el cajero:** la diferencia al cerrar ni el umbral de revisión.
- **Para qué:** cruzar las anulaciones con los faltantes sirve para ver un
  patrón, no para cobrarle a nadie (CT art. 44).

**Pendiente del dueño.** Umbral de diferencia y fondo inicial habitual (`docs/21` §7).

### 3.14 Factura electrónica ⬜ H25–H27 (`docs/22`)

**Objetivo.** Emitir, firmar, enviar al SRI y entregar al cliente la factura de un pedido pagado, con numeración sin huecos y 7 años de conservación.

**Hoy.** La web solo recoge los datos de factura (`billing_*`, `tablas:226-230`, `fase4:575-579`) y el restaurante factura fuera del sistema (`docs/00` E1). El RUC se acepta por formato (`ruc:26-40`, D23). El pasaporte (tipo 06) no se admite (`tablas:242`; `docs/22` §5.0 punto 8).

**Cuándo se emite.** Cuando el pedido con datos de factura queda **pagado** (o entregado si se cobra contra entrega); nunca al crearlo ni con pago `pendiente` (`docs/22` §3.2). Consumidor final: tope USD 50 y sin anulación desde 2026 (`docs/22` §2.4).

**Estados (docs/22 §3.7).**

```mermaid
stateDiagram-v2
  [*] --> pendiente: prepare_invoice numera y arma la clave de 49 digitos
  pendiente --> firmada: el firmador arma el XML 1.1.0 y firma XAdES-BES
  firmada --> firmada: sin respuesta, reintento con la misma clave
  firmada --> recibida: RECIBIDA
  firmada --> devuelta: DEVUELTA
  recibida --> autorizada: AUTORIZADO
  recibida --> no_autorizada: NO AUTORIZADO
  devuelta --> firmada: el admin corrige, misma clave y secuencial
  no_autorizada --> firmada: el admin corrige, misma clave y secuencial
  autorizada --> anulada: portal del SRI hasta el dia 7, nunca consumidor final
  autorizada --> [*]
```

**Dónde se decidirá (docs/22 §3.1 y §4.4).**

| Pieza | Qué decide | Grant |
| --- | --- | --- |
| `prepare_invoice(order_id)` (H25) | pedido pagado y sin factura; comprador 04/05/07; tarifa por fecha y categoría (`tax_rate_periods`); montos con IVA incluido y redondeo por línea; `formaPago` 01/16/19/20; secuencial con `select … for update` sobre `sri_emission_points`; clave con `sri_access_key_check_digit`; copia congelada del comprador y totales | admin |
| Firmador (Edge Function, DR28; H26) | lee el `.p12` y la clave desde Vault con `service_role`, valida contra el XSD, firma, envía a recepción y consulta autorización | `service_role` |
| `record_invoice_result` (H26) | estado, fecha, mensajes del SRI y cada intento | solo `service_role` |
| `add_billing_to_order` (H27) | datos de factura a un pedido del local, mismas validaciones | admin |
| Notas de crédito (H27) | al cancelar o reembolsar un pedido facturado; bloqueadas si fue consumidor final | admin revisa y envía |
| pg_cron (H26, H27) | reintentos con espera creciente; aviso de vencimiento de la firma; borrado a los 7 años | interno |

**Errores previstos (docs/22 §3.8).** Recepción caída → cola y botón «Reintentar»; error 43 → solo consultar; 70 → esperar hasta 24 h; 35/39/52/58 → alerta, corregir y reenviar en 24 h con la misma clave; errores del emisor (2, 10, 28, 37, 56, 57, 63) → se detiene toda la cola; 40 o firma vencida → cola hasta cargar una firma vigente; SRI caído por horas → talonario preimpreso (fuerza mayor).

**Bitácora.** `electronic_invoice_attempts` (hora, servicio, respuesta) es la evidencia de transmisión a tiempo (`docs/22` §3.7); cargar, reemplazar o quitar la firma queda en `audit_log` sin contenido (`docs/22` §4.3).

**Datos personales y plazo.** Comprador congelado en `electronic_invoices`; XML íntegro y RIDE 7 años en bucket privado (no se anonimizan, alteraría la firma); `anonymize_old_orders` no los toca; `export_my_data` incluye la factura con enlace firmado; `delete_my_account` desvincula la cuenta y avisa de los 7 años; las del ambiente de pruebas se borran al terminar (H25). Base legal: obligación tributaria (`docs/22` §2.13). Política y términos v3 en H27.

**Pruebas que traen.** H25: dígito verificador igual en SQL y TS; sin huecos con transacciones simultáneas; 07 con 50,00 pasa y 50,01 no; 8 % solo con catastro; borrar un pedido no borra su factura; conservación. H26: XML contra XSD; firma con certificado generado en la prueba; 5 facturas autorizadas en `celcer`; reintentos con SRI simulado; CI con `edge-runtime`. H27: `mailpit` recibe XML y RIDE; nota de crédito autorizada; job de 7 años con fechas simuladas.

**Pendiente del dueño y del contador.** Régimen, propina, débito o crédito, tope de consumidor final, redondeo, «RUC Proveedor», `.p12` cargado por él mismo, ambiente de pruebas habilitado (`docs/22` §6 y §7; DR26–DR28).

### 3.15 Requerimiento de autoridad ⬜ G06

**Objetivo.** Responder con orden y huella cuando una autoridad con competencia pide datos, entregando solo lo pedido (LOPDP arts. 11 y 36.3, `docs/25` §5.1).

**Hoy.** No hay registro. El dueño, como admin, puede leer todo por RLS; nada queda en bitácora. Las facturas ya se guardan 7 años por ley.

```mermaid
sequenceDiagram
  autonumber
  participant AU as Autoridad
  participant D as Dueno (customers.export, MFA)
  participant P as Postgres
  participant B as Bucket privado
  AU->>D: oficio con numero, fundamento, plazo y alcance
  D->>P: registra authority_requests y guarda el PDF del oficio
  D->>P: exporta solo titulares y periodo pedidos (RPC o Edge Function)
  P->>P: log_audit y data_disclosures con el hash del archivo
  P-->>D: archivo limitado
  D->>AU: entrega y registro de la comunicacion
```

**Dónde se decidirá.** Lectura con `customers.view`, exportación con `customers.export` y `aal2`, por RPC o Edge Function, nunca consulta directa (G06). Abrir una ficha deja bitácora. El perfil por persona (favoritos, horarios) solo existe con el consentimiento de cliente frecuente (H16, H18; `docs/25` §5.1: «guardarlo por si lo pide una autoridad» no es finalidad). No se avisa al titular de forma automática; lo decide el responsable.

**Errores previstos.** Sin `customers.view` → no lee fichas; sin `customers.export` o sin `aal2` → `forbidden` (G06).

**Datos personales y plazo.** El oficio y el hash del archivo entregado; registro de comunicaciones (RGLOPDP art. 23). La política debe declarar las comunicaciones a autoridades y los plazos (LOPDP art. 12; v2 o v3).

**Pruebas que trae.** `verif`: empleado sin `customers.view` no lee; exportar sin permiso o sin `aal2` → `forbidden`; abrir ficha y exportar dejan fila en la bitácora; e2e que registra un requerimiento de prueba.

**Pendiente del dueño.** Aprobar el texto de la política y decidir quién puede exportar (G06). Para el abogado: límite entre oficio de Fiscalía y orden judicial (`docs/25` §8 pregunta 21).

### 3.16 Cambio normativo y parámetros legales ⬜ G07, G08

**Objetivo.** Que ningún valor legal viva en el código: SBU, tasas del IESS, tabla del IR, topes de depreciación, feriados, con vigencia y evidencia; y que un cambio avise al desarrollador (`docs/25` §5.6 y §6.6).

**Hoy.** Nada de esto existe; no hay nómina ni activos. El único «parámetro» vivo es `app_settings` (`fase1:18-55`), con `rate_limits_disabled_until`.

```mermaid
flowchart LR
  F["Fuentes oficiales: Registro Oficial, SRI, MTDH, IESS, INEC"] --> V["Vigilante (GitHub Actions, DR36): diario, semanal, 1-dic a 15-ene dos veces al dia"]
  V --> B["Bandeja legal_change_detections con extracto y evidencia"]
  B --> C["Correo al desarrollador (secreto del servidor, R32)"]
  C --> K["Consola /plataforma: teclea el valor, simula casos de libro, aprueba"]
  K --> L["legal_parameter_versions: applies_from, ambito, base legal, hash; sin solapes"]
  L --> N["Aviso a RRHH y contabilidad de cada negocio; confirman antes de cerrar la nomina"]
  L --> Q["legal_param(key, scope, on_date) resuelve canton, luego region, luego nacional"]
```

**Dónde se decidirá.** Escritura solo desde la consola del desarrollador con el rol de plataforma (`platform_admins`); ningún negocio edita un parámetro; `exclude using gist` impide dos versiones aprobadas que se crucen; un cambio de más del 20 % pide confirmación extra; el valor debe aparecer en la evidencia o se exige justificación; una IA solo resume, nunca fija valores (G07, G08). Nóminas cerradas guardan la versión usada y no se recalculan; un cambio retroactivo se paga como ajuste (G07). Si cambia una **fórmula**, la alerta abre una tarea de desarrollo (G08).

**Errores previstos.** Fuente caída o con otra forma → alerta de salud; evento esperado que no salió («SBU 2027 no detectado» el 26-dic) → alerta; casos de libro que cambian sin versión nueva → error de código (G08).

**Bitácora.** Cada aprobación con quién, cuándo, evidencia y hash (`legal_parameter_versions`); detecciones deduplicadas por número de norma.

**Datos personales.** Ninguno de titulares. El contacto del desarrollador es secreto del servidor y jamás va al repo ni a una pantalla (regla 21).

**Pruebas que traen.** G07: un negocio no escribe; versiones sin solape; `legal_param` para fecha pasada y futura; nómina cerrada no cambia tras un SBU nuevo. G08: PDF de prueba crea la detección y no la duplica; correo con las cinco partes; fuente caída crea alerta.

**Pendiente.** DR36; cargar el contacto como secreto (dueño); lo DUDOSO de `docs/25` §5 entra como `provisional`.

### 3.17 Nómina mensual y declaraciones ⬜ G12, G14 (`docs/25`)

**Objetivo.** Calcular en Postgres el rol de pagos con los parámetros vigentes, con doble aprobación, y preparar lo que se presenta al IESS, al Ministerio de Trabajo y al SRI. Presentar, firmar y pagar lo hacen personas (`docs/25` §3 regla 4 y §5.5).

**Hoy.** No hay empleados ni módulo (`docs/25` §3 regla 6). Se probará con datos sembrados y casos de libro (`docs/25` §5.3).

```mermaid
stateDiagram-v2
  [*] --> borrador: calculate_payroll(run_id) con legal_param del mes
  borrador --> revisado_rrhh: RRHH revisa
  revisado_rrhh --> aprobado_contabilidad: contabilidad aprueba (otra persona)
  aprobado_contabilidad --> cerrado: guarda la version de cada parametro, inmutable
  cerrado --> [*]
  state Declaraciones {
    [*] --> d_borrador: archivos RDEP, 107, 103, CSV decimos, avisos IESS
    d_borrador --> d_revisado: RRHH
    d_revisado --> d_aprobado: contabilidad
    d_aprobado --> presentado: una persona presenta y sube el comprobante
    presentado --> d_cerrado
    d_cerrado --> [*]
  }
```

**Dónde se decidirá.** `calculate_payroll` en SQL, `SECURITY DEFINER`, `{ok,error,message}`; un rubro por fila con base y fórmula (`payroll_lines`); horas clasificadas por una función SQL (G11); utilidades solo si `keeps_books` (G02, G13); faltantes de caja nunca se descuentan solos (G05, G12). Quien revisa no aprueba; después de `presentado` no se cambia nada (G14). Calendario por noveno dígito del RUC, región y régimen, con recordatorios a 7, 3 y 1 días (G14). Ninguna entidad tiene API pública (PROBABLE en `docs/25` §5.5): no se guardan claves de portales ni robots.

**Errores previstos.** Sueldo bajo el SBU por fracción de jornada, menores de 15, jornada de adolescentes → validaciones en Postgres (G09); XML del RDEP que no valida contra el XSD → no se entrega (G14).

**Bitácora.** Revisión, aprobación, cierre y presentación en `audit_log`; cada lectura de datos de salud deja huella (G09, G10).

**Datos personales y plazo.** Tres niveles: `employees`, `employee_payroll` (cuenta enmascarada) y `employee_sensitive` (salud, solo con `hr.sensitive`); ficha + 5 años tras la salida; roles de pago 7 años (PROBABLE); documentos médicos relación + 3 años; `legal_hold` suspende el borrado (`docs/25` §5.1 y §5.7; G09, G10). EIPD y acuerdos de confidencialidad antes de encender `module_rrhh` en un negocio real (`docs/21` bloque 11b).

**Pruebas que traen.** Casos de libro al centavo: mesero neto 634,45 y costo 777,27; SBU neto 556,94 y costo 681,13; liquidación 2.470,25 (`docs/25` §5.3); nómina cerrada inmutable; empleado solo ve su rol; RDEP contra el XSD; CSV sin tildes; calendario de tres dígitos (G12–G14).

**Pendiente del contador.** IECE y SECAP, divisor 240, feriados, fracción del desahucio, 10 % de servicio, sectoriales 2026, canasta desde 2027 (`docs/25` §8).

### 3.18 Incidente de seguridad (🟡 procedimiento escrito en `docs/30` §7; sin registro ni simulacro)

**Objetivo.** Detectar, contener, avisar en plazo y aprender. El procedimiento (runbook) está en `docs/30` §7.3 y la plantilla de registro en §7.4; aquí solo el flujo y los plazos ya verificados.

**Hoy.** El procedimiento ya está escrito en `docs/30` §7 (criterio §7.2, runbook §7.3, plantilla §7.4, contactos §7.5); la nota `docs/investigacion/seguridad/iso-27001-27002.md` (A.5.24–A.5.26: «falta») es anterior a ese documento. Todavía no hay registro de incidentes (es un archivo privado del dueño, `docs/30` §7.4) ni simulacro. En el código existe: `logError` (`lib/log.ts`, H04) sin Sentry (DR8 pendiente), la bitácora de pedidos, los límites por IP y la regla «lo que se expone, se rota» (`CLAUDE.md`; `docs/10` §Credenciales).

**Plazos (docs/25 §5.1; `docs/investigacion/gerencia/proteccion-de-datos.md` §5.2).**

| Quién avisa | A quién | Plazo | Estado |
| --- | --- | --- | --- |
| Encargado (la plataforma) | Responsable (el restaurante) | **2 días** | CONFIRMADO (LOPDP art. 43) |
| Responsable | SPDP (SISPDP) y ARCOTEL | **5 días término** | CONFIRMADO (canal PROBABLE) |
| Responsable | Titulares afectados, si hay riesgo | **3 días** | CONFIRMADO (LOPDP art. 46) |

```mermaid
sequenceDiagram
  autonumber
  participant X as Quien detecta (CI, panel, cliente, proveedor)
  participant D as Desarrollador (encargado)
  participant O as Dueno (responsable)
  participant S as SPDP
  participant T as Titulares
  X->>D: senal de error, acceso raro, credencial expuesta o aviso de Supabase o Vercel
  D->>D: contiene, rota secretos, revoca permisos, pausa el modulo (interruptor)
  D->>O: aviso en 2 dias con los campos del RGLOPDP art. 26
  O->>S: notificacion en 5 dias termino
  O->>T: aviso en 3 dias si hay riesgo, lenguaje claro
  D->>D: registro del incidente con la plantilla de docs/30 seccion 7.4 y leccion
```

**Qué cuenta como incidente.** Evento que vulneró o probablemente vulnere datos personales (`docs/investigacion/seguridad/iso-27701-y-lopdp.md` «Art. 3»; criterio por tipo de evento en `docs/30` §7.2). Ejemplos ya vividos: contraseña del admin en el README y `sb_secret` del proyecto anterior en texto plano → se rotó y se recreó el proyecto (`docs/10` §Credenciales).

**Dónde se decide.** Contención técnica: secretos solo en `.env.local`, Vercel o Supabase (regla 11 de `docs/21`); interruptores por módulo para apagar (H14); rollback de Vercel. La decisión de notificar es del responsable (el dueño); el contrato de encargo fija el canal (`docs/25` §5.1).

**Bitácora.** Registro de incidentes con los campos del RGLOPDP art. 26 (naturaleza, titulares, sistemas, causa, volumen, medidas, riesgo) y constancia de cada aviso (R19 de `docs/investigacion/gerencia/proteccion-de-datos.md`; plantilla en `docs/30` §7.4).

**Pruebas.** Ninguna automática; `docs/30` §7.5 fija un simulacro de mesa antes de la defensa (fecha en su §9.2).

**Casos borde.** No notificar es infracción grave (LOPDP art. 68). Si el sistema se vende, la plataforma avisa a cada negocio en 2 días y cada negocio decide por sí mismo (`docs/investigacion/seguridad/iso-27701-y-lopdp.md` §5.2, punto 5 «Incidentes»; `docs/30` §6.4). Un preview de Vercel usa la base de producción: un dato de prueba olvidado ahí es un incidente menor pero real (`docs/21` regla 10).

### 3.19 Cierre contable mensual ✅ G16a, G16b (`docs/36`)

**Objetivo.** Que cada mes quede en los libros con lo que pasó, aprobado por otra persona y numerado sin huecos.

**Flujo.** Cada madrugada (pg_cron `accounting-daily`) lo cobrado, la caja, las compras, los gastos fijos, los motorizados, la nómina cerrada y lo de G13 pasan a borradores; contabilidad clasifica lo que lo necesita (Plan de cuentas → Clasificar) y aprueba (Asientos); al terminar el mes lo cierra (Periodos): la base vuelve a generar lo del mes, exige que no queden borradores ni saldo «por clasificar» y numera. Un cambio posterior (un reembolso, un pedido borrado) nace como asiento nuevo el día del cambio; solo el último mes cerrado se reabre, con motivo. Al final del año, el cierre del ejercicio.

```mermaid
stateDiagram-v2
  [*] --> Borrador: lo genera su origen o se arma a mano
  Borrador --> Aprobado: otra persona aprueba (el dueño, también lo suyo)
  Aprobado --> Numerado: se cierra el mes (sin borradores ni por clasificar)
  Numerado --> Aprobado: se reabre el último mes cerrado, con motivo
```

**Dónde se decide.** Todo en Postgres (B14): triggers que impiden cambiar lo aprobado; `acct_approve_entries`, `acct_set_period_status`, `acct_generate_core`, `acct_before_close` (`docs/02`, `docs/36` §3 y §5).

**Validaciones y errores.** Un asiento que no cuadra, de un mes cerrado o con una cuenta desactivada no se aprueba; un origen que no se pudo pasar no deja cerrar su mes; Caja = lo contado cuando todo está aprobado (conciliaciones).

**Bitácora.** `accounting.generated`, `accounting.entries_approved`, `accounting.period_closed`, `accounting.period_reopened`, `accounting.source_classified`, `accounting.year_closed`.

**Datos personales.** Ninguno en los asientos automáticos; leer los libros pide `accounting.view` y el acuerdo de confidencialidad.

**Pruebas.** `scripts/sql/verificar-contabilidad.sql` §1–§10; `tests/e2e/contabilidad.spec.ts`.

### 3.20 Despliegue y migración

**Objetivo.** Que producción solo reciba cambios probados contra un Supabase local, con permiso del dueño y camino de vuelta (`docs/21` §2 regla 4).

**Hoy.** Cada PR corre el job `check` (tipos, lint, formato, unitarias, secretos, i18n, código muerto, auditoría de dependencias, build; `.github/workflows/ci.yml`, job `check`), salvo los cambios que solo tocan documentación; un push a `main` no corre nada, porque `main` solo recibe PR que ya lo pasaron (`docs/08`). El job `schema` corre a pedido desde el 2026-10-15 (etiqueta `ci-completa` en el PR o «Run workflow», por los minutos de GitHub; `docs/08`): Supabase local con `supabase/config.toml`, migraciones y seed, tipos al día, admin y cliente de prueba, pruebas SQL de `scripts/sql/suite.json`, `verificar-esquema.mjs` y Playwright. `npm run ci:local` lo repite en la laptop. Un PR con migración pasa uno de los dos antes de fusionarse (`docs/00` B10). Vercel despliega `main`; los previews usan la **misma base** que producción (`docs/08` §Despliegue). Las migraciones se aplican con `supabase db push` o por el pooler (`supabase/README.md:64-82`), nunca a mano en el dashboard (`CLAUDE.md`). El admin se promueve con un `UPDATE` explícito como `postgres` (`supabase/README.md:101-120`), que `guard_profile` deja pasar por `session_user` (`fase4:183-186`).

```mermaid
flowchart TD
  A["1. Migracion nueva idempotente y no destructiva"] --> B["2. CI en verde: check + schema (etiqueta ci-completa o npm run ci:local) contra Supabase local"]
  B --> C["3. Permiso explicito del dueno en la misma conversacion"]
  C --> K["9. Plan de rollback escrito antes de aplicar"]
  K --> D{"toca pedidos, dinero o inventario"}
  D -->|si| E["4. Respaldo cifrado fuera del repo, borrado al terminar"]
  D -->|no| F["5. Aplicar"]
  E --> F
  F --> G["expand antes del deploy; contract despues"]
  G --> H["6. Regenerar tipos; docs/02 y supabase/README en el mismo commit"]
  H --> I["7. Deploy en Vercel"]
  I --> J["8. Prueba del dueno (P6) y borrar datos de prueba"]
```

**Dónde se decide.** Orden expand/contract y rollback: regla 4 de `docs/21`; el código nuevo funciona con el esquema viejo o va detrás de un interruptor apagado (H14). Todo cambio de esquema = migración con timestamp (`docs/00` B1–B2). Los tipos generados se comparan en CI (`ci.yml`, paso «Tipos de la base al día») y en `npm run ci:local` (paso `tipos`).

**Validaciones y errores.** CI roja bloquea el merge; `lib/database.types.ts` desactualizado falla con mensaje (`ci.yml`, paso «Tipos de la base al día»); secretos detectados por `scripts/escanear-secretos.mjs` (job `check` y pre-commit); `.p12` bloqueado (`docs/00` S5).

**Bitácora.** Commits con el porqué y `Co-Authored-By`; `CHANGELOG.md` por fase; `docs/10` con cada migración aplicada y verificada (por ejemplo `20261009210000` con respaldo previo, `docs/10` §Bloque 2).

**Datos personales.** El respaldo contiene datos reales: cifrado, fuera del repo y borrado al terminar (regla 4.3). Los datos de prueba en producción se borran (regla 10).

**Pruebas.** `verif` 64 comprobaciones en CI (`docs/00` §7); e2e 4 archivos (`tests/e2e/*.spec.ts`); unitarias (`tests/unit/*.test.ts`).

**Casos borde.** `verificar-esquema.mjs` es destructivo fuera del Supabase local: borra pedidos de clientes eliminados y pone un stock en 0 (`verif:1093-1101`; pruebas-11 → H06b; **no correrlo contra producción ni un preview hasta H06b**, `docs/10` §Auditoría 2). Si el script se cae a mitad, los límites quedan pausados 15 min (pruebas-12). `supabase init --force` regenera el `config.toml` versionado (docs-vs-codigo-12). «Confirm email» (`supabase/README.md:122-128`) y la contraseña mínima (`supabase/config.toml:188-189`) son configuración del dashboard, no SQL. Cambiar de región o de dominio toca Auth (Site URL, Redirect URLs): paso aparte con permiso (DR2, DR10).

---

### 3.21 Activos fijos: depreciación mensual, baja y toma física ✅ G15a, G15b (`docs/37`)

**Objetivo.** Que cada bien se deprecie cada mes como manda la norma (contable y deducible), que una baja deje sus cifras congeladas y que al cierre del año el contador tenga el diferido, la conciliación y la base municipal.

**Flujo.** Se pone el primer mes del sistema (Ajustes); se registran los bienes con su categoría (clase fiscal → tope del SRI); cada mes terminado se cierra en orden (Resumen o Depreciación) y, con contabilidad encendida, nace el borrador «Depreciación de MM/AAAA»; una baja pide los meses previos cerrados y nace su asiento; con la depreciación cerrada hasta diciembre (`asset_year_ready`; el primer ejercicio empieza en el primer mes del sistema y puede tener menos de doce meses), el cierre del ejercicio calcula el impuesto diferido y nace su asiento; en la toma física anual cada bien se marca visto por su código o el QR de su etiqueta y lo que no se vio queda como faltante.

```mermaid
stateDiagram-v2
  [*] --> Registrado: asset_save (vista previa del calendario)
  Registrado --> ConMesCerrado: asset_close_month (en orden; se congela el cálculo)
  ConMesCerrado --> ConMesCerrado: cada mes terminado
  ConMesCerrado --> DadoDeBaja: asset_dispose (meses previos cerrados; cifras congeladas)
  Registrado --> DadoDeBaja: asset_dispose
  ConMesCerrado --> EjercicioCerrado: asset_close_year (diciembre cerrado; impuesto diferido)
```

**Dónde se decide.** Todo en Postgres (B14): `asset_schedule` (el calendario), `asset_close_month`, `asset_dispose`, `asset_close_year`, los triggers `assets_immutable`; los libros por `acct_depreciation_target` y `acct_asset_event_target` (`docs/02`, `docs/37` §3 a §5).

**Validaciones y errores.** Un mes salteado o sin terminar no cierra; un bien con un mes cerrado no cambia su cálculo; una baja sin los meses previos cerrados, un robo sin denuncia o un precio en una baja que no es venta se rechazan; el ejercicio no cierra sin diciembre ni dos veces.

**Bitácora.** `assets.created`, `assets.updated`, `assets.category_created/updated`, `assets.settings_saved`, `assets.month_closed`, `assets.disposed`, `assets.document_uploaded/released/opened/discarded`, `assets.year_closed`, `assets.count_started/closed`.

**Datos personales.** El responsable del bien es un nombre del personal, visible solo con `assets.view`; los documentos se abren con motivo y huella.

**Pruebas.** `scripts/sql/verificar-activos.sql` §1–§3 (§3: el primer ejercicio a mitad de año, lote 4); `tests/e2e/activos.spec.ts`.

## 4. Reglas transversales de los flujos

| Regla | Qué exige | Hoy | Fase |
| --- | --- | --- | --- |
| **Idempotencia del pedido** (DR42, rutas-errores-5) | `client_ref` único generado al abrir el checkout; si llega dos veces, se devuelve el mismo `order_id` sin volver a descontar stock | `create_order` no es idempotente (`CheckoutSheet.tsx:248`) | H06b: columna `orders.client_ref` única y tres líneas en `create_order`; `verif` §5 con dos llamadas iguales → un pedido |
| **Fallo ≠ vacío** (C11, P2) | Toda lectura devuelve `{rows, degraded}` o lanza; la pantalla muestra un aviso `role="alert"`; una RPC pública devuelve `{ok:false, error}` cuando limita, nunca `[]` | `daily_points` ya avisa (`docs/05`); el panel ignora `error` (`ordenes/page.tsx:30-39`), `track_orders` devuelve `[]` al limitar (`fase1:553-556`), `GuestOrdersView` muestra `load_failed` (`:45`) | H06b (`rate_limited`), H06d (panel, `mis-pedidos`, `loadMenu`); grep en CI de `const { data` sin `error` |
| **Entradas saneadas** (S11, P3) | Parámetros de ruta y búsqueda, hash y `localStorage` pasan por una función nombrada de `lib/validation.ts`; si no cumplen, `notFound()` o valor por defecto; en `/admin` una ruta desconocida lleva al inicio del panel (DR38) | El carrito se sanea (`lib/cart-store.ts`); `?next=` con `safeInternalPath`; `[id]`, `?desde/?hasta`, `?tipo`, `#error_code` y los ids de seguimiento no | H06d: `parseUuid`, `parseDateKey`, `parseOrderType`; e2e «URL que no tenemos → 404 de la casa» |
| **Espejo obligatorio** (B12, P1) | Toda validación que hace React sobre un dato que llega a una RPC se repite en SQL; las fechas de dinero (`paid_at`, `consent_at`, `purchased_at`) las fija el servidor | `consent_at` sí (`fase4:583`); teléfono, dirección, `paid_at`, precio > 0 y versión de política solo en React | H06b (migración de endurecimiento), H28 (`invalid_price`) |
| **Bitácora** (regla 20 de `docs/21`) | Toda acción sensible (permisos, contraseñas, exportaciones, fichas de clientes, datos de salud, dinero) deja una fila en `audit_log` por `log_audit`; solo inserción; identificadores, nunca contenidos | Solo `order_events` para pedidos (5 eventos: `creado`, `estado`, `pago`, `eliminado`, `anonimizado`; `lib/types.ts:194`), escrita por triggers (`creado`, `estado`, `pago`, `eliminado`) y por `anonymize_old_orders` (`anonimizado`, `fase4:823-825`), lectura solo admin (`rls:145-147`), sin FK (`tablas:290-292`) | G01 crea `audit_log` y cada fase G suma sus acciones; plazo 5 años en el job de H08 |
| **Contrato de las RPC** (regla 5) | `{ok:false, error, message}`; el cliente revisa `error` **y** `result.ok` y muestra el `message` sin reescribirlo | Cumplido en `create_order`, `register_purchase`, `delete_purchase`, `set_recipe`, `anonymize_old_orders`, `delete_my_account` y sus pantallas | Los `mkt_*` (H11), `prepare_invoice` (H25), `dispatch_order` (H17) y toda RPC nueva |
| **Interruptores por módulo** (R31) | Un módulo apagado no aparece en el menú, sus pantallas dicen «no disponible» y sus RPC devuelven `module_disabled` | No existen | H14 (`is_module_enabled`), por negocio con `tenant_id` (regla 13); G02–G15 suman los suyos (`docs/25` §6.7) |
| **Hora y zona** | Todo lo que afecta dinero se agrupa en `America/Guayaquil`; el servidor fija las fechas | `daily_points` en SQL (`compras:193`, `:204`); `paid_at` del navegador (seguridad-bd-13) | H06b (trigger), H31a (helpers de fecha) |

---

## 5. Pendientes y DUDOSOS

**Lo que el código no deja claro.**

1. **`docs/30` ya existe** (`docs/30-seguridad-de-la-informacion.md`, escrito el 2026-10-09): el procedimiento de incidentes es su sección 7 (7.1 plazos, 7.2 criterio, 7.3 runbook, 7.4 plantilla, 7.5 contactos). Las notas de `docs/investigacion/seguridad/` proponían `docs/27-riesgos.md` y `docs/31-incidentes.md`; `docs/30` §10 explica que esos números ya tenían otro uso y los consolida en un solo documento. Pendiente: el registro de incidentes (archivo privado del dueño, §7.4) y el simulacro de mesa (§7.5, fecha en §9.2).
2. **`reembolsada`** existe en el enum (`20261007100000_extensiones_y_tipos.sql:33`) pero ninguna pantalla lo escribe: solo `create_order` del admin (`fase4:428-430`) o SQL. H27 lo usa para las notas de crédito.
3. **`tarjeta`** se acepta como método, pero no hay flujo de cobro con tarjeta: el cliente la elige en la web (`OrderFlow.tsx:893-894`) y el admin marca «Cobrada» a mano. Distinguir débito y crédito es pregunta del contador (H25).
4. **Pedidos del admin con `customer_id` del admin** (`fase4:561`): Marketing los contaría como de una persona. H11 agrega `created_by` y corrige el historial.
5. **`order_events.note` guarda el nombre del cliente al borrar** (`funciones:255`) y ninguna función LOPDP lo limpia (seguridad-bd-4). Hasta H11 es un dato personal sin plazo.
6. **El límite 60/min de `track_orders` devuelve `[]`** (`fase1:555`): ocho dispositivos tras una misma IP ven «no encontramos este pedido» (rutas-errores-1). H06b.
7. **Comprobantes en bucket público** y host fijo en `is_receipt_url` (`tablas:21-24`): en CI nunca se ejercita el camino transferencia + archivo (seguridad-bd-3, pruebas-2). H14.
8. **Confirm email** sigue activo en producción con el correo por defecto de Supabase, que tiene límite bajo (DR21, DR25): un registro puede quedar en «Confirma tu email» sin recibir nada.
9. **`delete_my_account` no deja evento** en `order_events` (solo `anonymized_at`): el rastro de la supresión es la ausencia del usuario. G01 lo cubre con `audit_log` si se considera acción sensible (DUDOSO).
10. **Proveedor** no es actor del sistema hoy: no hay tabla de proveedores de insumos ni fase que la cree (H34 mueve inventario con costo, `docs/17`).

**Lo que debe decidir el dueño** (detalle y recomendación en `docs/21` §6).

| Decisión | Afecta a | Fase |
| --- | --- | --- |
| DR39 · pedidos abandonados: cancelar a los 3 días (`nueva` sin pagar) y 7 el resto, anonimizar a los 90 | 3.5, 3.10 | H06b / H08 |
| DR41 · RPC temporal para ver qué cabecera trae la IP real | 3.1 (`client_ip`) | H06b |
| DR42 · `client_ref` en 2c (recomendado) o en H13a | 3.1 | H06b |
| DR38 · URL inexistente → 404 propia; en `/admin` → inicio del panel | 3.2, 3.19 | H06d |
| DR11 · cuenta del negocio y `show_holder_id` | 3.4 | H07 |
| DR40 · cifrar `profiles.cedula` y `orders.billing_id` o escribir el riesgo aceptado | 3.9, 3.10 | H16 |
| DR13, DR14 · pg_cron y MFA del admin | 3.10, 3.11 | H08, H09 |
| DR20, DR22 · qué se guarda del motorizado; tarifa de envío en el total | 3.6 | H17 |
| DR33, DR34 · dónde se crean las cuentas del personal; qué puede cada rol (si cocina marca «preparando» y «listo») | 3.11, 3.12 | G03, G04 |
| Umbral de diferencia de caja y fondo inicial | 3.13 | G05 |
| DR26–DR28 · régimen, precios con IVA incluido, dónde se firma; respuestas del contador (`docs/22` §6) | 3.14 | H25–H27 |
| Quién exporta para autoridades; texto de la política (comunicaciones a autoridades) | 3.15 | G06 |
| DR36, DR37 · dónde corre el vigilante; antivirus de documentos | 3.16, 3.17 | G08, G10 |
| Contador: preguntas 1–19 de `docs/25` §8 (IECE/SECAP, desahucio, 10 % de servicio, canasta 2027, capitalización) | 3.17 | G12–G15 |
| Abogado: «gran escala» de la SPDP, delegado de protección de datos, contrato de encargo antes de vender | 3.15, 3.18 | G09, H39c |
| Sentry (DR8) y proveedor de correo (DR25) | 3.9, 3.18 | H04 pendiente, v1.1 |

**Lo DUDOSO en la ley que toca estos flujos** (marcado así en `docs/22` y `docs/25`): redondeo del IVA por línea y tolerancia del SRI; qué va en «RUC Proveedor» con sistema propio; si El Ojo del Amo puede cobrar el 10 % de servicio; IECE y SECAP 2026; fracción del año en el desahucio; la fórmula de «gran escala» de la Res. SPDP 2026-0005 (con la que un solo restaurante podría necesitar delegado y auditoría anual); si el canal SISPDP es el vigente para notificar incidentes; el cómputo exacto de los «días término» de los plazos 2/5/3 (`docs/30` §7.1).

---

## Verificación (2026-10-10)

Revisión completa de este documento contra el código, las migraciones, `docs/21`, `docs/22`, `docs/25`, `docs/26`, `docs/30` y las notas de `docs/investigacion/`. Qué se comprobó: cada cita `archivo:línea` (migraciones, componentes, páginas, `lib/`, `es.json`, pruebas, CI, `config.toml`, `supabase/README.md`, `verificar-esquema.mjs`), cada id de hallazgo de `docs/26`, cada fase o decisión citada como «planificado», las referencias a secciones de otros documentos, los 19 diagramas (parser de mermaid 11.4.1: 19/19 válidos, sin entidades HTML, sin ids con espacios ni flechas a nodos inexistentes) y el markdown (cercas balanceadas, tablas, encabezados). Lo que sigue PROBABLE o DUDOSO en las notas se dejó igual.

| # | Dónde | Antes | Después |
| --- | --- | --- | --- |
| 1 | §1, §3.1, §3.2, §3.4, §3.7, §3.8 | ids `validacion-N` | `validacion-entradas-N`, que es el id real de `docs/26` §2 (todos los números citados existen) |
| 2 | §2 fila 18; §3.18 (título, objetivo, «Hoy», diagrama, bitácora, pruebas); §5 punto 1 | «`docs/30` no existe»; «⬜ procedimiento en `docs/30` §7»; «no hay procedimiento escrito» | `docs/30-seguridad-de-la-informacion.md` existe: criterio §7.2, runbook §7.3, plantilla §7.4, contactos y simulacro §7.5; marca 🟡 (escrito, sin registro ni simulacro) |
| 3 | §3.1 Pruebas | pruebas-2 (comprobante en CI) «llega en H06c» | llega en H14 (`docs/21`, tabla del bloque 2c); H06c solo trae pruebas-19 y -14 |
| 4 | §3.1 Casos borde | rutas-errores-9 → H13a | → H06d (`parseOrderType`); H13a lo reordena |
| 5 | §3.1 Datos personales; §3.10 Conservación | «90 días tras cerrar el pedido» | 90 días desde `created_at` en pedidos ya cerrados (`fase4:794-798`); 7 años también desde `created_at` (`:828-835`) |
| 6 | §3.2 | `mis-pedidos/page.tsx:51-55` | `:50-54` |
| 7 | §3.7 Referencias | `PurchaseForm.tsx:93-107` | `:80-107` (la llamada empieza en `:80`) |
| 8 | §3.7 Casos borde | validacion-entradas-14 → H06b | `docs/26` lo marca «nuevo» sin fase y H06b no lo lista: queda sin fase |
| 9 | §3.16 | línea que empezaba con `> 20 %` (se mostraba como cita) | «un cambio de más del 20 %», en la misma línea |
| 10 | §3.17 | «Ninguna entidad tiene API pública» sin marca | PROBABLE, como en `docs/25` §5.5 |
| 11 | §3.18 Casos borde | cita a una sección «Incidentes» que no existe en la nota 27701 | §5.2, punto 5 «Incidentes» de esa nota; `docs/30` §6.4 |
| 12 | §3.19 Casos borde | contraseña mínima citada en `supabase/README.md:122-128` | `supabase/config.toml:188-189` (el README solo cubre «Confirm email» y las URL de Auth) |
| 13 | §3.19 diagrama | el plan de rollback (paso 9) dibujado después del deploy | antes de aplicar, como dice la regla 4 de `docs/21` |
| 14 | §4 Bitácora | `order_events` «escrita por triggers» | por triggers (4 eventos) y por `anonymize_old_orders` (`anonimizado`) |
| 15 | §1 Desarrollador | «único con acceso a la consola `postgres`» | conexión por el pooler (`supabase/README.md:73-82`); el dueño entra por el SQL Editor (`:111-116`) |
| 16 | §5 DUDOSO | — | se agrega el cómputo de «días término» (`docs/30` §7.1) |
| 17 | Cabecera | — | nota de verificación |

**Confirmado sin cambios:** todas las citas a `fase4` de `create_order` (límites, consentimiento, cédula/RUC, estados del admin, precios, stock con `for update … order by id`, escritura, excepción); los códigos de error y sus mensajes (`lib/types.ts:211-228`, `es.json:522-539`); `track_orders` (60/min, 20 ids, campos seguros); `discard_receipt` (patrón, 20/min, `in_use`); `order_status_guard`, `restore_stock_on_delete`, `log_order_event`, `log_order_delete`; `register_purchase` y `delete_purchase`; `set_recipe`; `guard_profile`, `handle_new_user`, `export_my_data`, `delete_my_account` (13 columnas) y `anonymize_old_orders`; las policies de `rls`, `storage` y `fase1`; los grants de `privilegios` y `ruc`; las líneas citadas de `CheckoutSheet`, `NewOrderModal`, `OrderCard`, `OrderFlow`, `OrderTracker`, `GuestOrdersView`, `OrderNotifications`, `AccountPanel`, `DataRetentionPanel`, `PurchaseRow`, `InventoryRow`, `ProductionPanel`, `RealtimeOrders`, `order-tracking.ts` (20 ids, 30 días, 3 días, 10 s), `validation.ts`, `legal.ts`, `errors.ts`, `use-errors.ts`, `purchases.ts`, `middleware.ts`, `proxy.ts` y las páginas de registro, login, recuperación y panel; las pruebas e2e y unitarias citadas; `ci.yml`, `config.toml` y `supabase/README.md`; las secciones de `verificar-esquema.mjs`; y el alcance de H06b–H06d, H07–H09, H11, H13a/b, H14–H18, H25–H28, H31a/b, H33, H34, H39a/c y G01–G14 tal como lo describen `docs/21`, `docs/22` y `docs/25`.

**Sigue DUDOSO** (no se tocó): lo listado al final de la sección 5, más el punto 9 de esa sección (si `delete_my_account` cuenta como acción sensible para `audit_log`) y la fase de validacion-entradas-14.
