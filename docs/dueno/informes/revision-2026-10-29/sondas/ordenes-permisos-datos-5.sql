-- =====================================================================
-- Sonda ordenes-permisos-datos-5 · E3, lente «Permisos y datos personales»
-- (conservación: el contacto a los 90 días y las alergias con su permiso).
-- Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (una transacción que SIEMPRE se deshace: la corrida de la conservación,
-- lo que anonimiza de la base y lo que encola, también). Solo se imprimen
-- conteos y el estado de los pedidos «PRUEBA …» creados aquí.
--
-- Cuatro pedidos de hace 100 días con teléfono, dirección, notas, alergias
-- con su permiso y la línea con alergias:
--   R1 entregado y cobrado (lo normal) · R2 «preparando» y cobrado (una orden
--   de «Nueva orden» cobrada al crearla que nadie marcó «Entregado», F-246)
--   · R3 «retirada» y cobrado (listo para retirar, nadie lo cerró) · R4
--   «preparando» sin cobrar (abandonado).
-- Se corre run_scheduled_retention('manual') como la tarea mensual y se mira
-- qué le pasó a cada uno.
-- =====================================================================

create or replace function pg_temp.mk_old(p_status text, p_paid boolean, p_tag text) returns uuid
language plpgsql as $$
declare v_id uuid;
begin
  insert into public.orders (customer_name, customer_phone, order_type, status, payment_status, payment_method,
                             subtotal, total, address, delivery_reference, notes, branch_id, channel, created_at,
                             allergy_notes, health_consent_at, consent_version, consent_at, paid_at)
  values ('PRUEBA conservación ' || p_tag, '0990000004', 'domicilio', p_status::public.order_status,
          (case when p_paid then 'pagada' else 'pendiente' end)::public.payment_status, 'efectivo', 10, 10,
          'PRUEBA calle', 'PRUEBA referencia', 'PRUEBA nota', (select id from public.branches where is_default limit 1),
          'delivery', now() - interval '100 days', 'PRUEBA alergia', now() - interval '100 days',
          to_char(now() - interval '100 days', 'YYYY-MM-DD'), now() - interval '100 days',
          case when p_paid then now() - interval '100 days' end)
  returning id into v_id;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal, allergens)
  values (v_id, 'PRUEBA plato conservación', 1, 10, 10, array['mani']::public.allergen[]);
  return v_id;
end $$;

do $$
declare
  v_ids   uuid[];
  v_tags  text[] := array['R1 entregado cobrado', 'R2 preparando cobrado', 'R3 retirada cobrado',
                          'R4 preparando sin cobrar'];
  v_r     jsonb;
  i       int;
  v_o     record;
begin
  perform set_config('request.jwt.claims', '', true);
  v_ids := array[pg_temp.mk_old('entregado', true, 'R1'), pg_temp.mk_old('preparando', true, 'R2'),
                 pg_temp.mk_old('retirada', true, 'R3'), pg_temp.mk_old('preparando', false, 'R4')];
  raise notice 'Antes de la corrida, en la base: % pedidos de hace más de 90 días sin anonimizar (sin contar los 4 de prueba)',
    (select count(*) from public.orders where anonymized_at is null and created_at < now() - interval '90 days'
        and not (id = any (v_ids)));
  v_r := public.run_scheduled_retention('manual');
  raise notice 'Corrida: ok % · anonimizados % · cancelados por abandono %',
    v_r->>'ok', v_r->>'contact_anonymized', v_r->>'abandoned_cancelled';
  for i in 1 .. 4 loop
    select o.status, o.payment_status, o.anonymized_at is not null as anon, o.customer_phone is not null as phone,
           o.address is not null as address, o.allergy_notes is not null as allergy,
           o.health_consent_at is not null as consent,
           (select bool_or(cardinality(coalesce(oi.allergens, '{}')) > 0) from public.order_items oi
             where oi.order_id = o.id) as line_allergens
      into v_o from public.orders o where o.id = v_ids[i];
    raise notice '% → estado %/% · anonimizado % · teléfono % · dirección % · alergias % · permiso de salud % · alergias de la línea %',
      v_tags[i], v_o.status, v_o.payment_status, v_o.anon, v_o.phone, v_o.address, v_o.allergy, v_o.consent,
      v_o.line_allergens;
  end loop;
  raise notice 'Después, en la base: % pedidos de hace más de 90 días siguen sin anonimizar; de ellos, cobrados y sin cerrar: %',
    (select count(*) from public.orders where anonymized_at is null and created_at < now() - interval '90 days'),
    (select count(*) from public.orders where anonymized_at is null and created_at < now() - interval '90 days'
        and payment_status = 'pagada' and status not in ('entregado', 'cancelada'));
end $$;
