import { describe, expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * Las sucursales, bien separadas (D116, migración 20261104110000). Lo que
 * hacen lo prueba `scripts/sql/verificar-sucursales-separadas.sql` (sin la
 * migración fallan sus ocho bloques); esto cuida que cada función copiada
 * sea la vigente anterior con su cambio, y nada más (D83: una copia de otra
 * versión desharía en silencio lo que vino después), y que las nuevas nazcan
 * con sus permisos.
 */
const NEW = "20261104110000_sucursales_bien_separadas.sql";
const LEY = "20261029250000_nomina_como_dice_la_ley.sql";
const GUIDED = "20261029340000_web_agotado_y_plazo_del_permiso.sql";
const REAUTH = "20261027070000_reauth_ajustes_sensibles.sql";
const G05 = "20261012180000_g05_turnos_de_caja.sql";
const G05B = "20261013010000_g05b_alertas_de_caja.sql";
const CORTESIA = "20261016050000_corregir_y_cortesia.sql";

/** El cuerpo de una función en una migración (hasta su primer `revoke`, como `latestFunctionBody`). */
function bodyIn(file: string, name: string): string {
  const sql = migrationText(file);
  const start = sql.lastIndexOf(`create or replace function public.${name}(`);
  if (start < 0) throw new Error(`${file} no define ${name}`);
  const end = sql.indexOf("\nrevoke", start);
  return sql.slice(start, end < 0 ? undefined : end);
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

/** La anterior con estos reemplazos (cada «antes», una sola vez). */
function apply(previous: string, changes: [string, string][]): string {
  let out = code(previous);
  for (const [from, to] of changes) {
    expect(out.split(code(from)).length - 1, from).toBe(1);
    out = out.replace(code(from), () => code(to));
  }
  return out;
}

/**
 * D117 (4-nov, stock por sucursal; regla de D83): save_branch v6 y
 * acct_inventory_day_target v5 se arman sobre las de aquí, y
 * stock-por-sucursal-sql.test.ts fija la vigente; para ellas queda aquí su
 * lugar en la cadena, justo antes de la de D117.
 */
const NEXT: Record<string, string> = {
  save_branch: "20261104120000_stock_por_sucursal_saldos_y_consumos.sql",
  acct_inventory_day_target: "20261104125000_stock_por_sucursal_lecturas_y_libros.sql",
};

/** La vigente es la de la migración nueva (o la sigue NEXT) y la anterior, la de `previous`. */
function expectLatest(name: string, previous: string) {
  const chain = migrationFiles.filter((f) =>
    migrationText(f).includes(`create or replace function public.${name}(`)
  );
  if (NEXT[name]) {
    expect(chain.slice(-3)).toEqual([previous, NEW, NEXT[name]]);
    return;
  }
  expect(chain.slice(-2)).toEqual([previous, NEW]);
  expect(code(latestFunctionBody(name))).toBe(code(bodyIn(NEW, name)));
}

describe("D116 · cada función es la anterior con su cambio", () => {
  it("get_guided_config v3 suma el servicio y el tope de cada sucursal", () => {
    expectLatest("get_guided_config", GUIDED);
    expect(code(bodyIn(NEW, "get_guided_config"))).toBe(
      apply(bodyIn(GUIDED, "get_guided_config"), [
        [
          "'table_count', b.table_count, 'is_default', b.is_default)",
          `'table_count', b.table_count, 'is_default', b.is_default,
           'service_charge_pct', public.service_charge_pct(b.id),
           'final_consumer_cap', public.sri_final_consumer_cap(b.id))`,
        ],
      ])
    );
  });

  it("review_cash_session pide finance.view en la sucursal del turno", () => {
    expectLatest("review_cash_session", G05);
    expect(code(bodyIn(NEW, "review_cash_session"))).toBe(
      apply(bodyIn(G05, "review_cash_session"), [
        [
          "tenant_id = public.current_tenant_id() and (opened_by",
          "tenant_id = public.current_tenant_id() and public.has_permission('finance.view', branch_id) and (opened_by",
        ],
      ])
    );
  });

  it("review_cash_alert pide finance.view en todo el negocio", () => {
    expectLatest("review_cash_alert", G05B);
    expect(code(bodyIn(NEW, "review_cash_alert"))).toBe(
      apply(bodyIn(G05B, "review_cash_alert"), [
        [
          "if not public.has_permission('finance.view') then",
          "if not public.has_tenant_permission('finance.view') then",
        ],
      ])
    );
  });

  it("employee_hours_detail v3 toma el ámbito de feriados de la sucursal de cada día", () => {
    expectLatest("employee_hours_detail", LEY);
    expect(code(bodyIn(NEW, "employee_hours_detail"))).toBe(
      apply(bodyIn(LEY, "employee_hours_detail"), [
        [
          "v_hscope := public.holiday_scope(v_e.branch_id); for v_entry in",
          "for v_entry in",
        ],
        [
          "* 60); end if; v_s1 :=",
          "* 60); end if; v_hscope := public.holiday_scope(public.employee_branch_on(p_employee, v_day)); v_s1 :=",
        ],
      ])
    );
  });

  it("calculate_payroll v3 mira las sucursales de la historia del mes", () => {
    const employeesNow =
      "from public.employees e join public.branches b on b.id = e.branch_id where e.tenant_id = v_run.tenant_id";
    const month =
      "from public.payroll_month_branches(v_run.tenant_id, v_run.period, v_to) mb";
    expectLatest("calculate_payroll", LEY);
    expect(code(bodyIn(NEW, "calculate_payroll"))).toBe(
      apply(bodyIn(LEY, "calculate_payroll"), [
        [
          `for v_r in select distinct public.labor_scope(e.branch_id) as scope from public.employees e
             where e.tenant_id = v_run.tenant_id and e.hired_on <= v_to
               and (e.terminated_on is null or e.terminated_on >= v_run.period) loop`,
          `for v_r in select distinct public.labor_scope(mb.branch_id) as scope ${month} loop`,
        ],
        [
          `for v_r in select distinct public.holiday_scope(e.branch_id) as scope ${employeesNow}
             and b.holiday_canton is not null and e.hired_on <= v_to
             and (e.terminated_on is null or e.terminated_on >= v_run.period) loop`,
          `for v_r in select distinct public.holiday_scope(b.id) as scope ${month}
             join public.branches b on b.id = mb.branch_id where b.holiday_canton is not null loop`,
        ],
        [
          `for v_r in select distinct b.holiday_canton as canton, public.holiday_scope(b.id) as scope ${employeesNow}
             and b.holiday_canton is not null and e.hired_on <= v_to
             and (e.terminated_on is null or e.terminated_on >= v_run.period) loop`,
          `for v_r in select distinct b.holiday_canton as canton, public.holiday_scope(b.id) as scope ${month}
             join public.branches b on b.id = mb.branch_id where b.holiday_canton is not null loop`,
        ],
        [
          `for v_r in select distinct b.name ${employeesNow}
             and b.holiday_canton is null and e.hired_on <= v_to
             and (e.terminated_on is null or e.terminated_on >= v_run.period) and exists`,
          `for v_r in select distinct b.name ${month}
             join public.branches b on b.id = mb.branch_id where b.holiday_canton is null and exists`,
        ],
        [
          `if exists (select 1 ${employeesNow}
             and b.labor_region = 'insular' and e.hired_on <= v_to
             and (e.terminated_on is null or e.terminated_on >= v_run.period)) then`,
          `if exists (select 1 ${month}
             join public.branches b on b.id = mb.branch_id where b.labor_region = 'insular') then`,
        ],
      ])
    );
  });

  it("save_branch v5 es la v4 con la facturación lista, el cierre sin pendientes y el choque de códigos", () => {
    expectLatest("save_branch", REAUTH);
    const v4 = code(bodyIn(REAUTH, "save_branch"));
    const v5 = code(bodyIn(NEW, "save_branch"));
    // Lo de la v4 sigue: la principal, la caja «pos», la reautenticación y la bitácora.
    for (const kept of [
      "'message', 'La sucursal principal no se puede cerrar: atiende los pedidos de la web.'",
      "'message', 'Activa una caja de la sucursal antes de abrirla.'",
      "if v_reason = '' or not public.recent_strong_auth() then return public.reauth_required();",
      "perform public.log_audit(",
    ])
      expect([v4.includes(kept), v5.includes(kept)], kept).toEqual([true, true]);
    expect(v5).toContain(
      "v_gap := public.branch_invoicing_gap(v_id, coalesce(v_entity, v_old.legal_entity_id), v_web);"
    );
    expect(v5).toContain("where branch_id = v_id and status = 'abierta';");
    expect(v5).toContain("where branch_id = v_id and status = 'open';");
    expect(v5).toContain("exception when unique_violation then");
    // El choque de códigos se avisa antes de pedir la reautenticación.
    expect(
      v5.indexOf("'error', 'duplicate', 'message', format('La entidad legal de destino")
    ).toBeLessThan(v5.indexOf("return public.reauth_required();"));
  });

  it("acct_inventory_day_target v4 reparte el costo por la sucursal del pedido dentro de la entidad del stock", () => {
    expectLatest("acct_inventory_day_target", CORTESIA);
    const v4 = code(bodyIn(NEW, "acct_inventory_day_target"));
    expect(v4).toContain(
      "case when ob.legal_entity_id = v_entity then o.branch_id else v_branch end as branch"
    );
    expect(v4).toContain(
      "jsonb_build_object('key', 'food_inventory', 'branch_id', v_branch, 'amt', -(v_cogs + v_loss))"
    );
    // El estado que compara Contabilidad no cambia de forma.
    expect(v4).toContain(
      "'state', jsonb_build_object('cogs', v_cogs, 'loss', v_loss, 'method', v_method)"
    );
  });
});

describe("D116 · permisos de lo nuevo", () => {
  const sql = migrationText(NEW);
  it("my_order_branches es del panel; las ayudantes, internas", () => {
    expect(sql).toContain(
      "revoke all on function public.my_order_branches() from public, anon;"
    );
    expect(sql).toContain(
      "grant execute on function public.my_order_branches() to authenticated;"
    );
    for (const internal of [
      "branch_invoicing_gap(uuid, uuid, boolean)",
      "payroll_month_branches(uuid, date, date)",
      "acct_inventory_day_target(text)",
      "employee_hours_detail(uuid, date, date)",
    ]) {
      expect(sql).toContain(
        `revoke all on function public.${internal} from public, anon, authenticated;`
      );
      expect(sql).not.toContain(`grant execute on function public.${internal}`);
    }
    for (const name of [
      "my_order_branches",
      "branch_invoicing_gap",
      "payroll_month_branches",
    ])
      expect(latestFunctionBody(name), name).toMatch(
        /\bsecurity definer\s+set search_path = public\s+as \$/
      );
  });

  it("la vista order_history suma la sucursal al final y vuelve a quedar de solo lectura", () => {
    expect(sql).toMatch(
      /as items,\s+o\.branch_id,\s+\(select b\.name from public\.branches b where b\.id = o\.branch_id\) as branch_name/
    );
    expect(sql).toContain(
      "revoke all on public.order_history from public, anon, authenticated;"
    );
    expect(sql).toContain("grant select on public.order_history to authenticated;");
  });
});
