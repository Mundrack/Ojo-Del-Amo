import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D79 (migración 20261029330000; F-351): ponerle una fecha a
 * `rate_limits_disabled_until` (apagar los límites de intentos del público)
 * pide la reautenticación fuerte. `setting_needs_strong_auth` v3 es la
 * versión anterior con una rama más, y nada más; lo que hace lo prueba
 * `scripts/sql/verificar-reautenticacion-ajustes.sql` §9. Y la suite de
 * verificación ya no pausa los límites con la sesión del dueño: lo hace con
 * service_role (`pauseLimits` de `scripts/verificar-esquema.mjs`).
 */
const NAME = "setting_needs_strong_auth";
const V3 = "20261029330000_limites_con_reauth_y_asientos_sin_sqlerrm.sql";
const BRANCH = `when p_key = 'rate_limits_disabled_until'
      then p_new is not null and jsonb_typeof(p_new) <> 'null'`;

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

/**
 * La migración que definió la función justo antes de `file`. Si otra
 * migración anterior a esta la redefine al integrar, la v3 tiene que rehacerse
 * sobre aquella: la prueba de abajo lo exige.
 */
function previousDefinition(name: string, file: string): string {
  const files = migrationFiles.filter((f) =>
    migrationText(f).includes(`create or replace function public.${name}(`)
  );
  const at = files.indexOf(file);
  if (at < 1) throw new Error(`${file} no redefine ${name}`);
  return files[at - 1];
}

describe("setting_needs_strong_auth v3 (D79, F-351)", () => {
  it("la vigente es la de la migración nueva", () => {
    expect(code(latestFunctionBody(NAME))).toBe(code(bodyIn(V3, NAME)));
  });

  it("es la versión anterior con la rama de los límites de intentos, y nada más", () => {
    const before = code(bodyIn(previousDefinition(NAME, V3), NAME));
    expect(count(before, "else false")).toBe(1);
    expect(count(before, "rate_limits_disabled_until")).toBe(0);
    expect(code(bodyIn(V3, NAME))).toBe(
      before.replace("else false", () => `${code(BRANCH)} else false`)
    );
  });

  it("sigue interna: nadie la ejecuta por la API", () => {
    expect(migrationText(V3)).toContain(
      `revoke all on function public.${NAME}(text, jsonb, jsonb) from public, anon, authenticated;`
    );
  });
});

describe("verify:schema pausa los límites con service_role (D79)", () => {
  const script = readFileSync("scripts/verificar-esquema.mjs", "utf8");
  /** El cuerpo de `function <name>(`, hasta la llave que lo cierra en la columna 0. */
  function functionBody(name: string): string {
    const start = script.indexOf(`function ${name}(`);
    if (start < 0) throw new Error(`no está la función ${name}`);
    return script.slice(start, script.indexOf("\n}\n", start));
  }

  it("la pausa escribe la fila con service_role; reactivar va con null", () => {
    const body = functionBody("pauseLimits");
    expect(body).toContain("mintServiceRole()");
    expect(body).toContain('"app_settings?key=eq.rate_limits_disabled_until"');
    // La única llamada a set_app_setting es la que vuelve a encender los límites.
    expect(count(body, '"set_app_setting"')).toBe(1);
    expect(body).toMatch(
      /"set_app_setting",\s*\{\s*p_key: "rate_limits_disabled_until", p_value: null \}/
    );
  });

  it("una pausa o una reactivación que no se aplicó lo avisa donde pasa", () => {
    // Verificación del frente (3-nov): sin el aviso, una pausa fallida solo se
    // notaba después, cuando las secciones de los límites fallaban.
    const body = functionBody("pauseLimits");
    expect(count(body, "warnLimits(")).toBe(3);
    expect(body).toContain('warnLimits("la reactivación"');
    expect(body).toContain(
      'warnLimits("la pausa", "hace falta SUPABASE_JWT_SECRET y el Supabase local")'
    );
    expect(body).toContain("if (resumed.json?.ok !== true)");
    expect(body).toContain(
      "paused.status === 200 && Array.isArray(paused.json) && paused.json.length === 1;"
    );
    expect(body).toContain('if (!applied) warnLimits("la pausa"');
    expect(functionBody("warnLimits")).toContain("console.warn(");
  });

  it("la sesión del dueño sin la reautenticación fuerte ya no pausa: lo comprueba", () => {
    expect(script).toContain(
      "D79: la sesión del dueño sin la reautenticación fuerte NO apaga los límites de intentos"
    );
    expect(script).toContain(
      'unpaused.json?.ok === false && unpaused.json?.error === "reauth_required"'
    );
  });
});
