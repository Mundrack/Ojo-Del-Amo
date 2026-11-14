import { describe, expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * F-360 (C6 de docs/00; migración 20261029330000): `acct_generate_core` v9 no
 * pone el texto de Postgres de un error imprevisto en la lista `errors[]` que
 * ve Contabilidad (y el cierre del mes): lleva su código (sqlstate) y un texto
 * propio, y el detalle técnico va al registro del servidor. Un error propio
 * (P0001) sigue llegando tal cual. Es la versión anterior (la v8 de D70,
 * 20261029278000; D83) con esos dos cambios, y nada más: contabilidad no
 * cambia ni un asiento. Lo que hace lo prueba
 * `scripts/sql/verificar-contabilidad.sql` §14.
 */
const NAME = "acct_generate_core";
const V9 = "20261029330000_limites_con_reauth_y_asientos_sin_sqlerrm.sql";
const CONSTANT_BEFORE = "c_max_errors constant int := 50;";
const CONSTANT_AFTER = `c_max_errors constant int := 50;
  c_unexpected constant text := 'No se pudo generar el asiento de este origen (código %s): avisa al desarrollador.';`;
const HANDLER_BEFORE = `exception when others then
        v_nerr := v_nerr + 1;
        if v_nerr <= c_max_errors then
          v_errors := v_errors || jsonb_build_object('source_type', v_src.t, 'source_id', v_src.id, 'message', sqlerrm);
        end if;
      end;`;
const HANDLER_AFTER = `exception when others then
        v_nerr := v_nerr + 1;
        if v_nerr <= c_max_errors then
          if sqlstate <> 'P0001' then
            raise warning 'acct_generate_core: % % falló: % / %', v_src.t, v_src.id, sqlstate, sqlerrm;
          end if;
          v_errors := v_errors || jsonb_build_object('source_type', v_src.t, 'source_id', v_src.id,
            'code', sqlstate,
            'message', case when sqlstate = 'P0001' then sqlerrm else format(c_unexpected, sqlstate) end);
        end if;
      end;`;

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
 * migración anterior a esta la redefine al integrar (contabilidad la toca
 * seguido), la v9 tiene que rehacerse sobre aquella: la prueba de abajo lo
 * exige, para no deshacer un arreglo de los libros sin que nadie lo note.
 */
function previousDefinition(name: string, file: string): string {
  const files = migrationFiles.filter((f) =>
    migrationText(f).includes(`create or replace function public.${name}(`)
  );
  const at = files.indexOf(file);
  if (at < 1) throw new Error(`${file} no redefine ${name}`);
  return files[at - 1];
}

describe("acct_generate_core v9 (F-360, sobre la v8 de D70)", () => {
  // D117 (4-nov, stock por sucursal; regla de D83): la v10 es esta v9 con el
  // costo de ventas por día y entidad, y stock-por-sucursal-sql.test.ts fija
  // la vigente. Aquí queda el lugar de la v9: justo antes de la de D117.
  it("la v9 es la de la migración nueva, justo antes de la v10 de D117", () => {
    expect(
      previousDefinition(NAME, "20261104125000_stock_por_sucursal_lecturas_y_libros.sql")
    ).toBe(V9);
    expect(code(latestFunctionBody(NAME))).toBe(
      code(bodyIn("20261104125000_stock_por_sucursal_lecturas_y_libros.sql", NAME))
    );
  });

  it("es la versión anterior con el texto propio y el código en errors[], y nada más", () => {
    const before = code(bodyIn(previousDefinition(NAME, V9), NAME));
    for (const anchor of [CONSTANT_BEFORE, HANDLER_BEFORE]) {
      expect(count(before, code(anchor)), anchor).toBe(1);
    }
    const expected = before
      .replace(code(CONSTANT_BEFORE), () => code(CONSTANT_AFTER))
      .replace(code(HANDLER_BEFORE), () => code(HANDLER_AFTER));
    expect(code(bodyIn(V9, NAME))).toBe(expected);
  });

  it("el sqlerrm solo sale al registro del servidor o en un error propio (P0001)", () => {
    const v9 = code(bodyIn(V9, NAME));
    expect(count(v9, "sqlerrm")).toBe(2);
    expect(v9).not.toContain("'message', sqlerrm");
    expect(v9).toContain("raise warning 'acct_generate_core: % % falló: % / %'");
    expect(v9).toContain(
      "'message', case when sqlstate = 'P0001' then sqlerrm else format(c_unexpected, sqlstate) end"
    );
  });

  it("sigue interna: nadie la ejecuta por la API", () => {
    expect(migrationText(V9)).toContain(
      `revoke all on function public.${NAME}(date, date, text, int) from public, anon, authenticated;`
    );
  });
});
