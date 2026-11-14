-- =====================================================================
-- F-157 (B9.3, auditoría final parte 6): lo propio no se decide con datos
-- que la persona cambia.
--
-- La regla «nadie toca su propia ficha, sus ajustes, su salida ni su
-- sueldo» (D35: is_own_employee, is_own_id_number, own_employee_refusal y
-- raise_salaries_to_minimum) reconocía la ficha propia por las cédulas de
-- my_known_cedulas: la del perfil, que la persona cambia en «Mi cuenta»
-- (guard_profile solo valida el formato), y la de su cuenta del personal,
-- que save_staff_member dejaba cambiar a quien tiene staff.manage también
-- en la suya. Con otra cédula, su ficha dejaba de ser «suya» y podía
-- subirse el sueldo o registrarse una salida.
--
-- - my_known_cedulas v2: la cédula de la cuenta del personal y la de las
--   fichas vinculadas a la cuenta (employees.user_id, que pone RRHH); ya no
--   la del perfil. Sin ninguna, todo cuenta como propio, como antes.
-- - save_staff_member v2: nadie cambia su propia cuenta del personal, y la
--   de otra persona pide cubrirla (sus sucursales, D31); una cuenta que
--   todavía no se activa, staff.manage en el alcance que se le asignó.
-- - own_employee_refusal v2: el aviso dice también cómo se vincula la ficha.
--
-- CREATE OR REPLACE conserva los permisos (se repiten tal cual).
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.my_known_cedulas()
returns text[]
language sql stable security definer
set search_path = public
as $$
  select coalesce(array_agg(distinct c) filter (where c is not null), '{}'::text[])
    -- F-157: no la del perfil (la persona la cambia); la de la cuenta del
    -- personal y la de las fichas vinculadas a la cuenta.
    from (select sm.cedula as c from public.staff_members sm
           where sm.user_id = auth.uid() and sm.tenant_id = public.current_tenant_id()
          union all
          select e.id_number from public.employees e
           where e.user_id = auth.uid() and e.tenant_id = public.current_tenant_id()) x;
$$;

revoke all on function public.my_known_cedulas() from public, anon, authenticated;

create or replace function public.save_staff_member(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id     uuid := public.try_uuid(p->>'id');
  v_name   text := btrim(coalesce(p->>'full_name', ''));
  v_cedula text := nullif(btrim(coalesce(p->>'cedula', '')), '');
  v_phone  text := nullif(btrim(coalesce(p->>'phone', '')), '');
  v_member public.staff_members%rowtype;
begin
  if not public.has_permission('staff.manage') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para editar las fichas del personal.');
  end if;
  if v_id is null or char_length(v_name) not between 2 and 120
     or v_cedula is null or not public.is_valid_cedula(v_cedula)
     or (v_phone is not null and v_phone !~ '^[0-9+ ]{7,20}$') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa el nombre, la cédula y el teléfono.');
  end if;
  select * into v_member from public.staff_members
   where id = v_id and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no existe.');
  end if;
  -- F-157: nadie cambia su propia cuenta (su cédula decide qué ficha es la
  -- suya, D35); la de otra persona, solo si la cubre (D31).
  if v_member.user_id = auth.uid() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Tu propia cuenta del personal la cambia otra persona de RRHH o el dueño.');
  end if;
  if (v_member.user_id is not null and not public.covers_staff_member(v_member.user_id, array['staff.manage'], false))
     or (v_member.user_id is null and not public.holds_permissions_in_scope(array['staff.manage'],
           public.try_uuid(v_member.pending_assignment->>'branch_id'),
           public.try_uuid(v_member.pending_assignment->>'org_unit_id'))) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Esa cuenta es de un alcance mayor que el tuyo.');
  end if;
  if exists (select 1 from public.staff_members
              where tenant_id = public.current_tenant_id() and cedula = v_cedula and id <> v_id) then
    return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Esa cédula ya tiene otra ficha.');
  end if;
  update public.staff_members
     set full_name = v_name, cedula = v_cedula, phone = v_phone, updated_at = now()
   where id = v_id and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no existe.');
  end if;
  perform public.log_audit('staff.member_updated', 'staff_member', v_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

revoke all on function public.save_staff_member(jsonb) from public, anon;
grant execute on function public.save_staff_member(jsonb) to authenticated;

create or replace function public.own_employee_refusal()
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object('ok', false, 'error', 'forbidden',
    'message', case when not public.is_admin() and cardinality(public.my_known_cedulas()) = 0
                    then 'Pide que registren tu cédula en tu cuenta del personal o que vinculen tu ficha a tu cuenta: sin eso no se sabe qué ficha es la tuya (D35).'
                    else 'Lo que mueve tu propio pago lo registra otra persona de RRHH o el dueño.' end);
$$;

revoke all on function public.own_employee_refusal() from public, anon, authenticated;
