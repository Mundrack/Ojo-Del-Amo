import { describe, expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D97 (docs/09; migración 20261030130000; pregunta 37 del dueño, F-335):
 * `update_payment_settings` v3 es la v2 de D56 (`20261029180000`) con la
 * primera cuenta pidiendo también la reautenticación fuerte y el motivo, y su
 * bitácora con `first` y sin «antes», y nada más. Lo que hace lo prueba
 * `scripts/sql/verificar-reautenticacion-ajustes.sql` §8a; esto cuida que al
 * copiarla no cambiara nada más.
 */
const NAME = "update_payment_settings";
const V2 = "20261029180000_reauth_mfa_y_cuenta_bancaria.sql";
const V3 = "20261030130000_primera_cuenta_con_reauth_y_plazo_minimo_de_facturacion.sql";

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

const OLD_FROM =
  code(`'from', jsonb_build_object('bank', v_old.bank, 'account_type', v_old.account_type,
                                   'holder_name', v_old.holder_name,
                                   'account_last4', right(v_old.account_number, 4)),`);
/** Lo que la v3 suma a la v2, cada uno con lo que había en la v2. */
const CHANGES: ReadonlyArray<readonly [v3: string, v2: string]> = [
  ["v_strong boolean := false; v_had boolean := false;", "v_strong boolean := false;"],
  [
    "for update; v_had := found; if v_had then v_strong :=",
    "for update; if found then v_strong :=",
  ],
  [
    "or v_old.holder_id is distinct from v_holder_id; else v_strong := true; end if;",
    "or v_old.holder_id is distinct from v_holder_id; end if;",
  ],
  [
    code(`'first', not v_had,
        'from', case when v_had then
                  jsonb_build_object('bank', v_old.bank, 'account_type', v_old.account_type,
                                     'holder_name', v_old.holder_name,
                                     'account_last4', right(v_old.account_number, 4)) end,`),
    OLD_FROM,
  ],
  [
    "'holder_id_changed', v_had and v_old.holder_id is distinct from v_holder_id",
    "'holder_id_changed', v_old.holder_id is distinct from v_holder_id",
  ],
];

describe("update_payment_settings v3 (D97: la primera cuenta también)", () => {
  it("la vigente es la de 20261030130000 y va justo después de la v2 de D56", () => {
    const files = migrationFiles.filter((f) =>
      migrationText(f).includes(`create or replace function public.${NAME}(`)
    );
    expect(files.at(-1)).toBe(V3);
    expect(files[files.indexOf(V3) - 1]).toBe(V2);
    expect(code(latestFunctionBody(NAME))).toBe(code(bodyIn(V3, NAME)));
  });

  it("es la v2 con sus cinco cambios, y nada más", () => {
    const v2 = code(bodyIn(V2, NAME));
    let back = code(bodyIn(V3, NAME));
    for (const [now, before] of CHANGES) {
      expect(count(back, now), now).toBe(1);
      expect(count(v2, before), before).toBe(1);
      back = back.replace(now, () => before);
    }
    expect(back).toBe(v2);
  });

  it("sin cuenta guardada, guardar la primera pide el motivo y la reautenticación fuerte", () => {
    const v3 = code(bodyIn(V3, NAME));
    // La regla que la pide es la misma de la v2: sin motivo o sin la
    // reautenticación reciente, reauth_required antes de escribir nada.
    const strong = v3.indexOf("else v_strong := true; end if;");
    const asks = v3.indexOf(
      "if v_reason = '' or not public.recent_strong_auth() then return public.reauth_required();"
    );
    const writes = v3.indexOf("insert into public.payment_settings");
    expect(strong).toBeGreaterThan(0);
    expect(asks).toBeGreaterThan(strong);
    expect(writes).toBeGreaterThan(asks);
  });

  it("la bitácora sigue enmascarada: ni el número entero ni la cédula", () => {
    const v3 = code(bodyIn(V3, NAME));
    const audit = v3.slice(
      v3.indexOf("perform public.log_audit('config.payment_account_changed'"),
      v3.indexOf("return jsonb_build_object('ok', true);")
    );
    expect(audit.length).toBeGreaterThan(0);
    // Ninguna clave se llama así (`->>'account_number'` es leer el dato, no guardarlo).
    expect(audit).not.toMatch(/(?<!->>)'account_number'/);
    expect(audit).not.toMatch(/(?<!->>)'holder_id'/);
    // El número sale solo recortado a sus últimos 4 dígitos.
    expect(count(audit, "account_number")).toBe(count(audit, "right("));
    expect(count(audit, ", 4)")).toBe(count(audit, "right("));
    expect(audit).toContain("'first', not v_had");
  });

  it("los permisos no cambian y el comentario dice D97", () => {
    const sql = migrationText(V3);
    expect(sql).toContain(
      `revoke all on function public.${NAME}(jsonb) from public, anon, authenticated;`
    );
    expect(sql).toContain(
      `grant execute on function public.${NAME}(jsonb) to authenticated;`
    );
    expect(sql).toMatch(
      /comment on function public\.update_payment_settings\(jsonb\) is[\s\S]*D97 \(20261030130000\)/
    );
  });
});
