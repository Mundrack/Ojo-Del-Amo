-- =====================================================================
-- F-155 (B9.3, auditoría final parte 6): «Eliminar mi cuenta» es solo de
-- los clientes.
--
-- delete_my_account frenaba al dueño con is_admin(), que da false a un
-- dueño sin el segundo factor (aal1) cuando lo exige (admin_mfa_required):
-- con solo su contraseña, alguien borraba la cuenta del dueño. Y cualquiera
-- del personal borraba la suya por la API, con su rastro en la nómina, la
-- caja y la bitácora (el panel no lo ofrece: /mis-pedidos lo manda a
-- /admin). Ahora se mira el rol del perfil: la del dueño no se borra desde
-- aquí, y las del personal las da de baja el dueño o RRHH en Gerencia →
-- Personal (sus registros laborales se conservan). Lo de los clientes no
-- cambia.
--
-- CREATE OR REPLACE conserva los permisos (se repiten tal cual).
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.delete_my_account()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_ids uuid[];
  v_q   int := 0;
  v_inv int := 0;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Debes iniciar sesión.');
  end if;
  -- F-155: el rol del perfil, no is_admin() (da false sin el segundo factor).
  if exists (select 1 from public.profiles where id = v_uid and role = 'admin') then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'La cuenta de administrador no se elimina desde aquí.');
  end if;
  if exists (select 1 from public.profiles where id = v_uid and role = 'personal') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Las cuentas del personal las da de baja el dueño o RRHH en Gerencia → Personal; tus registros laborales se conservan.');
  end if;

  select coalesce(array_agg(id), '{}'::uuid[]) into v_ids
    from public.orders where customer_id = v_uid;

  -- Los comprobantes contienen datos bancarios del cliente. Supabase no
  -- permite borrar objetos de Storage desde SQL (storage.protect_delete),
  -- así que se desvinculan del pedido y su ruta queda en cola para que el
  -- admin los borre por la API (panel → Datos personales).
  insert into public.receipt_cleanup_queue (path, reason)
  select public.receipt_path(payment_receipt_url), 'delete_my_account'
    from public.orders
   where id = any(v_ids)
     and public.receipt_path(payment_receipt_url) is not null
  on conflict (path) do nothing;
  get diagnostics v_q = row_count;

  update public.orders set
    customer_name = 'Cliente eliminado', customer_phone = null, notes = null,
    allergy_notes = null, health_consent_at = null,
    address = null, delivery_reference = null,
    billing_name = null, billing_id = null, billing_email = null, billing_address = null,
    payment_receipt_url = null,
    customer_id = null,
    anonymized_at = coalesce(anonymized_at, now())
  where id = any(v_ids);

  update public.order_items set notes = null
   where order_id = any(v_ids) and notes is not null;

  -- H25: las facturas electrónicas se conservan 7 años (obligación
  -- tributaria). Al borrar la cuenta pierden el vínculo (customer_id pasa a
  -- null por la llave foránea), pero no se borran.
  select count(*) into v_inv from public.electronic_invoices where customer_id = v_uid;

  delete from auth.users where id = v_uid;
  return jsonb_build_object('ok', true,
    'orders_anonymized', coalesce(array_length(v_ids, 1), 0), 'receipts_queued', v_q,
    'invoices_kept', v_inv,
    'invoices_notice', case when v_inv > 0 then
      'Tus facturas electrónicas se conservan 7 años por obligación tributaria, ya sin vínculo con tu cuenta.' end);
exception when others then
  raise warning 'delete_my_account falló para %: % / %', v_uid, sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No pudimos eliminar la cuenta. Escríbenos y lo hacemos a mano.');
end;
$$;

revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
