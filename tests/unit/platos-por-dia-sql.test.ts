import { describe, expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D126, D127 y F-488 (migración 20261105110000): `create_order` v32 y
 * `save_menu_item_components` v3 son la versión anterior con sus bloques, y
 * nada más (D83: si partieran de otra versión, desharían en silencio lo que
 * vino después). Lo que hacen lo prueban `verificar-carta-por-dias.sql` y
 * `verificar-personalizacion.sql` §5–§6 (sin el arreglo por línea, §6a
 * falla: se comprobó contra la v31 en la base local el 5-nov).
 */
const FILE = "20261105110000_platos_por_dia_y_cambios_sin_costo.sql";

/** El cuerpo de una función en una migración, hasta el cierre de su cuerpo ($tag$;). */
function bodyIn(file: string, name: string): string {
  const sql = migrationText(file);
  const start = sql.lastIndexOf(`create or replace function public.${name}(`);
  if (start < 0) throw new Error(`${file} no define ${name}`);
  const tag = /\nas (\$[a-z]*\$)\n/.exec(sql.slice(start));
  if (!tag) throw new Error(`${name}: sin cuerpo en ${file}`);
  const close = sql.indexOf(`${tag[1]};`, start + tag.index + tag[0].length);
  return sql.slice(start, close + tag[1].length + 1);
}

/** El código sin las líneas que son solo comentario y con los espacios juntos. */
function code(sql: string): string {
  return sql
    .split("\n")
    .filter((line) => !/^\s*--/.test(line))
    .join("\n")
    .replace(/\s+/g, " ")
    .trim();
}

const COPIED: Record<
  string,
  { before: string; next?: string; changes: [string, string][] }
> = {
  create_order: {
    before: "20261104170000_pedidos_solo_en_horario.sql",
    // D129: la v33 (el tope de alergias, alergenos-pina-y-ajo.test.ts) se arma sobre esta.
    next: "20261105130000_alergenos_pina_y_ajo.sql",
    changes: [
      [
        `  -- D123 · el rechazo por el horario (null si se puede).
  v_hours          jsonb;
`,
        `  -- D123 · el rechazo por el horario (null si se puede).
  v_hours          jsonb;
  -- D126 · el día en que se sirve el pedido (el de la reserva, o hoy en Quito).
  v_serve_day      date;
`,
      ],
      [
        `    return jsonb_build_object('ok', false, 'error', 'item_not_available',
      'message', format('%s es solo para reservas de %s personas o más.', v_bad, v_specials_min));
  end if;
`,
        `    return jsonb_build_object('ok', false, 'error', 'item_not_available',
      'message', format('%s es solo para reservas de %s personas o más.', v_bad, v_specials_min));
  end if;

  -- D126 (5-nov): un plato que se vende solo ciertos días de la semana
  -- (menu_items.available_weekdays, 0 = domingo como extract(dow); null, todos)
  -- no lo pide el público otro día. El día es el de la reserva (la cuenta de
  -- una reserva, el de su reserva; una reserva directa, la hora reservada) o
  -- hoy, en hora de Quito. El dueño y el personal pasan: el panel avisa.
  if not v_is_admin then
    v_serve_day := (coalesce(
        case when v_res_account is not null then
               (select r.reserved_at from public.reservation_accounts a
                  join public.reservations r on r.id = a.reservation_id
                 where a.id = v_res_account)
             when v_order_type = 'reserva' then v_reservation end,
        now()) at time zone 'America/Guayaquil')::date;
    select string_agg(format('%s solo se vende %s.', x.name, public.menu_weekdays_text(x.days)),
                      ' ' order by x.name)
      into v_bad
      from (select distinct m.name, m.available_weekdays as days
              from jsonb_array_elements(v_items) it
              join public.menu_items m on m.id = (it->>'menu_item_id')::uuid
             where m.available_weekdays is not null
               and not (extract(dow from v_serve_day)::smallint = any (m.available_weekdays))) x;
    if v_bad is not null then
      return jsonb_build_object('ok', false, 'error', 'item_not_on_day', 'message', v_bad);
    end if;
  end if;
`,
      ],
      [
        `    -- H28: los cambios de ingredientes ya validados, con su precio y su insumo.
    cross join lateral (
      select coalesce(jsonb_agg(jsonb_build_object(
               'component_id', c.id, 'name', c.name, 'action', md->>'action',
               'price_delta', case when md->>'action' in ('add', 'extra') then c.extra_price else 0 end,
               'inventory_item_id', c.inventory_item_id,
               'quantity_delta', case when c.inventory_item_id is null then 0
                                      when md->>'action' = 'remove' then -c.quantity_needed
                                      else c.quantity_needed end)
               order by c.sort_order, md->>'action'), '[]'::jsonb) as list,
             coalesce(sum(case when md->>'action' in ('add', 'extra') then c.extra_price else 0 end), 0) as extra,
             left(string_agg(case md->>'action'
                               when 'remove' then 'sin ' || c.name
                               when 'extra' then 'extra ' || c.name
                               else '+ ' || c.name end, ' · ' order by c.sort_order, md->>'action'), 300) as label
        from jsonb_array_elements(r.modifiers) md
        join public.menu_item_components c
          on c.id = public.try_uuid(md->>'component_id') and c.menu_item_id = r.menu_item_id
    ) mo
`,
        `    -- H28: los cambios de ingredientes ya validados, con su precio y su insumo.
    -- D127 (5-nov): dentro de un grupo de cambio (swap_group), cada «quitar»
    -- deja en 0 un «agregar» o «extra» del mismo grupo, el más caro primero
    -- (sin tocino y con un queso extra, el queso sale gratis; con dos extras,
    -- se cobra uno). Sin grupo, o en otro grupo, se cobra como siempre. La
    -- gemela del navegador es modifiersPrice (lib/customization-pure.ts).
    cross join lateral (
      select coalesce(jsonb_agg(jsonb_build_object(
               'component_id', x.id, 'name', x.name, 'action', x.action,
               'price_delta', x.price_delta,
               'inventory_item_id', x.inventory_item_id,
               'quantity_delta', x.quantity_delta)
               order by x.sort_order, x.action), '[]'::jsonb) as list,
             coalesce(sum(x.price_delta), 0) as extra,
             left(string_agg(case x.action
                               when 'remove' then 'sin ' || x.name
                               when 'extra' then 'extra ' || x.name
                               else '+ ' || x.name end, ' · ' order by x.sort_order, x.action), 300) as label
        from (
          select s.id, s.name, s.action, s.sort_order, s.inventory_item_id, s.quantity_delta,
                 case when not s.priced then 0
                      when s.swap_group is not null and s.swap_rank <= s.swap_removed then 0
                      else s.extra_price end as price_delta
            from (
              select c.id, c.name, md.e->>'action' as action, c.sort_order, c.inventory_item_id,
                     c.extra_price, c.swap_group,
                     (md.e->>'action') in ('add', 'extra') as priced,
                     case when c.inventory_item_id is null then 0
                          when md.e->>'action' = 'remove' then -c.quantity_needed
                          else c.quantity_needed end as quantity_delta,
                     row_number() over (
                       partition by c.swap_group, (md.e->>'action') in ('add', 'extra')
                       order by c.extra_price desc, c.sort_order, md.n) as swap_rank,
                     count(*) filter (where md.e->>'action' = 'remove')
                       over (partition by c.swap_group) as swap_removed
                from jsonb_array_elements(r.modifiers) with ordinality as md(e, n)
                join public.menu_item_components c
                  on c.id = public.try_uuid(md.e->>'component_id') and c.menu_item_id = r.menu_item_id
            ) s
        ) x
    ) mo
`,
      ],
      [
        `  -- ================= 4) Reserva de stock (solo platos con receta) ======
  with raw as (
    select (it->>'menu_item_id')::uuid as menu_item_id,
           coalesce(public.try_int(it->>'quantity'), 1) as quantity,
           case when jsonb_typeof(it->'modifiers') = 'array' then it->'modifiers' else '[]'::jsonb end as modifiers,
           coalesce(nullif(it->>'variant_key', ''), nullif(it->>'variant_label', '')) as variant_ref,
           (lower(coalesce(it->>'combo', 'false')) in ('true', 't', '1')) as combo
    from jsonb_array_elements(v_items) it
  ),
  needs as (
    -- F-133: la receta de su variante (si no tiene, la del plato) y, en
    -- combo, lo que agrega el combo.
    select rc.inventory_item_id as iid, rc.quantity_needed * r.quantity as needed`,
        `  -- ================= 4) Reserva de stock (solo platos con receta) ======
  with raw as (
    select t.line_no,
           (it->>'menu_item_id')::uuid as menu_item_id,
           coalesce(public.try_int(it->>'quantity'), 1) as quantity,
           case when jsonb_typeof(it->'modifiers') = 'array' then it->'modifiers' else '[]'::jsonb end as modifiers,
           coalesce(nullif(it->>'variant_key', ''), nullif(it->>'variant_label', '')) as variant_ref,
           (lower(coalesce(it->>'combo', 'false')) in ('true', 't', '1')) as combo
    from jsonb_array_elements(v_items) with ordinality as t(it, line_no)
  ),
  needs as (
    -- F-133: la receta de su variante (si no tiene, la del plato) y, en
    -- combo, lo que agrega el combo.
    select r.line_no, rc.inventory_item_id as iid, rc.quantity_needed * r.quantity as needed`,
      ],
      [
        `    select c.inventory_item_id,
           case when md->>'action' = 'remove' then -c.quantity_needed else c.quantity_needed end * r.quantity`,
        `    select r.line_no, c.inventory_item_id,
           case when md->>'action' = 'remove' then -c.quantity_needed else c.quantity_needed end * r.quantity`,
      ],
      [
        `     where c.inventory_item_id is not null and c.quantity_needed > 0
  )
  select array_agg(iid order by iid), array_agg(needed order by iid)
    into v_ids, v_needs
  from (
    select iid, round(sum(needed), 3) as needed
      from needs
     group by iid
    having sum(needed) > 0
  ) n;`,
        `     where c.inventory_item_id is not null and c.quantity_needed > 0
  ),
  -- F-488 (D126, 5-nov): primero por línea e insumo, como
  -- order_line_stock_needs: un ingrediente quitado que pesa más que la
  -- receta deja su línea en 0 y no le resta a otra línea del pedido (antes
  -- se sumaba todo el pedido junto y la otra línea no descontaba).
  per_line as (
    select iid, round(sum(needed), 3) as needed
      from needs
     group by line_no, iid
    having sum(needed) > 0
  )
  select array_agg(iid order by iid), array_agg(needed order by iid)
    into v_ids, v_needs
  from (
    select iid, round(sum(needed), 3) as needed
      from per_line
     group by iid
    having sum(needed) > 0
  ) n;`,
      ],
    ],
  },
  save_menu_item_components: {
    before: "20261015120000_traducciones_que_no_se_borran.sql",
    changes: [
      [
        `  c_layer   constant text := '^[a-z0-9_]{1,40}$';
`,
        `  c_layer   constant text := '^[a-z0-9_]{1,40}$';
  -- D127: el grupo de cambio sin costo (minúsculas, números y guion bajo).
  c_swap    constant text := '^[a-z0-9_]{1,30}$';
`,
      ],
      [
        `  v_layer text;
`,
        `  v_layer text;
  v_swap  text;
`,
      ],
      [
        `      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La clave de capa de ' || v_name || ' lleva solo minúsculas, números y guion bajo (hasta 40).');
    end if;
`,
        `      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La clave de capa de ' || v_name || ' lleva solo minúsculas, números y guion bajo (hasta 40).');
    end if;
    -- D127: dentro del mismo grupo, quitar uno deja agregar otro sin costo.
    v_swap := nullif(lower(btrim(coalesce(r->>'swap_group', ''))), '');
    if v_swap is not null and v_swap !~ c_swap then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El grupo de cambio de ' || v_name || ' lleva solo minúsculas, números y guion bajo (hasta 30).');
    end if;
`,
      ],
      [
        `      'layer_key', v_layer,
`,
        `      'layer_key', v_layer,
      'swap_group', v_swap,
`,
      ],
      [
        `    update public.menu_item_components set name = v_name, layer_key = r->>'layer_key',
`,
        `    update public.menu_item_components set name = v_name, layer_key = r->>'layer_key',
        swap_group = r->>'swap_group',
`,
      ],
      [
        `      insert into public.menu_item_components (menu_item_id, name, layer_key, default_included, removable, addable,
        extra_price, max_extra, inventory_item_id, quantity_needed, sort_order, translations, is_active)
      values (v_item, v_name, r->>'layer_key',`,
        `      insert into public.menu_item_components (menu_item_id, name, layer_key, default_included, removable, addable,
        extra_price, max_extra, inventory_item_id, quantity_needed, sort_order, translations, is_active, swap_group)
      values (v_item, v_name, r->>'layer_key',`,
      ],
      [
        `        coalesce(v_tr, v_prev -> lower(v_name), '{}'::jsonb), (r->>'is_active')::boolean)
      returning id into v_id;`,
        `        coalesce(v_tr, v_prev -> lower(v_name), '{}'::jsonb), (r->>'is_active')::boolean,
        r->>'swap_group')
      returning id into v_id;`,
      ],
    ],
  },
};

describe("D126/D127 · cada función copiada es la anterior con sus bloques", () => {
  for (const [name, { before, next, changes }] of Object.entries(COPIED)) {
    it(`${name}: va después de la de ${before.slice(0, 14)}`, () => {
      const chain = migrationFiles.filter((f) =>
        migrationText(f).includes(`create or replace function public.${name}(`)
      );
      if (next) {
        const at = chain.indexOf(FILE);
        expect(chain.slice(at - 1, at + 2)).toEqual([before, FILE, next]);
        return;
      }
      expect(chain.slice(-2)).toEqual([before, FILE]);
      expect(code(latestFunctionBody(name))).toBe(code(bodyIn(FILE, name)));
    });
    it(`${name}: es la anterior con sus ${changes.length} cambio(s), y nada más`, () => {
      let expected = code(bodyIn(before, name));
      for (const [from, to] of changes) {
        expect(expected.split(code(from)).length - 1, from).toBe(1);
        expected = expected.replace(code(from), () => code(to));
      }
      expect(code(bodyIn(FILE, name))).toBe(expected);
    });
  }

  it("create_order suma solo item_not_on_day; save_menu_item_components, ningún código", () => {
    const codes = (sql: string) =>
      [...new Set([...sql.matchAll(/'error', '([a-z_]+)'/g)].map((m) => m[1]))].sort();
    const added = (name: string, before: string) =>
      codes(bodyIn(FILE, name)).filter((c) => !codes(bodyIn(before, name)).includes(c));
    expect(added("create_order", COPIED.create_order.before)).toEqual([
      "item_not_on_day",
    ]);
    expect(
      added("save_menu_item_components", COPIED.save_menu_item_components.before)
    ).toEqual([]);
  });

  it("las columnas nacen con su check y la función del texto es interna", () => {
    const sql = migrationText(FILE);
    expect(sql).toContain("add column if not exists available_weekdays smallint[]");
    expect(sql).toContain("available_weekdays <@ array[0, 1, 2, 3, 4, 5, 6]::smallint[]");
    expect(sql).toContain("add column if not exists swap_group text");
    expect(sql).toContain("swap_group ~ '^[a-z0-9_]{1,30}$'");
    expect(sql).toContain(
      "revoke all on function public.menu_weekdays_text(smallint[]) from public, anon, authenticated;"
    );
  });
});
