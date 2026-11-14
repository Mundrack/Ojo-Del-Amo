import { describe, expect, it } from "vitest";
import {
  collectFunctionEvents,
  functionHistory,
} from "../../scripts/sql-vigente-pure.mjs";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * F-244 (parte web) y F-338 (docs/41, revisión E5 del 29-oct). La migración
 * 20261029340000 saca la regla de «cuántas porciones alcanzan» de
 * `menu_portions_available` v2 a una interna, `menu_portions_compute`, que
 * leen el panel (v3, la misma salida) y la web (`menu_sold_out`, solo los ids
 * de lo agotado). Y `get_guided_config` v2 suma el plazo del permiso de
 * salud. Esta prueba no necesita base: lee las migraciones y cuida que la
 * regla quede escrita una sola vez (B12). Lo que hace la base lo prueban
 * `verificar-platos-agotados.sql` §1-§6 y `verificar-pedido-guiado.sql` §7.
 */
const NEW = "20261029340000_web_agotado_y_plazo_del_permiso.sql";
/** La v2 de `menu_portions_available` (F-252), de donde sale la regla. */
const F252 = "20261029100000_agotado_sin_personalizacion.sql";
/** La v1 de `get_guided_config` (6.1). */
const GUIDED_V1 = "20261017010000_pedido_guiado.sql";
/** El tope del mapa (`delivery_zone_for`), el mismo para la carta. */
const RATE_LIMIT =
  "if not public.is_admin() and public.rate_limit_hit('sold_out_ip_min', public.client_ip(), 60, 60) then";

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

/** El trozo de `text` entre `from` (incluido) y `to` (incluido); falla si falta alguno. */
function between(text: string, from: string, to: string): string {
  const start = text.indexOf(from);
  const end = text.indexOf(to, start);
  if (start < 0 || end < 0) throw new Error(`no está «${from}» … «${to}»`);
  return text.slice(start, end + to.length);
}

const events = collectFunctionEvents(
  migrationFiles.map((file) => ({ file, sql: migrationText(file) }))
);

describe("F-244 web: la regla de las porciones, una sola vez (20261029340000)", () => {
  it("menu_portions_compute lleva los CTE de la v2 tal cual; la personalización pasa de variable a CTE", () => {
    const v2 = code(bodyIn(F252, "menu_portions_available"));
    const rule = between(v2, "with dishes as (", "from options o )")
      .replace("with dishes as (", "dishes as (")
      .replace("where v_can_remove", "where (select f.can_remove from flags f)");
    const compute = code(bodyIn(NEW, "menu_portions_compute"));
    expect(compute).toContain(
      "with flags as ( select public.is_module_enabled('module_personalizacion') as can_remove ),"
    );
    expect(compute).toContain(rule);
    expect(compute).toContain("select id, variant_key, combo, portions from counted;");
    // La v2 tomaba la condición de create_order en una variable (F-252).
    expect(v2).toContain(
      "v_can_remove boolean := public.is_module_enabled('module_personalizacion');"
    );
  });

  it("menu_portions_available v3: el mismo control y la misma salida, sin la regla adentro", () => {
    const v2 = code(bodyIn(F252, "menu_portions_available"));
    const v3 = code(bodyIn(NEW, "menu_portions_available"));
    const control = between(
      v2,
      "if not (public.is_admin() or public.has_permission('orders.create')) then",
      "end if;"
    );
    expect(v3).toContain(control);
    expect(v3).toContain(
      between(
        v2,
        "per_option as (",
        "return jsonb_build_object('ok', true, 'portions', v_portions);"
      )
    );
    expect(v3).toContain("from public.menu_portions_compute() p");
    expect(v3).not.toContain("recipe_lines_for");
    // D117 (4-nov, stock por sucursal): la v4 pasa la misma agregación a
    // menu_portions_map(p_branch), una vez por sucursal; la regla sigue
    // afuera, en menu_portions_compute.
    const v4 = code(latestFunctionBody("menu_portions_available"));
    const map = code(latestFunctionBody("menu_portions_map"));
    expect(v4).toContain(control);
    expect(v4).not.toContain("recipe_lines_for");
    expect(v4).toContain("public.menu_portions_map(public.default_branch_id())");
    expect(map).toContain("from public.menu_portions_compute(p_branch) p");
    expect(map).toContain(between(v2, "per_option as (", "'{}'::jsonb)), '{}'::jsonb)"));
  });

  it("menu_sold_out: solo opciones sin combo, con variantes solo las variantes, null no agota y el tope del mapa", () => {
    const body = code(bodyIn(NEW, "menu_sold_out"));
    expect(body).toContain(RATE_LIMIT);
    // D117 (4-nov, stock por sucursal): la v2 conserva el tope y pasa la
    // misma regla a menu_sold_out_ids(p_branch), una vez por sucursal.
    const v2 = code(latestFunctionBody("menu_sold_out"));
    const ids = code(latestFunctionBody("menu_sold_out_ids"));
    expect(v2).toContain(RATE_LIMIT);
    expect(v2).toContain(
      "'sold_out', public.menu_sold_out_ids(public.default_branch_id())"
    );
    expect(ids).toContain(
      "from public.menu_portions_compute(p_branch) p where not p.combo"
    );
    expect(ids).toContain(
      between(body, "d as (", ") x;").replace(" into v_ids", "").slice(0, -1)
    );
    for (const later of [v2, ids]) {
      expect(later).not.toContain("'portions'");
      expect(later).not.toContain("recipe_lines_for");
    }
    expect(code(latestFunctionBody("delivery_zone_for"))).toContain(
      "if not public.is_admin() and public.rate_limit_hit('zone_ip_min', public.client_ip(), 60, 60) then"
    );
    expect(body).toContain("from public.menu_portions_compute() p where not p.combo");
    expect(body).toContain("where d.has_variants = (c.variant_key is not null)");
    expect(body).toContain("having bool_and(coalesce(c.portions, 1) = 0)");
    expect(body).toContain("return jsonb_build_object('ok', true, 'sold_out', v_ids);");
    // Sin cantidades: la web solo sabe qué está agotado.
    expect(body).not.toContain("'portions'");
    expect(body).not.toContain("recipe_lines_for");
  });

  it("get_guided_config v2 = v1 + contact_retention_days, con la expresión de get_public_business_profile (F-338)", () => {
    const v1 = code(bodyIn(GUIDED_V1, "get_guided_config"));
    const v2 = code(bodyIn(NEW, "get_guided_config"));
    const retention =
      ", 'contact_retention_days', coalesce(( select public.try_int(value #>> '{}') from public.app_settings where key = 'contact_retention_days'), 90)";
    const last = "where key = 'reservation_specials_min_people'), 20)";
    expect(v1.split(last)).toHaveLength(2);
    expect(v2).toBe(v1.replace(last, () => `${last}${retention}`));
    expect(code(latestFunctionBody("get_public_business_profile"))).toContain(
      "'contact_days', coalesce((select public.try_int(value #>> '{}') from public.app_settings where key = 'contact_retention_days'), 90)"
    );
  });

  it("permisos: la interna sin la API; menu_sold_out y get_guided_config para la web; el panel igual que antes", () => {
    const sql = migrationText(NEW);
    expect(sql).toContain(
      "revoke all on function public.menu_portions_compute() from public, anon, authenticated;"
    );
    expect(sql).not.toMatch(/grant execute on function public\.menu_portions_compute/);
    expect(sql).toContain("revoke all on function public.menu_sold_out() from public;");
    expect(sql).toContain(
      "grant execute on function public.menu_sold_out() to anon, authenticated;"
    );
    expect(sql).toContain(
      "revoke all on function public.menu_portions_available() from public, anon;"
    );
    expect(sql).toContain(
      "grant execute on function public.menu_portions_available() to authenticated;"
    );
    expect(sql).toContain(
      "grant execute on function public.get_guided_config() to anon, authenticated;"
    );
    for (const name of [
      "menu_portions_compute",
      "menu_portions_available",
      "menu_sold_out",
      "get_guided_config",
    ]) {
      expect(latestFunctionBody(name), name).toMatch(
        /\bsecurity definer\s+set search_path = public\s+as \$/
      );
      const [signature] = functionHistory(events, name);
      expect(signature.definition?.file && signature.definition.file >= NEW, name).toBe(
        true
      );
    }
  });
});
