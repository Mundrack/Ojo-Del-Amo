-- =====================================================================
-- Caja: la persona de una cuenta que ya no existe (migración
-- 20261103126000, docs/02; revisión visual del 3-nov, lote 4) · pruebas
-- como postgres (CI), en una transacción que se deshace.
--
-- Se arma una alerta de caja y una anulación en efectivo (un pedido
-- eliminado en efectivo) de una persona sin perfil (su cuenta se borró), y
-- una alerta del dueño.
-- 1) cash_voids_report no escribe «—»: «person» es null y «person_deleted»
--    true en la alerta, la anulación y el resumen por persona.
-- 2) La alerta del dueño trae su nombre o correo y «person_deleted» false.
-- =====================================================================
\set ON_ERROR_STOP on

begin;

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;

do $$
declare
  v_owner uuid := (select id from public.profiles where role = 'admin' order by created_at limit 1);
  v_gone  uuid := gen_random_uuid();
  v_alert uuid;
  v_own   uuid;
  v_r     jsonb;
  v_a     jsonb;
  v_e     jsonb;
  v_p     jsonb;
begin
  if v_owner is null then
    raise exception 'caja-cuenta-eliminada: la base no tiene una cuenta de dueño';
  end if;
  if exists (select 1 from public.profiles where id = v_gone) then
    raise exception 'caja-cuenta-eliminada: el id de prueba ya existe';
  end if;
  insert into public.cash_alerts (kind, person_id, window_days, threshold, events, amount, first_at, last_at)
  values ('voids', v_gone, 7, 3, 3, 16.50, now() - interval '1 hour', now() - interval '1 hour')
  returning id into v_alert;
  insert into public.cash_alerts (kind, person_id, window_days, threshold, events, amount, first_at, last_at)
  values ('shortages', v_owner, 7, 3, 3, 9.00, now() - interval '1 hour', now() - interval '1 hour')
  returning id into v_own;
  -- Un pedido eliminado en efectivo por esa persona (el pedido ya no está).
  insert into public.order_events (order_id, actor, event, payment_method, total, note)
  values (gen_random_uuid(), v_gone, 'eliminado', 'efectivo', 7.25, 'total 7.25 · restaurante');

  perform pg_temp.as_user(v_owner);
  v_r := public.cash_voids_report('{"days": 1}'::jsonb);
  perform pg_temp.as_user(null);
  if coalesce(v_r->>'ok', 'false') <> 'true' then
    raise exception 'caja-cuenta-eliminada: el reporte no salió: %', v_r;
  end if;

  -- 1) Nada de «—»: la persona de la cuenta borrada es null y lo dice el indicador.
  if strpos(v_r::text, '"—"') > 0 then
    raise exception '§1 FALLA: el reporte todavía escribe «—»';
  end if;
  v_a := (select a from jsonb_array_elements(v_r->'alerts') a where a->>'id' = v_alert::text);
  if v_a is null or v_a->'person' <> 'null'::jsonb or (v_a->>'person_deleted')::boolean is not true then
    raise exception '§1 FALLA: la alerta de la cuenta borrada: %', v_a;
  end if;
  v_e := (select e from jsonb_array_elements(v_r->'events') e
           where e->>'kind' = 'eliminado' and (e->>'total')::numeric = 7.25);
  if v_e is null or v_e->'person' <> 'null'::jsonb or (v_e->>'person_deleted')::boolean is not true then
    raise exception '§1 FALLA: la anulación de la cuenta borrada: %', v_e;
  end if;
  v_p := (select x from jsonb_array_elements(v_r->'people') x
           where (x->>'person_deleted')::boolean and (x->>'amount')::numeric = 7.25);
  if v_p is null or v_p->'person' <> 'null'::jsonb then
    raise exception '§1 FALLA: el resumen por persona de la cuenta borrada: %', v_r->'people';
  end if;
  raise notice '§1 OK: la cuenta borrada sale sin «—», con person null y person_deleted';

  -- 2) Una persona que existe sigue con su nombre o su correo.
  v_a := (select a from jsonb_array_elements(v_r->'alerts') a where a->>'id' = v_own::text);
  if v_a is null or coalesce(v_a->>'person', '') = ''
     or v_a->>'person' <> (select coalesce(nullif(full_name, ''), email) from public.profiles where id = v_owner)
     or (v_a->>'person_deleted')::boolean is not false then
    raise exception '§2 FALLA: la alerta del dueño: %', v_a;
  end if;
  raise notice '§2 OK: la persona que existe trae su nombre o correo';
end $$;

rollback;
