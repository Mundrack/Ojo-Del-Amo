-- =====================================================================
-- D130 · Cambiar el número de factura pide la reautenticación fuerte
-- (5-nov-2026)
--
-- Hasta aquí save_sri_emission_point solo pedía is_admin(). Después de la
-- primera factura de un punto, su código y su secuencial ya no cambian
-- (F-311, D77); antes, una sesión de administrador robada podía fijar
-- cualquier secuencial inicial (el SRI rechaza o acepta por número: un salto
-- o un número repetido es un problema con el SRI).
--
-- save_sri_emission_point v3: cuando la cuenta tiene una app autenticadora
-- verificada, fijar o cambiar el código o un secuencial pide
-- recent_strong_auth() y un motivo (reauth_required si faltan), como
-- save_legal_entity (el régimen) y save_menu_item_tax (la categoría de IVA).
-- Si no cambia nada, no se pide. La bitácora guarda el motivo. Lo demás es la
-- v2 tal cual.
--
-- Idempotente (create or replace) y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- save_sri_emission_point v3 (D130). La v2 es
-- 20261029320000_facturacion_emisor_produccion_y_tarifas.sql:53.
-- ---------------------------------------------------------------------
create or replace function public.save_sri_emission_point(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- El número del comprobante lleva 9 dígitos.
  c_seq_max  constant bigint := 999999999;
  -- La clave de p que trae el secuencial de cada ambiente (1 pruebas, 2
  -- producción) y tipo (01 factura, 04 nota de crédito). Gemela de
  -- EMISSION_SEQUENCES (lib/sri-config-pure.ts, prueba unitaria).
  c_keys     constant jsonb := '{"1-01": "next_sequential", "1-04": "credit_next_sequential", "2-01": "production_next_sequential", "2-04": "production_credit_next_sequential"}';
  v_register uuid := public.try_uuid(p->>'cash_register_id');
  v_code     text := btrim(coalesce(p->>'code', ''));
  v_estab    uuid;
  v_env      int;
  v_doc      text;
  v_slot     text;
  v_raw      numeric;
  v_next     bigint;
  v_seqs     jsonb := '{}'::jsonb;
  v_emitted  text[] := '{}';
  v_row      public.sri_emission_points%rowtype;
  -- D130: el motivo del cambio (con la reautenticación fuerte) y si cambia
  -- el código o un secuencial de lo que ya está guardado.
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  v_reason   text := btrim(coalesce(p->>'reason', ''));
  v_changed  boolean := false;
  v_points   int := 0;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño configura la facturación.');
  end if;
  select e.id into v_estab
    from public.cash_registers r join public.sri_establishments e on e.branch_id = r.branch_id
   where r.id = v_register and e.tenant_id = public.current_tenant_id();
  if v_estab is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Primero registra el establecimiento de esa sucursal.');
  end if;
  if v_code !~ '^[0-9]{3}$' or v_code = '000' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El punto de emisión lleva 3 dígitos y el secuencial va de 1 a 999 999 999.');
  end if;
  -- Se valida antes de convertir: lo que viene es un entero de 1 a
  -- 999 999 999. Lo que no viene no se toca (en la v1, sin next_sequential
  -- volvía a 1).
  for v_slot in select k from jsonb_object_keys(c_keys) k loop
    if p ? (c_keys->>v_slot) then
      v_raw := public.try_numeric(p->>(c_keys->>v_slot));
      if v_raw is null or v_raw <> trunc(v_raw) or v_raw not between 1 and c_seq_max then
        return jsonb_build_object('ok', false, 'error', 'invalid_input',
          'message', 'Cada secuencial es un número entero de 1 a 999 999 999.');
      end if;
      v_seqs := v_seqs || jsonb_build_object(v_slot, v_raw::bigint);
    end if;
  end loop;
  -- Primero se bloquean y se revisan los puntos de la caja (prepare_invoice
  -- numera con la fila bloqueada): si uno que ya emitió cambiaría su código
  -- o su secuencial, no cambia ninguno.
  for v_row in select * from public.sri_emission_points
                where cash_register_id = v_register
                order by environment, doc_type
                  for update loop
    v_slot := v_row.environment || '-' || v_row.doc_type;
    if exists (select 1 from public.electronic_invoices i where i.emission_point_id = v_row.id) then
      if v_row.code <> v_code or (v_seqs->>v_slot)::bigint <> v_row.next_sequential then
        return jsonb_build_object('ok', false, 'error', 'invalid_state',
          'message', format('Ese punto de emisión ya emitió comprobantes (%s, %s): su código y su secuencial ya no cambian.',
                            case when v_row.environment = 1 then 'pruebas' else 'producción' end,
                            case when v_row.doc_type = '01' then 'factura' else 'nota de crédito' end));
      end if;
      v_emitted := v_emitted || v_slot;
    end if;
    v_points := v_points + 1;
    v_changed := v_changed or v_row.code <> v_code
                 or (v_seqs ? v_slot and (v_seqs->>v_slot)::bigint <> v_row.next_sequential);
  end loop;
  -- D130 (5-nov): fijar o cambiar el número de las facturas (el código o un
  -- secuencial; también la primera vez, antes de la primera factura) pide la
  -- reautenticación fuerte y un motivo, como el régimen o la categoría de IVA,
  -- cuando la cuenta tiene una app autenticadora (sin ella no hay segundo
  -- factor que pedir). Si no cambia nada, no se pide. Sin motivo, el pedido no
  -- pasó por el cuadro de la reautenticación: se pide aunque la sesión ya sea
  -- fuerte, así el panel abre el cuadro y no un error sin campo para el motivo.
  v_changed := v_changed or v_points < 4;
  if v_changed and exists (select 1 from auth.mfa_factors f
                            where f.user_id = auth.uid() and f.status = 'verified') then
    if v_reason = '' or not public.recent_strong_auth() then
      return public.reauth_required();
    end if;
    if char_length(v_reason) not between c_reason_min and c_reason_max then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Escribe el motivo del cambio (de 3 a 300 caracteres).');
    end if;
  end if;
  foreach v_env in array array[1, 2] loop
    foreach v_doc in array array['01', '04'] loop
      v_slot := v_env || '-' || v_doc;
      -- El que ya emitió queda como está (código y secuencial revisados arriba).
      continue when v_slot = any (v_emitted);
      v_next := (v_seqs->>v_slot)::bigint;
      update public.sri_emission_points
         set code = v_code, establishment_id = v_estab, next_sequential = coalesce(v_next, next_sequential)
       where cash_register_id = v_register and environment = v_env and doc_type = v_doc;
      if not found then
        insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type, next_sequential)
        values (v_estab, v_register, v_code, v_env, v_doc, coalesce(v_next, 1));
      end if;
    end loop;
  end loop;
  perform public.log_audit('sri.emission_point_saved', 'cash_register', v_register::text,
    jsonb_build_object('code', v_code, 'sequentials', v_seqs, 'changed', v_changed,
                       'reason', nullif(v_reason, '')));
  return jsonb_build_object('ok', true);
exception when unique_violation then
  return jsonb_build_object('ok', false, 'error', 'duplicate',
    'message', 'Otra caja de ese establecimiento ya usa ese código.');
end $$;
revoke all on function public.save_sri_emission_point(jsonb) from public, anon;
grant execute on function public.save_sri_emission_point(jsonb) to authenticated;
comment on function public.save_sri_emission_point(jsonb) is
  'H25 y D77: el código y los secuenciales del punto de emisión de una caja (los cuatro: pruebas y producción, factura y nota de crédito); lo que ya emitió no cambia (invalid_state) y lo que no llega no se toca. Desde D130 (5-nov), con una app autenticadora verificada en la cuenta, fijar o cambiar el código o un secuencial pide recent_strong_auth y un motivo (reauth_required); si no cambia nada, no. Solo el dueño; queda en la bitácora (sri.emission_point_saved) con el motivo.';
