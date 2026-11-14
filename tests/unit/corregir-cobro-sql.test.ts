import { describe, expect, it } from "vitest";
import {
  collectFunctionEvents,
  functionHistory,
} from "../../scripts/sql-vigente-pure.mjs";
import { AUDIT_ACTIONS } from "@/lib/audit-actions-pure";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D100 (F-256; respuesta del dueño del 30-oct a la pregunta 3: «como diga la
 * ley», fácil y con la seguridad primero): corregir la forma de pago de un
 * cobro, con o sin factura. La migración 20261030150000 vuelve a crear seis
 * funciones con cambios chicos y suma cinco. Esta prueba no necesita base:
 * lee las migraciones y comprueba que cada función nueva es la anterior con
 * sus cambios, y nada más, y los permisos y los CHECK. Lo que hace la base lo
 * prueba `scripts/sql/verificar-corregir-cobro.sql`.
 */
const NEW = "20261030150000_corregir_el_cobro_con_factura.sql";

/** El código sin las líneas que son solo comentario y con los espacios juntos. */
function code(sql: string): string {
  return sql
    .split("\n")
    .filter((line) => !/^\s*--/.test(line))
    .join("\n")
    .replace(/\s+/g, " ")
    .trim();
}

/** Los códigos de error que devuelve un cuerpo (`'error', 'codigo'`). */
function codesIn(sql: string): string[] {
  return [
    ...new Set([...sql.matchAll(/'error',\s*'([a-z_]+)'/g)].map((m) => m[1])),
  ].sort();
}

const events = collectFunctionEvents(
  migrationFiles.map((file) => ({
    file: `supabase/migrations/${file}`,
    sql: migrationText(file),
  }))
);

/** Las dos últimas definiciones de una función: [anterior, vigente]. */
function lastTwo(name: string) {
  const [signature, ...others] = functionHistory(events, name);
  expect(others, name).toHaveLength(0);
  return signature.versions.slice(-2);
}

/**
 * Cada función que la migración vuelve a crear: la migración de su versión
 * anterior y los cambios exactos (la misma lista con que se escribió).
 */
const REDEFINED: Record<string, { before: string; changes: [string, string][] }> = {
  decide_refund: {
    before: "20261029230000_registrada_por_error.sql",
    changes: [
      ["v_removed jsonb; begin", "v_removed jsonb; v_fix jsonb; begin"],
      [
        "v_problem := 'El turno de caja del que iba a salir el efectivo ya cerró: pide la devolución de nuevo desde un turno abierto.';",
        `v_problem := case
        when v_req.kind <> 'payment_fix' then
          'El turno de caja del que iba a salir el efectivo ya cerró: pide la devolución de nuevo desde un turno abierto.'
        when v_req.cash_session_id is not distinct from v_order.cash_session_id then
          'El turno de caja del cobro ya cerró y su efectivo ya se contó: esta corrección va con el contador, como un ajuste en Contabilidad.'
        else 'El turno de caja de quien pidió la corrección ya cerró: pídela de nuevo desde un turno abierto.' end;`,
      ],
      [
        "if v_req.kind = 'revert' then perform set_config('ojo.order_reason', v_req.reason_code, true);",
        `if v_req.kind = 'payment_fix' then
    begin
      v_fix := public.order_payment_fix_apply(v_order, v_req);
    exception when sqlstate 'P0001' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', sqlerrm);
    end;
    update public.refund_requests
       set status = 'autorizada', decided_by = auth.uid(), decided_at = now(), decision_note = v_note
     where id = v_id;
    if v_req.method = 'efectivo' then
      perform public.cash_alert_check(v_req.requested_by, 'voids');
    end if;
    perform public.log_audit('orders.payment_fixed', 'order', v_order.id::text,
      jsonb_build_object('request_id', v_id, 'requested_by', v_req.requested_by, 'reason', v_req.note,
                         'total', v_order.total, 'cash_session_id', v_req.cash_session_id) || v_fix);
    return jsonb_build_object('ok', true, 'approved', true, 'order_id', v_order.id, 'fixed', true) || v_fix;
  end if;
  if v_req.kind = 'revert' then perform set_config('ojo.order_reason', v_req.reason_code, true);`,
      ],
    ],
  },
  log_order_event: {
    before: "20261016020000_cobro_con_comprobante_y_r35.sql",
    changes: [
      [
        `insert into public.order_events (order_id, actor, event, payment_method, total, cash_session_id, note)
      values (new.id, auth.uid(), 'metodo', new.payment_method::text, new.total,
        coalesce(new.cash_session_id, old.cash_session_id),
        left(coalesce(old.payment_method::text, '-') || ' → ' || coalesce(new.payment_method::text, '-'), 300));`,
        `insert into public.order_events (order_id, actor, event, payment_method, total, cash_session_id,
        reason_code, note)
      values (new.id, auth.uid(), 'metodo', new.payment_method::text, new.total,
        coalesce(new.cash_session_id, old.cash_session_id), v_reason,
        left(coalesce(old.payment_method::text, '-') || ' → ' || coalesce(new.payment_method::text, '-')
             || case when v_reason is not null and v_note is not null then ' · ' || v_note else '' end, 300));`,
      ],
    ],
  },
  order_refund_request: {
    before: "20261016060000_quitar_plato_con_devolucion.sql",
    changes: [
      [
        "then jsonb_build_object('name', oi.name, 'quantity', r.quantity) end)",
        "then jsonb_build_object('name', oi.name, 'quantity', r.quantity) end, 'new_method', case when r.kind = 'payment_fix' then r.new_method end)",
      ],
    ],
  },
  cash_voids: {
    before: "20261016060000_quitar_plato_con_devolucion.sql",
    changes: [
      [
        "order by q.decided_at desc limit 1), e.actor) else e.actor end,",
        `order by q.decided_at desc limit 1), e.actor)
              when e.event = 'metodo'
              then coalesce((select q.requested_by from public.refund_requests q
                              where q.order_id = e.order_id and q.kind = 'payment_fix' and q.status = 'autorizada'
                                and q.decided_at = e.at
                              limit 1), e.actor)
              else e.actor end,`,
      ],
    ],
  },
  prepare_invoice: {
    before: "20261027450000_servicio_en_mesa.sql",
    changes: [
      [
        "v_adv numeric; v_pays jsonb; v_single text; v_fix text;",
        "v_pays jsonb; v_single text;",
      ],
      [
        "if exists (select 1 from public.electronic_invoices where order_id = p_order) then",
        "if exists (select 1 from public.electronic_invoices where order_id = p_order and doc_type = '01') then",
      ],
      [
        `v_payment := case v_order.payment_method when 'efectivo' then '01' when 'transferencia' then '20' when 'tarjeta' then coalesce( (select case when op.card_type ilike 'deb%' then '16' when op.card_type ilike 'cred%' then '19' end from public.online_payments op where op.order_id = v_order.id and op.status = 'aprobado' order by op.confirmed_at desc limit 1), v_cfg.card_payment_code) end;`,
        "v_payment := public.sri_payment_code(v_order.id, v_order.payment_method::text, v_cfg.card_payment_code);",
      ],
      [
        // Desde «v_adv := …» hasta el «end if;» del reparto (6.1 B): lo hace sri_invoice_payments.
        `v_adv := public.order_advance_applied(p_order); if v_adv > 0 then select coalesce(jsonb_agg(jsonb_build_object('code', x.code, 'total', x.total) order by x.code), '[]'::jsonb) into v_pays from (select y.code, sum(y.total)::numeric(12,2) as total from (select case p.method when 'efectivo' then '01' when 'transferencia' then '20' else v_cfg.card_payment_code end as code, round(v_adv * p.amount / sum(p.amount) over (), 2) as total from public.reservation_payments p join public.reservation_accounts a on a.reservation_id = p.reservation_id where a.id = v_order.reservation_account_id and p.status = 'verificado' union all select v_payment, v_subtotal + v_taxsum + v_tip - v_adv) y where y.total > 0 group by y.code) x; if jsonb_array_length(v_pays) < 2 then v_single := v_pays->0->>'code'; v_pays := null; else v_fix := coalesce((select e->>'code' from jsonb_array_elements(v_pays) e where e->>'code' = v_payment), v_pays->(jsonb_array_length(v_pays) - 1)->>'code'); v_pays := (select jsonb_agg(case when e.v->>'code' = v_fix then jsonb_set(e.v, '{total}', to_jsonb(round((e.v->>'total')::numeric + (v_subtotal + v_taxsum + v_tip) - (select sum((z->>'total')::numeric) from jsonb_array_elements(v_pays) z), 2))) else e.v end order by e.ord) from jsonb_array_elements(v_pays) with ordinality e(v, ord)); end if; end if;`,
        "select x.payment_code, x.payments into v_single, v_pays from public.sri_invoice_payments(p_order, v_payment, v_subtotal + v_taxsum + v_tip, v_cfg.card_payment_code) x;",
      ],
    ],
  },
  issue_credit_note: {
    before: "20261027430000_nota_sin_solicitud_solo_dueno.sql",
    changes: [
      [
        "v_inv.order_id, v_inv.customer_id, v_inv.legal_entity_id, v_point.id, v_inv.environment, '04',",
        "coalesce(v_inv.order_id, v_inv.replaced_order_id), v_inv.customer_id, v_inv.legal_entity_id, v_point.id, v_inv.environment, '04',",
      ],
    ],
  },
};

/** Las funciones nuevas: su firma y si se ejecutan por la API. */
const CREATED: Record<string, { signature: string; api: boolean }> = {
  request_payment_fix: { signature: "jsonb", api: true },
  order_payment_fix_case: { signature: "public.orders", api: false },
  order_payment_fix_apply: {
    signature: "public.orders, public.refund_requests",
    api: false,
  },
  sri_payment_code: { signature: "uuid, text, text", api: false },
  sri_invoice_payments: { signature: "uuid, text, numeric, text", api: false },
};

describe("D100 · la migración 20261030150000 cambia solo lo que dice", () => {
  for (const [name, { before, changes }] of Object.entries(REDEFINED)) {
    it(`${name}: la vigente es la nueva y la anterior es la de ${before.slice(0, 14)}`, () => {
      const [previous, current] = lastTwo(name);
      expect(current.file).toBe(`supabase/migrations/${NEW}`);
      expect(previous.file).toBe(`supabase/migrations/${before}`);
      expect(code(latestFunctionBody(name))).toBe(code(current.text));
    });

    it(`${name}: es la anterior con sus ${changes.length} cambio(s), y nada más`, () => {
      const [previous, current] = lastTwo(name);
      let expected = code(previous.text);
      for (const [from, to] of changes) {
        const snippet = code(from);
        expect(expected.split(snippet).length - 1, snippet).toBe(1);
        expected = expected.replace(snippet, () => code(to));
      }
      expect(code(current.text)).toBe(expected);
    });
  }

  it("ninguna de las que vuelve a crear suma códigos de error", () => {
    for (const name of Object.keys(REDEFINED)) {
      const [previous, current] = lastTwo(name);
      expect(codesIn(current.text), name).toEqual(codesIn(previous.text));
    }
  });

  it("las nuevas son SECURITY DEFINER con search_path fijo; solo request_payment_fix es de la API", () => {
    const sql = migrationText(NEW);
    for (const [name, { signature, api }] of Object.entries(CREATED)) {
      const [fn, ...others] = functionHistory(events, name);
      expect(others, name).toHaveLength(0);
      expect(
        fn.versions.map((v) => v.file),
        name
      ).toEqual([`supabase/migrations/${NEW}`]);
      expect(sql, name).toContain(
        `revoke all on function public.${name}(${signature}) from public, anon, authenticated;`
      );
      const grant = `grant execute on function public.${name}(${signature}) to authenticated;`;
      if (api) expect(sql, name).toContain(grant);
      else expect(sql, name).not.toContain(grant);
      expect(latestFunctionBody(name), name).toMatch(
        /\bsecurity definer\s+set search_path = public\s+as \$\$/
      );
    }
  });

  it("las que vuelve a crear conservan sus permisos", () => {
    const sql = migrationText(NEW);
    for (const [fn, api] of [
      ["decide_refund(jsonb)", true],
      ["order_refund_request(public.orders)", true],
      ["prepare_invoice(uuid)", true],
      ["issue_credit_note(jsonb)", true],
      ["cash_voids(timestamptz)", false],
      ["log_order_event()", false],
    ] as const) {
      expect(sql, fn).toContain(
        `revoke all on function public.${fn} from public, anon, authenticated;`
      );
      const grant = `grant execute on function public.${fn} to authenticated;`;
      if (api) expect(sql, fn).toContain(grant);
      else expect(sql, fn).not.toContain(grant);
    }
  });

  it("el tipo payment_fix, la forma correcta (solo en él y distinta) y la causa de la nota tienen su CHECK", () => {
    const sql = code(migrationText(NEW));
    expect(sql).toContain(
      "check (kind in ('cancel', 'void', 'revert', 'removal', 'payment_fix'))"
    );
    expect(sql).toContain("add column if not exists new_method text;");
    expect(sql).toContain(
      "check (new_method is null or new_method in ('efectivo', 'tarjeta', 'transferencia'))"
    );
    expect(sql).toContain(
      "check ((kind = 'payment_fix') = (new_method is not null) and (new_method is null or new_method <> method))"
    );
    expect(sql).toContain(
      "check (cause in ('cancelada', 'reembolsada', 'item_removed', 'payment_fix'))"
    );
  });

  it("decide_refund conserva lo de D61 y su comentario nombra las dos decisiones", () => {
    const body = latestFunctionBody("decide_refund");
    expect(body).toContain("la autoriza solo el dueño");
    const [fn] = functionHistory(events, "decide_refund");
    const comment = fn.extras.findLast((e) => e.kind === "comment");
    expect(comment?.file).toBe(`supabase/migrations/${NEW}`);
    expect(comment?.text).toMatch(/D61/);
    expect(comment?.text).toMatch(/D100/);
  });
});

describe("D100 · request_payment_fix y la corrección", () => {
  const body = code(latestFunctionBody("request_payment_fix"));

  it("revisa en orden: el personal y la forma antes de castear; el pedido antes del permiso; la factura en camino y el turno antes de escribir", () => {
    const steps = [
      "if auth.uid() is null then",
      "if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then",
      "if p is null or jsonb_typeof(p) <> 'object' then",
      "v_id := public.try_uuid(p->>'order_id');",
      "if v_id is null or not public.order_in_my_tenant(v_id) then",
      "for update of rs;",
      "select * into v_order from public.orders where id = v_id for update;",
      "and not public.has_permission('payments.refund', v_order.branch_id) then",
      "if v_new is null or v_new not in ('efectivo', 'tarjeta', 'transferencia')",
      "if v_note is null or char_length(v_note) not between c_note_min and c_note_max then",
      "if v_order.status = 'cancelada' or v_order.payment_status <> 'pagada' then",
      "if v_order.online_payment then",
      "if exists (select 1 from public.refund_requests q where q.order_id = v_id and q.status = 'pendiente') then",
      "v_case := public.order_payment_fix_case(v_order);",
      "if v_order.cash_session_id is not null then",
      "insert into public.refund_requests",
      "perform public.log_audit('orders.payment_fix_requested', 'order', v_id::text,",
    ];
    let last = -1;
    for (const step of steps) {
      const at = body.indexOf(code(step));
      expect(at, step).toBeGreaterThan(last);
      last = at;
    }
  });

  it("devuelve solo códigos que el panel ya conoce", () => {
    expect(codesIn(latestFunctionBody("request_payment_fix"))).toEqual([
      "cash_session_required",
      "forbidden",
      "invalid_input",
      "invalid_state",
      "not_found",
    ]);
  });

  it("la corrección bloquea la factura antes de mirar su caso, y en camino al SRI no toca nada", () => {
    const apply = code(latestFunctionBody("order_payment_fix_apply"));
    const lock = apply.indexOf("where order_id = o.id and doc_type = '01' for update;");
    const look = apply.indexOf("v_case := public.order_payment_fix_case(o);");
    const stop = apply.indexOf("if v_case = 'invoice_in_flight' then raise exception");
    const write = apply.indexOf("update public.orders");
    expect(lock).toBeGreaterThan(0);
    expect(look).toBeGreaterThan(lock);
    expect(stop).toBeGreaterThan(look);
    expect(write).toBeGreaterThan(stop);
    // Antes de autorizarse, la misma factura con la misma clave (R18 art. 9).
    expect(apply).toContain(
      "set payment_code = v_code, payments = v_pays, status = 'pendiente', next_attempt_at = now(), claimed_until = null"
    );
    expect(apply).not.toMatch(/update public\.electronic_invoices set access_key/);
    // Autorizada con datos: la vieja sin pedido y la nueva por prepare_invoice.
    expect(apply).toContain(
      "update public.electronic_invoices set order_id = null, replaced_order_id = o.id where id = v_inv.id;"
    );
    expect(apply).toContain("v_new := public.prepare_invoice(o.id);");
    // A consumidor final, solo una solicitud bloqueada con la regla del SRI.
    expect(apply).toContain("'payment_fix', 'bloqueada'");
    expect(apply).toContain("Res. NAC-DGERCGC25-00000014, art. 3");
  });

  it("sus dos acciones de la bitácora tienen su lugar en la lista", () => {
    expect(AUDIT_ACTIONS as readonly string[]).toContain("orders.payment_fix_requested");
    expect(AUDIT_ACTIONS as readonly string[]).toContain("orders.payment_fixed");
  });
});
