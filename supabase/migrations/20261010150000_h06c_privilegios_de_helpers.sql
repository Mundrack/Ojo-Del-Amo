-- =====================================================================
-- H06c (auditoría 2, parte B) · Privilegios de los helpers puros
--
-- La matriz rol × función de scripts/verificar-esquema.mjs (§4b) y la lista
-- blanca scripts/funciones-publicas.json recorren TODAS las funciones de
-- public. Al escribirlas quedó a la vista que siete helpers puros
-- (try_uuid, try_timestamptz, try_int, try_numeric, receipt_path,
-- is_receipt_url y app_storage_host) seguían ejecutables por anon y
-- authenticated: Supabase concede EXECUTE por defecto y la migración
-- 20261009170000 los dejó a propósito «por si los usan los CHECK».
--
-- Con ellos no se expone ningún dato (son conversiones y comparaciones de
-- texto), pero la regla S4 de docs/00 dice que una función interna no se
-- ejecuta por la API. Se revoca a anon y authenticated lo que solo usan
-- funciones SECURITY DEFINER (corren como su dueño: no les afecta).
-- is_receipt_url y app_storage_host sí los evalúa el CHECK
-- orders_receipt_url_fmt con el rol de quien escribe la fila (el admin, por
-- PostgREST, es `authenticated`): a esos solo se les quita anon, que nunca
-- escribe en orders. is_translations queda como está (CHECK de la carta,
-- migración 20261009120000) e is_admin también (lo evalúan las policies).
--
-- Idempotente: revocar un privilegio que no existe no hace nada. No toca datos.
-- =====================================================================

-- Solo las llaman create_order, register_purchase, set_recipe, rate_limits_active,
-- anonymize_old_orders, delete_my_account y discard_receipt (todas SECURITY DEFINER).
revoke execute on function public.try_uuid(text)        from public, anon, authenticated;
revoke execute on function public.try_timestamptz(text) from public, anon, authenticated;
revoke execute on function public.try_int(text)         from public, anon, authenticated;
revoke execute on function public.try_numeric(text)     from public, anon, authenticated;
revoke execute on function public.receipt_path(text)    from public, anon, authenticated;

-- Los usa el CHECK orders_receipt_url_fmt con el rol que escribe (authenticated).
revoke execute on function public.is_receipt_url(text)  from public, anon;
revoke execute on function public.app_storage_host()    from public, anon;
