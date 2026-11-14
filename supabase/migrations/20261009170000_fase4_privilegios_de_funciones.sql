-- =====================================================================
-- Fase 4 (hallazgo nuevo) · Privilegios de funciones en Supabase
--
-- Supabase concede EXECUTE sobre toda función nueva del esquema public a los
-- roles anon y authenticated mediante privilegios por defecto. Por eso
-- `revoke all … from public` no basta: en producción el rol anon podía llamar
-- por la API funciones internas como rate_limit_hit, que es SECURITY DEFINER
-- y permitiría inflar el contador de un teléfono o una IP ajenos para
-- bloquearles los pedidos durante una hora. Se comprobó con
-- has_function_privilege('anon', …) el 2026-10-09.
--
-- Esta migración quita EXECUTE a anon y authenticated en las funciones
-- internas (solo las llaman otras funciones SECURITY DEFINER, que corren como
-- su dueño y no se ven afectadas) y a anon en las RPC que exigen sesión.
-- No se tocan is_admin (la evalúan las policies de RLS como el usuario que
-- consulta) ni los helpers puros que usan los CHECK de las tablas.
--
-- Idempotente: revocar un privilegio que no existe no hace nada.
-- =====================================================================

-- Internas: nadie las llama por la API.
revoke execute on function public.rate_limit_hit(text, text, integer, integer) from anon, authenticated;
revoke execute on function public.rate_limits_active() from anon, authenticated;
revoke execute on function public.client_ip() from anon, authenticated;
revoke execute on function public.is_valid_cedula(text) from anon, authenticated;
revoke execute on function public.ruc_mod11_ok(text, integer[]) from anon, authenticated;
revoke execute on function public.is_valid_billing_id(text) from anon, authenticated;

-- Solo con sesión (admin o el propio titular); por dentro ya validan el rol.
revoke execute on function public.set_app_setting(text, jsonb) from anon;
revoke execute on function public.register_purchase(jsonb, boolean) from anon;
revoke execute on function public.set_recipe(uuid, integer, jsonb) from anon;
revoke execute on function public.daily_points(date, date) from anon;
revoke execute on function public.export_my_data() from anon;
revoke execute on function public.delete_my_account() from anon;
revoke execute on function public.anonymize_old_orders(integer, integer) from anon;
