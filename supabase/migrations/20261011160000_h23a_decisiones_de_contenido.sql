-- =====================================================================
-- H23a · Panel de contenido: decisiones del equipo (docs/16 §4, docs/21 H23)
-- Expand: una RPC para que el admin apruebe, descarte (con motivo) o marque
-- como publicada una propuesta del lote semanal, y otra para marcar una
-- compra sugerida como comprada o descartada. Los motivos de rechazo
-- alimentan la retro mensual de las skills (ai/rubric.md). El cron, el
-- aviso por correo y «pedir variante» llegan con H23b (necesitan la clave de
-- la IA en el servidor y el proveedor de correo de DR25).
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.ai_decide_proposal(p_id uuid, p_decision text, p_reason text)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_status text;
  v_reason text := nullif(trim(coalesce(p_reason, '')), '');
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador decide sobre las propuestas.');
  end if;
  if p_id is null or p_decision is null or p_decision not in ('aprobada', 'descartada', 'publicada') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Decisión no válida.');
  end if;
  if p_decision = 'descartada' and (v_reason is null or char_length(v_reason) < 3 or char_length(v_reason) > 500) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe el motivo del descarte (de 3 a 500 caracteres): sirve para mejorar las propuestas.');
  end if;
  select status into v_status from public.marketing_proposals
   where id = p_id and tenant_id = public.current_tenant_id()
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa propuesta no existe.');
  end if;
  -- propuesta → aprobada | descartada; aprobada → publicada | descartada.
  if not ((v_status = 'propuesta' and p_decision in ('aprobada', 'descartada'))
          or (v_status = 'aprobada' and p_decision in ('publicada', 'descartada'))) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa propuesta ya cambió en otra pantalla. Se actualizó la lista.');
  end if;
  update public.marketing_proposals
     set status = p_decision,
         decided_by = auth.uid(),
         decline_reason = case when p_decision = 'descartada' then v_reason else decline_reason end
   where id = p_id;
  return jsonb_build_object('ok', true, 'id', p_id, 'status', p_decision);
end $$;
revoke all on function public.ai_decide_proposal(uuid, text, text) from public, anon;
grant execute on function public.ai_decide_proposal(uuid, text, text) to authenticated;

create or replace function public.ai_mark_purchase(p_id uuid, p_status text)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador marca las compras sugeridas.');
  end if;
  if p_id is null or p_status is null or p_status not in ('sugerida', 'comprada', 'descartada') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Estado no válido.');
  end if;
  update public.purchase_recommendations set status = p_status
   where id = p_id and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa compra sugerida no existe.');
  end if;
  return jsonb_build_object('ok', true, 'id', p_id, 'status', p_status);
end $$;
revoke all on function public.ai_mark_purchase(uuid, text) from public, anon;
grant execute on function public.ai_mark_purchase(uuid, text) to authenticated;
