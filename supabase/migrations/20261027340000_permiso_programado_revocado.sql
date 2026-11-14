-- =====================================================================
-- F-159 (B9.3, auditoría final parte 6): un permiso temporal programado y
-- revocado no llega a valer.
--
-- revoke_temporary_permission ponía ends_at = greatest(starts_at + 1 s,
-- now()): a uno que todavía no empezaba le dejaba un segundo de vigencia al
-- llegar su inicio. Ahora, si no empezó, se borra (su ventana queda en la
-- bitácora); si ya empezó, termina ahora, como antes.
--
-- CREATE OR REPLACE conserva los permisos (se repiten tal cual).
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.revoke_temporary_permission(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_branch uuid;
  v_gone   public.temporary_grants%rowtype;
begin
  select branch_id into v_branch from public.temporary_grants
   where id = p_id and tenant_id = public.current_tenant_id();
  if v_branch is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese permiso temporal no existe.');
  end if;
  if not public.has_permission('cash.grant_temporary', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para quitar permisos temporales en esa sucursal.');
  end if;
  -- F-159: uno que todavía no empieza no llega a valer (antes le quedaba un
  -- segundo al llegar su inicio); su ventana queda en la bitácora.
  delete from public.temporary_grants where id = p_id and starts_at > now() returning * into v_gone;
  if v_gone.id is not null then
    perform public.log_audit('staff.temporary_revoked', 'temporary_grant', p_id::text,
      jsonb_build_object('user', v_gone.user_id, 'permission', v_gone.permission_key,
                         'starts_at', v_gone.starts_at, 'ends_at', v_gone.ends_at, 'before_start', true));
    return jsonb_build_object('ok', true);
  end if;
  update public.temporary_grants set ends_at = greatest(starts_at + interval '1 second', now())
   where id = p_id and ends_at > now();
  perform public.log_audit('staff.temporary_revoked', 'temporary_grant', p_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public.revoke_temporary_permission(uuid) from public, anon;
grant execute on function public.revoke_temporary_permission(uuid) to authenticated;
