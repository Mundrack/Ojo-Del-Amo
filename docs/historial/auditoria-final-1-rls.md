# Auditoría final · parte 1: RLS, policies y privilegios

**Fecha:** 25-oct-2026 (B9.3 del plan de cierre). **Rama:** `fase/b9-cierre`.
**Base:** la local del dueño (sembrada), con todas las migraciones hasta
`20261027140000`. **Quién:** Claude (Opus 5.5), con consultas al catálogo de
Postgres; cada hallazgo va a `docs/41` y cada corrección, con su prueba.

## Método

Se recorrió el catálogo entero (`pg_class`, `pg_policies`, `pg_proc`,
`pg_roles`, `storage.buckets`) en lugar de leer migración por migración: así
cuenta lo que de verdad rige hoy, no lo que dice cada archivo. Los mismos
chequeos se pueden repetir con las consultas del final. La lista blanca de
funciones (`scripts/funciones-publicas.json`) y los privilegios de las vistas
los revisa además `npm run verify:privileges` (en verde el 25-oct); la matriz
§4b de `verify:schema` corre en la `ci:local` final sobre base nueva (B3.3),
que espera las pruebas del SRI del dueño.

## Resultados

| Chequeo | Resultado | Lectura |
| --- | --- | --- |
| Tablas de `public` sin RLS | 0 de 150 | ✅ |
| Tablas con RLS y sin ninguna policy | 12 | ✅ a propósito: por la API no se leen y solo entran por funciones definer (abajo) |
| Policies que alcanzan a `anon` | 6 de lectura de la carta pública y la subida de capturas | ✅ la carta es pública; la captura sube con nombre al azar y solo vale cuando una RPC la liga (B6.1) |
| Policies de escritura que no miran quién llama | 1: la subida anónima de capturas | ✅ por diseño (B6.1) |
| Policies que llaman una función que su rol no puede ejecutar | 0 | ✅ (el riesgo existía al escribir DR34: `has_tenant_permission` no es de `anon`; las policies nuevas van aparte) |
| Policies de tablas con `tenant_id` que abren por `is_admin()` sin mirar el negocio | 25 → 0 | **F-127**, corregida (migración `20261027140000`) |
| Tablas sin `tenant_id` | 37 | **F-128**, registrada: su aislamiento entre negocios depende de H37/H38 (abajo) |
| Vistas | 2: `order_history` (definer con `security_barrier` y su propio filtro de permisos, B6.6) y `order_items_sold` (invoker, sin permisos para la API) | ✅; `order_history` comparte F-128 (el dueño ve los pedidos de todos los negocios) |
| Funciones `SECURITY DEFINER` sin `search_path` | 0 | ✅ |
| EXECUTE contra la lista blanca | igual a la lista (`verify:privileges`) | ✅ |
| Buckets | 8 privados; `menu-images` y `menu-models` públicos | ✅ la carta y sus modelos 3D son públicos a propósito; los demás se leen con URL firmada |

**Las 12 tablas sin policies** (solo por funciones definer): `branch_assignment_changes`,
`compliance_filing_payloads`, `compliance_reminders_sent`,
`employee_branch_history`, `employee_sensitive` (RRHH, con `hr.sensitive` y el
acuerdo de confidencialidad), `journal_counters`, `legal_entity_tax_history`,
`platform_admins`, `push_subscriptions`, `push_vapid` (las claves de los
avisos), `rate_limits` y `translation_jobs`.

## Hallazgos

- **F-127 (media, corregida sin publicar).** 25 policies de lectura en tablas
  con `tenant_id` abrían por `is_admin()` (o por la fila propia) sin mirar el
  negocio, entre ellas las de `integration_secrets`,
  `sri_signing_certificates`, `customer_consents`, `loyalty_members`,
  `reservations`, `online_payments`, `staff_roles` y `temporary_grants`. Con
  un segundo negocio, su dueño las leería por la API. Se rehicieron con su
  mismo texto dentro de `tenant_id = current_tenant_id() and (…)`. Hoy no
  cambia lo que se ve (un solo negocio); queda listo para H37/H38. Prueba:
  `verificar-policies-del-negocio.sql` (la consulta de la auditoría da cero
  filas; con un segundo negocio, el dueño del primero no ve sus avisos ni
  sus interruptores; dos mutantes atrapados).
- **F-128 (alta para la plantilla, sin efecto hoy; decisión).** 37 tablas no
  tienen `tenant_id`. Unas son globales a propósito (los parámetros legales,
  el catálogo de permisos, los roles contables, los motivos, los negocios,
  los administradores de la plataforma, las claves de los avisos y los
  topes). Otras heredan el negocio de su tabla madre (líneas, eventos y
  modificadores del pedido, cuentas y pagos de la reserva, líneas e intentos
  de la factura, alergias del perfil). Y otras son datos del negocio sin
  ningún alcance: `orders` (va por su sucursal, como `order_in_my_tenant`),
  la carta (`menu_items`, `menu_categories` y sus alérgenos), `expenses`,
  `purchases`, `inventory_items`, `recipes`, `app_settings`,
  `payment_settings`, `profiles` y `receipt_cleanup_queue`. Sus policies del
  dueño y la vista `order_history` abren para todos los negocios. Es el
  trabajo de H37/H38 (`docs/34`): sumar `tenant_id` con su relleno y sus
  policies. Hasta entonces, una instalación es de un solo negocio.

## Cómo repetirla

```sql
-- Policies de tablas con tenant_id que abren por is_admin() sin el negocio (debe dar 0 filas).
select p.tablename, p.policyname
  from pg_policies p
  join pg_class c on c.relname = p.tablename
  join pg_namespace n on n.oid = c.relnamespace and n.nspname = p.schemaname
 where p.schemaname = 'public'
   and exists (select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'tenant_id' and not a.attisdropped)
   and (coalesce(p.qual, '') || coalesce(p.with_check, '')) ~ 'is_admin'
   and (coalesce(p.qual, '') || coalesce(p.with_check, '')) !~ '(tenant_id|current_tenant_id)';

-- Policies que llaman una función que su rol no puede ejecutar (debe dar 0 filas).
with calls as (
  select p.tablename, p.policyname, r.rolname, m[1] as fn
    from pg_policies p
    cross join lateral regexp_matches(coalesce(p.qual, '') || ' ' || coalesce(p.with_check, ''),
                                      '([a-z_][a-z0-9_]*)\(', 'g') m
    cross join lateral unnest(p.roles) as rr(role)
    join pg_roles r on r.rolname = case when rr.role = 'public' then 'anon' else rr.role end
)
select distinct c.tablename, c.policyname, c.rolname, c.fn
  from calls c join pg_proc f on f.proname = c.fn
  join pg_namespace n on n.oid = f.pronamespace and n.nspname = 'public'
 where not has_function_privilege(c.rolname, f.oid, 'execute');

-- Policies de escritura que no miran quién llama.
select schemaname, tablename, policyname, cmd from pg_policies
 where cmd in ('INSERT', 'UPDATE', 'DELETE', 'ALL') and schemaname in ('public', 'storage')
   and not (coalesce(qual, '') || coalesce(with_check, ''))
       ~ '(is_admin|has_permission|has_tenant_permission|auth\.uid|is_platform_admin|holds_permissions|has_confidentiality|current_user)';
```

La primera consulta es el bloque 1 de `verificar-policies-del-negocio.sql`,
que corre con las demás suites SQL.
