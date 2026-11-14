-- =====================================================================
-- Activos: la baja no cae en un mes cerrado y el tope del avalúo de los
-- vehículos sigue la LRTI vigente (F-320, F-321; D91, D92; 3-nov).
--
-- 1) asset_dispose v2 = v1 (20261013140000) con un chequeo (D91, pregunta 38
--    del plan de arreglos): una baja con fecha de un mes que
--    depreciation_periods ya cerró, o anterior al primer mes del sistema
--    (asset_settings.start_period), se rechaza con invalid_state y el
--    primer mes abierto en el mensaje. Antes se aceptaba y congelaba el
--    valor en libros de asset_balances(), que suma todas las líneas
--    cerradas, también las posteriores a la baja (F-321: con la cocina de
--    la base del dueño, una baja del 15-08-2026 congelaba 4 800,00). Lo de
--    un mes cerrado se corrige con un asiento del contador, como D91 hace
--    con el último día de un gasto. Solo en los bienes que deprecian (los
--    demás no tienen líneas cerradas que mover), como el chequeo de antes.
-- 2) asset_schedule v2 = v1 (20261013130000) con su cambio (D92): «sobre el
--    tope» se calcula una vez (v_over_cap) y solo ese caso deja el
--    deducible en 0. Antes, dentro del bloqueo de los bienes anteriores a
--    2023, todo vehículo con avalúo cargado deducía 0 aunque estuviera bajo
--    el tope (F-320: una camioneta de 20 000 de 2022 deducía 0,00 al mes).
--    Texto leído el 30-oct-2026 en el PDF que publica el SRI en su
--    biblioteca (compilación de Ediciones Legales, «Última Reforma:
--    Suplemento del Registro Oficial 525, 25-III-2024»), LRTI art. 10
--    num. 18, sustituido por el Art. 6 num. 2 de la Ley s/n, R.O. 461-S,
--    20-XII-2023: «Si el avalúo del vehículo a la fecha de adquisición,
--    supera los USD 35,000.00 […] no aplicará ninguno de los deducibles
--    enumerados en los 4 numerales anteriores», con excepciones (blindados,
--    100 % eléctricos o de 0 emisiones para transporte público, comercial y
--    de cuenta propia, exonerados o con rebaja del impuesto a la propiedad,
--    y quien solo alquila vehículos) que fixed_assets no modela y quedan con
--    el contador (docs/37 §8). El RLRTI (SRI, última modificación R.O. 186,
--    10-XI-2022), art. 28 num. 6 a) iii, fija el 20 % anual para vehículos
--    y no habla del avalúo. El parámetro dep_vehicle_value_cap (35 000) no
--    cambia; el bloqueo de antes de 2023 sigue quitando solo el diferido.
--
-- Sin funciones nuevas ni firmas cambiadas; cada una reemite su revoke (de
-- public, anon y authenticated), su grant si es de la API y su comentario
-- (F-363). Idempotente (create or replace) y no destructiva: no cambia datos.
-- =====================================================================

-- 1) La baja desde el primer mes abierto.
create or replace function public.asset_dispose(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard   jsonb := public.asset_guard('assets.manage');
  v_t       uuid := public.current_tenant_id();
  v_today   date := (now() at time zone 'America/Guayaquil')::date;
  v_a       public.fixed_assets%rowtype;
  v_s       public.asset_settings%rowtype;
  v_kind    text := coalesce(p->>'kind', '');
  v_on      date := public.try_date(p->>'disposed_on');
  v_price   numeric := coalesce(public.try_numeric(p->>'sale_price'), 0);
  v_account uuid := public.try_uuid(p->>'counterpart_account_id');
  v_report  text := nullif(left(btrim(coalesce(p->>'police_report', '')), 80), '');
  v_invoice text := nullif(left(btrim(coalesce(p->>'invoice_number', '')), 30), '');
  v_notes   text := nullif(left(btrim(coalesce(p->>'notes', '')), 500), '');
  v_month   date;
  v_next    date;
  v_bal     record;
  v_temp    numeric;
  v_fiscal  numeric;
  v_book    numeric;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_a from public.fixed_assets where id = public.try_uuid(p->>'id') and tenant_id = v_t for update;
  if v_a.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese bien no existe.');
  end if;
  if v_a.status <> 'active' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese bien ya fue dado de baja.');
  end if;
  if v_kind not in ('sale', 'scrap', 'donation', 'theft', 'loss') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el tipo de baja.');
  end if;
  if v_on is null or v_on > v_today or v_on < v_a.available_for_use_on then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La fecha de la baja va desde que el bien quedó disponible hasta hoy.');
  end if;
  if v_price < 0 or v_price <> round(v_price, 2) or (v_kind <> 'sale' and v_price > 0) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El precio de venta solo va en una venta.');
  end if;
  if v_kind in ('theft', 'loss') and v_report is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Un robo o un siniestro llevan el número de la denuncia.');
  end if;
  if v_account is not null and not exists (select 1 from public.ledger_accounts a
       where a.id = v_account and a.tenant_id = v_t and a.type = 'asset' and a.is_postable and a.active) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La cuenta a la que entra el dinero debe ser una cuenta de activo del plan (Caja, Bancos…).');
  end if;
  if exists (select 1 from public.fixed_assets c where c.parent_asset_id = v_a.id and c.status = 'active') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Primero da de baja sus componentes.');
  end if;
  v_month := date_trunc('month', v_on::timestamp)::date;
  select * into v_s from public.asset_settings where tenant_id = v_t;
  if v_a.useful_life_months is not null then
    select coalesce((max(period) + interval '1 month')::date, v_s.start_period) into v_next
      from public.depreciation_periods where tenant_id = v_t;
    -- D91 (F-321): la baja no cae en un mes que la depreciación ya cerró ni
    -- antes del primer mes del sistema (ese tiempo es saldo de apertura):
    -- asset_balances() sumaría la depreciación de meses posteriores a la
    -- baja y el valor en libros congelado no sería el de su fecha.
    if v_s.start_period is not null and v_month < v_next then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', case
          when v_month < v_s.start_period then
            format('El sistema lleva la depreciación desde %s: una baja de antes es parte del saldo de apertura y se registra con un asiento del contador.',
                   to_char(v_s.start_period, 'MM/YYYY'))
          else
            format('La depreciación de %s ya está cerrada: la baja va desde %s (el primer mes abierto). Lo anterior se corrige con un asiento del contador.',
                   to_char(v_month, 'MM/YYYY'), to_char(v_next, 'MM/YYYY'))
        end);
    end if;
    if v_s.start_period is not null and v_month > v_s.start_period and (v_next is null or v_next < v_month) then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', format('Antes de la baja cierra la depreciación hasta %s (el bien deprecia hasta el mes anterior a la baja).',
                          to_char(v_month - 1, 'MM/YYYY')));
    end if;
  end if;
  perform pg_advisory_xact_lock(hashtext('ojo.assets_close:' || v_t::text));
  select * into v_bal from public.asset_balances() b where b.asset_id = v_a.id;
  select coalesce(sum(s.temporary_difference), 0) into v_temp
    from public.asset_schedule(v_a.id) s where s.period < v_month;
  v_book := v_a.cost - v_bal.book_accumulated;
  v_fiscal := v_a.cost - v_a.revaluation_amount - v_bal.deductible_accumulated;
  insert into public.asset_disposals (asset_id, legal_entity_id, branch_id, kind, disposed_on, sale_price,
    counterpart_account_id, invoice_number, police_report, notes, cost, book_accumulated, book_value,
    deductible_accumulated, fiscal_value, book_gain_loss, fiscal_gain_loss, temporary_reversed, created_by)
  values (v_a.id, v_a.legal_entity_id, v_a.branch_id, v_kind, v_on, v_price, v_account, v_invoice, v_report, v_notes,
    v_a.cost, v_bal.book_accumulated, v_book, v_bal.deductible_accumulated, v_fiscal, v_price - v_book,
    v_price - v_fiscal, greatest(v_temp, 0), auth.uid());
  update public.fixed_assets set status = 'disposed', disposed_on = v_on, updated_at = now() where id = v_a.id;
  insert into public.asset_events (asset_id, actor, event, details)
  values (v_a.id, auth.uid(), 'disposed', jsonb_build_object('kind', v_kind, 'disposed_on', v_on, 'sale_price', v_price,
    'book_gain_loss', v_price - v_book));
  perform public.log_audit('assets.disposed', 'fixed_asset', v_a.id::text,
    jsonb_build_object('code', v_a.code, 'kind', v_kind, 'disposed_on', v_on, 'sale_price', v_price));
  return jsonb_build_object('ok', true, 'book_value', v_book, 'fiscal_value', v_fiscal,
    'book_gain_loss', v_price - v_book, 'fiscal_gain_loss', v_price - v_fiscal, 'temporary_reversed', greatest(v_temp, 0));
end $$;
revoke all on function public.asset_dispose(jsonb) from public, anon, authenticated;
grant execute on function public.asset_dispose(jsonb) to authenticated;
comment on function public.asset_dispose(jsonb) is
  'G15b: da de baja un bien (venta, desecho, donación, robo o siniestro) con su valor en libros y fiscal congelados, la utilidad o pérdida y el diferido que se revierte; quien tiene assets.manage. D91 (F-321): la fecha va desde el primer mes abierto de la depreciación; lo de un mes cerrado, con un asiento del contador.';

-- 2) El tope del avalúo de los vehículos.
create or replace function public.asset_schedule(p_asset uuid)
returns table (month_index int, period date, book_amount numeric, deductible_amount numeric,
               permanent_difference numeric, temporary_difference numeric,
               book_accumulated numeric, deductible_accumulated numeric)
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_months_year   constant numeric := 12;
  c_deferred_from constant date := date '2023-01-01';
  v_a          public.fixed_assets%rowtype;
  v_class      text;
  v_first      date;
  v_life       int;
  v_base       numeric;
  v_perm_total numeric;
  v_fiscal     numeric;
  v_cap        numeric;
  v_cap_month  numeric;
  v_over_cap   boolean;
  v_blocked    boolean;
  v_book_m     numeric;
  v_perm_m     numeric;
  v_book_acc   numeric := 0;
  v_ded_acc    numeric := 0;
  v_perm_acc   numeric := 0;
  v_temp_acc   numeric := 0;
  v_rec_months int;
  v_rec_m      numeric;
  v_rec_acc    numeric := 0;
  v_book       numeric;
  v_perm       numeric;
  v_eligible   numeric;
  v_ded        numeric;
  v_temp       numeric;
  i            int;
begin
  select * into v_a from public.fixed_assets where id = p_asset;
  if v_a.id is null or v_a.useful_life_months is null then
    return;
  end if;
  select c.fiscal_class into v_class from public.asset_categories c where c.id = v_a.category_id;
  v_first := public.asset_first_period(v_a.available_for_use_on);
  v_life := v_a.useful_life_months;
  v_base := v_a.cost - v_a.residual_value;
  v_perm_total := least(v_a.revaluation_amount, v_base);
  v_fiscal := v_base - v_perm_total;
  v_cap := coalesce(public.asset_cap_pct(v_class, v_a.available_for_use_on), 0);
  -- D92 (F-320): LRTI art. 10 num. 18 (sustituido por la Ley s/n, R.O.
  -- 461-S, 20-XII-2023): con el avalúo sobre el tope, ninguno de los
  -- deducibles del vehículo.
  v_over_cap := coalesce(v_class = 'vehicles' and v_a.vehicle_appraisal is not null
                and v_a.vehicle_appraisal > public.legal_num('dep_vehicle_value_cap', v_a.available_for_use_on), false);
  v_blocked := v_over_cap or v_a.available_for_use_on < c_deferred_from;
  v_cap_month := case when v_cap <= 0 then 0
                      else round((v_a.cost - v_a.revaluation_amount) * v_cap / 100 / c_months_year, 2) end;
  v_book_m := round(v_base / v_life, 2);
  v_perm_m := round(v_perm_total / v_life, 2);
  for i in 1..v_life loop
    v_book := case when i = v_life then v_base - v_book_acc else v_book_m end;
    v_perm := case when i = v_life then v_perm_total - v_perm_acc else v_perm_m end;
    v_eligible := v_book - v_perm;
    v_ded := greatest(least(v_eligible, v_cap_month, v_fiscal - v_ded_acc), 0.00);
    if v_blocked then
      -- Sin impuesto diferido: lo que no se deduce se pierde (permanente).
      -- Un vehículo sobre el avalúo tope no deduce nada (D92); bajo el tope,
      -- uno de antes de 2023 deduce como los demás bienes de antes de 2023.
      if v_over_cap then
        v_ded := 0.00;
      end if;
      v_temp := 0.00;
      v_perm := v_perm + (v_eligible - v_ded);
    else
      v_temp := v_eligible - v_ded;
    end if;
    v_book_acc := v_book_acc + v_book;
    v_ded_acc := v_ded_acc + v_ded;
    v_perm_acc := v_perm_acc + case when i = v_life then v_perm_total - v_perm_acc else v_perm_m end;
    v_temp_acc := v_temp_acc + v_temp;
    month_index := i; period := (v_first + make_interval(months => i - 1))::date;
    book_amount := v_book; deductible_amount := v_ded;
    permanent_difference := v_perm; temporary_difference := v_temp;
    book_accumulated := v_book_acc; deductible_accumulated := v_ded_acc;
    return next;
  end loop;
  -- La recuperación del exceso (impuesto diferido): en los meses que le
  -- faltan a la vida fiscal, redondeada hacia arriba; el último absorbe.
  if v_temp_acc > 0 and v_cap > 0 then
    v_rec_months := greatest(ceil(c_months_year * 100 / v_cap)::int - v_life, 1);
    v_rec_m := round(v_temp_acc / v_rec_months, 2);
    for i in 1..v_rec_months loop
      v_ded := case when i = v_rec_months then v_temp_acc - v_rec_acc else v_rec_m end;
      v_rec_acc := v_rec_acc + v_ded;
      v_ded_acc := v_ded_acc + v_ded;
      month_index := v_life + i; period := (v_first + make_interval(months => v_life + i - 1))::date;
      book_amount := 0.00; deductible_amount := v_ded;
      permanent_difference := 0.00; temporary_difference := -v_ded;
      book_accumulated := v_book_acc; deductible_accumulated := v_ded_acc;
      return next;
    end loop;
  end if;
  return;
end $$;
revoke all on function public.asset_schedule(uuid) from public, anon, authenticated;
comment on function public.asset_schedule(uuid) is
  'G15a: el calendario de depreciación de un bien, contable y fiscal, con la diferencia permanente y la temporaria (diferido desde 2023). D92 (F-320): un vehículo con avalúo sobre el tope de la LRTI art. 10 num. 18 no deduce nada; bajo el tope deduce como los demás. Interna.';
