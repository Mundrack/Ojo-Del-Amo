import { describe, expect, it } from "vitest";
import {
  collectFunctionEvents,
  functionHistory,
} from "../../scripts/sql-vigente-pure.mjs";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D118 §1, el otro camino (lote 6, 4-nov; verificación del frente de
 * órdenes): el guardián v12 cerró el PATCH de «Preparando» a «En camino»,
 * pero solo mira los UPDATE. create_order acepta del personal y del dueño
 * el estado inicial, y con Envíos encendido el Encargado de caja creaba por
 * la API un domicilio que nacía en «motorizado» o «entregado», sin viaje.
 * `orders_birth_guard` v2 (migración 20261104136000) es la v1 de D51 con un
 * bloque, y nada más; create_order no cambia (el frente de stock por
 * sucursal la redefine en otra migración). Lo que hace lo prueba
 * `scripts/sql/verificar-envio-por-el-despacho.sql` §5.
 */
const NEW = "20261104136000_domicilio_con_envios_no_nace_en_camino.sql";
/** La v1 (D51, F-265). */
const BEFORE = "20261029110000_columnas_protegidas_de_orders.sql";

/** El bloque de D118, tal cual está en la v2 (sin sus comentarios). */
const D118_BLOCK = `if new.created_by = auth.uid()
     and new.order_type = 'domicilio'
     and new.status in ('motorizado', 'retirada', 'entregado') then
    if (public.get_module_switches() -> 'data' -> 'module_envios') = 'true'::jsonb then
      raise exception 'Con Envíos asistidos encendido, un domicilio nace «Nueva» o «Preparando»: sale a «En camino» con el panel de envío del administrador, que registra el motorizado y el costo.'
        using errcode = 'P0001';
    end if;
  end if;`;

/** El final de la v1, antes del cual va el bloque. */
const END = "return new; end $$;";

/** El cuerpo de una función en una migración dada (hasta su primer `revoke`). */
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

const events = collectFunctionEvents(
  migrationFiles.map((file) => ({ file, sql: migrationText(file) }))
);

describe("orders_birth_guard v2 (D118 §1): con Envíos, un domicilio no nace en camino", () => {
  it("la vigente es la de la migración nueva y la anterior es la v1 de D51", () => {
    const files = migrationFiles.filter((f) =>
      migrationText(f).includes("create or replace function public.orders_birth_guard(")
    );
    expect(files).toEqual([BEFORE, NEW]);
    const [guard, ...others] = functionHistory(events, "orders_birth_guard");
    expect(others).toHaveLength(0);
    expect(guard.definition?.file).toBe(NEW);
    expect(code(latestFunctionBody("orders_birth_guard"))).toBe(
      code(bodyIn(NEW, "orders_birth_guard"))
    );
  });

  it("es la v1 con el bloque de D118 al final, y nada más", () => {
    const before = code(bodyIn(BEFORE, "orders_birth_guard"));
    expect(before.split(END).length - 1).toBe(1);
    expect(code(bodyIn(NEW, "orders_birth_guard"))).toBe(
      before.replace(END, () => `${code(D118_BLOCK)} ${END}`)
    );
  });

  it("mira solo el domicilio que registra la sesión, con el interruptor que authenticated ejecuta", () => {
    const body = code(latestFunctionBody("orders_birth_guard"));
    expect(body).toContain("security invoker set search_path = public");
    expect(body).toContain("if new.created_by = auth.uid()");
    expect(body).not.toContain("is_module_enabled");
  });

  it("los mismos permisos, ningún disparador nuevo y el comentario con D51 y D118", () => {
    const sql = migrationText(NEW);
    expect(sql).toContain(
      "revoke all on function public.orders_birth_guard() from public, anon, authenticated;"
    );
    expect(sql).not.toMatch(/create\s+trigger/i);
    expect(sql).not.toMatch(/function public\.create_order\(/);
    const [guard] = functionHistory(events, "orders_birth_guard");
    const comment = guard.extras.findLast((e) => e.kind === "comment");
    expect(comment?.file).toBe(NEW);
    expect(comment?.text).toContain("D51 (F-265)");
    expect(comment?.text).toContain("D118 §1 (lote 6, 4-nov)");
  });
});
