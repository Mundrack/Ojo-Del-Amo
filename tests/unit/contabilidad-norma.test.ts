import { describe, expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * Lote 1 «Contabilidad según la norma» (docs/09 D69 y D70): cada función se
 * volvió a crear desde su versión vigente con su cambio, y nada más. Lo que
 * hacen lo prueban `scripts/sql/verificar-contabilidad.sql` (§2g, §3, §8,
 * §10 a §13) y `verificar-finanzas.sql` §11; esto cuida que al copiar la
 * versión anterior no cambiara nada más y que los permisos sigan iguales.
 * D68 (la nómina) tiene su propio archivo: `provisiones-de-nomina.test.ts`.
 * D84 (integración del lote 1): Finanzas (D73) vuelve a definir `finance_pnl`
 * después de D69; su v8 se arma sobre la v7 y el bloque de D84 lo cuida.
 */
const D69 = "20261029275000_conciliacion_y_finanzas_comparan_lo_mismo.sql";

/**
 * El cuerpo de una función en una migración dada, hasta su «end $$;». No
 * hasta el primer `revoke`, como `latestFunctionBody`: en una migración vieja
 * pueden venir otras funciones antes (acct_overview en 20261016110000). En
 * las de este lote el `revoke` va justo después, así que dan lo mismo.
 */
function bodyIn(file: string, name: string): string {
  const sql = migrationText(file);
  const start = sql.lastIndexOf(`create or replace function public.${name}(`);
  if (start < 0) throw new Error(`${file} no define ${name}`);
  const endMark = "\nend $$;";
  const end = sql.indexOf(endMark, start);
  return sql.slice(start, end < 0 ? undefined : end + endMark.length);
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

/** Cuántas veces aparece un texto en otro. */
function count(text: string, part: string): number {
  return text.split(part).length - 1;
}

/** Las migraciones que definen la función, en orden. */
function definitions(name: string): string[] {
  return migrationFiles.filter((f) =>
    migrationText(f).includes(`create or replace function public.${name}(`)
  );
}

/** Las dos últimas migraciones que definen la función. */
function lastTwo(name: string): string[] {
  return definitions(name).slice(-2);
}

/** La versión anterior con los reemplazos (cada uno una vez), en código normalizado. */
function apply(previous: string, changes: [string, string][]): string {
  let out = code(previous);
  for (const [from, to] of changes) {
    expect(count(out, code(from)), from).toBe(1);
    out = out.replace(code(from), () => code(to));
  }
  return out;
}

/**
 * Cada función: su versión anterior, la migración nueva y los cambios exactos.
 * Con `next`, una migración posterior la vuelve a definir y tiene su propia
 * prueba de «la anterior con su cambio» (D83): esta fija el lugar de su
 * versión en la cadena, y la vigente la cuida la prueba de la última.
 */
function sameButChanges(
  name: string,
  previous: string,
  file: string,
  changes: [string, string][],
  next?: string
): void {
  if (next) {
    it(`${name}: la de ${file.slice(0, 14)} va justo después de la de ${previous.slice(0, 14)} y antes de la de ${next.slice(0, 14)} (D83)`, () => {
      const chain = definitions(name);
      const at = chain.indexOf(file);
      expect(at, `${file} no define ${name}`).toBeGreaterThan(0);
      expect(chain.slice(at - 1, at + 2)).toEqual([previous, file, next]);
    });
  } else {
    it(`${name}: la vigente es la de ${file.slice(0, 14)}, y la anterior la de ${previous.slice(0, 14)}`, () => {
      expect(lastTwo(name)).toEqual([previous, file]);
      expect(code(latestFunctionBody(name))).toBe(code(bodyIn(file, name)));
    });
  }
  it(`${name}: es la anterior con su cambio, y nada más`, () => {
    expect(code(bodyIn(file, name))).toBe(apply(bodyIn(previous, name), changes));
  });
}

/** `sameButChanges` cuando `next` la vuelve a definir después (D83). */
function sameButChangesThen(
  next: string,
  name: string,
  previous: string,
  file: string,
  changes: [string, string][]
): void {
  sameButChanges(name, previous, file, changes, next);
}

/**
 * D84 (integración del lote 1): la v8 de finance_pnl, la de «Finanzas e Inicio
 * con una sola regla» (D73), armada sobre la v7 de D69.
 */
const FINANCE_PNL_V8 = "20261029290000_finanzas_una_sola_regla.sql";
/** Lote 4 (p3): la v9, con el aviso de la depreciación sin cerrar (D83: en cadena). */
const FINANCE_PNL_V9 =
  "20261103124000_finanzas_una_proyeccion_y_depreciacion_sin_cerrar.sql";

const MONEY = `'cash_on_hand', 'bank', 'card_receivables', 'unidentified_receipts'`;
const PAYROLL7 = `'payroll_salaries', 'payroll_employer_iess', 'payroll_iece_secap', 'payroll_d13',
                  'payroll_d14', 'payroll_reserve_fund', 'payroll_vacation'`;

describe("D69 · lo comparable compara lo mismo (F-277, F-291, F-292)", () => {
  sameButChanges("acct_reconciliation", "20261027600000_finanzas_revision.sql", D69, [
    [
      "v_pending int; v_drafts int; begin",
      "v_pending int; v_drafts int; v_refunds numeric; v_pay_books numeric; v_pay_all numeric; begin",
    ],
    [
      "select jsonb_build_object( 'books', public.acct_role_balance(v_entity, 'cash_on_hand', v_end),",
      `v_refunds := coalesce((select sum(f.amount) from public.order_refunds f
                           join public.cash_movements cm on cm.id = f.cash_movement_id
                           join public.orders o on o.id = f.order_id
                           join public.branches b on b.id = coalesce(o.branch_id, public.default_branch_id())
                          where b.legal_entity_id = v_entity and cm.created_at >= v_tf and cm.created_at < v_tt), 0)
             + coalesce((select sum(q.amount) from public.reservation_refund_requests q
                           join public.branches b on b.id = q.branch_id
                          where b.legal_entity_id = v_entity and q.status = 'autorizada' and q.method = 'efectivo'
                            and q.decided_at >= v_tf and q.decided_at < v_tt), 0);
       select jsonb_build_object( 'books', public.acct_role_balance(v_entity, 'cash_on_hand', v_end),`,
    ],
    [
      "select coalesce(sum(d.driver_cost), 0) as unpaid",
      `select coalesce(sum(x.amt) filter (where x.of_run), 0), coalesce(sum(x.amt), 0)
         into v_pay_books, v_pay_all
         from (select l.debit - l.credit as amt,
                      e.family = 'payroll' and e.auto_key like 'payroll:%'
                      and exists (select 1 from public.ledger_role_accounts m2
                                   where m2.tenant_id = e.tenant_id and m2.account_id = l.account_id
                                     and m2.role in (${PAYROLL7})) as of_run
                 from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
                where e.status = 'posted' and e.legal_entity_id = v_entity and e.entry_date between v_month and v_end
                  and exists (select 1 from public.ledger_role_accounts m join public.ledger_roles r on r.key = m.role
                               where m.tenant_id = e.tenant_id and m.account_id = l.account_id
                                 and r.family = 'payroll' and r.expected_type = 'expense')) x;
       select coalesce(sum(d.driver_cost), 0) as unpaid`,
    ],
    [
      `'books', public.acct_role_movement(v_entity, 'cash_on_hand', v_month, v_end)
             + public.acct_role_movement(v_entity, 'bank', v_month, v_end)
             + public.acct_role_movement(v_entity, 'card_receivables', v_month, v_end)
             + public.acct_role_movement(v_entity, 'unidentified_receipts', v_month, v_end),`,
      `'books', (select coalesce(sum(l.debit - l.credit), 0)
                  from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
                 where e.status = 'posted' and e.legal_entity_id = v_entity and e.family = 'sales'
                   and e.entry_date between v_month and v_end
                   and exists (select 1 from public.ledger_role_accounts m
                                where m.tenant_id = e.tenant_id and m.account_id = l.account_id
                                  and m.role in (${MONEY}))),
       'refund_movements', v_refunds,`,
    ],
    [
      `'books', (select coalesce(sum(public.acct_role_movement(v_entity, r.key, v_month, v_end)), 0)
                  from public.ledger_roles r where r.family = 'payroll' and r.expected_type = 'expense')),`,
      `'books', v_pay_books, 'other_books', v_pay_all - v_pay_books),`,
    ],
  ]);

  // D84 (integración del lote 1): Finanzas (D73, 20261029290000) la vuelve a
  // definir después, sobre esta v7; la vigente la cuida el bloque de D84 de
  // abajo y aquí queda el lugar de la v7 en la cadena.
  sameButChangesThen(
    FINANCE_PNL_V8,
    "finance_pnl",
    "20261027630000_finanzas_decisiones.sql",
    D69,
    [
      [
        `(select coalesce(round(sum(l.book_amount), 2), 0) from public.asset_depreciation_lines l
        where l.tenant_id = public.current_tenant_id() and l.schedule_period = p.m_start) as depreciation,`,
        `(select coalesce(round(sum(l.book_amount), 2), 0) from public.asset_depreciation_lines l
         join public.depreciation_periods dp on dp.id = l.period_id
        where l.tenant_id = public.current_tenant_id() and dp.period = p.m_start) as depreciation,`,
      ],
    ]
  );

  sameButChanges("acct_order_target", "20261027450000_servicio_en_mesa.sql", D69, [
    [
      `if v_o.status = 'cancelada' then
         v_lines := v_lines || jsonb_build_object('key', 'customer_refunds_payable', 'branch_id', v_branch, 'amt', -v_o.total);`,
      `if v_o.status = 'cancelada' then
         v_lines := v_lines || jsonb_build_object('key', 'customer_refunds_payable', 'branch_id', v_branch,
                                                  'amt', -(v_o.total - v_adv));`,
    ],
  ]);

  it("los permisos no cambian: las dos de la API, solo authenticated; la interna, de nadie", () => {
    const sql = migrationText(D69);
    for (const sig of ["acct_reconciliation(jsonb)", "finance_pnl(date, date)"]) {
      expect(sql).toContain(`revoke all on function public.${sig} from public, anon;`);
      expect(sql).toContain(`grant execute on function public.${sig} to authenticated;`);
    }
    expect(sql).toContain(
      "revoke all on function public.acct_order_target(uuid) from public, anon, authenticated;"
    );
    expect(sql).not.toContain("grant execute on function public.acct_order_target");
    expect(count(sql, "security definer")).toBe(3);
    expect(count(sql, "set search_path = public")).toBe(3);
  });
});

describe("D84 · finance_pnl v8: «Salidas y utilidades» (D73) sobre la v7 de D69", () => {
  // Lo de D73, y nada más, sobre la depreciación por periodo de D69: si la
  // migración de Finanzas volviera a partir de la v6, esta prueba falla.
  // D83: el lote 4 (p3, 20261103124000) la vuelve a definir después, sobre
  // esta v8 (depreciation_pending); la vigente la cuida
  // finanzas-una-proyeccion.test.ts y aquí queda el lugar de la v8 en la cadena.
  sameButChangesThen(FINANCE_PNL_V9, "finance_pnl", D69, FINANCE_PNL_V8, [
    [
      "(select coalesce(round(sum(l.book_amount), 2), 0) from public.asset_depreciation_lines l",
      `(select coalesce(round(sum(l.amount), 2), 0)
         from public.employee_terminations t
         join public.employee_termination_lines l on l.termination_id = t.id
        where t.tenant_id = public.current_tenant_id() and t.status in ('approved', 'paid')
          and t.terminated_on between p.m_start and p.m_end
          and l.concept in ('desahucio', 'dismissal_indemnity', 'ineffective_dismissal_indemnity',
                            'disability_indemnity', 'vacation_art74_surcharge'))
      + (select coalesce(round(sum(r.participation_total + r.dignified_total), 2), 0)
           from public.profit_sharing_runs r
          where r.tenant_id = public.current_tenant_id() and r.status in ('approved', 'paid')
            and make_date(r.fiscal_year, 12, 31) between p.m_start and p.m_end) as settlements,
      (select coalesce(round(sum(l.book_amount), 2), 0) from public.asset_depreciation_lines l`,
    ],
    [
      "'payroll', c.payroll, 'depreciation', c.depreciation,",
      "'payroll', c.payroll, 'settlements', c.settlements, 'depreciation', c.depreciation,",
    ],
    [
      "+ c.delivery_cost + c.payroll + c.depreciation, 2),",
      "+ c.delivery_cost + c.payroll + c.settlements + c.depreciation, 2),",
    ],
    [
      "- c.payroll - c.depreciation, 2), 'other_income', c.other_income,",
      "- c.payroll - c.settlements - c.depreciation, 2), 'other_income', c.other_income,",
    ],
    [
      "- c.payroll - c.depreciation + c.other_income, 2)",
      "- c.payroll - c.settlements - c.depreciation + c.other_income, 2)",
    ],
  ]);

  it("los permisos no cambian y el comentario junta D69 y D73", () => {
    const sql = migrationText(FINANCE_PNL_V8);
    expect(sql).toContain(
      "revoke all on function public.finance_pnl(date, date) from public, anon;"
    );
    expect(sql).toContain(
      "grant execute on function public.finance_pnl(date, date) to authenticated;"
    );
    expect(sql).toContain(
      "D69 (F-291): la depreciación va por el periodo de Activos en que se reconoció (period_id), como Contabilidad. D73 (F-283): settlements"
    );
  });
});

const D70 = "20261029278000_libros_siguen_a_la_operacion.sql";
const G16A = "20261013110000_g16a_contabilidad_nucleo.sql";
const G16B = "20261013120000_g16b_asientos_automaticos.sql";
const B11 = "20261027580000_anticipo_devolucion_y_cierre.sql";
/** F-360 (Seguridad transversal): la v9 de acct_generate_core, armada sobre la v8 de D70 (D83). */
const F360 = "20261029330000_limites_con_reauth_y_asientos_sin_sqlerrm.sql";

describe("D70 · los libros siguen a la operación y no se desarman (F-284, F-280, F-290, F-289)", () => {
  sameButChanges("acct_expense_target", G16B, D70, [
    [
      "select * into v_e from public.expenses where id = v_eid;",
      `select * into v_e from public.expenses where id = v_eid;
       if v_e.id is not null and v_e.voided_at is not null then return null; end if;`,
    ],
  ]);

  sameButChanges("acct_source_target", B11, D70, [
    [
      "where e.order_id = public.try_uuid(p_id)) end,",
      `where e.order_id = public.try_uuid(p_id))
       when p_type = 'expense'
       then (select (x.voided_at at time zone 'America/Guayaquil')::date from public.expenses x
              where x.id = public.try_uuid(split_part(p_id, ':', 1))) end,`,
    ],
  ]);

  // D83: F-360 la vuelve a definir después (20261029330000) y su prueba,
  // asientos-sin-sqlerrm.test.ts, cuida la vigente; aquí, el lugar de la v8.
  sameButChangesThen(F360, "acct_generate_core", B11, D70, [
    [
      `from public.ledger_roles r
       where not exists (select 1 from public.ledger_role_accounts m where m.tenant_id = v_tenant and m.role = r.key);`,
      `from public.ledger_roles r
       where r.retired_at is null
         and not exists (select 1 from public.ledger_role_accounts m where m.tenant_id = v_tenant and m.role = r.key);`,
    ],
    [
      "where e.scope = 'restaurante' and e.start_date <=",
      "where e.scope = 'restaurante' and e.voided_at is null and e.start_date <=",
    ],
    [
      `or (sp.source_type = 'cash_movement'
           and not exists (select 1 from public.cash_movements m where m.id = public.try_uuid(sp.source_id))))`,
      `or (sp.source_type = 'cash_movement'
           and not exists (select 1 from public.cash_movements m where m.id = public.try_uuid(sp.source_id)))
       or (sp.source_type = 'expense'
           and exists (select 1 from public.expenses x
                        where x.id = public.try_uuid(split_part(sp.source_id, ':', 1))
                          and x.voided_at is not null)))`,
    ],
  ]);

  sameButChanges("void_expense", "20261027130000_carta_y_gastos_por_permiso.sql", D70, [
    [
      "'message', 'Gasto anulado: ya no cuenta en Finanzas. Queda en «Anulados» con su motivo.');",
      "'message', 'Gasto anulado: ya no cuenta en Finanzas y, si ya estaba en los libros, la próxima generación de borradores lo revierte con la fecha de hoy. Queda en «Anulados» con su motivo.');",
    ],
  ]);

  sameButChanges("acct_save_settings", G16A, D70, [
    [
      "select * into v_s from public.accounting_settings where tenant_id = public.current_tenant_id();",
      `select * into v_s from public.accounting_settings where tenant_id = public.current_tenant_id();
       if nullif(p->>'inventory_method', '') is null then
         v_method := coalesce(v_s.inventory_method, v_method);
       end if;
       if v_s.inventory_method is not null and v_method is distinct from v_s.inventory_method
          and exists (select 1 from public.journal_entries e
                       where e.tenant_id = public.current_tenant_id() and e.status = 'posted') then
         return jsonb_build_object('ok', false, 'error', 'invalid_state',
           'message', 'Ya hay asientos aprobados: el método de inventario no cambia. Si el contador lo necesita, se cambia al empezar un ejercicio con un asiento de ajuste del inventario.');
       end if;`,
    ],
  ]);

  sameButChanges("acct_chart", G16A, D70, [
    [
      "'account_id', m.account_id) order by r.sort_order)",
      "'account_id', m.account_id, 'retired', r.retired_at is not null) order by r.sort_order)",
    ],
    [
      "on m.role = r.key and m.tenant_id = public.current_tenant_id()), '[]'::jsonb));",
      `on m.role = r.key and m.tenant_id = public.current_tenant_id()
       where r.retired_at is null or m.account_id is not null), '[]'::jsonb));`,
    ],
  ]);

  sameButChanges("acct_overview", "20261016110000_anular_gastos_y_compras.sql", D70, [
    [
      "from public.ledger_roles r where not exists (select 1 from public.ledger_role_accounts m",
      "from public.ledger_roles r where r.retired_at is null and not exists (select 1 from public.ledger_role_accounts m",
    ],
  ]);

  it("tips_payable queda retirado con una columna nueva, sin borrar nada", () => {
    const sql = migrationText(D70);
    expect(sql).toContain(
      "alter table public.ledger_roles add column if not exists retired_at timestamptz;"
    );
    expect(sql).toContain(
      "update public.ledger_roles set retired_at = now() where key = 'tips_payable' and retired_at is null;"
    );
    expect(sql).not.toMatch(
      /\bdelete from\b|\bdrop table\b|\bdrop column\b|\btruncate\b public/i
    );
  });

  it("los seis libros tienen su guardián de TRUNCATE, como la nómina", () => {
    const sql = migrationText(D70);
    expect(sql).toContain(
      "array['journal_entries', 'journal_lines', 'journal_source_postings', 'journal_source_accounts', 'journal_counters', 'accounting_periods']"
    );
    expect(sql).toContain(
      "create trigger %I before truncate on public.%I for each statement execute function public.acct_no_truncate()"
    );
    expect(sql).toContain("drop trigger if exists %I on public.%I");
    expect(code(sql)).toContain(
      code(
        `raise exception 'Los libros no se vacían de golpe.' using errcode = 'check_violation';`
      )
    );
  });

  it("los permisos no cambian: las de la API, solo authenticated; las internas, de nadie", () => {
    const sql = migrationText(D70);
    for (const sig of [
      "void_expense(uuid, text)",
      "acct_save_settings(jsonb)",
      "acct_chart()",
      "acct_overview()",
    ]) {
      expect(sql).toContain(`revoke all on function public.${sig} from public, anon;`);
      expect(sql).toContain(`grant execute on function public.${sig} to authenticated;`);
    }
    for (const sig of [
      "acct_expense_target(text)",
      "acct_source_target(text, text)",
      "acct_generate_core(date, date, text, int)",
      "acct_no_truncate()",
    ]) {
      expect(sql).toContain(
        `revoke all on function public.${sig} from public, anon, authenticated;`
      );
      expect(sql).not.toContain(`grant execute on function public.${sig.split("(")[0]}(`);
    }
    expect(count(sql, "security definer")).toBe(8);
    expect(count(sql, "set search_path = public")).toBe(8);
  });
});
