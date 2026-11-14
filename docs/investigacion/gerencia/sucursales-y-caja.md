# Sucursales, establecimientos SRI y cajas: investigación y modelo de datos

> **Nota de investigación** (asistente de IA, verificada contra fuentes primarias el 2026-10-09). No es asesoría legal ni contable. Resumen y diseño en `docs/25`.

Fecha de la investigación: 09/10/2026. Tema: cómo modelar un negocio con varias
sucursales (y cadenas en varias ciudades o países) en un sistema multi-tenant,
alineado con el SRI (RUC → establecimiento → punto de emisión), los permisos
municipales de Quito y la práctica de manejo de caja.

Estados: **CONFIRMADO** (fuente oficial o texto normativo leído), **PROBABLE**
(fuente secundaria seria o deducción razonable), **DUDOSO** (fuentes en
conflicto o no verificado). No se inventan montos ni plazos: lo no hallado se
marca como «no investigado».

Relación con lo que ya existe en el repo (solo lectura): `docs/22` ya define
`sri_establishments` y `sri_emission_points` (clave estab + pto + ambiente +
codDoc, con `next_sequential` y `select … for update`), y `docs/13`/`docs/21`
definen `tenants`, `tenant_id default current_tenant_id()` e interruptores
`module_*`. Este documento **extiende** ese plan; no lo contradice.

---

## 1. Hechos legales y técnicos

### 1.1 SRI: RUC, establecimientos y puntos de emisión

| # | Hecho | Estado | Fuente (fecha) |
|---|---|---|---|
| 1 | Un mismo RUC puede tener varios **establecimientos**. Desde la actualización del RUC una sociedad puede «crear establecimientos con las mismas actividades registradas» y eliminar establecimientos «a excepción de la matriz». | CONFIRMADO | [GOB-RUC-PJ] (act. 18/03/2026) |
| 2 | Abrir o cerrar una sucursal se comunica al SRI **dentro de 30 días** («Establecimiento o supresión de sucursales, agencias, depósitos u otro tipo de negocios», art. 14 Ley del RUC). | CONFIRMADO | [GOB-RUC-PJ] (18/03/2026); [GOB-RUC-PN] (act. 23/06/2025) |
| 3 | El trámite de actualización (que incluye abrir un establecimiento) es **gratuito** y se hace **en línea** (SRI en Línea → RUC → Actualización) o en persona. | CONFIRMADO (gratuito y canales); PROBABLE (que la apertura concreta se haga en línea: la página no detalla ese paso) | [GOB-RUC-PJ]; [GOB-RUC-PN] |
| 4 | Requisitos específicos para abrir un establecimiento (p. ej. documento de ubicación del local): la página oficial solo dice «documento de respaldo… conforme la ficha de requisitos». | DUDOSO / no investigado a fondo | [GOB-RUC-PJ]; [NMS-17] (resumen de la Res. NAC-DGERCGC17-00000587, 2017) |
| 5 | El establecimiento **001** suele ser la **matriz**. | PROBABLE (certificados de RUC de ejemplo y librerías; no se halló norma que lo fije) | [SIIGO-NUM]; búsqueda de catastro RUC (09/10/2026) |
| 6 | Art. 26 del Reglamento de Comprobantes: «en cada establecimiento… podrá ubicar uno o más **puntos de emisión**, en función de sus necesidades operativas. A cada punto de emisión se asignará un número secuencial que se iniciará con el 001, en cada establecimiento». La reforma de 2022 añade que el SRI puede **ampliar el número de dígitos** de los puntos de emisión por resolución. | CONFIRMADO (texto vigente leído en la codificación del SRI: Art. 26, reformado por el DE 586, RO 186-3S, 10/11/2022) | [RCV-SRI] (29/12/2023); [EY-22] (nov-2022) |
| 7 | Número del comprobante = establecimiento (3) + punto de emisión (3) + secuencial (9), p. ej. `001-001-000000001`. | CONFIRMADO | [F234] Tabla 1; `docs/22` §2.10 |
| 8 | La **clave de acceso** (49 dígitos) incluye la **serie** de 6 dígitos (estab + pto) y el secuencial de 9; el dígito verificador es módulo 11. | CONFIRMADO | [F234] Tabla 1 (v2.34, 27/07/2026) |
| 9 | «Es responsabilidad del emisor controlar la no generación de un mismo secuencial para un **mismo tipo de comprobante**» → la secuencia va por punto de emisión **y** tipo (factura 01, nota de crédito 04, etc.). Error 45 «Secuencial registrado». | CONFIRMADO | [F234] §11 y tabla de errores |
| 10 | El XML lleva `estab`, `ptoEmi`, `secuencial` y `dirMatriz` en `infoTributaria`, y `dirEstablecimiento` en `infoFactura`. | CONFIRMADO | [F234] formato XML factura |
| 11 | Al recibir, el SRI valida «RUC activo» y «**Establecimiento activo**»; un establecimiento cerrado o clausurado impide autorizar aunque el XML esté bien. | CONFIRMADO | [F234] validaciones y notas de la tabla de errores |
| 12 | El punto de emisión **no se registra** en el SRI (lo asigna el contribuyente); el establecimiento sí. | PROBABLE (deducción ya documentada) | `docs/22` §2.10; [SIIGO-NUM] («esta serie no requiere contar con la autorización del SRI») |
| 13 | Los emisores electrónicos usan **puntos de emisión exclusivos** para esa modalidad (no se mezclan con talonario preimpreso). | CONFIRMADO (texto de 2018) | `docs/22` §2.10 ([R18] art. 3) |
| 14 | Desde el **01/01/2026** la transmisión al SRI es **inmediata** (se eliminó el plazo de 4 días hábiles), y ya no se pueden anular facturas a «consumidor final». | CONFIRMADO (texto de las resoluciones: la Res. NAC-DGERCGC25-00000014, firmada el 27/06/2025, eliminó del Art. 7 de la Res. 18-233 la frase «o hasta dentro de un máximo de cuatro días hábiles» y prohibió anular facturas a consumidor final; la Res. NAC-DGERCGC25-00000017, **firmada el 29/07/2025**, difirió ambas reglas al 01/01/2026) | [R25a]; [R25b]; [NMS-25] (04/08/2025); [PRIM-26] (ene-2026) |
| 15 | **Proveedores de sistemas de facturación** que comercializan su software deben registrarse en el RUC con un **establecimiento exclusivo** y CIIU J62021002 (desarrollo) o J62021003 (reventa). Res. NAC-DGERCGC26-00000027, suscrita el 27/07/2026; 30 días desde su publicación en el R.O. (la prensa dice 30 días **hábiles**). | PROBABLE (consultora y bufete coinciden; no se leyó el texto de la resolución) | [MOORE-168] (sep-2026); [NMS-26] (03/08/2026); [TA-26] |
| 16 | Quien emita con software de terceros debe poner el **RUC del proveedor** en `<infoAdicional>` → `<campoAdicional nombre="RUC Proveedor">`, obligatorio a los 60 días calendario de la publicación en el R.O. | CONFIRMADO | [F234] Anexo 26 (v2.34, 27/07/2026) |
| 17 | Fecha de publicación de la Res. 26-27 en el R.O. (de ella dependen los 30 y 60 días): **28/07/2026** según la prensa; número de R.O. no hallado. Con esa fecha, los 60 días calendario del hecho 16 vencieron alrededor del 26/09/2026 (cálculo propio). | PROBABLE (Teleamazonas, Primicias y Vistazo coinciden) | [TA-26]; [PRIM-SRI-26] |

**Consecuencia de diseño (1.1):** el árbol organizativo del cliente (cadena,
país, ciudad…) es **libre**; la estructura fiscal (RUC → establecimiento →
punto de emisión) es **rígida y la fija la ley**. Hay que modelarlas por
separado y unirlas en la sucursal y en la caja.

### 1.2 Quito: permisos por sucursal (breve)

| # | Hecho | Estado | Fuente (fecha) |
|---|---|---|---|
| 18 | La **LUAE** es el permiso de funcionamiento «para el desarrollo de actividades económicas **en un establecimiento** ubicado en el DMQ» → se saca **una por local**. | CONFIRMADO | [GOB-LUAE] (act. 21/08/2024) |
| 19 | LUAE: categorías 1 (bajo impacto), 2 (medio) y 3 (alto); renovación **anual** según el **noveno dígito del RUC** (1 = febrero … 9 = octubre, 0 = noviembre); el trámite **no tiene costo**; requisitos previos: patente registrada y pagada del año anterior, número de predio del local y RUC actualizado. | CONFIRMADO | [GOB-LUAE] (21/08/2024) |
| 20 | Los datos de la LUAE deben **coincidir con el RUC** (nombre comercial, actividad, dirección, representante, razón social) → cada sucursal debe existir primero como establecimiento en el RUC. | PROBABLE (formulario de Quito Turismo) | [QT-AYB] (2024) |
| 21 | Los restaurantes pueden registrarse en línea (registro turístico); Quito Turismo verifica en sitio tipo y categoría; la tasa de turismo se emite tras aprobar los componentes de la LUAE. | PROBABLE | [PRIM-QT]; [QT-AYB] |
| 22 | **Patente municipal**: impuesto anual del contribuyente (no del local) sobre el **patrimonio que opera en el cantón** (COOTAD arts. 547-548; tarifa por ordenanza). Una cadena con locales en varios cantones paga patente en cada cantón. | PROBABLE (no se halló el método de reparto entre cantones) | [DE-PAT]; [GOB-PAT] (21/08/2024) |
| 23 | En Quito, la declaración de patente / 1,5 por mil exige estar inscrito en el **RAET** y se hace solo en línea; los obligados a llevar contabilidad declaran en **junio** según el noveno dígito del RUC. | CONFIRMADO (página oficial; fechas sujetas al calendario anual) | [GOB-PAT] (21/08/2024) |
| 24 | Otros permisos por local (bomberos como componente de la LUAE, registro de turismo / catastro para el IVA 8 % de feriados). | PROBABLE / no investigado a fondo | [QT-AYB]; `docs/22` (catastro de turismo) |

**Consecuencia de diseño (1.2):** cada sucursal necesita un registro de
**permisos con vencimiento** (LUAE, registro turístico, etc.) con alertas; la
patente es por **entidad legal + cantón**, no por local. Fuera de Quito cada
municipio tiene su propia ordenanza (no investigado).

### 1.3 Responsabilidad de caja (práctica y límites laborales)

| # | Hecho / práctica | Estado | Fuente (fecha) |
|---|---|---|---|
| 25 | No se halló norma ecuatoriana específica sobre arqueos de caja en restaurantes: es **control interno**, no obligación legal. | PROBABLE (ausencia de hallazgo) | búsquedas del 09/10/2026 |
| 26 | Práctica: **un cajón por responsable**; apertura con **fondo inicial** que cuadra con el cierre anterior; registrar todo ingreso o retiro en el momento; arqueo en cada cambio de responsable. | PROBABLE (guías de POS) | [YOF]; [BEAN-Z] (14/09/2026) |
| 27 | **Conteo ciego**: quien cuenta no ve el esperado; el sistema fija el esperado antes del conteo; máximo dos reconteos y luego se reporta la diferencia tal cual; testigo en el conteo; los sobrantes se investigan igual que los faltantes. | PROBABLE (práctica de la industria) | [PLUM-BLIND]; [BEAN-Z]; [TOAST-BLIND] |
| 28 | En restaurantes no se cierra el turno con **cuentas abiertas**; un cobro después de medianoche puede partir la venta entre dos días. | PROBABLE | [BEAN-Z] |
| 29 | Esperado = fondo inicial + ventas en efectivo − devoluciones − pagos/retiros autorizados. Tarjeta, transferencia y QR se concilian contra el voucher o el banco, no se cuentan. | PROBABLE | [YOF]; [BEAN-Z] |
| 30 | Código del Trabajo, art. 44: el empleador no puede imponer **multas no previstas en el Reglamento Interno aprobado** (lit. a), ni retener más del **10 %** de la remuneración por multas (lit. b). Un faltante de caja **no se descuenta automáticamente** del sueldo. | CONFIRMADO (art. 44 leído en la compilación del CT al 09/04/2026; la última frase es conclusión propia) | [CT-2026]; [UTMACH]; [ED-44] (31/03/2026) |

**Consecuencia de diseño (1.3):** el sistema **registra** responsable,
conteos y diferencias, y exige revisión del gerente; **no** genera descuentos
de nómina por faltantes (eso sería decisión de RRHH con reglamento interno
aprobado, fuera de este módulo).

### 1.4 Cómo organizan las cadenas su jerarquía (referencia de la industria)

| # | Patrón | Estado | Fuente |
|---|---|---|---|
| 31 | Oracle Simphony: **Enterprise → Property (local) → Revenue Center (salón, bar) → Workstation (terminal)**; los **roles** de empleado se definen a nivel empresa y los **impuestos** a nivel local. | CONFIRMADO (documentación del fabricante) | [ORA-ENT] |
| 32 | Simphony **Zones**: agrupaciones libres y anidadas (país, región, ciudad, zona de precios) superpuestas a los locales; lo definido arriba se **hereda** y un nivel inferior puede **sobrescribir**; gana la definición más cercana. Un local puede estar en varias zonas. | CONFIRMADO | [ORA-ZON] |
| 33 | Toast: módulo «enterprise» para compartir menús, motivos de anulación, empleados y puestos entre locales («una instancia compartida» en lugar de una por local). | CONFIRMADO | [TOAST-ENT] |

**Consecuencia de diseño (1.4):** jerarquía = árbol libre (cadena → país →
región → ciudad → zona) + sucursal como hoja + cajas dentro de la sucursal;
la configuración (carta, precios, roles) se define arriba y se **sobrescribe**
abajo.

---

## 2. Modelo de datos recomendado (multi-tenant, Postgres/Supabase)

Principios: todo con `tenant_id default current_tenant_id()` y RLS (regla 13
de `docs/21`); dinero, estados y secuenciales solo por RPC `SECURITY DEFINER`
con `{ok, error, message}`; identificadores en inglés.

### 2.1 Dos ejes separados

```
EJE ORGANIZATIVO (libre, lo arma el dueño)      EJE FISCAL (lo fija el SRI)
tenants (la cadena / cliente que paga)          legal_entities (cada RUC)
  └─ org_units (árbol: país/región/ciudad/zona)    └─ sri_establishments (001, 002…)
       └─ branches (sucursal = local físico) ───────────┘  (1 sucursal ↔ 1 establecimiento)
            └─ cash_registers (cajas) ─────────────────── sri_emission_points (001, 002…)
                 └─ cash_sessions (turnos)                    └─ secuencia por ambiente + codDoc
```

### 2.2 Tablas

| Tabla | Para qué | Columnas clave | Reglas |
|---|---|---|---|
| `tenants` (ya planificada) | El cliente de la plataforma (una cadena o un restaurante) | `modules` (interruptores) | Un restaurante con un solo local también es un tenant con **una** sucursal. |
| `legal_entities` | Cada **titular fiscal** (RUC). Una cadena puede tener varios (otra sociedad, un franquiciado, otro país). | `tenant_id`, `country_code`, `tax_id`, `legal_name`, `trade_name`, `head_office_address` (→ `dirMatriz`), `keeps_books` (→ `obligadoContabilidad`), `tax_regime` | `unique (tenant_id, country_code, tax_id)`. `sri_issuer_settings` de `docs/22` pasa a colgar de aquí (una por RUC, no una por tenant). |
| `org_unit_kinds` | Catálogo **editable** de niveles (país, región, ciudad, zona, marca…) con opción «crear nuevo», como pidió el autor para las listas de opciones | `tenant_id`, `name`, `sort` | Valores semilla + los que cree el dueño. |
| `org_units` | Árbol de la cadena | `tenant_id`, `parent_id`, `kind_id`, `name`, `path ltree` | Mismo tenant que el padre; sin ciclos (trigger); `path` mantenido por trigger; índice GiST en `path`. |
| `branches` | **Sucursal** = local físico que vende | `tenant_id`, `org_unit_id`, `legal_entity_id`, `code`, `name`, `address`, `city`, `country_code`, `timezone`, `lat/lng`, `status` (`planned`, `active`, `temporarily_closed`, `closed`), `opened_on`, `closed_on` | Una sucursal pertenece a **una** entidad legal. No se borra: se cierra (conserva el historial de ventas). |
| `sri_establishments` (de `docs/22`) | Establecimiento del RUC | + `legal_entity_id`, `branch_id unique`, `estab_code`, `address` (→ `dirEstablecimiento`), `ruc_status` (abierto/cerrado), `registered_on` | `unique (legal_entity_id, estab_code)`; `estab_code ~ '^[0-9]{3}$'` y distinto de `000` (CHECK fácil de ampliar si el SRI cambia los dígitos, hecho 6). Si `ruc_status = cerrado`, no se emite (hecho 11). |
| `cash_registers` | **Caja** física o canal de cobro | `tenant_id`, `branch_id`, `name`, `kind` (`pos`, `web`, `sri_backup`, `manual_booklet`), `is_active` | La web tiene su propia «caja» lógica sin turnos. |
| `sri_emission_points` (de `docs/22`) | Punto de emisión | + `establishment_id`, `pto_code`, `cash_register_id unique`, `mode` (`electronic`, `preprinted`) | `unique (establishment_id, pto_code)`; un punto por caja y **exclusivo por modalidad** (hecho 13). Mismo CHECK de dígitos. |
| `sri_sequences` (o columnas en `sri_emission_points`, como hoy en `docs/22`) | Siguiente secuencial | `emission_point_id`, `environment`, `cod_doc`, `next_sequential` | Clave `(emission_point_id, environment, cod_doc)`; `select … for update` (hecho 9). El inicial es editable solo mientras no se haya emitido nada. |
| `branch_permits` + `permit_kinds` | Permisos por local y su vencimiento | `branch_id`, `kind_id` (LUAE, registro turístico, bomberos…, **ampliable**), `number`, `issued_on`, `expires_on`, `file_path` (bucket privado) | Alerta N días antes del vencimiento. La patente va en `legal_entity_tax_registrations` (`legal_entity_id`, `municipality`) porque es por cantón (hecho 22). |
| `staff_assignments` | Quién trabaja dónde y con qué rol (enlaza con RRHH) | `employee_id`, `branch_id`, `role_id`, `valid_from`, `valid_to` | Un empleado puede rotar entre sucursales y queda el historial. |
| `access_scopes` | **Alcance** de acceso al panel | `user_id`, `org_unit_id` **o** `branch_id`, `role` | Un gerente de ciudad ve todas las sucursales bajo su nodo (`path <@`). |
| `cash_sessions` | **Turno de caja** | `tenant_id`, `branch_id`, `cash_register_id`, `responsible_employee_id`, `opened_by`, `opened_at`, `opening_float`, `closed_by`, `closed_at`, `expected_cash`, `counted_cash`, `difference`, `status` (`open`, `counting`, `closed`, `reviewed`), `reviewed_by`, `review_note` | Índice único parcial: **una sola sesión abierta por caja**. `expected_cash` y `difference` los calcula Postgres al cerrar. |
| `cash_movements` | Entradas y salidas de efectivo que no son ventas | `session_id`, `kind` (`pay_in`, `pay_out`, `drop`, `refund`), `amount`, `reason`, `authorized_by`, `created_at` | Solo por RPC; motivo obligatorio; los montos sobre el umbral requieren un autorizador distinto del cajero. |
| `cash_counts` | Arqueos (ciegos) | `session_id`, `attempt` (1–2), `breakdown jsonb` (billetes y monedas), `total`, `counted_by`, `witness_id`, `counted_at` | `attempt <= 2` (hecho 27). |
| `orders` (existente) | Venta | + `branch_id not null`, `channel` (`dine_in`, `takeaway`, `web`, `delivery`), `cash_session_id` (si se cobró en efectivo en caja) | Permite saber qué sucursal vende qué plato, qué cliente compró dónde y a qué hora. |
| `branch_menu_items` | Disponibilidad y **precio sobrescrito** por sucursal | `branch_id`, `menu_item_id`, `is_available`, `price_override` | Herencia tipo Simphony: precio de la carta central salvo que la sucursal lo sobrescriba (hecho 32). El precio **lo resuelve `create_order`**, nunca el navegador. |
| `branch_stock` | Inventario por sucursal | `branch_id`, `ingredient_id`, `quantity` | **Impacto grande**: hoy el stock es único; obliga a leer `docs/03` y `docs/04` completos antes de tocarlo. |

### 2.3 RPC y funciones (todas `SECURITY DEFINER`, `search_path` fijo, revocadas a `public, anon, authenticated` salvo grant explícito)

| Función | Qué hace | Notas |
|---|---|---|
| `user_branch_ids()` | Devuelve las sucursales visibles para el usuario (por `access_scopes` y `org_units.path`) | STABLE; la usan las policies, así que conserva EXECUTE para `authenticated` (excepción documentada en la regla 2 de `docs/21`). |
| `open_cash_session(register_id, opening_float)` | Abre el turno | Falla si ya hay una abierta (`session_already_open`) o si el usuario no está asignado a esa sucursal. |
| `register_cash_movement(session_id, kind, amount, reason, authorizer)` | Pago, retiro o depósito | Valida el umbral y el autorizador. |
| `submit_cash_count(session_id, breakdown)` | Conteo ciego | **No devuelve el esperado** hasta el segundo intento o el cierre. |
| `close_cash_session(session_id)` | Cierra | Rechaza si hay pedidos abiertos en esa caja (hecho 28); calcula el esperado y la diferencia en Postgres. |
| `review_cash_session(session_id, note)` | Revisión del gerente | Obligatoria si `abs(difference) > umbral` (umbral configurable por tenant, no un número mágico). |
| `prepare_invoice(order_id)` (de `docs/22`) | Numera la factura | Toma `estab` de la sucursal del pedido y `ptoEmi` de la caja que cobró (o del punto web). |

### 2.4 Interruptores (venta por módulos)

- `module_sucursales`: apagado ⇒ el tenant tiene una sola sucursal creada
  automáticamente, el árbol no se muestra y todo funciona igual.
- `module_caja`: apagado ⇒ no se exigen turnos; las ventas se asocian solo a
  la sucursal.
- La facturación ya tiene `module_facturacion` (`docs/21` H14). Mismo patrón:
  `is_module_enabled(key)` en SQL y `{ok:false, error:'module_disabled'}`.

---

## 3. Mapeo sistema ↔ SRI

| Concepto del sistema | Concepto SRI | Campo XML / dónde | Regla |
|---|---|---|---|
| `legal_entities` (RUC) | Contribuyente / RUC | `ruc`, `razonSocial`, `nombreComercial`, `dirMatriz`, `obligadoContabilidad` | Una cadena puede tener varios RUC; cada uno emite con su propia firma y configuración. |
| `branches` + `sri_establishments` | Establecimiento (001 = matriz, PROBABLE) | `estab`, `dirEstablecimiento` | Abrir una sucursal ⇒ abrir el establecimiento en el RUC (≤ 30 días) **antes** de facturar desde ella; cerrarla ⇒ cerrarlo y bloquear la emisión. |
| `cash_registers` + `sri_emission_points` | Punto de emisión | `ptoEmi` | Uno por caja; la web y el respaldo (Facturador SRI) con puntos propios; no requiere trámite (PROBABLE). |
| `sri_sequences` | Secuencial | `secuencial` (9 dígitos) | Por punto de emisión, ambiente y tipo de comprobante; sin huecos ni duplicados. |
| `cash_sessions` | — (no existe en el SRI) | — | Control interno: responsable del efectivo; el cajero queda en la sesión, no en la numeración. |
| `org_units` | — (no existe en el SRI) | — | Solo para gestión y reportes (país, ciudad, zona). |
| Plataforma vendida a terceros | Proveedor de sistemas de facturación | `campoAdicional nombre="RUC Proveedor"` | Si se comercializa con facturación: registro con establecimiento exclusivo (CIIU J62021002) y RUC del proveedor en cada comprobante. |
| `legal_entities.country_code ≠ EC` | — | — | Otro país = otro régimen fiscal (series, numeración, firma). Diseñar tablas `fiscal_*` por país con un adaptador; **no investigado**. |

Por qué un punto de emisión **por caja** (y no por cajero): el secuencial se
bloquea con `select … for update`; dos cajas en el mismo punto se esperarían
entre sí y un error en una afectaría a la otra. Al cajero se le identifica por
la sesión de caja.

---

## 4. Preguntas para el contador / el dueño

1. ¿Qué establecimientos están abiertos hoy en el RUC y cuál es la matriz?
2. Si se abre un local en un centro comercial o un kiosco en otra dirección,
   ¿se registra como establecimiento nuevo? (PROBABLE que sí, por tener otra
   dirección; confirmar.)
3. ¿Cuántas cajas tendrá cada local y qué códigos de punto de emisión se usan
   ya (caja, web, Facturador SRI, talonario)?
4. ¿Qué umbral de diferencia de caja obliga a la revisión del gerente? ¿Existe
   un reglamento interno aprobado (necesario para cualquier sanción por
   faltantes)?
5. Si se vende la plataforma con facturación: ¿quién es el proveedor ante el
   SRI (el RUC del desarrollador o una sociedad) y cuándo se registra?

---

## 5. Fuentes

| Clave | Fuente | Fecha | URL |
|---|---|---|---|
| F234 | SRI, Ficha técnica de comprobantes electrónicos, esquema offline v2.34 (leída localmente con pdftotext) | 27/07/2026 | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/f8d9bb36-5632-4f96-b463-b9265b55338c/FICHA%20TE%cc%81CNICA%20COMPROBANTES%20ELECTRO%cc%81NICOS%20ESQUEMA%20OFFLINE%20Versio%cc%81n%202.34.pdf |
| SRI-FE | SRI, página de facturación electrónica | consultada 09/10/2026 | https://www.sri.gob.ec/facturacion-electronica |
| RCV-SRI | SRI, Reglamento de Comprobantes de Venta, Retención y Documentos Complementarios (DE 430), codificación | última modificación 29/12/2023 | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/9fb49475-f058-49a1-b08a-f31bf4deb074/Reglamento_Comprobantes_Venta_RetencionYDC_29122023.pdf |
| R25a | SRI, Res. NAC-DGERCGC25-00000014 (anulación y transmisión) | firmada 27/06/2025 | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar?id=137046a6-787c-47fb-a2d7-176595d292dc&nombre=NAC-DGERCGC25-00000014.pdf |
| R25b | SRI, Res. NAC-DGERCGC25-00000017 (reforma a la 25-14) | firmada 29/07/2025 | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar?id=e98fc8a6-299e-4ea9-8de7-2f6c70dbb4f5&nombre=NAC-DGERCGC25-00000017.pdf |
| CT-2026 | Código del Trabajo, compilación con última reforma 09/04/2026 (PDF alojado por el SERCOP) | consultada 09/10/2026 | https://portal.compraspublicas.gob.ec/sercop/wp-content/uploads/2026/08/CODIGO-DEL-TRABAJO.pdf |
| TA-26 | Teleamazonas, el SRI dispone el registro obligatorio de proveedores de facturación electrónica | jul-2026 | https://www.teleamazonas.com/actualidad/noticias/economia/sri-dispone-registro-obligatorio-proveedores-facturacion-electronica-ecuador-124276/ |
| PRIM-SRI-26 | Primicias, nuevas obligaciones para proveedores y contribuyentes de facturación electrónica | jul-2026 | https://www.primicias.ec/economia/sri-facturacion-electronica-proveedores-contribuyentes-registro-comprobantes-129013/ |
| EY-22 | EY Ecuador, Tax Alert: reformas al Reglamento de Comprobantes (comparativo, art. 26) | nov-2022 | https://ey.com/content/dam/ey-unified-site/ey-com/es-ec/technical/tax/documents/ey-tax-alert-nov10-reformas-reglamento-comprobantes-venta-retencion-documentos-complementarios.pdf |
| GOB-RUC-PJ | gob.ec, Actualización del RUC, persona jurídica | act. 18/03/2026 | https://www.gob.ec/sri/tramites/actualizacion-registro-unico-contribuyente-ruc-persona-juridica |
| GOB-RUC-PN | gob.ec, Actualización del RUC, persona natural | act. 23/06/2025 | https://www.gob.ec/sri/tramites/actualizacion-registro-unico-contribuyente-ruc-persona-natural |
| NMS-17 | nmslaw, requisitos del RUC (Res. NAC-DGERCGC17-00000587) | 26/12/2017 | https://nmslaw.com.ec/blog/2017/12/26/requisitos-inscripcion-actualizacion-suspension-cancelacion-ruc/ |
| MOORE-168 | Moore Ecuador, Conectados 168: registro de proveedores (Res. NAC-DGERCGC26-00000027) | sep-2026 | https://ec.moore-global.com/wp-content/uploads/sites/12/2026/09/Conectados-Moore-No.-168-SRI-crea-el-Registro-de-Proveedores-de-Sistemas-Informaticos-y-Servicios-de-Facturacion-Electronica.pdf |
| NMS-26 | nmslaw, registro obligatorio de proveedores de facturación electrónica | 03/08/2026 | https://nmslaw.com.ec/blog/2026/08/03/registro-obligatorio-proveedores-sistemas-facturacion-electronica-ecuador/ |
| NMS-25 | nmslaw, reforma a la anulación de comprobantes (Res. 25-14 y 25-17) | 04/08/2025 | https://nmslaw.com.ec/blog/2025/08/04/sri-reforma-reglas-anulacion-comprobantes-electronicos-ecuador/ |
| PRIM-26 | Primicias, transmisión inmediata obligatoria desde enero de 2026 | ene-2026 | https://www.primicias.ec/economia/transmision-facturas-electronicas-sri-obligatoria-enero2026-112780/ |
| SIIGO-NUM | Siigo, qué es el número de factura | sin fecha visible | https://www.siigo.com/ec/blog/obligaciones-fiscales/que-es-el-numero-de-factura-y-como-se-ve/ |
| GOB-LUAE | gob.ec, LUAE (GADDMQ) | act. 21/08/2024 | https://www.gob.ec/gaddmq/tramites/licencia-metropolitana-unica-ejercicio-actividades-economicas-luae |
| GOB-PAT | gob.ec, Declaración de patente y 1,5 por mil (Quito) | act. 21/08/2024 | https://www.gob.ec/gaddmq/tramites/declaracion-impuestos-patente-15-x-mil-activos-totales-quito |
| DE-PAT | Derecho Ecuador, Patente municipal (COOTAD 547-548) | sin fecha visible | https://derechoecuador.com/patente-municipal/ |
| QT-AYB | Quito Turismo, formulario de registro de alimentos y bebidas | 2024 | https://www.quito-turismo.gob.ec/descargas/2024/FORMULARIO_AYB.pdf |
| PRIM-QT | Primicias, registro turístico en Quito en 10 minutos | sin fecha visible | https://www.primicias.ec/noticias/economia/registro-turisticos-negocios-quito-municipio |
| UTMACH | Tesis UTMachala sobre el art. 44 del Código del Trabajo | sin fecha visible | https://repositorio.utmachala.edu.ec/handle/48000/10285 |
| ED-44 | El Diario, multas por faltas y art. 44 | 31/03/2026 | https://www.eldiario.ec/centro/no-cumplir-con-tu-jornada-laboral-en-ecuador-te-puede-representar-una-multa-que-supera-los-80-dolares-31032026/ |
| ORA-ENT | Oracle Simphony, Enterprise | consultada 09/10/2026 | https://docs.oracle.com/en/industries/food-beverage/simphony/simcg/c_enterprise.htm |
| ORA-ZON | Oracle Simphony, Zones | consultada 09/10/2026 | https://docs.oracle.com/en/industries/food-beverage/simphony/simcg/c_zones.htm |
| TOAST-ENT | Toast, Enterprise module overview | consultada 09/10/2026 | https://doc.toasttab.com/doc/platformguide/sharingMenusAndOtherInformationAmongRestaurants.html |
| TOAST-BLIND | Toast, conteo ciego de caja | consultada 09/10/2026 | https://support.toasttab.com/es-US/article/configure-blind-cash-out-but-still-seeing-cash-in-hand-on-shift-review |
| BEAN-Z | Beancount, cierre del día y arqueo | 14/09/2026 | https://beancount.io/blog/2026/09/14/end-of-day-close-z-reports-cash-drawer-daily-sales-reconciliation-guide |
| PLUM-BLIND | PlumPOS, Blind cash count | sin fecha visible | https://plumpos.com/glossary/blind-cash-count.html |
| YOF | Yo-Facturo, cierre de caja diario | sin fecha visible | https://yo-facturo.com/blog/como-hacer-el-cierre-de-caja-diario/ |
| docs/22 | Repo, `docs/22-facturacion-electronica.md` §2.10, §4 y H25 | 09/10/2026 | (interno) |

---

## Verificación (2026-10-09)

Verificación adversarial contra fuentes primarias: páginas oficiales de gob.ec
(actualización del RUC, LUAE, patente de Quito), Reglamento de Comprobantes de
Venta (codificación del SRI), Res. NAC-DGERCGC25-00000014 y 25-00000017, ficha
técnica del SRI v2.34 y Código del Trabajo (compilación al 09/04/2026).
Confirmados sin cambios: hechos 1, 2 y 3 (crear establecimientos, 30 días del
art. 14 de la Ley del RUC, trámite gratuito en línea o presencial; página
actualizada el 18/03/2026), 7-11 y 16 (49 dígitos, módulo 11, error 45, RUC y
establecimiento activos, RUC del proveedor a los 60 días calendario), 18-19
(LUAE por establecimiento, categorías 1-3, mes por noveno dígito de febrero a
noviembre, sin costo, requisitos previos) y 23 (RAET, en línea, junio para
obligados a llevar contabilidad).

| Hecho | Qué cambió | Antes → después |
|---|---|---|
| 6 | Leído el art. 26 vigente en la codificación del SRI | CONFIRMADO por comparativo de EY → CONFIRMADO por texto oficial (reforma DE 586, RO 186-3S, 10/11/2022) |
| 14 | Leídas las dos resoluciones del SRI | PROBABLE → CONFIRMADO; la duda «29 o 30/07/2025» se resuelve: la Res. 25-17 se firmó el 29/07/2025 |
| 15 | **Estado corregido** | CONFIRMADO → PROBABLE (solo consultora y bufete; no se leyó la resolución); se añade que la prensa habla de 30 días hábiles |
| 17 | Fecha de publicación hallada en prensa | DUDOSO → PROBABLE: R.O. del 28/07/2026; los 60 días calendario vencieron hacia el 26/09/2026 |
| 30 | Leído el art. 44 del CT | PROBABLE → CONFIRMADO (lit. a y b) |
| Fuentes | Nuevas | RCV-SRI, R25a, R25b, CT-2026, TA-26, PRIM-SRI-26 |

Sin cambios de estado: 4 (DUDOSO), 5, 12, 20-22, 24-29 (PROBABLE: práctica de la
industria o fuentes secundarias) y 31-33 (documentación de los fabricantes).
