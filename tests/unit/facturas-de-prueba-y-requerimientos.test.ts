import { describe, expect, it } from "vitest";
import {
  collectFunctionEvents,
  functionHistory,
  splitStatements,
} from "../../scripts/sql-vigente-pure.mjs";
import { parseSubjects, subjectsToText } from "@/lib/customers-pure";
import es from "@/messages/es.json";
import en from "@/messages/en.json";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D101 (F-372): las facturas del ambiente de pruebas se guardan lo que el
 * contacto de un pedido y la limpieza diaria las borra; F-371: un
 * requerimiento de autoridad encuentra al comprador del local por la cédula o
 * el RUC de su factura. Lee la migración 20261030155000 (cada función es la
 * anterior con sus cambios, y nada más) y prueba la lectura de los titulares.
 * Lo que hace la base lo prueban `verificar-sri.sql` §4 y
 * `verificar-requerimientos-identificacion.sql`.
 */
const NEW = "20261030155000_facturas_de_prueba_y_requerimientos_por_identificacion.sql";
const G06 = "20261013170000_g06_clientes_y_requerimientos.sql";
const H27 = "20261012210000_h27_sri_ride_y_produccion.sql";

function code(sql: string): string {
  return sql
    .split("\n")
    .filter((line) => !/^\s*--/.test(line))
    .join("\n")
    .replace(/\s+/g, " ")
    .trim();
}

const events = collectFunctionEvents(
  migrationFiles.map((file) => ({ file, sql: migrationText(file) }))
);

/** La versión anterior y la vigente de una función de una sola firma. */
function lastTwo(name: string) {
  const [signature, ...others] = functionHistory(events, name);
  expect(others, name).toHaveLength(0);
  return signature.versions.slice(-2);
}

const REDEFINED: Record<string, { before: string; changes: [string, string][] }> = {
  invoices_expired: {
    before: H27,
    changes: [
      [
        "where environment = 2 and keep_until is not null",
        "where keep_until is not null",
      ],
    ],
  },
  purge_invoice: {
    before: H27,
    changes: [
      ["declare v_count int; begin", "declare v_count int; v_env int; begin"],
      [
        "where id = p_invoice and environment = 2 and keep_until <= (now() at time zone 'America/Guayaquil')::date;",
        "where id = p_invoice and keep_until is not null and keep_until <= (now() at time zone 'America/Guayaquil')::date returning environment into v_env;",
      ],
      [
        "p_invoice::text, '{}'::jsonb);",
        "p_invoice::text, jsonb_build_object('environment', v_env));",
      ],
    ],
  },
  authority_subjects_error: {
    before: G06,
    changes: [
      [
        "'Escribe al menos un titular (correo, cédula, teléfono o cuenta).'",
        "'Escribe al menos un titular (correo, cédula, RUC, teléfono o cuenta).'",
      ],
      [
        "if k not in ('email', 'cedula', 'phone', 'account') or char_length(v) not between 3 and 120 then return 'Cada titular lleva su clase (correo, cédula, teléfono o cuenta) y su valor.';",
        "if k not in ('email', 'cedula', 'ruc', 'phone', 'account') or char_length(v) not between 3 and 120 then return 'Cada titular lleva su clase (correo, cédula, RUC, teléfono o cuenta) y su valor.';",
      ],
      [
        "then return 'Una cédula no tiene 10 dígitos.'; end if;",
        "then return 'Una cédula no tiene 10 dígitos.'; end if; if k = 'ruc' and regexp_replace(v, '[^0-9]', '', 'g') !~ '^[0-9]{13}$' then return 'Un RUC no tiene 13 dígitos.'; end if;",
      ],
    ],
  },
  authority_request_export: {
    before: G06,
    changes: [
      ["v_phone text;", "v_phone text; v_ident text;"],
      [
        "v_pr := null; v_phone := null;",
        "v_pr := null; v_phone := null; v_ident := null;",
      ],
      [
        "when 'cedula' then select pr.id into v_pr from public.profiles pr where pr.cedula = public.digits_only(v_s->>'value') limit 1;",
        "when 'cedula' then v_ident := public.digits_only(v_s->>'value'); select pr.id into v_pr from public.profiles pr where pr.cedula = v_ident limit 1; when 'ruc' then v_ident := public.digits_only(v_s->>'value');",
      ],
      [
        "if v_pr is null and v_phone is null then",
        "if v_pr is null and v_phone is null and v_ident is null then",
      ],
      [
        "v_data := public.authority_subject_data(v_pr, v_phone, v_req.period_from, v_req.period_to);",
        "v_data := public.authority_subject_data(v_pr, v_phone, v_ident, v_req.period_from, v_req.period_to); if v_pr is null and v_phone is null and coalesce((v_data->>'orders_count')::int, 0) = 0 and coalesce((v_data->>'invoices_count')::int, 0) = 0 then v_out := v_out || jsonb_build_object('subject', v_s, 'found', false); continue; end if;",
      ],
    ],
  },
};

describe("D101 y F-371 · la migración 20261030155000 cambia solo lo que dice", () => {
  for (const [name, { before, changes }] of Object.entries(REDEFINED)) {
    it(`${name}: la vigente es la nueva, la anterior la de ${before.slice(0, 14)}, con sus cambios y nada más`, () => {
      const [previous, current] = lastTwo(name);
      expect(previous.file).toBe(before);
      expect(current.file).toBe(NEW);
      expect(code(latestFunctionBody(name))).toBe(code(current.text));
      let expected = code(previous.text);
      for (const [from, to] of changes) {
        const snippet = code(from);
        expect(expected.split(snippet).length - 1, snippet).toBe(1);
        expected = expected.replace(snippet, () => code(to));
      }
      expect(code(current.text)).toBe(expected);
    });
  }

  it("authority_subject_data: la firma vieja se borra y la nueva busca también por la identificación", () => {
    const signatures = functionHistory(events, "authority_subject_data");
    const old = signatures.find((s) => s.key.includes("uuid, text, date, date"));
    const now = signatures.find((s) => s.key.includes("uuid, text, text, date, date"));
    expect(old?.definition).toBeNull();
    expect(old?.dropped?.file).toBe(NEW);
    expect(now?.definition?.file).toBe(NEW);
    const body = code(now?.definition?.text ?? "");
    expect(body).toContain(
      "or (p_identification is not null and public.digits_only(o.billing_id) = p_identification))"
    );
    expect(body).toContain("where i.tenant_id = public.current_tenant_id()");
    expect(body).toContain("or i.replaced_order_id in (select o.id from o)");
    expect(body).toContain("'invoices_count', (select count(*) from inv)");
  });

  it("las de pruebas nacen con su plazo y las que ya existen lo toman, sin borrar nada en la migración", () => {
    const sql = code(migrationText(NEW));
    expect(sql).toContain(
      "if new.environment = 1 and new.keep_until is null then new.keep_until := public.invoice_test_keep_until(new.issue_date);"
    );
    expect(sql).toContain(
      "create trigger trg_electronic_invoices_test_keep before insert on public.electronic_invoices"
    );
    expect(sql).toContain(
      "update public.electronic_invoices set keep_until = public.invoice_test_keep_until(issue_date) where environment = 1 and keep_until is null;"
    );
    // Ninguna sentencia de la migración borra filas (la purga es de la limpieza diaria).
    const statements = splitStatements(migrationText(NEW)).map((st) =>
      code(st.text).toLowerCase()
    );
    expect(
      statements.filter((st) => st.startsWith("delete") || st.startsWith("truncate"))
    ).toEqual([]);
    // El plazo es el del contacto de un pedido (Configuración → Datos).
    expect(code(latestFunctionBody("invoice_test_keep_until"))).toContain(
      "where key = 'contact_retention_days'"
    );
  });

  it("los permisos: todo interno salvo la exportación; la limpieza, solo service_role", () => {
    const sql = migrationText(NEW);
    for (const fn of [
      "invoice_test_keep_until(date)",
      "electronic_invoices_test_keep()",
      "invoices_expired(int)",
      "purge_invoice(uuid)",
      "authority_subject_data(uuid, text, text, date, date)",
      "authority_subjects_error(jsonb)",
      "authority_request_export(jsonb)",
    ])
      expect(sql, fn).toContain(
        `revoke all on function public.${fn} from public, anon, authenticated;`
      );
    expect(sql).toContain(
      "grant execute on function public.invoices_expired(int) to service_role;"
    );
    expect(sql).toContain(
      "grant execute on function public.purge_invoice(uuid) to service_role;"
    );
    expect(sql).toContain(
      "grant execute on function public.authority_request_export(jsonb) to authenticated;"
    );
    expect(sql).not.toContain("grant execute on function public.authority_subject_data");
    expect(sql).not.toContain("grant execute on function public.invoice_test_keep_until");
  });
});

describe("F-371 · los titulares en el formulario", () => {
  it("lee el RUC con prefijo y el de 13 dígitos que termina en 001; uno de 12 no", () => {
    const { subjects, invalid } = parseSubjects(
      [
        "ruc: 9912345678001",
        "9912345678001",
        "ruc: 991234567800",
        "9912345678",
        "+5939912345678",
      ].join("\n")
    );
    expect(subjects).toEqual([
      { kind: "ruc", value: "9912345678001" },
      { kind: "ruc", value: "9912345678001" },
      { kind: "cedula", value: "9912345678" },
      { kind: "phone", value: "5939912345678" },
    ]);
    expect(invalid).toEqual(["ruc: 991234567800"]);
  });

  it("vuelve al formulario con su prefijo y se lee igual", () => {
    const text = subjectsToText([{ kind: "ruc", value: "9912345678001" }]);
    expect(text).toBe("ruc: 9912345678001");
    expect(parseSubjects(text).subjects).toEqual([
      { kind: "ruc", value: "9912345678001" },
    ]);
  });

  it("la ayuda del formulario nombra el RUC en español y en inglés", () => {
    expect(es.admin.management.customers.form.subjects_hint).toContain("RUC");
    expect(en.admin.management.customers.form.subjects_hint).toContain("RUC");
  });
});
