import { describe, expect, it } from "vitest";
import { expiredContactOr } from "@/lib/retention-pure";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D63 y D64 (F-273, F-274, F-245; migración 20261029240000): el contacto
 * vencido lo retira una sola regla (`anonymize_expired_contact`), cerrados o
 * no, y la tarea diaria `contact-retention-daily` la corre cada día; la
 * cédula de «Cobrar» reusa la factura mientras se conserva por ley y, si esa
 * identificación no facturó aquí, la cuenta del cliente (respuesta del dueño
 * del 30-oct). Lo que hacen lo prueban `scripts/sql/verificar-pedidos-vencidos.sql`
 * §7 y §8 y `verificar-datos-por-cedula.sql` §3 y §5; esto cuida que cada
 * función nueva sea la anterior con su cambio, y nada más.
 */
const MIGRATION = "20261029240000_conservacion_diaria_del_contacto.sql";
const RETENTION_V14 = "20261027590000_anticipo_revision.sql";
const LOOKUP_V1 = "20261028019000_datos_de_factura_por_cedula.sql";
const CATALOG_V11 = "20261027580000_anticipo_devolucion_y_cierre.sql";

/** La función de una migración: de su `create or replace` a donde cierra su cuerpo. */
function functionIn(file: string, name: string): string {
  const sql = migrationText(file);
  const start = sql.lastIndexOf(`create or replace function public.${name}(`);
  if (start < 0) throw new Error(`${file} no define ${name}`);
  const tag = /\bas (\$[a-z]*\$)/.exec(sql.slice(start))?.[1];
  if (!tag) throw new Error(`${name} no tiene cuerpo en ${file}`);
  const open = sql.indexOf(`as ${tag}`, start) + `as ${tag}`.length;
  return sql.slice(start, sql.indexOf(tag, open) + tag.length);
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

/** La migración anterior a la nueva que define la función. */
function previousDefinition(name: string): string | undefined {
  return migrationFiles
    .filter((f) => f < MIGRATION)
    .filter((f) =>
      migrationText(f).includes(`create or replace function public.${name}(`)
    )
    .at(-1);
}

// El paso a de la v14 (solo los cerrados) y su bloque b–c, que se mueve.
const OLD_SELECT = code(`select coalesce(array_agg(id), '{}'::uuid[]) into v_ids
      from public.orders
     where anonymized_at is null
       and status in ('entregado', 'cancelada')
       and created_at < now() - make_interval(days => p_contact_days);`);
const MOVED_FROM =
  "insert into public.receipt_cleanup_queue (path, reason) select public.receipt_path(payment_receipt_url)";
const MOVED_TO = "datos de contacto retirados a los %s días', p_source, p_contact_days);";
const OLD_LINES = code(`update public.order_items set notes = null
     where order_id = any(v_ids) and notes is not null;`);
const NEW_LINES = code(`update public.order_items set notes = null, allergens = '{}'
   where order_id = any(v_ids) and (notes is not null or allergens <> '{}');`);
// Lo que la regla de los abandonados todavía anula sola (cancel_expired_unpaid
// y el paso 0) espera esa anulación: esa regla no toca lo anonimizado.
const WAITS_FOR_CANCEL = code(`not (o.payment_status = 'pendiente'
                       and ((o.status = 'nueva' and o.payment_receipt_url is null
                             and o.reservation_account_id is null)
                            or (o.status in ('preparando', 'motorizado', 'retirada')
                                and public.order_advance_applied(o.id) = 0)))`);
const NEW_SELECT = code(`select coalesce(array_agg(o.id), '{}'::uuid[]) into v_ids
    from public.orders o
   where o.anonymized_at is null
     and o.created_at < now() - make_interval(days => p_contact_days)
     and (o.status in ('entregado', 'cancelada')
          or (public.order_sale_at(o) < now() - make_interval(days => p_contact_days)
              and ${WAITS_FOR_CANCEL}));`);
const CALL =
  code(`v_contact   := public.anonymize_expired_contact(p_contact_days, p_source);
    v_contact_n := coalesce((v_contact->>'contact_anonymized')::int, 0);
    v_receipts  := coalesce((v_contact->>'receipts_queued')::int, 0);`);

/** El bloque a–c de la v14, del select del paso a hasta el evento «anonimizado». */
function blockAtoC(v14: string): { start: number; end: number } {
  const start = v14.indexOf(OLD_SELECT);
  const end = v14.indexOf(MOVED_TO, start) + MOVED_TO.length;
  return { start, end };
}

describe("anonymize_expired_contact (D63): la regla única del contacto vencido", () => {
  const v14 = code(functionIn(RETENTION_V14, "run_scheduled_retention"));
  const fresh = code(functionIn(MIGRATION, "anonymize_expired_contact"));

  it("toma el bloque b–c de la v14 tal cual, salvo las alergias de las líneas (F-248/F-272)", () => {
    const moved = v14.slice(
      v14.indexOf(MOVED_FROM),
      v14.indexOf(MOVED_TO, v14.indexOf(MOVED_FROM)) + MOVED_TO.length
    );
    expect(count(moved, OLD_LINES)).toBe(1);
    expect(fresh).toContain(moved.replace(OLD_LINES, () => NEW_LINES));
  });

  it("el paso a alcanza a los abiertos; la reserva abierta cuenta también desde su fecha", () => {
    expect(fresh).toContain(NEW_SELECT);
    expect(fresh).not.toContain(OLD_SELECT);
    // La fecha de la venta es la de order_sale_at: la de la reserva, o la del pedido.
    expect(code(latestFunctionBody("order_sale_at"))).toContain(
      "case when o.order_type = 'reserva' and o.reservation_at is not null then o.reservation_at else o.created_at end"
    );
  });

  it("lo que espera es justo lo que la regla de los abandonados anula sola, sin tocar lo anonimizado", () => {
    // cancel_expired_unpaid: nuevo sin cobrar, sin comprobante, fuera de una reserva.
    expect(code(latestFunctionBody("cancel_expired_unpaid"))).toContain(
      "where status = 'nueva' and payment_status = 'pendiente' and anonymized_at is null and payment_receipt_url is null and reservation_account_id is null"
    );
    // El paso 0 de run_scheduled_retention: en la cocina sin cobrar ni anticipo.
    expect(code(latestFunctionBody("run_scheduled_retention"))).toContain(
      "where anonymized_at is null and status in ('preparando', 'motorizado', 'retirada') and payment_status = 'pendiente' and public.order_advance_applied(id) = 0"
    );
    expect(fresh).toContain(WAITS_FOR_CANCEL);
  });

  it("valida el plazo antes de usarlo y devuelve sus dos cuentas", () => {
    expect(fresh).toContain(
      "if p_contact_days is null or p_contact_days < c_min_days then raise exception"
    );
    expect(fresh).toContain("c_min_days constant int := 30;");
    expect(fresh.indexOf("raise exception")).toBeLessThan(fresh.indexOf(NEW_SELECT));
    expect(fresh).toContain(
      "return jsonb_build_object('contact_anonymized', coalesce(array_length(v_ids, 1), 0), 'receipts_queued', v_receipts);"
    );
  });

  it("Datos personales cuenta con la misma fecha de venta (lib/retention-pure)", () => {
    const cutoff = "2026-08-01T05:00:00.000Z";
    expect(expiredContactOr(cutoff)).toBe(
      `status.in.(entregado,cancelada),order_type.neq.reserva,reservation_at.lt."${cutoff}"`
    );
  });
});

describe("run_scheduled_retention v15 (D63)", () => {
  it("la anterior es la v14", () => {
    expect(previousDefinition("run_scheduled_retention")).toBe(RETENTION_V14);
  });

  it("es la v14 con el bloque a–c reemplazado por la llamada, y nada más", () => {
    const v14 = code(functionIn(RETENTION_V14, "run_scheduled_retention"));
    const { start, end } = blockAtoC(v14);
    expect(start).toBeGreaterThan(0);
    expect(count(v14, "coalesce(array_length(v_ids, 1), 0)")).toBe(2);
    const declare = (text: string) =>
      text
        .replace("v_uid uuid := auth.uid(); ", "")
        .replace("v_ids uuid[]; ", "")
        .replace(
          "v_receipts int := 0; ",
          "v_receipts int := 0; v_contact jsonb; v_contact_n int := 0; "
        );
    const expected = declare(v14.slice(0, start) + CALL + v14.slice(end)).replaceAll(
      "coalesce(array_length(v_ids, 1), 0)",
      "v_contact_n"
    );
    expect(code(functionIn(MIGRATION, "run_scheduled_retention"))).toBe(expected);
  });

  it("la vigente sigue usando la regla única", () => {
    const current = code(latestFunctionBody("run_scheduled_retention"));
    expect(current).toContain(
      "public.anonymize_expired_contact(p_contact_days, p_source)"
    );
    expect(current).not.toContain(
      "and status in ('entregado', 'cancelada') and created_at <"
    );
  });
});

describe("billing_buyer_lookup v2 (D64; el dueño, 30-oct)", () => {
  // La v1 anunciaba sus datos y terminaba aquí; la v2 busca antes la cuenta y
  // la bitácora dice de dónde salieron.
  const V1_TAIL = code(`perform public.log_audit('sri.billing_lookup', 'order',
    case when v_order.id is not null then v_order.id::text end,
    jsonb_build_object(
      'found', v_order.id is not null,
      'kind', case when char_length(v_id) = c_cedula_digits then 'cedula' else 'ruc' end,
      'id_masked', repeat('*', char_length(v_id) - c_visible) || right(v_id, c_visible)));

  if v_order.id is null then
    return jsonb_build_object('ok', true, 'found', false);
  end if;
  return jsonb_build_object('ok', true, 'found', true,
    'name', v_order.billing_name,
    'email', v_order.billing_email,
    'address', v_order.billing_address);`);
  const V2_TAIL = code(`if v_order.id is null then
    select p.* into v_account
      from public.profiles p
     where p.cedula = v_id
       and p.role = 'cliente'
       and nullif(btrim(p.full_name), '') is not null
     order by p.updated_at desc, p.id
     limit 1;
  end if;

  perform public.log_audit('sri.billing_lookup',
    case when v_account.id is not null then 'profile' else 'order' end,
    coalesce(v_order.id::text, v_account.id::text),
    jsonb_strip_nulls(jsonb_build_object(
      'found', v_order.id is not null or v_account.id is not null,
      'source', case when v_order.id is not null then 'invoice'
                     when v_account.id is not null then 'account' end,
      'kind', case when char_length(v_id) = c_cedula_digits then 'cedula' else 'ruc' end,
      'id_masked', repeat('*', char_length(v_id) - c_visible) || right(v_id, c_visible))));

  if v_order.id is not null then
    return jsonb_build_object('ok', true, 'found', true,
      'name', v_order.billing_name,
      'email', v_order.billing_email,
      'address', v_order.billing_address);
  end if;
  if v_account.id is not null then
    return jsonb_build_object('ok', true, 'found', true,
      'name', btrim(v_account.full_name),
      'email', v_account.email,
      'address', null);
  end if;
  return jsonb_build_object('ok', true, 'found', false);`);

  it("la anterior es la v1", () => {
    expect(previousDefinition("billing_buyer_lookup")).toBe(LOOKUP_V1);
  });

  it("es la v1 con el plazo de facturación en lugar de lo anonimizado y la cuenta, y nada más", () => {
    const v1 = code(functionIn(LOOKUP_V1, "billing_buyer_lookup"));
    const anchors = [
      [
        "c_visible constant int := 3;",
        "c_visible constant int := 3; c_default_years constant int := 7;",
      ],
      [
        "v_order public.orders%rowtype;",
        "v_order public.orders%rowtype; v_years int := coalesce((select public.try_int(value #>> '{}') from public.app_settings where key = 'billing_retention_years'), c_default_years); v_account public.profiles%rowtype;",
      ],
      [
        "and o.anonymized_at is null",
        "and o.created_at >= now() - make_interval(years => v_years)",
      ],
      [V1_TAIL, V2_TAIL],
    ] as const;
    let expected = v1;
    for (const [from, to] of anchors) {
      expect(count(v1, from), from).toBe(1);
      expected = expected.replace(from, () => to);
    }
    expect(code(functionIn(MIGRATION, "billing_buyer_lookup"))).toBe(expected);
  });

  it("la vigente reusa la factura por el plazo de facturación, no por el contacto", () => {
    const current = code(latestFunctionBody("billing_buyer_lookup"));
    expect(current).toContain(
      "and o.created_at >= now() - make_interval(years => v_years)"
    );
    expect(current).not.toContain("anonymized_at");
    expect(current).not.toContain("contact_retention_days");
  });

  it("busca la cuenta por un índice parcial de la cédula", () => {
    expect(migrationText(MIGRATION)).toContain(
      "create index if not exists profiles_cedula_lookup_idx\n  on public.profiles (cedula)\n  where cedula is not null;"
    );
  });
});

describe("la tarea diaria contact-retention-daily (D64)", () => {
  const sql = migrationText(MIGRATION);

  it("automation_catalog v12 es la v11 con su fila, después de retention-monthly", () => {
    expect(previousDefinition("automation_catalog")).toBe(CATALOG_V11);
    const v11 = code(functionIn(CATALOG_V11, "automation_catalog"));
    const after = "'legal', false, 'monthly', 20),";
    expect(count(v11, after)).toBe(1);
    const row = code(`('contact-retention-daily', 'Contacto de los pedidos vencido',
     'Cada día retira el teléfono, la dirección, las notas y las alergias de los pedidos que cumplieron el plazo de contacto (Configuración → Datos), estén cerrados o no, y avisa de los pedidos cobrados de días pasados que nadie marcó «Entregado». La exige la LOPDP.',
     'legal', false, 'daily', 25),`);
    expect(code(functionIn(MIGRATION, "automation_catalog"))).toBe(
      v11.replace(after, () => `${after} ${row}`)
    );
  });

  it("se programa una sola vez a las 08:15 UTC (03:15 de Quito) y llama a la tarea", () => {
    const unschedule = sql.indexOf(
      "perform cron.unschedule(jobid) from cron.job where jobname = 'contact-retention-daily';"
    );
    const schedule = sql.indexOf(
      "perform cron.schedule('contact-retention-daily', '15 8 * * *',\n    $job$select public.contact_retention_daily()$job$);"
    );
    expect(unschedule).toBeGreaterThan(0);
    expect(schedule).toBeGreaterThan(unschedule);
  });

  it("la tarea lee el plazo de Configuración, avisa una vez al día y corre la misma regla", () => {
    const daily = code(functionIn(MIGRATION, "contact_retention_daily"));
    expect(daily).toContain("where key = 'contact_retention_days'), c_default_days);");
    expect(daily).toContain("c_notice_gap constant interval := interval '20 hours';");
    expect(daily).toContain(
      "public.order_sale_at(o) at time zone c_tz)::date < (now() at time zone c_tz)::date"
    );
    expect(daily).toContain(
      "v_contact := public.anonymize_expired_contact(v_days, 'cron');"
    );
    // El aviso va antes de la limpieza: un fallo de esta no lo tapa.
    expect(
      daily.indexOf("insert into public.automation_notices (tenant_id, jobname, message)")
    ).toBeLessThan(daily.indexOf("public.anonymize_expired_contact("));
  });

  it("las internas sin EXECUTE para la API; solo la cédula sigue para authenticated", () => {
    for (const signature of [
      "anonymize_expired_contact(int, text)",
      "run_scheduled_retention(text, int, int)",
      "contact_retention_daily()",
      "automation_catalog()",
    ]) {
      expect(sql, signature).toContain(
        `revoke all on function public.${signature} from public, anon, authenticated;`
      );
    }
    expect(sql).toContain(
      "revoke all on function public.billing_buyer_lookup(text) from public, anon;"
    );
    expect(sql.match(/^grant /gm)).toEqual(["grant "]);
    expect(sql).toContain(
      "grant execute on function public.billing_buyer_lookup(text) to authenticated;"
    );
    for (const name of ["anonymize_expired_contact", "contact_retention_daily"]) {
      expect(functionIn(MIGRATION, name)).toMatch(
        /security definer\s+set search_path = public/
      );
    }
  });
});
