import { describe, expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * F-272 (migración 20261029140000): `move_reservation_item` v4 es la v3
 * (`20261027450000`) con el bloque del permiso de salud antes de mover el
 * plato y la línea entera que se mueve con sus alergias, y nada más. Lo que
 * hace lo prueba `scripts/sql/verificar-reservas.sql` §14e y §14f; esto cuida
 * que no cambie nada más de una función de 240 líneas.
 */
const V3 = "20261027450000_servicio_en_mesa.sql";
const V4 = "20261029140000_pasar_platos_con_permiso.sql";
const NAME = "move_reservation_item";
const WHOLE_BEFORE =
  "update public.order_items set order_id = v_to.id where id = v_line.id;";
const WHOLE_AFTER =
  "update public.order_items set order_id = v_to.id, allergens = v_line.allergens where id = v_line.id;";
const ANCHOR = "if v_whole then";
const BLOCK = `if cardinality(v_line.allergens) > 0 and v_to.health_consent_at is null then
    if v_from.health_consent_at is not null then
      update public.orders
         set health_consent_at = coalesce(health_consent_at, v_from.health_consent_at),
             allergy_notes = coalesce(allergy_notes, v_from.allergy_notes)
       where id = v_to.id;
    else
      v_line.allergens := '{}';
      insert into public.order_events (order_id, event, actor, note)
      values (v_to.id, 'ajuste', auth.uid(),
              left(format('%s pasó sin sus alergias: ninguna de las dos cuentas tiene el permiso de salud.',
                          v_line.name), 300));
    end if;
  end if;`;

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

describe("move_reservation_item v4 (F-272)", () => {
  it("la vigente es la de la migración nueva, y la anterior es la v3", () => {
    const defining = migrationFiles.filter((f) =>
      migrationText(f).includes(`create or replace function public.${NAME}(`)
    );
    expect(defining.at(-1)).toBe(V4);
    expect(defining.at(-2)).toBe(V3);
    expect(code(latestFunctionBody(NAME))).toBe(code(bodyIn(V4, NAME)));
  });

  it("es la v3 con el bloque del permiso y la línea entera con sus alergias, y nada más", () => {
    const v3 = code(bodyIn(V3, NAME));
    expect(count(v3, code(WHOLE_BEFORE))).toBe(1);
    expect(count(v3, ANCHOR)).toBe(1);
    const expected = v3
      .replace(code(WHOLE_BEFORE), () => code(WHOLE_AFTER))
      .replace(ANCHOR, () => `${code(BLOCK)} ${ANCHOR}`);
    expect(code(bodyIn(V4, NAME))).toBe(expected);
  });

  it("los permisos no cambian: la API la llama con sesión y nadie más", () => {
    const sql = migrationText(V4);
    expect(sql).toContain(
      `revoke all on function public.${NAME}(jsonb) from public, anon;`
    );
    expect(sql).toContain(
      `grant execute on function public.${NAME}(jsonb) to authenticated;`
    );
    expect(sql).toMatch(
      /comment on function public\.move_reservation_item\(jsonb\) is[\s\S]*F-272/
    );
  });
});
