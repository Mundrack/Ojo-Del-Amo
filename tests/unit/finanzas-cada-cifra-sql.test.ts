import { describe, expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";
import { apply, bodyIn, code, count, sameButChanges } from "./migraciones-cambios";

/**
 * D119 (lote 6, frente r2: «Finanzas: cada cifra cuadra con la base»): cada
 * función se volvió a crear desde su versión vigente con su cambio, y nada
 * más (D83). Lo que hacen lo prueban `verificar-finanzas.sql` §21 y
 * `verificar-perdidas-reporte.sql` §4 (sin la migración fallan los cinco
 * bloques); esto cuida que al copiar la anterior no cambiara nada más y que
 * los permisos sigan iguales.
 */
const NEW = "20261104140000_finanzas_cada_cifra_cuadra.sql";
const STOCK_DAY = "20261016070000_reserva_stock_el_dia.sql";
const P3B = "20261103124000_finanzas_una_proyeccion_y_depreciacion_sin_cerrar.sql";
const D73 = "20261029290000_finanzas_una_sola_regla.sql";
const P5B = "20261016080000_perdidas_y_calidad.sql";
/** La segunda parte de D119: Platos sin IVA. */
const PLATOS = "20261104145000_platos_sin_iva.sql";
const RECIPES = "20261027240000_recetas_por_variante_y_combo.sql";

/** El cuerpo de una función `language sql` (termina en «$$;», no en «end $$;»). */
function sqlBodyIn(file: string, name: string): string {
  const sql = migrationText(file);
  const start = sql.lastIndexOf(`create or replace function public.${name}(`);
  if (start < 0) throw new Error(`${file} no define ${name}`);
  const endMark = "\n$$;";
  const end = sql.indexOf(endMark, start);
  return sql.slice(start, end + endMark.length);
}

describe("D119 · cada función es la anterior con su cambio", () => {
  it("finance_vat_between v3 va después de la de 20261016070000 y antes de la v4 de Platos (D83)", () => {
    const chain = migrationFiles.filter((f) =>
      migrationText(f).includes("create or replace function public.finance_vat_between(")
    );
    expect(chain.slice(-3)).toEqual([STOCK_DAY, NEW, PLATOS]);
  });

  it("finance_vat_between v3: el envío con la tarifa general sin la de turismo, y nada más", () => {
    expect(code(sqlBodyIn(NEW, "finance_vat_between"))).toBe(
      apply(sqlBodyIn(STOCK_DAY, "finance_vat_between"), [
        [
          "select o.day, o.entity_id, coalesce(mi.tax_category, 'general') as category,",
          "select o.day, o.entity_id, coalesce(mi.tax_category, 'general') as category, false as delivery,",
        ],
        [
          "select o.day, o.entity_id, 'general', 1, o.delivery_fee",
          "select o.day, o.entity_id, 'general', true, 1, o.delivery_fee",
        ],
        [
          `select l.day, l.entity_id, l.category, r.rate
      from (select distinct day, entity_id, category from lines) l`,
          `select l.day, l.entity_id, l.category, l.delivery, r.rate
      from (select distinct day, entity_id, category, delivery from lines) l`,
        ],
        [
          "e.tourism and (e.luaf_until is null",
          "not l.delivery and e.tourism and (e.luaf_until is null",
        ],
        [
          "and r.category = l.category",
          "and r.category = l.category and r.delivery = l.delivery",
        ],
      ])
    );
  });

  // El costo de ventas por el mes de la venta del pedido; la devolución, al
  // costo de su venta, y lo que volvió de más o de menos, en su mes (la
  // revisión del verificador: anular con merma devuelve al promedio del día).
  sameButChanges("finance_pnl", P3B, NEW, [
    [
      `from months m
  ),
  calc as (`,
      `from months m
  ),
  cogs_parts as materialized (
    select x.at, x.cost
      from public.inventory_movements m
      left join public.orders so on so.id = m.order_id
      left join lateral (
        select v.unit_cost from public.inventory_movements v
         where m.kind = 'devolucion' and so.id is not null
           and v.order_id = m.order_id and v.inventory_item_id = m.inventory_item_id
           and v.kind = 'venta' and v.id < m.id
         order by v.id desc limit 1) vs on true
      cross join lateral (
        select coalesce(public.order_sale_at(so), m.at) as at,
               case when m.kind = 'devolucion' and so.id is not null
                    then round(m.quantity * coalesce(vs.unit_cost, 0), 4) else m.total_cost end as cost
        union all
        select m.at, m.total_cost - round(m.quantity * coalesce(vs.unit_cost, 0), 4)
         where m.kind = 'devolucion' and so.id is not null) x
     where m.kind in ('venta', 'devolucion')
  ),
  calc as (`,
    ],
    [
      `(select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind in ('venta', 'devolucion') and m.at >= p.tf and m.at < p.tt) as cogs,`,
      `(select coalesce(round(-sum(c.cost), 2), 0) from cogs_parts c
         where c.at >= p.tf and c.at < p.tt) as cogs,`,
    ],
  ]);

  it("finance_pnl: la devolución busca el costo de su venta con la regla de inventory_apply", () => {
    // inventory_apply devuelve al costo de la última «venta» del pedido y del
    // insumo (order by m.id desc limit 1); Resultados busca la misma.
    const inventory = code(latestFunctionBody("inventory_apply"));
    expect(inventory).toContain(
      "where m.order_id = p_order and m.inventory_item_id = p_item and m.kind = 'venta' order by m.id desc limit 1"
    );
    const pnl = code(bodyIn(NEW, "finance_pnl"));
    expect(pnl).toContain(
      "v.order_id = m.order_id and v.inventory_item_id = m.inventory_item_id and v.kind = 'venta' and v.id < m.id order by v.id desc limit 1"
    );
  });

  sameButChanges("finance_cashflow", D73, NEW, [
    ["v_trend numeric;\nbegin", "v_trend numeric;\n  v_trend_days int;\nbegin"],
    [
      `expenses as (
    select d.day, sum(public.expense_amount_between(e.id, d.day, d.day)) as amount
      from days d cross join public.expenses e
     where e.scope = 'restaurante'
     group by d.day
  ),`,
      `expense_cum as (
    select e.id, d.day,
           public.expense_amount_between(e.id, greatest(p_from, date_trunc('month', d.day)::date), d.day) as cum
      from days d cross join public.expenses e
     where e.scope = 'restaurante'
  ),
  expenses as (
    select y.day, sum(y.amount) as amount
      from (select c.day,
                   c.cum - coalesce(lag(c.cum) over (partition by c.id, date_trunc('month', c.day) order by c.day), 0)
                     as amount
              from expense_cum c) y
     group by y.day
  ),`,
    ],
    [
      "select coalesce(avg((r->>'net')::numeric), 0) into v_trend",
      `select coalesce(avg((r->>'net')::numeric + (r->>'expenses')::numeric), 0), count(*)
    into v_trend, v_trend_days`,
    ],
    [
      "'daily_trend', round(v_trend, 2),",
      "'daily_trend', round(v_trend, 2), 'trend_days', v_trend_days,",
    ],
  ]);

  sameButChanges("finance_losses", P5B, NEW, [
    [
      "select a.kind, a.reason_code, a.quantity, a.cost, a.amount,",
      "select a.kind, a.reason_code, a.quantity, a.cost, a.amount - coalesce(a.service_share, 0) as amount,",
    ],
  ]);

  it("los permisos no cambian: las tres de la API, solo authenticated; la interna, de nadie", () => {
    const sql = migrationText(NEW);
    for (const fn of [
      "finance_pnl(date, date)",
      "finance_cashflow(date, date)",
      "finance_losses(date, date)",
    ]) {
      expect(sql).toContain(`revoke all on function public.${fn} from public, anon;`);
      expect(sql).toContain(`grant execute on function public.${fn} to authenticated;`);
    }
    expect(sql).toContain(
      "revoke all on function public.finance_vat_between(date, date) from public, anon, authenticated;"
    );
    expect(sql).not.toMatch(/grant execute on function public\.finance_vat_between/);
    expect(count(sql, "security definer")).toBe(4);
    expect(count(sql, "set search_path = public")).toBe(4);
  });
});

describe("D119 · Platos sin IVA (20261104145000)", () => {
  it("finance_sale_tax_lines es la v3 de finance_vat_between línea por línea, con lo cobrado", () => {
    // Las mismas CTE (los pedidos, la entidad, las líneas con el envío sin
    // turismo y las tarifas); cambia que cada línea lleva su pedido, su plato
    // y lo cobrado, y que no se suma por día.
    const v3 = code(sqlBodyIn(NEW, "finance_vat_between"));
    const lines = code(sqlBodyIn(PLATOS, "finance_sale_tax_lines"));
    const ctes = (body: string, from: string, to: string) =>
      body.slice(body.indexOf(from), body.indexOf(to));
    expect(ctes(lines, "with o as", "lines as")).toBe(ctes(v3, "with o as", "lines as"));
    const ratesEnd = "e.luaf_until >= l.day)) r";
    expect(ctes(lines, "rates as", ratesEnd)).toBe(ctes(v3, "rates as", ratesEnd));
    expect(lines).toContain(
      "round(l.qty * round(l.subtotal / l.qty / (1 + r.rate / 100), 6), 2) as base"
    );
    expect(lines).toContain("round(b.base * b.rate / 100, 2) as tax");
  });

  it("finance_vat_between v4 es la vigente y solo suma las líneas por día", () => {
    expect(code(latestFunctionBody("finance_vat_between"))).toBe(
      code(sqlBodyIn(PLATOS, "finance_vat_between"))
    );
    expect(code(sqlBodyIn(PLATOS, "finance_vat_between"))).toContain(
      "as $$ select t.day, sum(t.tax) as tax from public.finance_sale_tax_lines(p_from, p_to) t group by t.day; $$;"
    );
  });

  sameButChanges("finance_dish_margin", RECIPES, PLATOS, [
    [
      "v_rows jsonb;\nbegin",
      `v_rows jsonb;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_regime text;
  v_tourism boolean;
begin`,
    ],
    [
      "v_tt := (p_to + 1)::timestamp at time zone 'America/Guayaquil';",
      `v_tt := (p_to + 1)::timestamp at time zone 'America/Guayaquil';
  select le.regime,
         coalesce(s.tourism_registry, false) and (s.luaf_until is null or s.luaf_until >= v_today)
    into v_regime, v_tourism
    from public.branches b
    join public.legal_entities le on le.id = b.legal_entity_id
    left join public.sri_issuer_settings s on s.legal_entity_id = le.id
   where b.id = public.default_branch_id();`,
    ],
    [
      `with sold as (
    select oi.menu_item_id, sum(oi.quantity)::int as units, round(sum(oi.subtotal), 2) as revenue,
           round(sum(oi.quantity * lc.cost), 2) as cogs
      from public.orders o join public.order_items oi on oi.order_id = o.id`,
      `with tax_lines as (
    select t.order_item_id, t.amount - t.tax as net from public.finance_sale_tax_lines(p_from, p_to) t
     where t.order_item_id is not null
  ),
  sold as (
    select oi.menu_item_id, sum(oi.quantity)::int as units, round(sum(oi.subtotal), 2) as revenue,
           round(sum(coalesce(tl.net, oi.subtotal)), 2) as revenue_ex_vat,
           round(sum(oi.quantity * lc.cost), 2) as cogs
      from public.orders o join public.order_items oi on oi.order_id = o.id
      left join tax_lines tl on tl.order_item_id = oi.id`,
    ],
    [
      `coalesce(s.units, 0) as units, coalesce(s.revenue, 0) as revenue, s.cogs
      from public.menu_items mi
      left join recipe rc on rc.menu_item_id = mi.id
      left join sold s on s.menu_item_id = mi.id
     where mi.is_active or s.units > 0
  )`,
      `coalesce(s.units, 0) as units, coalesce(s.revenue, 0) as revenue,
           coalesce(s.revenue_ex_vat, 0) as revenue_ex_vat, s.cogs,
           coalesce(px.rate, 0) as rate
      from public.menu_items mi
      left join recipe rc on rc.menu_item_id = mi.id
      left join sold s on s.menu_item_id = mi.id
      left join lateral (
        select r.rate from public.sri_tax_rate(coalesce(mi.tax_category, 'general'), v_today, v_regime, v_tourism) r
      ) px on true
     where mi.is_active or s.units > 0
  ),
  dish_net as (
    select d.*, case when d.price is not null then round(d.price / (1 + d.rate / 100), 2) end as price_ex_vat
      from dish d
  )`,
    ],
    ["'price', d.price,", "'price', d.price, 'price_ex_vat', d.price_ex_vat,"],
    [
      `'margin', case when d.cost is not null and d.price is not null then round(d.price - d.cost, 2) end,
           'margin_pct', case when d.cost is not null and coalesce(d.price, 0) > 0 then round((d.price - d.cost) / d.price * 100, 1) end,
           'units', d.units, 'revenue', d.revenue,`,
      `'margin', case when d.cost is not null and d.price_ex_vat is not null then round(d.price_ex_vat - d.cost, 2) end,
           'margin_pct', case when d.cost is not null and coalesce(d.price_ex_vat, 0) > 0
                              then round((d.price_ex_vat - d.cost) / d.price_ex_vat * 100, 1) end,
           'units', d.units, 'revenue', d.revenue, 'revenue_ex_vat', d.revenue_ex_vat,`,
    ],
    [
      `'contribution', case when d.cost is not null then round(d.revenue - coalesce(d.cogs, 0), 2) end
         ) order by case when d.cost is not null then d.revenue - coalesce(d.cogs, 0) end desc nulls last, d.revenue desc), '[]'::jsonb)
    into v_rows
    from dish d;`,
      `'contribution', case when d.cost is not null then round(d.revenue_ex_vat - coalesce(d.cogs, 0), 2) end
         ) order by case when d.cost is not null then d.revenue_ex_vat - coalesce(d.cogs, 0) end desc nulls last,
                    d.revenue_ex_vat desc), '[]'::jsonb)
    into v_rows
    from dish_net d;`,
    ],
    [
      "'revenue', (select coalesce(round(sum((r->>'revenue')::numeric), 2), 0) from jsonb_array_elements(v_rows) r),",
      `'revenue', (select coalesce(round(sum((r->>'revenue')::numeric), 2), 0) from jsonb_array_elements(v_rows) r),
    'revenue_ex_vat', (select coalesce(round(sum((r->>'revenue_ex_vat')::numeric), 2), 0) from jsonb_array_elements(v_rows) r),`,
    ],
  ]);

  it("los permisos: Platos sigue de la API; las dos internas, de nadie", () => {
    const sql = migrationText(PLATOS);
    expect(sql).toContain(
      "revoke all on function public.finance_dish_margin(date, date) from public, anon;"
    );
    expect(sql).toContain(
      "grant execute on function public.finance_dish_margin(date, date) to authenticated;"
    );
    for (const fn of [
      "finance_sale_tax_lines(date, date)",
      "finance_vat_between(date, date)",
    ]) {
      expect(sql).toContain(
        `revoke all on function public.${fn} from public, anon, authenticated;`
      );
    }
    expect(sql).not.toMatch(
      /grant execute on function public\.finance_(sale_tax_lines|vat_between)/
    );
    expect(count(sql, "security definer")).toBe(3);
    expect(count(sql, "set search_path = public")).toBe(3);
  });
});
