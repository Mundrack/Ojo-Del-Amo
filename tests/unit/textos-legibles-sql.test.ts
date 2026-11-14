import { describe, expect, it } from "vitest";
import { latestFunctionBody } from "./migraciones";
import { code, sameButChanges } from "./migraciones-cambios";

/**
 * D110 (lote 4, revisión visual del 3-nov): las funciones que cambian sus
 * textos o lo que anotan son la versión anterior con su cambio, y nada más.
 * Lo que hacen lo prueba `scripts/sql/verificar-textos-legibles.sql`.
 */
const NOISE = "20261103121000_bitacora_sin_ruido_de_automatizaciones.sql";
const TEXTS = "20261103122000_textos_legibles_de_la_base.sql";

describe("La bitácora sin el ruido de las automatizaciones (hallazgo 1)", () => {
  sameButChanges(
    "audit_app_setting",
    "20261030135000_cola_de_comprobantes_por_rpc_y_bitacora_con_valores.sql",
    NOISE,
    [
      [
        "c_masked      constant jsonb := '\"***\"'::jsonb;",
        "c_masked      constant jsonb := '\"***\"'::jsonb;\n  c_machine_keys constant text[] := array['zone_stats_refreshed_at'];",
      ],
      [
        "begin\n  if tg_op = 'INSERT'",
        "begin\n  if new.key = any (c_machine_keys) then\n    return new;\n  end if;\n  if tg_op = 'INSERT'",
      ],
    ]
  );
});

describe("Los textos que escribe la base (hallazgos 60, 61, 62 y 83)", () => {
  sameButChanges(
    "compliance_overview",
    "20261013080000_g14a_calendario_y_declaraciones.sql",
    TEXTS,
    [
      [
        "'domicile_region', le.domicile_region, 'domicile_canton', le.domicile_canton,",
        "'domicile_region', le.domicile_region, 'domicile_canton', le.domicile_canton,\n'current_regions', coalesce((select jsonb_agg(distinct b.labor_region) from public.branches b where b.legal_entity_id = le.id and b.status <> 'closed' and b.labor_region is not null), '[]'::jsonb),",
      ],
      [
        "'kinds', coalesce((select jsonb_agg(",
        "'holiday_cantons', coalesce((select jsonb_agg(distinct jsonb_build_object('region', split_part(v.scope, '-', 2), 'canton', split_part(v.scope, '-', 3))) from public.legal_parameter_versions v where v.key = 'local_holidays' and v.status = 'approved' and v.scope ~ '^EC-[a-z_]+-[a-z_]+$'), '[]'::jsonb),\n'kinds', coalesce((select jsonb_agg(",
      ],
    ]
  );

  sameButChanges(
    "tax_certificate",
    "20261013090000_g14b_rdep_107_y_salarios_en_linea.sql",
    TEXTS,
    [
      [
        "if v_year is null or v_emp is null then return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige la persona y el año.'); end if;",
        "if v_year is null then return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el año.'); end if; if v_emp is null and nullif(p->>'employee_id', '') is not null then return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige la persona.'); end if; if v_emp is null then return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'No tienes una ficha de empleado en este negocio.'); end if;",
      ],
    ]
  );

  sameButChanges(
    "reservations_closeout_daily",
    "20261027590000_anticipo_revision.sql",
    TEXTS,
    [
      [
        "left(format('Hay %s reservas de días pasados sin cerrar o con anticipo sin resolver: márcalas «Entregado», ciérralas como «No llegó» o devuelve el anticipo (Órdenes → Reservas).', v_tenant.n), 300));",
        "left(case when v_tenant.n = 1 then 'Hay 1 reserva de días pasados sin cerrar o con anticipo sin resolver: márcala «Entregado», ciérrala como «No llegó» o devuelve el anticipo (Órdenes → Reservas).' else format('Hay %s reservas de días pasados sin cerrar o con anticipo sin resolver: márcalas «Entregado», ciérralas como «No llegó» o devuelve el anticipo (Órdenes → Reservas).', v_tenant.n) end, 300));",
      ],
    ]
  );

  it("el 107 de quien no tiene ficha no pide «la persona y el año»", () => {
    const body = code(latestFunctionBody("tax_certificate"));
    expect(body).not.toContain("Elige la persona y el año.");
    expect(body).toContain(
      "'error', 'not_found', 'message', 'No tienes una ficha de empleado en este negocio.'"
    );
  });
});
