import { describe, expect, it } from "vitest";
import { migrationText } from "./migraciones";
import { sameButChanges } from "./migraciones-cambios";

/**
 * Lote 4, frente p3 (revisión visual del 3-nov-2026): cada función se volvió
 * a crear desde su versión vigente con su cambio, y nada más (D83). Lo que
 * hacen lo prueban `verificar-activos.sql` §3, `verificar-contabilidad.sql`
 * §17 y `verificar-finanzas.sql` §19 y §20; esto cuida que al copiar la
 * versión anterior no cambiara nada más y que los permisos sigan iguales.
 */
const G15B = "20261013140000_g15b_activos_bajas_diferido_reportes.sql";
const R6B2 = "20261016110000_anular_gastos_y_compras.sql";
const F210 = "20261027600000_finanzas_revision.sql";
const D73 = "20261029290000_finanzas_una_sola_regla.sql";
const P3A = "20261103123000_activos_y_contabilidad_estados_claros.sql";
const P3B = "20261103124000_finanzas_una_proyeccion_y_depreciacion_sin_cerrar.sql";
const D119 = "20261104140000_finanzas_cada_cifra_cuadra.sql";

describe("Activos → Reportes en el primer ejercicio (20261103123000)", () => {
  sameButChanges("asset_reports", G15B, P3A, [
    [
      "v_prev   date;\n  v_s      public.asset_settings%rowtype;",
      "v_prev   date;\n  v_open   date;\n  v_first  date;\n  v_s      public.asset_settings%rowtype;",
    ],
    [
      "select * into v_s from public.asset_settings where tenant_id = v_t;\n  return jsonb_build_object(",
      `select * into v_s from public.asset_settings where tenant_id = v_t;
  v_first := case when v_s.start_period is null or v_s.start_period > v_to then null
                  else greatest(v_s.start_period, v_from) end;
  v_open := case when v_s.start_period > v_from and v_s.start_period <= v_to then v_s.start_period - 1
                 else v_prev end;
  return jsonb_build_object(`,
    ],
    [
      "dp.period between v_from and v_to),",
      `dp.period between v_from and v_to),
    'months_expected', case when v_first is null then 0 else 13 - extract(month from v_first)::int end,
    'first_period', v_first,
    'year_ready', public.asset_year_ready(v_year),
    'opening_at', v_open,`,
    ],
    [
      `coalesce(sum(bp.book_accumulated) filter (where a.available_for_use_on <= v_prev
                                                   and (a.disposed_on is null or a.disposed_on > v_prev)), 0) as dep_open,`,
      `coalesce(sum(bp.book_accumulated) filter (where a.available_for_use_on <= v_open
                                                   and (a.disposed_on is null or a.disposed_on > v_prev)), 0) as dep_open,`,
    ],
    [
      "left join public.asset_balances(v_prev) bp",
      "left join public.asset_balances(v_open) bp",
    ],
  ]);

  sameButChanges("asset_close_year", G15B, P3A, [
    [
      `if v_s.start_period is null or not exists (select 1 from public.depreciation_periods
       where tenant_id = v_t and period = make_date(v_year, 12, 1)) then`,
      "if not public.asset_year_ready(v_year) then",
    ],
    [
      "format('Primero cierra la depreciación de los doce meses de %s.', v_year)",
      "format('Primero cierra la depreciación de %s hasta diciembre.', v_year)",
    ],
  ]);

  it("los permisos no cambian y la interna nueva no la ejecuta nadie por la API", () => {
    const sql = migrationText(P3A);
    for (const fn of [
      "asset_reports(jsonb)",
      "asset_close_year(jsonb)",
      "acct_classification_list()",
    ]) {
      expect(sql).toContain(`revoke all on function public.${fn} from public, anon;`);
      expect(sql).toContain(`grant execute on function public.${fn} to authenticated;`);
    }
    expect(sql).toContain(
      "revoke all on function public.asset_year_ready(int) from public, anon, authenticated;"
    );
    expect(sql).not.toMatch(/grant execute on function public\.asset_year_ready/);
  });
});

describe("Contabilidad: lo sin cuenta va primero al clasificar (20261103123000)", () => {
  sameButChanges("acct_classification_list", R6B2, P3A, [
    [
      "'cash_movements', coalesce((select jsonb_agg(x.j order by x.k, x.at desc) from (",
      "'cash_movements', coalesce((select jsonb_agg(x.j order by x.k desc, x.at desc) from (",
    ],
    [
      "'purchases', coalesce((select jsonb_agg(x.j order by x.k, x.at desc) from (",
      "'purchases', coalesce((select jsonb_agg(x.j order by x.k desc, x.at desc) from (",
    ],
  ]);
});

describe("D111: la proyección también sin IVA (20261103124000)", () => {
  sameButChanges("finance_projection", F210, P3B, [
    [
      "v_actual  numeric;\n  v_by_dow  jsonb;\n  v_rest    numeric := 0;",
      "v_actual  numeric;\n  v_vat     numeric;\n  v_by_dow  jsonb;\n  v_rest    numeric := 0;\n  v_rest_ex numeric := 0;",
    ],
    [
      "((v_cut + 1)::timestamp at time zone 'America/Guayaquil');\n  with days as (",
      `((v_cut + 1)::timestamp at time zone 'America/Guayaquil');
  select coalesce(round(sum(t.tax), 2), 0) into v_vat
    from public.finance_vat_between(v_m, v_cut) t;
  with days as (`,
    ],
    [
      "interval '1 day') g\n  ),\n  daily as (",
      `interval '1 day') g
  ),
  vat as (
    select t.day, t.tax from public.finance_vat_between(v_cut - c_weeks * 7 + 1, v_cut) t
  ),
  daily as (`,
    ],
    [
      "'America/Guayaquil')), 0) as revenue\n      from days d\n  )",
      `'America/Guayaquil')), 0) as revenue,
           coalesce(v.tax, 0) as vat
      from days d
      left join vat v on v.day = d.day
  )`,
    ],
    [
      "'n', x.n)), '{}'::jsonb)",
      "'n', x.n, 'avg_ex_vat', round(x.a_ex, 2))), '{}'::jsonb)",
    ],
    [
      "count(*) as n from daily group by dow) x;",
      "count(*) as n, avg(revenue - vat) as a_ex from daily group by dow) x;",
    ],
    [
      "'sd')::numeric), 0)\n    into v_rest, v_sd",
      `'sd')::numeric), 0),
         coalesce(sum((v_by_dow->(extract(dow from g)::int)::text->>'avg_ex_vat')::numeric), 0)
    into v_rest, v_sd, v_rest_ex`,
    ],
    [
      "'high', round(v_actual + v_rest + v_sd, 2),",
      `'high', round(v_actual + v_rest + v_sd, 2),
    'actual_ex_vat', round(v_actual - v_vat, 2), 'projected_ex_vat', round(v_actual - v_vat + v_rest_ex, 2),`,
    ],
  ]);
});

describe("Resultados avisa la depreciación sin cerrar (20261103124000)", () => {
  // La v9 sobre la v8 de D73 (D84); contabilidad-norma.test.ts fija el lugar
  // de la v8 en la cadena (D83). D119 (lote 6, r2; 20261104140000) la vuelve
  // a definir después: aquí queda el lugar de la v9 y la vigente la cuida
  // finanzas-cada-cifra-sql.test.ts.
  sameButChanges(
    "finance_pnl",
    D73,
    P3B,
    [
      [
        "and r.advance_retained_at >= p.tf and r.advance_retained_at < p.tt) as other_income",
        `and r.advance_retained_at >= p.tf and r.advance_retained_at < p.tt) as other_income,
      (p.m_end < (now() at time zone 'America/Guayaquil')::date
        and exists (select 1 from public.asset_settings s
                     where s.tenant_id = public.current_tenant_id()
                       and s.start_period is not null and s.start_period <= p.m_start)
        and exists (select 1 from public.fixed_assets a
                      join public.asset_categories ac on ac.id = a.category_id
                     where a.tenant_id = public.current_tenant_id() and ac.fiscal_class <> 'land'
                       and a.available_for_use_on <= p.m_end
                       and (a.disposed_on is null or a.disposed_on >= p.m_start))
        and not exists (select 1 from public.depreciation_periods dp
                         where dp.tenant_id = public.current_tenant_id() and dp.period = p.m_start))
        as depreciation_pending`,
      ],
      [
        "'depreciation', c.depreciation,",
        "'depreciation', c.depreciation,\n           'depreciation_pending', c.depreciation_pending,",
      ],
    ],
    D119
  );

  it("los permisos de las dos no cambian", () => {
    const sql = migrationText(P3B);
    for (const fn of ["finance_projection(date)", "finance_pnl(date, date)"]) {
      expect(sql).toContain(`revoke all on function public.${fn} from public, anon;`);
      expect(sql).toContain(`grant execute on function public.${fn} to authenticated;`);
    }
  });
});
