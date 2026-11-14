-- =====================================================================
-- D122 · La producción pasa al proyecto de Supabase pbfzrteqrbbbzzordvgp
-- (us-east-1, Postgres 17), decisión del dueño del 4-nov-2026. El proyecto
-- anterior queda de respaldo, sin datos que conservar (0 pedidos y 0
-- facturas), de 2 a 4 semanas, y después se pausa o se borra.
--
-- 1. app_storage_host() devuelve el host del proyecto nuevo. Es el único
--    lugar del esquema con el proyecto escrito (docs/34 §5): comparan con
--    él is_receipt_url (create_order y los CHECK orders_receipt_url_fmt y
--    reservation_payments_receipt), receipt_visible_to_staff y
--    receipts_enqueue_orphans. Sin este cambio, en el proyecto nuevo toda
--    captura de transferencia saldría rechazada. Los mismos atributos que
--    la versión de 20261007100100 (sql, immutable, sin security definer) y
--    los mismos permisos: create or replace conserva los privilegios, y el
--    revoke de 20261010150000 se repite aquí (idempotente) para que la
--    migración diga quién la ejecuta: authenticated, por los CHECK que
--    corren con el rol que escribe; anon, no. Los CHECK no se vuelven a
--    validar: no cambia ninguna fila. En la pila local,
--    `herramientas-claude/app-local.mjs host-local` y
--    `respaldar-local.mjs --restaurar` la vuelven a poner con el host local,
--    como después de un `db reset`.
--
-- 2. La política y los términos suben a la versión 2026-11-04 (D7 de
--    docs/00, D81): el texto ahora dice que los servidores de Supabase
--    están en Estados Unidos (región us-east-1), no en Canadá. Cambia el
--    país de una transferencia internacional (LOPDP Art. 12), y la política
--    promete pedir aceptar la nueva cuando cambie. El código
--    (PRIVACY_VERSION, lib/legal.ts) y la base suben en la misma ventana:
--    el despliegue que apunta al proyecto nuevo. Solo avanza: si la base ya
--    tiene una versión igual o posterior, no la toca.
--
-- Idempotente y no destructiva: no borra nada ni cambia datos de negocio.
-- La versión de la política queda en la bitácora (config.setting_changed,
-- con el antes y el después), como todo cambio de app_settings.
-- Cómo se revierte: una migración nueva con el host anterior y la versión
-- 2026-10-09 (D122).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) El host del Storage de producción
-- ---------------------------------------------------------------------
create or replace function public.app_storage_host()
returns text language sql immutable as $$
  select 'https://pbfzrteqrbbbzzordvgp.supabase.co'
$$;
revoke execute on function public.app_storage_host() from public, anon;
comment on function public.app_storage_host() is
  'Host público del Storage del proyecto de producción (D122: pbfzrteqrbbbzzordvgp, us-east-1, desde el 4-nov-2026). Lo usan is_receipt_url y los CHECK de los comprobantes. En la pila local lo cambian app-local.mjs host-local y respaldar-local.mjs --restaurar.';

-- ---------------------------------------------------------------------
-- 2) La versión de la política y los términos que la web exige
-- ---------------------------------------------------------------------
insert into public.app_settings (key, value) values
  ('privacy_version', '"2026-11-04"'::jsonb)
on conflict (key) do update
  set value = excluded.value, updated_at = now()
  where public.app_settings.value #>> '{}' < excluded.value #>> '{}';
