-- =====================================================================
-- Gastos e inventario con sus reglas en la base (D89, D90 y D91; F-317,
-- F-318, F-323 en parte, F-324, F-325, F-326, F-327 y F-330; 30-oct,
-- retomada el 3-nov sobre el lote 1, que no cambió ninguna de estas
-- funciones).
--
-- La revisión E5 (sondas `modulos-inventario-gerencia-1.sql` y `-2.sql`)
-- encontró reglas de dinero y de stock que decidía el navegador o nadie:
-- una compra con cualquier fecha (también futura o de un mes cerrado) y en
-- cualquier unidad; un ajuste que baja el stock sin motivo; un insumo
-- archivado con stock (el valor del inventario no cuadraba entre pantallas)
-- y que todavía entraba en una receta; el objetivo de producción cambiado
-- por REST por quien solo lleva la carta; un gasto terminado con una fecha
-- que sacaba de Finanzas meses que Contabilidad ya cerró; y un gasto en 0
-- por la API. El dueño eligió las opciones recomendadas (preguntas 32 a 37
-- del plan de arreglos, §11.4).
--
-- Qué cambia (las firmas y los permisos de cada función, igual):
-- 1) `register_purchase` v6 = v5 (20261027130000) con
--    · la ventana de la fecha (D89, F-317): nunca futura (día de Quito) y,
--      hacia atrás, hasta el primer día del mes en curso o 7 días, lo que
--      sea más antiguo; si no, `invalid_date`. Las sesiones de
--      mantenimiento (la semilla, un respaldo), que no entran por la API
--      (`session_user` distinto de `authenticator`), cargan compras
--      históricas con la bandera `ojo.purchase_backfill = 'on'`;
--    · la unidad del insumo (D89, F-318): ligada a un insumo (elegido o
--      hallado por su nombre, también sin sumar al stock), la compra va en
--      su unidad; si no, `invalid_unit`. Hoy no hay conversiones;
--    · su huella (F-323): `purchases.registered` en la bitácora, con el
--      scope (D60: el hogar solo lo ve el dueño).
-- 2) `adjust_stock` v2 = v1 (20261013180000): un ajuste que baja la
--    cantidad lleva motivo de 3 a 300 caracteres, como la merma (D90,
--    F-326); un insumo archivado no se ajusta (`invalid_state`): primero se
--    restaura.
-- 3) `set_recipe` v5 = v4 (20261027240000): un ingrediente archivado no
--    entra en una receta (D90, F-327 a); el mensaje dice cuál. Y su huella
--    (F-323): `inventory_items.recipe_saved` con el plato, cuántas filas y
--    hasta 15 ingredientes (el cambio del objetivo lo anota el disparador de
--    menu_items de 20261030045000, que ve también los otros caminos).
-- 4) `inventory_item_archive_guard` v2 = v1 (20261016100000): un insumo se
--    archiva (o nace archivado) solo con la cantidad en 0 (D90, F-327 b).
-- 5) `inventory_valuation` v3 = v2 (20261027120000): deja fuera los
--    archivados en el total, el conteo, los «sin costo» y la lista (D90,
--    F-327 c): Inventario y Movimientos dan la misma cifra.
-- 6) `menu_items_target_guard` (nueva, de disparador; D90, F-325): el
--    objetivo de producción (`target_batch`) lo cambia el dueño o quien
--    tiene `inventory.manage`; por REST, `menu.manage` sigue cambiando el
--    precio y lo demás. Como `guard_menu_item_tax`, deja pasar las sesiones
--    directas sin claims (migraciones, semilla, SQL Editor).
-- 7) `end_expense` v4 = v3 (20261029190000): un gasto del restaurante no
--    cambia lo que cuenta en los meses que Contabilidad ya cerró (D91,
--    F-324): cambiar el último día mueve los días entre el de antes (o
--    ninguno, si no tenía) y el nuevo, y ninguno puede caer entre el inicio
--    de los libros y el fin del último mes cerrado. Así, el último día no va
--    antes de ese fin, y un gasto que ya terminó dentro de lo cerrado no se
--    alarga. Lee `accounting_periods` de la entidad legal de la sucursal
--    por omisión (la de `acct_expense_target`; la frontera de
--    `acct_first_open_day`), aunque el módulo esté apagado. El hogar no
--    entra en los libros: su último día solo mira su inicio.
-- 8) `expenses_amount_pos` pasa de `amount >= 0` a `amount > 0` (F-330 b),
--    como ya pedía el formulario. Si hubiera gastos en 0 (en la base local
--    del dueño no hay ninguno, 30-oct), quedan como están: la regla nace
--    NOT VALID y vale para los nuevos y los cambios.
--
-- Idempotente (create or replace, drop … if exists, comment on) y no
-- destructiva: no cambia ni borra ninguna fila.
-- =====================================================================

-- 1) register_purchase v6: la fecha, la unidad y la huella de una compra.
create or replace function public.register_purchase(p jsonb, p_apply_stock boolean default true)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  -- D89 (F-317): además del mes en curso, cuántos días hacia atrás.
  c_back_days constant int := 7;
  v_name   text;
  v_unit   text;
  v_qty    numeric;
  v_price  numeric;
  v_at     timestamptz;
  v_inv    uuid;
  v_pid    uuid;
  v_scope  text;
  v_apply  boolean;
  v_move   jsonb;
  v_today  date;
  v_day    date;
  v_floor  date;
  v_item_unit text;
  v_item_name text;
begin
  -- DR34 (B9.1): el dueño, o quien administra los gastos o lleva el
  -- inventario, las del local (las del hogar son del dueño).
  if not (public.is_admin()
          or public.has_tenant_permission('expenses.manage')
          or public.has_tenant_permission('inventory.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño o quien administra los gastos registra compras.');
  end if;

  v_name  := nullif(trim(coalesce(p->>'item_name', '')), '');
  v_unit  := coalesce(nullif(trim(coalesce(p->>'unit', '')), ''), 'unidad');
  v_qty   := public.try_numeric(p->>'quantity');
  v_price := coalesce(public.try_numeric(p->>'unit_price'), 0);
  v_at    := coalesce(public.try_timestamptz(p->>'purchased_at'), now());
  v_inv   := public.try_uuid(p->>'inventory_item_id');
  v_scope := coalesce(nullif(trim(coalesce(p->>'scope', '')), ''), 'restaurante');

  if v_scope not in ('restaurante', 'hogar') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La compra es del restaurante o del hogar.');
  end if;
  if v_scope = 'hogar' and not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Las compras del hogar las registra el dueño.');
  end if;
  if v_name is null or char_length(v_name) > 120 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El nombre del producto es obligatorio (máx. 120).');
  end if;
  if v_qty is null or v_qty <= 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_quantity', 'message', 'La cantidad debe ser mayor que cero.');
  end if;
  if v_price < 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El precio no puede ser negativo.');
  end if;
  if char_length(coalesce(p->>'notes', '')) > 500 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Las notas no pueden pasar de 500 caracteres.');
  end if;
  -- D89 (F-317): la fecha la elige quien registra, dentro de la ventana:
  -- nunca futura y, hacia atrás, hasta el primer día del mes en curso o
  -- hasta 7 días, lo que sea más antiguo (días de Quito). Una sesión de
  -- mantenimiento (la semilla, un respaldo; nunca la API, que entra como
  -- authenticator) carga compras históricas con ojo.purchase_backfill.
  v_today := (now() at time zone 'America/Guayaquil')::date;
  v_day   := (v_at at time zone 'America/Guayaquil')::date;
  v_floor := least(date_trunc('month', v_today)::date, v_today - c_back_days);
  if (v_day > v_today or v_day < v_floor)
     and not (session_user <> 'authenticator'
              and coalesce(current_setting('ojo.purchase_backfill', true), '') = 'on') then
    return jsonb_build_object('ok', false, 'error', 'invalid_date',
      'message', format('La fecha de la compra va del %s a hoy (%s): nunca futura y, hacia atrás, dentro del mes en curso o de los últimos %s días. Una compra más antigua se registra con el contador, como un ajuste.',
                        to_char(v_floor, 'DD/MM/YYYY'), to_char(v_today, 'DD/MM/YYYY'), c_back_days));
  end if;

  -- Una compra del hogar nunca toca el inventario del restaurante.
  v_apply := coalesce(p_apply_stock, false) and v_scope = 'restaurante';
  if v_scope = 'hogar' then
    v_inv := null;
  end if;

  if v_apply then
    if v_inv is null then
      select id into v_inv from public.inventory_items where name = v_name;
    end if;
    if v_inv is not null and not exists (select 1 from public.inventory_items where id = v_inv) then
      return jsonb_build_object('ok', false, 'error', 'invalid_items', 'message', 'El ítem de inventario ya no existe.');
    end if;
  end if;
  -- D89 (F-318): ligada a un insumo (elegido o hallado por su nombre, sume
  -- o no al stock), la compra va en la unidad del insumo: hoy no hay
  -- conversiones, y 3 «unidad» no son 3 kg.
  if v_inv is not null then
    select i.unit, i.name into v_item_unit, v_item_name from public.inventory_items i where i.id = v_inv;
    if found and v_item_unit is distinct from v_unit then
      return jsonb_build_object('ok', false, 'error', 'invalid_unit',
        'message', format('«%s» se lleva en %s: la compra va en esa unidad (hoy no hay conversiones).',
                          left(v_item_name, 60), v_item_unit));
    end if;
  end if;
  if v_apply then
    -- R6b: comprar un insumo archivado lo vuelve a la lista.
    update public.inventory_items set archived_at = null where id = v_inv and archived_at is not null;
    if v_inv is null then
      -- Nace vacío: la compra es su primer movimiento.
      insert into public.inventory_items (name, unit, quantity, category)
      values (v_name, v_unit, 0, 'otros')
      returning id into v_inv;
    end if;
  end if;

  insert into public.purchases (item_name, inventory_item_id, quantity, unit, unit_price, purchased_at, notes, scope, stock_applied)
  values (v_name, v_inv, v_qty, v_unit, v_price, v_at, nullif(trim(coalesce(p->>'notes', '')), ''),
          v_scope::public.expense_scope, v_apply)
  returning id into v_pid;

  if v_apply then
    -- H34: la entrada al precio de la compra (si es 0, no mueve el promedio).
    v_move := public.inventory_apply(v_inv, 'compra', v_qty, v_price, null, v_pid, null, v_at);
    if coalesce(v_move->>'ok', 'false') <> 'true' then
      raise exception 'inventory_apply: %', v_move->>'message';
    end if;
  end if;

  -- F-323: la huella de la compra, con su scope (D60: el hogar solo lo ve el dueño).
  perform public.log_audit('purchases.registered', 'purchases', v_pid::text,
    jsonb_build_object('name', v_name, 'quantity', v_qty, 'unit', v_unit, 'unit_price', v_price,
                       'total', round(v_qty * v_price, 2), 'purchased_at', v_at, 'scope', v_scope,
                       'stock_applied', v_apply));

  return jsonb_build_object('ok', true, 'purchase_id', v_pid, 'inventory_item_id', v_inv, 'scope', v_scope,
    'avg_cost', v_move->'avg_cost');
exception when others then
  raise warning 'register_purchase falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo registrar la compra.');
end;
$fn$;
revoke all on function public.register_purchase(jsonb, boolean) from public, anon, authenticated;
grant execute on function public.register_purchase(jsonb, boolean) to authenticated;
comment on function public.register_purchase(jsonb, boolean) is
  'H05 y R6b-2: registra una compra del restaurante (y, si se pide, la suma al stock al precio de la compra: H34) o del hogar (nunca toca el inventario). El dueño o quien tiene expenses.manage o inventory.manage (DR34); el hogar, solo el dueño. La fecha va del primer día del mes en curso o de 7 días atrás (lo más antiguo) a hoy, salvo una sesión de mantenimiento con ojo.purchase_backfill (D89, F-317); ligada a un insumo, en su unidad (D89, F-318). Deja «purchases.registered» en la bitácora con el scope (F-323).';

-- 2) adjust_stock v2: lo que baja el stock lleva motivo; un archivado no se ajusta.
create or replace function public.adjust_stock(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_reason constant int := 300;
  -- D90 (F-326): el motivo de una merma o de un ajuste que baja la cantidad.
  c_min_reason constant int := 3;
  v_id     uuid := public.try_uuid(p->>'id');
  v_kind   text := coalesce(nullif(p->>'kind', ''), 'ajuste');
  v_qty    numeric := public.try_numeric(p->>'quantity');
  v_cost   numeric := public.try_numeric(p->>'unit_cost');
  v_reason text := left(btrim(coalesce(p->>'reason', '')), c_max_reason);
  v_cur    numeric;
  v_archived timestamptz;
  v_delta  numeric;
  v_r      jsonb;
begin
  if not (public.is_admin() or public.has_tenant_permission('inventory.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para ajustar el inventario.');
  end if;
  if v_kind not in ('ajuste', 'merma') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El movimiento es un ajuste o una merma.');
  end if;
  if v_qty is null or v_qty < 0 or (v_kind = 'merma' and v_qty = 0) then
    return jsonb_build_object('ok', false, 'error', 'invalid_quantity',
      'message', case when v_kind = 'merma' then 'Escribe cuánto se perdió (más que cero).' else 'Escribe una cantidad válida (0 o más).' end);
  end if;
  if v_kind = 'merma' and char_length(v_reason) < c_min_reason then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Una merma lleva su motivo (qué pasó).');
  end if;
  select quantity, archived_at into v_cur, v_archived from public.inventory_items where id = v_id;
  if v_cur is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese insumo ya no existe en el inventario.');
  end if;
  -- D90 (F-327): un insumo archivado está en 0 y no se ajusta; una compra o
  -- «Restaurar» lo vuelven a la lista.
  if v_archived is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese insumo está archivado: restáuralo antes de ajustarlo.');
  end if;
  v_delta := case when v_kind = 'merma' then -v_qty else round(v_qty - v_cur, 3) end;
  -- D90 (F-326): bajar la cantidad cuenta como costo de ventas: lleva motivo, como la merma.
  if v_kind = 'ajuste' and v_delta < 0 and char_length(v_reason) < c_min_reason then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Bajar la cantidad lleva su motivo (de 3 a 300 caracteres): qué pasó con lo que falta.');
  end if;
  if v_delta = 0 then
    return jsonb_build_object('ok', true, 'unchanged', true, 'balance', v_cur);
  end if;
  v_r := public.inventory_apply(v_id, v_kind, v_delta, case when v_delta > 0 then v_cost end, null, null,
           nullif(v_reason, ''), now());
  return v_r;
end $$;
revoke all on function public.adjust_stock(jsonb) from public, anon, authenticated;
grant execute on function public.adjust_stock(jsonb) to authenticated;
comment on function public.adjust_stock(jsonb) is
  'H34: un ajuste (la cantidad real contada) o una merma (lo que se perdió), como movimiento del inventario. El dueño o quien tiene inventory.manage. La merma y el ajuste que baja la cantidad llevan motivo de 3 a 300 caracteres (D90, F-326); un insumo archivado no se ajusta (D90).';

-- 3) set_recipe v5: un ingrediente archivado no entra en una receta, y la receta deja huella.
create or replace function public.set_recipe(p_menu_item_id uuid, p_target_batch integer, p_rows jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  -- F-323: cuántos ingredientes y de qué largo van en la bitácora (el detalle
  -- cabe en los 2000 bytes de audit_log).
  c_audit_names    constant int := 15;
  c_audit_name_len constant int := 40;
  v_n    int;
  v_menu public.menu_items%rowtype;
  v_keys text[];
  v_bad  text;
begin
  -- DR34 (B9.1): el dueño o quien lleva el inventario.
  if not (public.is_admin() or public.has_tenant_permission('inventory.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño o quien lleva el inventario edita recetas.');
  end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La receta debe ser una lista de ingredientes.');
  end if;
  -- La forma de cada fila, antes de leer nada como uuid, número o booleano.
  if exists (
    select 1 from jsonb_array_elements(p_rows) r
    where jsonb_typeof(r) <> 'object'
       or public.try_uuid(r->>'inventory_item_id') is null
       or public.try_numeric(r->>'quantity_needed') is null
       or public.try_numeric(r->>'quantity_needed') <= 0
       or (r ? 'combo' and jsonb_typeof(r->'combo') not in ('boolean', 'null'))
       or (r ? 'variant_key' and jsonb_typeof(r->'variant_key') not in ('string', 'null'))
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Cada ingrediente necesita un id válido y una cantidad mayor que cero.');
  end if;
  select * into v_menu from public.menu_items where id = p_menu_item_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'invalid_items', 'message', 'El plato no existe.');
  end if;
  -- F-133: la variante tiene que ser del plato.
  v_keys := array(select e->>'key' from jsonb_array_elements(
                    case when jsonb_typeof(v_menu.variants) = 'array' then v_menu.variants else '[]'::jsonb end) e);
  select r->>'variant_key' into v_bad
    from jsonb_array_elements(p_rows) r
   where nullif(r->>'variant_key', '') is not null and not (r->>'variant_key' = any(v_keys))
   limit 1;
  if v_bad is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('«%s» no es una variante de este plato.', left(v_bad, 40)));
  end if;
  -- Lo que agrega el combo: solo si el plato tiene combo, y sin variante.
  if exists (select 1 from jsonb_array_elements(p_rows) r where coalesce((r->>'combo')::boolean, false)) then
    if coalesce(v_menu.combo_extra_price, 0) <= 0 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Este plato no tiene combo: quita lo que agrega el combo.');
    end if;
    if exists (select 1 from jsonb_array_elements(p_rows) r
                where coalesce((r->>'combo')::boolean, false) and nullif(r->>'variant_key', '') is not null) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Lo que agrega el combo es uno solo para el plato, sin variante.');
    end if;
  end if;
  if (select count(*) <> count(distinct (coalesce(nullif(r->>'variant_key', ''), ''),
                                         coalesce((r->>'combo')::boolean, false),
                                         r->>'inventory_item_id'))
        from jsonb_array_elements(p_rows) r) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Hay un ingrediente repetido en la misma receta.');
  end if;
  if exists (select 1 from jsonb_array_elements(p_rows) r
              where not exists (select 1 from public.inventory_items i
                                 where i.id = (r->>'inventory_item_id')::uuid)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Un ingrediente de la receta ya no existe en el inventario.');
  end if;
  -- D90 (F-327 a): un insumo archivado no entra en una receta (no se ve en
  -- Inventario ni se repone); el mensaje dice cuál.
  select i.name into v_bad
    from jsonb_array_elements(p_rows) r
    join public.inventory_items i on i.id = (r->>'inventory_item_id')::uuid
   where i.archived_at is not null
   order by i.name
   limit 1;
  if v_bad is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('«%s» está archivado: restáuralo en Inventario → Archivados o quítalo de la receta.', left(v_bad, 60)));
  end if;

  update public.menu_items
     set target_batch = greatest(0, coalesce(p_target_batch, 0)), updated_at = now()
   where id = p_menu_item_id;

  -- Reemplaza todas las recetas del plato (la suya, las de sus variantes y la del combo).
  delete from public.recipes where menu_item_id = p_menu_item_id;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed, variant_key, is_combo)
  select p_menu_item_id, (r->>'inventory_item_id')::uuid, round((r->>'quantity_needed')::numeric, 3),
         nullif(r->>'variant_key', ''), coalesce((r->>'combo')::boolean, false)
    from jsonb_array_elements(p_rows) r;

  get diagnostics v_n = row_count;
  -- F-323: la huella de la receta (docs/25 §3, punto 7), en el área de
  -- Inventario. El cambio del objetivo lo anota el disparador de menu_items.
  perform public.log_audit('inventory_items.recipe_saved', 'menu_items', p_menu_item_id::text,
    jsonb_build_object('name', v_menu.name, 'rows', v_n,
      'ingredients', (select coalesce(jsonb_agg(x.n order by x.n), '[]'::jsonb)
                        from (select distinct left(i.name, c_audit_name_len) as n
                                from jsonb_array_elements(p_rows) r
                                join public.inventory_items i on i.id = (r->>'inventory_item_id')::uuid
                               order by 1
                               limit c_audit_names) x)));
  return jsonb_build_object('ok', true, 'rows', v_n);
exception when others then
  raise warning 'set_recipe falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo guardar la receta.');
end;
$fn$;
revoke all on function public.set_recipe(uuid, integer, jsonb) from public, anon, authenticated;
grant execute on function public.set_recipe(uuid, integer, jsonb) to authenticated;
comment on function public.set_recipe(uuid, integer, jsonb) is
  'H31b y F-133: reemplaza la receta de un plato (la suya, la de cada variante y la del combo) y su objetivo de producción. El dueño o quien tiene inventory.manage (DR34). Un insumo archivado no entra (D90, F-327). Deja «inventory_items.recipe_saved» en la bitácora (F-323).';

-- 4) inventory_item_archive_guard v2: un insumo se archiva en 0.
create or replace function public.inventory_item_archive_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_dishes text;
begin
  if new.archived_at is null then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.archived_at is not null then
    -- Ya archivado: la fecha no se reescribe.
    new.archived_at := old.archived_at;
    return new;
  end if;
  if tg_op = 'UPDATE' then
    select string_agg(distinct x.name, ', ' order by x.name) into v_dishes
      from (select m.name from public.recipes r
              join public.menu_items m on m.id = r.menu_item_id
             where r.inventory_item_id = new.id and m.archived_at is null
            union
            select m.name from public.menu_item_components c
              join public.menu_items m on m.id = c.menu_item_id
             where c.inventory_item_id = new.id and c.is_active and m.archived_at is null) x;
    if v_dishes is not null then
      raise exception 'Este insumo está en la receta de: %. Quítalo de esas recetas antes de archivarlo.', v_dishes
        using errcode = 'P0001';
    end if;
  end if;
  -- D90 (F-327 b): archivado sale del valor del inventario; con stock, las
  -- pantallas no cuadrarían. Primero un ajuste (con motivo) o una merma.
  if coalesce(new.quantity, 0) <> 0 then
    raise exception 'Este insumo todavía tiene % %: déjalo en 0 con un ajuste o una merma antes de archivarlo.',
      trim_scale(new.quantity), new.unit using errcode = 'P0001';
  end if;
  new.archived_at := now();
  return new;
end $$;
revoke all on function public.inventory_item_archive_guard() from public, anon, authenticated;
comment on function public.inventory_item_archive_guard() is
  'R6b-1: archivar un insumo (no se borra): la fecha es la de la base y no se reescribe; no se archiva si está en la receta de un plato vigente, ni con stock (D90, F-327: primero un ajuste o una merma a 0).';

-- 5) inventory_valuation v3: sin los archivados.
create or replace function public.inventory_valuation()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  if not (public.is_admin() or public.has_tenant_permission('inventory.view') or public.has_tenant_permission('inventory.manage')
          or public.has_tenant_permission('finance.view')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para ver el inventario.');
  end if;
  -- D90 (F-327 c): lo archivado no cuenta, como en Inventario (stockValue).
  return jsonb_build_object('ok', true,
    'total', (select coalesce(round(sum(i.quantity * i.avg_cost), 2), 0) from public.inventory_items i where i.archived_at is null),
    'items', (select count(*) from public.inventory_items i where i.archived_at is null),
    'without_cost', (select count(*) from public.inventory_items i where i.quantity > 0 and i.avg_cost = 0 and i.archived_at is null),
    'data', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'name', i.name, 'unit', i.unit,
               'category', i.category, 'quantity', i.quantity, 'avg_cost', i.avg_cost,
               'value', round(i.quantity * i.avg_cost, 2)) order by i.category, i.name), '[]'::jsonb)
               from public.inventory_items i where i.archived_at is null));
end $$;
revoke all on function public.inventory_valuation() from public, anon, authenticated;
grant execute on function public.inventory_valuation() to authenticated;
comment on function public.inventory_valuation() is
  'H34: el inventario valorado al costo promedio (total, conteo, insumos con stock y sin costo, y la lista), sin los archivados (D90, F-327). El dueño o quien tiene inventory.view, inventory.manage o finance.view.';

-- 6) menu_items_target_guard: el objetivo de producción es del inventario.
create or replace function public.menu_items_target_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  -- Una sesión directa sin claims (migraciones, semilla, SQL Editor), como
  -- guard_menu_item_tax. set_recipe pasa: ya exige inventory.manage o dueño.
  if session_user <> 'authenticator'
     and nullif(current_setting('request.jwt.claims', true), '') is null then
    return new;
  end if;
  if ((tg_op = 'UPDATE' and new.target_batch is distinct from old.target_batch)
      or (tg_op = 'INSERT' and coalesce(new.target_batch, 0) <> 0))
     and not (public.is_admin() or public.has_tenant_permission('inventory.manage')) then
    raise exception 'El objetivo de producción se cambia en Inventario → Objetivos y recetas, por quien lleva el inventario.'
      using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function public.menu_items_target_guard() from public, anon, authenticated;
comment on function public.menu_items_target_guard() is
  'D90 (F-325): el objetivo de producción de un plato (target_batch, del que sale el mínimo del inventario) lo cambia el dueño o quien tiene inventory.manage; por REST, quien lleva la carta (menu.manage) recibe 42501. Las sesiones directas sin claims pasan (migraciones, semilla).';
drop trigger if exists menu_items_target_guard on public.menu_items;
create trigger menu_items_target_guard
  before insert or update of target_batch on public.menu_items
  for each row execute function public.menu_items_target_guard();

-- 7) end_expense v4: los meses que Contabilidad cerró no cambian.
create or replace function public.end_expense(p_id uuid, p_last_day date)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_e public.expenses%rowtype;
  v_from   date;
  v_closed date;
begin
  -- DR34 (B9.1): el dueño o quien administra los gastos, los del local (el
  -- hogar es del dueño: para los demás no existe).
  if not (public.is_admin()
          or public.has_tenant_permission('expenses.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño o quien administra los gastos cambia los gastos.');
  end if;
  if p_id is null or p_last_day is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el gasto o su último día.');
  end if;
  select * into v_e from public.expenses where id = p_id for update;
  if not found or (v_e.scope = 'hogar' and not public.is_admin()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'El gasto ya no existe.');
  end if;
  if v_e.voided_at is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese gasto está anulado.');
  end if;
  if p_last_day < v_e.start_date then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El último día no puede ser antes de que empiece el gasto (' || to_char(v_e.start_date, 'DD/MM/YYYY') || ').');
  end if;
  -- D91 (F-324): lo que un gasto del restaurante cuenta en los meses que
  -- Contabilidad ya cerró no cambia (los libros lo tienen asentado). Lo
  -- cerrado va del inicio de los libros al fin del último mes cerrado de la
  -- entidad de la sucursal por omisión (la de acct_expense_target; la misma
  -- frontera que acct_first_open_day), aunque el módulo esté apagado. Cambiar
  -- el último día mueve los días entre el de antes (sin fin: nunca) y el
  -- nuevo; si alguno cae en lo cerrado, no va. El hogar no entra en los libros.
  if v_e.scope = 'restaurante' then
    select min(ap.period), (max(ap.period) + interval '1 month' - interval '1 day')::date
      into v_from, v_closed
      from public.accounting_periods ap
     where ap.status = 'closed'
       and ap.legal_entity_id = (select b.legal_entity_id from public.branches b where b.id = public.default_branch_id());
    v_from := coalesce((select s.start_date from public.accounting_settings s
                         where s.tenant_id = public.current_tenant_id()), v_from);
    if v_closed is not null
       and least(coalesce(v_e.end_date, 'infinity'::date), p_last_day) < v_closed
       and greatest(coalesce(v_e.end_date, 'infinity'::date), p_last_day) >= v_from then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', case
          when v_e.end_date < v_closed then
            format('Este gasto terminó el %s: cambiarlo movería meses que Contabilidad ya cerró (hasta %s). Lo de antes se corrige con un asiento del contador.',
                   to_char(v_e.end_date, 'DD/MM/YYYY'), to_char(v_closed, 'MM/YYYY'))
          else
            format('Contabilidad ya cerró hasta %s: el último día no puede ser antes del %s. Lo de antes se corrige con un asiento del contador.',
                   to_char(v_closed, 'MM/YYYY'), to_char(v_closed, 'DD/MM/YYYY'))
        end);
    end if;
  end if;
  update public.expenses set end_date = p_last_day where id = p_id;
  -- D60 (F-315): con el scope, la bitácora no le muestra un gasto del hogar
  -- a quien no es el dueño.
  insert into public.audit_log (tenant_id, actor, action, target_type, target_id, detail)
  values (public.current_tenant_id(), auth.uid(), 'expenses.ended', 'expenses', p_id::text,
          jsonb_build_object('name', v_e.name, 'amount', v_e.amount, 'frequency', v_e.frequency,
                             'scope', v_e.scope, 'from', v_e.end_date, 'to', p_last_day));
  return jsonb_build_object('ok', true,
    'message', 'Listo: el gasto cuenta hasta el ' || to_char(p_last_day, 'DD/MM/YYYY') || '. Lo anterior queda en Finanzas.');
exception when others then
  raise warning 'end_expense falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo cambiar el gasto.');
end $$;
revoke all on function public.end_expense(uuid, date) from public, anon, authenticated;
grant execute on function public.end_expense(uuid, date) to authenticated;
comment on function public.end_expense(uuid, date) is
  'R6b-2: «ya no se paga»: fija el último día de un gasto fijo (lo anterior queda en Finanzas). El dueño o quien tiene expenses.manage (DR34); el hogar, solo el dueño. En un gasto del restaurante, lo que cuenta en un mes que Contabilidad ya cerró no cambia (D91, F-324). Deja «expenses.ended» en la bitácora con el scope del gasto (D60).';

-- 8) F-330 b: un gasto cuesta más de 0, también por la API.
do $$
declare
  v_zero int;
begin
  select count(*) into v_zero from public.expenses where amount <= 0;
  alter table public.expenses drop constraint if exists expenses_amount_pos;
  if v_zero = 0 then
    alter table public.expenses add constraint expenses_amount_pos check (amount > 0);
  else
    raise notice 'expenses_amount_pos: % gastos en 0 quedan como están (NOT VALID); los nuevos y los cambios piden más de 0.', v_zero;
    alter table public.expenses add constraint expenses_amount_pos check (amount > 0) not valid;
  end if;
end $$;
