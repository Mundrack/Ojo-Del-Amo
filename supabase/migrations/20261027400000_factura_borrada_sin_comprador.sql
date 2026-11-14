-- =====================================================================
-- F-165 (B9.3, auditoría final parte 3, SRI): la foto de una factura
-- borrada no guarda al comprador.
--
-- audit_row_delete copia la fila entera a deleted_rows y una foto a la
-- bitácora (5 años): al purgar una factura a los 7 años (purge_invoice) o
-- borrar una de prueba (delete_test_invoice), el nombre, la cédula o RUC,
-- el correo y la dirección del comprador sobrevivían a la purga.
--
-- - audit_row_delete v3: en electronic_invoices quita buyer_id, buyer_name,
--   buyer_email y buyer_address de la foto (con la marca buyer_redacted);
--   la clave de acceso, el número y los totales quedan.
-- - audit_log_immutable v2: la bitácora sigue sin aceptar cambios, salvo
--   esta tachadura (ojo.audit_redact, que solo esta migración enciende) y
--   solo en el detalle.
-- - Las fotos de antes se tachan aquí mismo, en deleted_rows y en la
--   bitácora.
--
-- Idempotente y no destructiva (quitar datos personales que la ley manda
-- borrar es el arreglo).
-- =====================================================================

create or replace function public.audit_row_delete()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  -- audit_log.detail admite 2000 bytes (G01); se deja margen para «omitted».
  c_detail_max constant int := 1800;
  v_row    jsonb := to_jsonb(old);
  v_tenant uuid := coalesce(public.try_uuid(v_row->>'tenant_id'), public.current_tenant_id());
  v_keep   jsonb;
  v_cut    text[] := '{}';
  v_key    text;
  v_saved  bigint;
begin
  -- F-165: al comprador de una factura borrada (purgada a los 7 años o de
  -- prueba) no se le guarda la foto.
  if tg_table_name = 'electronic_invoices' then
    v_row := (v_row - array['buyer_id', 'buyer_name', 'buyer_email', 'buyer_address'])
             || jsonb_build_object('buyer_redacted', true);
  end if;
  insert into public.deleted_rows (tenant_id, table_name, row_id, row_data, deleted_by)
  values (v_tenant, tg_table_name, v_row->>'id', v_row, auth.uid())
  returning id into v_saved;
  -- La bitácora lleva una foto que cabe: sin los campos más grandes, si hace
  -- falta, y la referencia a la completa.
  v_keep := v_row;
  while pg_column_size(jsonb_build_object('row', v_keep, 'omitted', to_jsonb(v_cut))) > c_detail_max loop
    select e.key into v_key from jsonb_each(v_keep) e
     where e.key not in ('id', 'tenant_id', 'name', 'key')
     order by pg_column_size(e.value) desc
     limit 1;
    exit when v_key is null;
    v_keep := v_keep - v_key;
    v_cut := v_cut || v_key;
  end loop;
  insert into public.audit_log (tenant_id, actor, action, target_type, target_id, detail)
  values (v_tenant, auth.uid(), tg_table_name || '.deleted', tg_table_name, coalesce(v_row->>'id', ''),
          jsonb_build_object('row', v_keep, 'deleted_row', v_saved)
          || case when cardinality(v_cut) > 0 then jsonb_build_object('omitted', to_jsonb(v_cut))
                  else '{}'::jsonb end);
  return old;
end $$;

revoke all on function public.audit_row_delete() from public, anon, authenticated;

create or replace function public.audit_log_immutable()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'DELETE' and current_setting('ojo.audit_purge', true) = 'on' then
    return old;
  end if;
  -- F-165: tachar datos personales del detalle (solo la migración que lo
  -- hace enciende la marca); lo demás de la fila no cambia.
  if tg_op = 'UPDATE' and current_setting('ojo.audit_redact', true) = 'on'
     and (new.id, new.tenant_id, new.actor, new.action, new.target_type, new.target_id, new.created_at)
         is not distinct from
         (old.id, old.tenant_id, old.actor, old.action, old.target_type, old.target_id, old.created_at) then
    return new;
  end if;
  raise exception 'La bitácora solo admite agregar filas.';
end $$;


-- Las fotos de antes.
update public.deleted_rows
   set row_data = (row_data - array['buyer_id', 'buyer_name', 'buyer_email', 'buyer_address'])
                  || jsonb_build_object('buyer_redacted', true)
 where table_name = 'electronic_invoices'
   and row_data ?| array['buyer_id', 'buyer_name', 'buyer_email', 'buyer_address'];

select set_config('ojo.audit_redact', 'on', true);
update public.audit_log
   set detail = jsonb_set(detail, '{row}',
                  ((detail->'row') - array['buyer_id', 'buyer_name', 'buyer_email', 'buyer_address'])
                  || jsonb_build_object('buyer_redacted', true))
 where action = 'electronic_invoices.deleted'
   and detail->'row' ?| array['buyer_id', 'buyer_name', 'buyer_email', 'buyer_address'];
select set_config('ojo.audit_redact', 'off', true);
