-- =====================================================================
-- F-163 (B9.3, auditoría final parte 3, SRI): una nota de crédito
-- rechazada y ya reemplazada no se reenvía.
--
-- El tope de las notas (credit_note_sum_guard, al insertar) no cuenta las
-- rechazadas (no_autorizada): con la nota 1 rechazada, la nota 2 acredita
-- la factura entera. Pero sri_send_authorize y sri_claim_invoices con
-- force dejaban reenviar la nota 1, y record_invoice_result no vuelve a
-- mirar el tope: autorizadas las dos, la factura quedaba acreditada dos
-- veces.
--
-- credit_note_fits (interna): la nota cabe si, con las demás notas de esa
-- factura que siguen en pie (no rechazadas ni anuladas), no pasa de lo
-- facturado. sri_send_authorize v2 y sri_claim_invoices v2 no reenvían una
-- nota devuelta o rechazada que ya no cabe.
--
-- CREATE OR REPLACE conserva los permisos (se repiten tal cual).
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.credit_note_fits(p_note uuid)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select not exists (
    select 1 from public.electronic_invoices n
      join public.electronic_invoices f on f.id = n.modifies_invoice_id
     where n.id = p_note and n.doc_type = '04'
       and (select coalesce(sum(o.total), 0) from public.electronic_invoices o
             where o.modifies_invoice_id = n.modifies_invoice_id and o.doc_type = '04' and o.id <> n.id
               and o.status not in ('no_autorizada', 'anulada')) + n.total
           > f.subtotal + f.tax_total + 0.005);
$$;

revoke all on function public.credit_note_fits(uuid) from public, anon, authenticated;

create or replace function public.sri_send_authorize(p_invoice uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare v_inv public.electronic_invoices%rowtype;
begin
  if not public.invoice_send_allowed() then
    return public.invoice_send_denied();
  end if;
  select * into v_inv from public.electronic_invoices where id = p_invoice and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa factura no existe.');
  end if;
  -- Desde aquí la respuesta lleva quién pide: «Reenviar» (el correo de una
  -- autorizada) sigue adelante con invalid_state o module_disabled y anota
  -- su intento con esa persona.
  if not public.is_module_enabled('module_facturacion') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled', 'actor', auth.uid(),
      'message', 'La facturación electrónica está apagada (Configuración → Módulos).');
  end if;
  if v_inv.status in ('autorizada', 'anulada') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'actor', auth.uid(),
      'message', 'Esa factura ya está autorizada.');
  end if;
  -- F-163: una nota rechazada que ya se reemplazó acreditaría dos veces.
  if v_inv.doc_type = '04' and v_inv.status in ('devuelta', 'no_autorizada')
     and not public.credit_note_fits(v_inv.id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'actor', auth.uid(),
      'message', 'Esa nota de crédito ya se reemplazó con otra: reenviarla acreditaría la factura dos veces.');
  end if;
  return jsonb_build_object('ok', true, 'invoice_id', v_inv.id, 'actor', auth.uid());
end $$;

revoke all on function public.sri_send_authorize(uuid) from public, anon;
grant execute on function public.sri_send_authorize(uuid) to authenticated;

create or replace function public.sri_claim_invoices(p_limit int, p_ids uuid[], p_force boolean)
returns uuid[]
language plpgsql security definer
set search_path = public
as $$
declare
  -- Lo que dura la reserva; record_invoice_result la extiende mientras avanza.
  c_claim         constant interval := interval '2 minutes';
  c_default_batch constant int := 10;
  c_max_batch     constant int := 50;
  v_force         boolean := coalesce(p_force, false);
  v_ids           uuid[];
begin
  if not public.is_module_enabled('module_facturacion') then
    return '{}';
  end if;
  with due as (
    select i.id from public.electronic_invoices i
     where i.tenant_id = public.current_tenant_id()
       and (i.claimed_until is null or i.claimed_until <= now())
       and (i.status in ('pendiente', 'firmada', 'recibida')
            or (p_ids is not null and v_force and i.status in ('devuelta', 'no_autorizada')
                -- F-163: una nota ya reemplazada no se reenvía.
                and (i.doc_type <> '04' or public.credit_note_fits(i.id))))
       and (p_ids is null or i.id = any (p_ids))
       and (v_force or i.next_attempt_at is null or i.next_attempt_at <= now())
     order by i.created_at, i.id
     limit greatest(least(coalesce(p_limit, c_default_batch), c_max_batch), 1)
       for update skip locked
  ), claimed as (
    update public.electronic_invoices e set claimed_until = now() + c_claim
      from due where e.id = due.id
    returning e.id, e.created_at
  )
  select coalesce(array_agg(id order by created_at, id), '{}') into v_ids from claimed;
  return v_ids;
end $$;

revoke all on function public.sri_claim_invoices(int, uuid[], boolean) from public, anon, authenticated;
grant execute on function public.sri_claim_invoices(int, uuid[], boolean) to service_role;
