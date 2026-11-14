-- =====================================================================
-- La configuración solo se escribe por sus RPC y `anon` no escribe ninguna
-- tabla (D55; F-333 y F-335, el camino directo; F-350, que amplía F-276;
-- 29-oct).
--
-- Hasta aquí `app_settings` y `payment_settings` tenían una policy FOR ALL
-- para el dueño (`app_settings_admin_all` y `payment_settings_admin_all`,
-- migración 20261008190000) y `authenticated` conservaba INSERT, UPDATE y
-- DELETE en las dos. Con un PATCH, POST o DELETE de PostgREST, la sesión del
-- dueño (o una robada) cambiaba cualquier ajuste o la cuenta bancaria donde
-- transfieren los clientes sin pasar por `set_app_setting` ni por
-- `update_payment_settings`: sin la validación de la base (rango, tipo y
-- clave conocida), sin la reautenticación fuerte de S15 y sin el motivo en
-- la bitácora. Un DELETE no dejaba ninguna fila (los disparadores de la
-- bitácora son AFTER INSERT OR UPDATE) y un valor que no es booleano en
-- `admin_mfa_required` apagaba la exigencia del código, porque `is_admin()`
-- solo la pide con `true` (sondas `modulos-web-marketing-config-1.sql` y
-- `modulos-transversal-3.sql` de la revisión E5).
--
-- `anon` conservaba además escritura de tabla en siete tablas (F-350):
-- INSERT en `expenses`; INSERT y UPDATE en `inventory_items` y
-- `menu_items`; INSERT, UPDATE y DELETE en `menu_categories`,
-- `receipt_cleanup_queue` y `recipes`; UPDATE y DELETE en `profiles`. La RLS
-- los frenaba (sonda `modulos-transversal-1.sql`), pero la causa seguía: los
-- privilegios por omisión de `postgres` en `public` le dan `anon=arwd` a toda
-- tabla nueva. (`orders` y `order_events` los cerró D51, 20261029110000.)
--
-- Verificado antes de escribir (29-oct, consultas de solo lectura a la base
-- local del dueño y lectura del código):
-- - el panel solo LEE las dos tablas (`lib/settings.ts`, `lib/dispatch.ts`,
--   `lib/personal-data.ts`); ninguna Edge Function ni script de `scripts/`
--   las escribe por la API, y las e2e lo hacen con service_role
--   (`verify:schema` tenía dos limpiezas con la sesión del dueño: pasan a
--   service_role en este mismo cambio);
-- - las cuatro funciones que las escriben (`set_app_setting`,
--   `update_payment_settings`, `update_payment_options` y
--   `refresh_zone_daily_stats`) son SECURITY DEFINER de postgres;
-- - de las 19 funciones que `anon` ejecuta, 18 son SECURITY DEFINER y la
--   otra (`is_translations`) no escribe; ninguna función SECURITY INVOKER
--   escribe esas siete tablas, y ningún disparador de `storage` escribe en
--   `public`. Ninguna tabla de `public` es de una extensión, ni tiene un
--   permiso para PUBLIC, y `anon` no es miembro de otro rol.
--
-- Qué cambia:
-- 1) `app_settings` y `payment_settings`: `authenticated` solo lee, y solo
--    el dueño (policy FOR SELECT con `is_admin()`, como `module_switches`).
--    Las escriben las RPC SECURITY DEFINER y service_role; sus disparadores
--    (bitácora, motor de traducción, tarjeta en línea, `updated_at`) siguen
--    igual y ahora solo se disparan desde ahí.
-- 2) `anon` sin INSERT, UPDATE ni DELETE en ninguna tabla ni vista de
--    `public` (en la base del dueño, justo las siete de arriba). SELECT se
--    queda: lo gobierna la RLS de cada tabla. Revocar el privilegio de tabla
--    quita también el de cada columna.
-- 3) Los privilegios por omisión de postgres en `public` ya no le dan a
--    `anon` INSERT, UPDATE ni DELETE en las tablas que se creen desde aquí,
--    como 20261027200000 hizo con TRUNCATE y compañía. Las secuencias
--    (`anon=rwU`) quedan para después (E9).
--
-- `scripts/verificar-privilegios.mjs` vigila desde aquí las tres cosas: una
-- tabla de `public` sin RLS, una tabla que `anon` pueda escribir y los
-- privilegios por omisión. Idempotente (revocar dos veces no cambia nada; las
-- policies se borran si existen y se vuelven a crear) y no destructiva: no
-- cambia datos. Se revierte con `grant insert, update, delete on
-- public.app_settings, public.payment_settings to authenticated` y las dos
-- policies FOR ALL de antes, en una migración nueva.
-- =====================================================================

-- 1) La configuración: el dueño la lee; la escriben solo las RPC.
revoke insert, update, delete on table public.app_settings from public, anon, authenticated;
drop policy if exists app_settings_admin_all on public.app_settings;
drop policy if exists app_settings_admin_select on public.app_settings;
create policy app_settings_admin_select on public.app_settings
  for select to authenticated
  using ((select public.is_admin()));
comment on table public.app_settings is
  'Ajustes del negocio, clave y valor. D55 (20261029170000): el dueño los lee y se escriben solo por set_app_setting (que los valida con validate_app_setting y pide S15 donde corresponde) o por funciones internas SECURITY DEFINER; authenticated no tiene INSERT, UPDATE ni DELETE.';

revoke insert, update, delete on table public.payment_settings from public, anon, authenticated;
drop policy if exists payment_settings_admin_all on public.payment_settings;
drop policy if exists payment_settings_admin_select on public.payment_settings;
create policy payment_settings_admin_select on public.payment_settings
  for select to authenticated
  using ((select public.is_admin()));
comment on table public.payment_settings is
  'La cuenta para transferencias y las formas de pago de la web (fila id = 1). D55 (20261029170000): el dueño la lee y se escribe solo por update_payment_settings y update_payment_options; el público recibe lo necesario por get_payment_settings y get_payment_options.';

-- 2) anon no escribe ninguna tabla ni vista de public.
do $$
declare
  v_rel record;
begin
  for v_rel in
    select c.oid::regclass as rel
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public'
       and c.relkind in ('r', 'p', 'v', 'm', 'f')
       and not exists (select 1 from pg_depend d
                        where d.objid = c.oid and d.deptype = 'e')
  loop
    execute format('revoke insert, update, delete on table %s from public, anon', v_rel.rel);
  end loop;
end $$;

-- 3) Ni a las tablas que postgres cree desde aquí.
alter default privileges for role postgres in schema public
  revoke insert, update, delete on tables from anon;
