import { describe, expect, it } from "vitest";
import { migrationFiles, migrationText } from "./migraciones";

/**
 * D56 (migración 20261029180000; F-334 y F-335): `setting_needs_strong_auth`
 * v2 es la v1 (`20261027070000`) con la rama de la exigencia del código, y
 * `update_payment_settings` v2 es la v1 (`20261010190000`) con la cuenta de
 * antes bloqueada, la reautenticación fuerte al cambiarla y su bitácora, y
 * nada más. Lo que hacen lo prueba `scripts/sql/verificar-reautenticacion-ajustes.sql`
 * §7 y §8; esto cuida que al copiarlas no cambiara nada más. Las dos ya no son
 * las vigentes: las siguieron la v3 de D79 y la v3 de D97.
 */
const V2 = "20261029180000_reauth_mfa_y_cuenta_bancaria.sql";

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

describe("setting_needs_strong_auth v2 (D56, F-334)", () => {
  const NAME = "setting_needs_strong_auth";
  const V1 = "20261027070000_reauth_ajustes_sensibles.sql";
  const BRANCH = `when p_key in ('admin_mfa_required', 'staff_mfa_required')
      then p_old is not distinct from 'true'::jsonb
           and p_new is distinct from 'true'::jsonb`;

  // D79 (docs/09; migración 20261029330000): la v3 suma la rama de
  // rate_limits_disabled_until y es la vigente desde entonces (la cuida
  // reauth-limites-de-intentos.test.ts). Antes esta prueba pedía que la
  // vigente fuera la v2; ahora pide que la v2 venga justo después de la v1.
  it("la v2 viene justo después de la v1", () => {
    const files = migrationFiles.filter((f) =>
      migrationText(f).includes(`create or replace function public.${NAME}(`)
    );
    expect(files[files.indexOf(V2) - 1]).toBe(V1);
  });

  it("es la v1 con la rama de la exigencia del código, y nada más", () => {
    const v1 = code(bodyIn(V1, NAME));
    expect(count(v1, "else false")).toBe(1);
    expect(code(bodyIn(V2, NAME))).toBe(
      v1.replace("else false", () => `${code(BRANCH)} else false`)
    );
  });

  it("sigue interna: nadie la ejecuta por la API", () => {
    expect(migrationText(V2)).toContain(
      `revoke all on function public.${NAME}(text, jsonb, jsonb) from public, anon, authenticated;`
    );
  });
});

describe("update_payment_settings v2 (D56, F-335)", () => {
  const NAME = "update_payment_settings";
  const V1 = "20261010190000_h07_configuracion_del_negocio.sql";
  const DECLARE_BEFORE = "declare v_holder_id text;";
  const DECLARE_AFTER = `declare c_reason_min constant int := 3; c_reason_max constant int := 300;
    v_holder_id text;`;
  const SHOW_BEFORE = "v_show boolean;";
  const SHOW_AFTER = `v_show boolean; v_old public.payment_settings%rowtype;
    v_strong boolean := false; v_reason text := '';`;
  const UPSERT = "insert into public.payment_settings (id,";
  const STRONG = `select * into v_old from public.payment_settings where id = 1 for update;
  if found then
    v_strong := v_old.bank is distinct from trim(p->>'bank')
      or v_old.account_type is distinct from trim(p->>'account_type')
      or v_old.account_number is distinct from (p->>'account_number')
      or v_old.holder_name is distinct from trim(p->>'holder_name')
      or v_old.holder_id is distinct from v_holder_id;
  end if;
  if v_strong then
    v_reason := btrim(coalesce(p->>'reason', ''));
    if v_reason = '' or not public.recent_strong_auth() then
      return public.reauth_required();
    end if;
    if char_length(v_reason) not between c_reason_min and c_reason_max then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Escribe el motivo del cambio (de 3 a 300 caracteres).');
    end if;
  end if;`;
  const OK = "return jsonb_build_object('ok', true);";
  const AUDIT = `if v_strong then
    perform public.log_audit('config.payment_account_changed', 'payment_settings', '1',
      jsonb_build_object(
        'reason', v_reason,
        'from', jsonb_build_object('bank', v_old.bank, 'account_type', v_old.account_type,
                                   'holder_name', v_old.holder_name,
                                   'account_last4', right(v_old.account_number, 4)),
        'to', jsonb_build_object('bank', trim(p->>'bank'), 'account_type', trim(p->>'account_type'),
                                 'holder_name', trim(p->>'holder_name'),
                                 'account_last4', right(p->>'account_number', 4)),
        'holder_id_changed', v_old.holder_id is distinct from v_holder_id));
  end if;`;

  // D97 (docs/09; migración 20261030130000): la v3 suma que la primera cuenta
  // también pide la reautenticación fuerte y es la vigente desde entonces (la
  // cuida primera-cuenta-con-reauth.test.ts). Antes esta prueba pedía que la
  // vigente fuera la v2; ahora pide que la v2 venga justo después de la v1,
  // como hizo D79 con setting_needs_strong_auth.
  it("la v2 viene justo después de la v1", () => {
    const files = migrationFiles.filter((f) =>
      migrationText(f).includes(`create or replace function public.${NAME}(`)
    );
    expect(files[files.indexOf(V2) - 1]).toBe(V1);
  });

  it("es la v1 con la cuenta de antes, la reautenticación y su bitácora, y nada más", () => {
    const v1 = code(bodyIn(V1, NAME));
    for (const anchor of [DECLARE_BEFORE, SHOW_BEFORE, UPSERT, OK]) {
      expect(count(v1, code(anchor)), anchor).toBe(1);
    }
    const expected = v1
      .replace(code(DECLARE_BEFORE), () => code(DECLARE_AFTER))
      .replace(code(SHOW_BEFORE), () => code(SHOW_AFTER))
      .replace(code(UPSERT), () => `${code(STRONG)} ${code(UPSERT)}`)
      .replace(code(OK), () => `${code(AUDIT)} ${code(OK)}`);
    expect(code(bodyIn(V2, NAME))).toBe(expected);
  });

  it("la bitácora no guarda el número entero ni la cédula", () => {
    const audit = code(AUDIT);
    // Ninguna clave se llama así (`->>'account_number'` es leer el dato, no guardarlo).
    expect(audit).not.toMatch(/(?<!->>)'account_number'/);
    expect(audit).not.toMatch(/(?<!->>)'holder_id'/);
    // El número sale solo recortado a sus últimos 4 dígitos; la cédula, solo comparada.
    expect(count(audit, "account_number")).toBe(count(audit, "right("));
    expect(count(audit, ", 4)")).toBe(count(audit, "right("));
    expect(audit).toContain(
      "'holder_id_changed', v_old.holder_id is distinct from v_holder_id"
    );
  });

  it("los permisos no cambian: la ejecuta authenticated (por dentro, solo el dueño)", () => {
    const sql = migrationText(V2);
    expect(sql).toContain(
      `revoke all on function public.${NAME}(jsonb) from public, anon, authenticated;`
    );
    expect(sql).toContain(
      `grant execute on function public.${NAME}(jsonb) to authenticated;`
    );
    expect(sql).toMatch(
      /comment on function public\.update_payment_settings\(jsonb\) is[\s\S]*D56/
    );
  });
});
