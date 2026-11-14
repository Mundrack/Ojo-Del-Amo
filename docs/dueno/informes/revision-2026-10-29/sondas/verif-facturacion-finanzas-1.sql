-- =====================================================================
-- Sonda verif-facturacion-finanzas-1 · E5, verificación adversaria del
-- grupo «Facturación electrónica, Finanzas e Inicio». Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- que abre una transacción y SIEMPRE la deshace. Datos: solo «PRUEBA …»
-- creados aquí (una cuenta @ci.test y una caja de prueba). No imprime
-- nombres, RUC ni correos: solo códigos, conteos y secuenciales.
--
-- Qué reproduce (hallazgo facturacion-finanzas-10): save_sri_emission_point
-- aplica el «primer número» elegido SOLO al punto (ambiente 1, factura) y
-- deja en 1 los de producción (ambiente 2) y los de notas de crédito (04),
-- también al volver a guardar; y en una caja que ya emitió no deja tocar
-- ninguno. Con eso, el secuencial de producción no se puede fijar desde el
-- panel.
-- =====================================================================

create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'prueba-verif-fin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
create or replace function pg_temp.points(p_register uuid) returns text language sql stable as $$
  select string_agg(p.environment || '/' || p.doc_type || '=' || p.next_sequential, ' ' order by p.environment, p.doc_type)
    from public.sri_emission_points p where p.cash_register_id = p_register;
$$;

do $$
declare
  v_owner    uuid := pg_temp.mk_owner();
  v_branch   uuid := (select id from public.branches where is_default limit 1);
  v_new      uuid;
  v_used     uuid := (select p.cash_register_id from public.sri_emission_points p
                       where p.environment = 1 and p.doc_type = '01'
                         and exists (select 1 from public.electronic_invoices i where i.emission_point_id = p.id)
                       order by p.next_sequential desc limit 1);
  v_used_pts text := pg_temp.points(v_used);
  v_r        jsonb;
begin
  insert into public.cash_registers (branch_id, name, kind) values (v_branch, 'PRUEBA caja verif E5', 'pos')
  returning id into v_new;

  perform pg_temp.as_user(v_owner);
  set local role authenticated;
  -- A) Caja nueva: el dueño elige empezar en 500.
  v_r := public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_new, 'code', '900', 'next_sequential', 500));
  raise notice 'A1 caja nueva, primer número 500 → % · puntos: %', v_r->>'ok', pg_temp.points(v_new);
  -- A2) Vuelve a guardar con 700: solo cambia (1, 01).
  v_r := public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_new, 'code', '900', 'next_sequential', 700));
  raise notice 'A2 misma caja, ahora 700 → % · puntos: %', v_r->>'ok', pg_temp.points(v_new);
  -- B) La caja que ya emitió: ningún número se puede tocar (ni el de producción, que sigue en 1).
  v_r := public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_used,
           'code', (select code from public.sri_emission_points where cash_register_id = v_used and environment = 1 and doc_type = '01'),
           'next_sequential', 7));
  raise notice 'B1 caja que ya emitió, pedir 7 → ok=% error=% · puntos antes: % · después: %',
    v_r->>'ok', v_r->>'error', v_used_pts, pg_temp.points(v_used);
  reset role;
end $$;
