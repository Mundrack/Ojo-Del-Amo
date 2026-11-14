import { describe, expect, it } from "vitest";
import { AUDIT_ACTIONS } from "@/lib/audit-actions-pure";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * Frente «Gastos, Inventario y Activos» (lote 2a; docs/09 D89 a D92): cada
 * función se volvió a crear desde su versión vigente con su cambio, y nada
 * más, y sus permisos y comentarios siguen al día (F-363). Lo que hacen lo
 * prueban `scripts/sql/verificar-gastos-y-compras.sql`,
 * `verificar-inventario.sql` §4, `verificar-permisos-carta-gastos.sql` §5,
 * `verificar-bitacora-por-area.sql` §7 y §8 y `verificar-activos.sql`; esto
 * cuida que al copiar la versión anterior no cambiara nada más.
 */
const A = "20261030040000_gastos_inventario_reglas.sql";

/** El cuerpo de una función en una migración dada (hasta su primer `revoke`, como `latestFunctionBody`). */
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

/** La versión anterior con los reemplazos (cada uno una sola vez), en código normalizado. */
function apply(previous: string, changes: [string, string][]): string {
  let out = code(previous);
  for (const [from, to] of changes) {
    expect(count(out, code(from)), from).toBe(1);
    out = out.replace(code(from), () => code(to));
  }
  return out;
}

/**
 * D117 (4-nov, stock por sucursal; regla de D83): estas funciones se vuelven
 * a definir después, sobre las versiones de aquí, y la prueba de D117
 * (stock-por-sucursal-sql.test.ts) fija la vigente. Para ellas, aquí queda su
 * lugar en la cadena: justo antes de la siguiente.
 */
const NEXT: Record<string, string> = {
  register_purchase: "20261104120000_stock_por_sucursal_saldos_y_consumos.sql",
  adjust_stock: "20261104120000_stock_por_sucursal_saldos_y_consumos.sql",
  inventory_valuation: "20261104125000_stock_por_sucursal_lecturas_y_libros.sql",
};

/**
 * Cada función: su versión anterior, la migración nueva y los cambios exactos.
 * La nueva es la vigente (la última que la define) y la anterior va justo
 * antes en la cadena; o, si NEXT la nombra, la sigue esa migración.
 */
function sameButChanges(
  name: string,
  previous: string,
  file: string,
  changes: [string, string][]
): void {
  it(`${name}: la de ${file.slice(0, 14)} sigue a la de ${previous.slice(0, 14)} y es la vigente o la anterior a NEXT`, () => {
    const chain = definitions(name);
    const at = chain.indexOf(file);
    expect(chain[at - 1]).toBe(previous);
    if (NEXT[name]) {
      expect(chain[at + 1]).toBe(NEXT[name]);
    } else {
      expect(chain.slice(-2)).toEqual([previous, file]);
      expect(code(latestFunctionBody(name))).toBe(code(bodyIn(file, name)));
    }
  });
  it(`${name}: es la anterior con su cambio, y nada más`, () => {
    expect(code(bodyIn(file, name))).toBe(apply(bodyIn(previous, name), changes));
  });
}

describe("D89 · la fecha, la unidad y la huella de una compra (F-317, F-318, F-323)", () => {
  sameButChanges(
    "register_purchase",
    "20261027130000_carta_y_gastos_por_permiso.sql",
    A,
    [
      ["declare v_name text;", "declare c_back_days constant int := 7; v_name text;"],
      [
        "v_move jsonb;",
        "v_move jsonb; v_today date; v_day date; v_floor date; v_item_unit text; v_item_name text;",
      ],
      [
        "v_apply := coalesce(p_apply_stock, false) and v_scope = 'restaurante';",
        `v_today := (now() at time zone 'America/Guayaquil')::date;
       v_day   := (v_at at time zone 'America/Guayaquil')::date;
       v_floor := least(date_trunc('month', v_today)::date, v_today - c_back_days);
       if (v_day > v_today or v_day < v_floor)
          and not (session_user <> 'authenticator'
                   and coalesce(current_setting('ojo.purchase_backfill', true), '') = 'on') then
         return jsonb_build_object('ok', false, 'error', 'invalid_date',
           'message', format('La fecha de la compra va del %s a hoy (%s): nunca futura y, hacia atrás, dentro del mes en curso o de los últimos %s días. Una compra más antigua se registra con el contador, como un ajuste.',
                             to_char(v_floor, 'DD/MM/YYYY'), to_char(v_today, 'DD/MM/YYYY'), c_back_days));
       end if;
       v_apply := coalesce(p_apply_stock, false) and v_scope = 'restaurante';`,
      ],
      [
        "end if; update public.inventory_items set archived_at = null where id = v_inv and archived_at is not null;",
        `end if;
       end if;
       if v_inv is not null then
         select i.unit, i.name into v_item_unit, v_item_name from public.inventory_items i where i.id = v_inv;
         if found and v_item_unit is distinct from v_unit then
           return jsonb_build_object('ok', false, 'error', 'invalid_unit',
             'message', format('«%s» se lleva en %s: la compra va en esa unidad (hoy no hay conversiones).',
                               left(v_item_name, 60), v_item_unit));
         end if;
       end if;
       if v_apply then
         update public.inventory_items set archived_at = null where id = v_inv and archived_at is not null;`,
      ],
      [
        "return jsonb_build_object('ok', true, 'purchase_id', v_pid,",
        `perform public.log_audit('purchases.registered', 'purchases', v_pid::text,
         jsonb_build_object('name', v_name, 'quantity', v_qty, 'unit', v_unit, 'unit_price', v_price,
                            'total', round(v_qty * v_price, 2), 'purchased_at', v_at, 'scope', v_scope,
                            'stock_applied', v_apply));
       return jsonb_build_object('ok', true, 'purchase_id', v_pid,`,
      ],
    ]
  );
});

describe("D90 · lo que baja el stock lleva motivo y un insumo se archiva en cero (F-326, F-327, F-323)", () => {
  sameButChanges("adjust_stock", "20261013180000_h34_movimientos_de_inventario.sql", A, [
    [
      "c_max_reason constant int := 300;",
      "c_max_reason constant int := 300; c_min_reason constant int := 3;",
    ],
    ["v_cur numeric;", "v_cur numeric; v_archived timestamptz;"],
    [
      "if v_kind = 'merma' and char_length(v_reason) < 3 then",
      "if v_kind = 'merma' and char_length(v_reason) < c_min_reason then",
    ],
    [
      "select quantity into v_cur from public.inventory_items where id = v_id;",
      "select quantity, archived_at into v_cur, v_archived from public.inventory_items where id = v_id;",
    ],
    [
      "v_delta := case when v_kind = 'merma' then -v_qty else round(v_qty - v_cur, 3) end;",
      `if v_archived is not null then
         return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese insumo está archivado: restáuralo antes de ajustarlo.');
       end if;
       v_delta := case when v_kind = 'merma' then -v_qty else round(v_qty - v_cur, 3) end;
       if v_kind = 'ajuste' and v_delta < 0 and char_length(v_reason) < c_min_reason then
         return jsonb_build_object('ok', false, 'error', 'invalid_input',
           'message', 'Bajar la cantidad lleva su motivo (de 3 a 300 caracteres): qué pasó con lo que falta.');
       end if;`,
    ],
  ]);

  sameButChanges("set_recipe", "20261027240000_recetas_por_variante_y_combo.sql", A, [
    [
      "declare v_n int;",
      "declare c_audit_names constant int := 15; c_audit_name_len constant int := 40; v_n int;",
    ],
    [
      "'message', 'Un ingrediente de la receta ya no existe en el inventario.'); end if;",
      `'message', 'Un ingrediente de la receta ya no existe en el inventario.');
       end if;
       select i.name into v_bad
         from jsonb_array_elements(p_rows) r
         join public.inventory_items i on i.id = (r->>'inventory_item_id')::uuid
        where i.archived_at is not null
        order by i.name
        limit 1;
       if v_bad is not null then
         return jsonb_build_object('ok', false, 'error', 'invalid_input',
           'message', format('«%s» está archivado: restáuralo en Inventario → Archivados o quítalo de la receta.', left(v_bad, 60)));
       end if;`,
    ],
    [
      "get diagnostics v_n = row_count; return jsonb_build_object('ok', true, 'rows', v_n);",
      `get diagnostics v_n = row_count;
       perform public.log_audit('inventory_items.recipe_saved', 'menu_items', p_menu_item_id::text,
         jsonb_build_object('name', v_menu.name, 'rows', v_n,
           'ingredients', (select coalesce(jsonb_agg(x.n order by x.n), '[]'::jsonb)
                             from (select distinct left(i.name, c_audit_name_len) as n
                                     from jsonb_array_elements(p_rows) r
                                     join public.inventory_items i on i.id = (r->>'inventory_item_id')::uuid
                                    order by 1
                                    limit c_audit_names) x)));
       return jsonb_build_object('ok', true, 'rows', v_n);`,
    ],
  ]);

  sameButChanges(
    "inventory_item_archive_guard",
    "20261016100000_archivar_platos_e_insumos.sql",
    A,
    [
      [
        "new.archived_at := now(); return new;",
        `if coalesce(new.quantity, 0) <> 0 then
         raise exception 'Este insumo todavía tiene % %: déjalo en 0 con un ajuste o una merma antes de archivarlo.',
           trim_scale(new.quantity), new.unit using errcode = 'P0001';
       end if;
       new.archived_at := now();
       return new;`,
      ],
    ]
  );

  sameButChanges(
    "inventory_valuation",
    "20261027120000_finanzas_e_inventario_por_permiso.sql",
    A,
    [
      [
        "'total', (select coalesce(round(sum(i.quantity * i.avg_cost), 2), 0) from public.inventory_items i),",
        "'total', (select coalesce(round(sum(i.quantity * i.avg_cost), 2), 0) from public.inventory_items i where i.archived_at is null),",
      ],
      [
        "'items', (select count(*) from public.inventory_items),",
        "'items', (select count(*) from public.inventory_items i where i.archived_at is null),",
      ],
      [
        "'without_cost', (select count(*) from public.inventory_items i where i.quantity > 0 and i.avg_cost = 0),",
        "'without_cost', (select count(*) from public.inventory_items i where i.quantity > 0 and i.avg_cost = 0 and i.archived_at is null),",
      ],
      [
        "from public.inventory_items i));",
        "from public.inventory_items i where i.archived_at is null));",
      ],
    ]
  );

  it("menu_items_target_guard: el objetivo lo cambia el dueño o inventory.manage, y es solo de disparador", () => {
    const sql = migrationText(A);
    const body = code(bodyIn(A, "menu_items_target_guard"));
    expect(body).toContain(
      "if session_user <> 'authenticator' and nullif(current_setting('request.jwt.claims', true), '') is null then return new; end if;"
    );
    expect(body).toContain(
      "and not (public.is_admin() or public.has_tenant_permission('inventory.manage')) then"
    );
    expect(body).toContain("using errcode = '42501';");
    expect(code(sql)).toContain(
      "create trigger menu_items_target_guard before insert or update of target_batch on public.menu_items for each row execute function public.menu_items_target_guard();"
    );
    expect(sql).toContain(
      "revoke all on function public.menu_items_target_guard() from public, anon, authenticated;"
    );
    expect(sql).not.toMatch(/grant execute on function public\.menu_items_target_guard/);
  });

  it("las acciones nuevas de la bitácora tienen su texto (AUDIT_ACTIONS)", () => {
    for (const action of ["purchases.registered", "inventory_items.recipe_saved"]) {
      expect(AUDIT_ACTIONS as readonly string[], action).toContain(action);
    }
  });
});

describe("D91 · el último día de un gasto contra los meses que Contabilidad cerró (F-324)", () => {
  sameButChanges("end_expense", "20261029190000_bitacora_hogar_por_registro.sql", A, [
    [
      "v_e public.expenses%rowtype;",
      "v_e public.expenses%rowtype; v_from date; v_closed date;",
    ],
    [
      "update public.expenses set end_date = p_last_day where id = p_id;",
      `if v_e.scope = 'restaurante' then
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
       update public.expenses set end_date = p_last_day where id = p_id;`,
    ],
  ]);

  it("expenses_amount_pos pide más de 0 (F-330 b); con gastos en 0, nace NOT VALID y no los toca", () => {
    const sql = code(migrationText(A));
    expect(sql).toContain(
      "alter table public.expenses drop constraint if exists expenses_amount_pos;"
    );
    expect(sql).toContain(
      "alter table public.expenses add constraint expenses_amount_pos check (amount > 0);"
    );
    expect(sql).toContain(
      "alter table public.expenses add constraint expenses_amount_pos check (amount > 0) not valid;"
    );
  });
});

const B = "20261030045000_bitacora_dinero_stock_permisos.sql";

describe("F-323 · la huella del plato, del alta de un gasto y de los permisos de un rol", () => {
  sameButChanges("save_role", "20261016010000_sri_envio_inmediato.sql", B, [
    [
      "declare v_id uuid := public.try_uuid(p->>'id');",
      "declare c_detail_max constant int := 1800; v_id uuid := public.try_uuid(p->>'id');",
    ],
    ["v_sys text; begin", "v_sys text; v_old text[] := '{}'; v_detail jsonb; begin"],
    [
      "update public.roles set name = v_name where id = v_id; delete from public.role_permissions where role_id = v_id;",
      `update public.roles set name = v_name where id = v_id;
       select coalesce(array_agg(permission_key order by permission_key), '{}') into v_old
         from public.role_permissions where role_id = v_id;
       delete from public.role_permissions where role_id = v_id;`,
    ],
    [
      "perform public.log_audit('staff.role_saved', 'role', v_id::text, jsonb_build_object('permissions', cardinality(v_keys)));",
      `v_detail := jsonb_build_object('name', v_name, 'permissions', cardinality(v_keys),
         'added', to_jsonb(array(select k from unnest(v_keys) k except select o from unnest(v_old) o order by 1)),
         'removed', to_jsonb(array(select o from unnest(v_old) o except select k from unnest(v_keys) k order by 1)));
       if pg_column_size(v_detail) > c_detail_max then
         v_detail := jsonb_build_object('name', v_name, 'permissions', cardinality(v_keys),
           'added_count', jsonb_array_length(v_detail->'added'),
           'removed_count', jsonb_array_length(v_detail->'removed'));
       end if;
       perform public.log_audit('staff.role_saved', 'role', v_id::text, v_detail);`,
    ],
  ]);

  const sql = migrationText(B);
  const direct =
    "if session_user <> 'authenticator' and nullif(current_setting('request.jwt.claims', true), '') is null then return null; end if;";

  it("los dos disparadores escriben la bitácora como definer y saltan las sesiones directas sin claims", () => {
    for (const fn of ["menu_items_audit_changes", "expenses_audit_insert"]) {
      const body = code(bodyIn(B, fn));
      expect(body, fn).toContain(
        "language plpgsql security definer set search_path = public"
      );
      expect(body, fn).toContain(direct);
      // La sesión directa se mira antes de escribir nada.
      expect(body.indexOf(direct), fn).toBeLessThan(
        body.indexOf("insert into public.audit_log")
      );
    }
  });

  it("el del plato corre después de cualquier update (también lo que cambia un before, como archivar)", () => {
    expect(code(sql)).toContain(
      "create trigger menu_items_audit_changes after update on public.menu_items for each row when ("
    );
    expect(sql).not.toMatch(/after update of [^;]*on public\.menu_items/);
    expect(code(sql)).toContain(
      "create trigger expenses_audit_insert after insert on public.expenses for each row execute function public.expenses_audit_insert();"
    );
  });

  it("el plato guarda el antes y el después como texto y, si no caben las variantes, solo los conteos", () => {
    const body = code(bodyIn(B, "menu_items_audit_changes"));
    for (const action of [
      "menu_items.price_changed",
      "menu_items.variants_changed",
      "menu_items.combo_price_changed",
      "menu_items.visibility_changed",
      "inventory_items.target_changed",
    ]) {
      expect(count(body, `'${action}'`), action).toBe(1);
    }
    expect(body).toContain("c_detail_max constant int := 1800;");
    expect(body).toContain("if pg_column_size(v_detail) > c_detail_max then");
    expect(body).toContain("'from_count'");
    expect(code(bodyIn(B, "expenses_audit_insert"))).toContain("'scope', new.scope");
  });

  it("revoke de public, anon y authenticated; solo save_role se otorga, a authenticated; cada una con su comentario", () => {
    for (const fn of ["menu_items_audit_changes()", "expenses_audit_insert()"]) {
      expect(sql, fn).toContain(
        `revoke all on function public.${fn} from public, anon, authenticated;`
      );
      expect(sql, fn).not.toContain(`grant execute on function public.${fn}`);
      expect(sql, fn).toContain(`comment on function public.${fn} is`);
    }
    expect(sql).toContain(
      "revoke all on function public.save_role(jsonb) from public, anon, authenticated;"
    );
    expect(sql).toContain(
      "grant execute on function public.save_role(jsonb) to authenticated;"
    );
    expect(sql).toContain("comment on function public.save_role(jsonb) is");
    expect(sql).not.toMatch(/to anon\b/);
  });

  it("las acciones nuevas están en AUDIT_ACTIONS (y bitacora.test.ts exige su texto)", () => {
    for (const action of [
      "menu_items.price_changed",
      "menu_items.variants_changed",
      "menu_items.combo_price_changed",
      "menu_items.visibility_changed",
      "inventory_items.target_changed",
      "expenses.created",
    ]) {
      expect(AUDIT_ACTIONS as readonly string[], action).toContain(action);
    }
  });
});

const C = "20261030048000_activos_baja_y_tope_vehiculos.sql";

describe("D91 y D92 · la baja desde el primer mes abierto y el tope del avalúo (F-321, F-320)", () => {
  sameButChanges(
    "asset_dispose",
    "20261013140000_g15b_activos_bajas_diferido_reportes.sql",
    C,
    [
      [
        "from public.depreciation_periods where tenant_id = v_t; if v_s.start_period is not null and v_month > v_s.start_period",
        `from public.depreciation_periods where tenant_id = v_t;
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
       if v_s.start_period is not null and v_month > v_s.start_period`,
      ],
    ]
  );

  sameButChanges("asset_schedule", "20261013130000_g15a_activos_fijos.sql", C, [
    ["v_blocked boolean;", "v_over_cap boolean; v_blocked boolean;"],
    [
      `v_blocked := (v_class = 'vehicles' and v_a.vehicle_appraisal is not null
         and v_a.vehicle_appraisal > public.legal_num('dep_vehicle_value_cap', v_a.available_for_use_on))
         or v_a.available_for_use_on < c_deferred_from;`,
      `v_over_cap := coalesce(v_class = 'vehicles' and v_a.vehicle_appraisal is not null
         and v_a.vehicle_appraisal > public.legal_num('dep_vehicle_value_cap', v_a.available_for_use_on), false);
       v_blocked := v_over_cap or v_a.available_for_use_on < c_deferred_from;`,
    ],
    [
      "if v_class = 'vehicles' and v_a.vehicle_appraisal is not null then v_ded := 0.00;",
      "if v_over_cap then v_ded := 0.00;",
    ],
  ]);

  it("asset_dispose sigue de la API y asset_schedule interna; las dos con su comentario", () => {
    const sql = migrationText(C);
    expect(sql).toContain(
      "revoke all on function public.asset_dispose(jsonb) from public, anon, authenticated;"
    );
    expect(sql).toContain(
      "grant execute on function public.asset_dispose(jsonb) to authenticated;"
    );
    expect(sql).toContain(
      "revoke all on function public.asset_schedule(uuid) from public, anon, authenticated;"
    );
    expect(sql).not.toContain("grant execute on function public.asset_schedule");
    expect(sql).toContain("comment on function public.asset_dispose(jsonb) is");
    expect(sql).toContain("comment on function public.asset_schedule(uuid) is");
    expect(sql).not.toMatch(/to anon\b/);
  });
});

describe("permisos y comentarios de la migración A (F-363)", () => {
  const sql = migrationText(A);
  const api = [
    "register_purchase(jsonb, boolean)",
    "adjust_stock(jsonb)",
    "set_recipe(uuid, integer, jsonb)",
    "inventory_valuation()",
    "end_expense(uuid, date)",
  ];
  const triggers = ["inventory_item_archive_guard()", "menu_items_target_guard()"];

  it("revoke de public, anon y authenticated; grant solo a authenticated en las de la API", () => {
    for (const fn of [...api, ...triggers]) {
      expect(sql, fn).toContain(
        `revoke all on function public.${fn} from public, anon, authenticated;`
      );
    }
    for (const fn of api) {
      expect(sql, fn).toContain(
        `grant execute on function public.${fn} to authenticated;`
      );
    }
    for (const fn of triggers) {
      expect(sql, fn).not.toContain(`grant execute on function public.${fn}`);
    }
    expect(sql).not.toMatch(/to anon\b/);
  });

  it("cada función lleva su comentario al día", () => {
    for (const fn of [...api, ...triggers]) {
      expect(sql, fn).toContain(`comment on function public.${fn} is`);
    }
  });
});
