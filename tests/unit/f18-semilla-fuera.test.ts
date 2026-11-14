import { describe, expect, it } from "vitest";
import {
  collectFunctionEvents,
  functionHistory,
} from "../../scripts/sql-vigente-pure.mjs";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * F-18 (docs/41): «quitar de la base la exención de la semilla R37 y retirar
 * su sembrador; B5 (demo:operacion) la reemplaza». La migración
 * 20261028017000 copia las versiones vigentes de `orders_action_guard`,
 * `orders_auto_invoice` y `create_order` sin las líneas de la excepción y
 * borra `is_demo_order` y las dos ayudas de las ubicaciones de la semilla.
 * Esta prueba no necesita base: lee las migraciones. Lo que hace la base lo
 * prueba `scripts/sql/verificar-semilla-r37-fuera.sql`.
 */
const F18 = "20261028017000_semilla_r37_fuera.sql";
/** La marca de la semilla R37 y las funciones que solo le servían a ella. */
const SEED = /de300000|is_demo_order|demo_(set|clear)_delivery/;

/**
 * La versión que F-18 reemplaza de cada función y lo único que le quita (el
 * código, sin sus comentarios: esos también se van o cambian de texto).
 */
const REPLACED: Record<string, { file: string; removed: string[] }> = {
  orders_action_guard: {
    file: "20261027620000_anticipo_revision_2.sql",
    removed: [
      `if public.is_admin() and public.is_demo_order(old.client_ref)
         and new.created_at is distinct from old.created_at
         and not public.order_has_invoice(old.id)
         and new.payment_status is distinct from 'reembolsada'
         and (new.status is distinct from 'cancelada' or new.payment_status = 'pendiente') then
        return new;
      end if;`,
    ],
  },
  orders_auto_invoice: {
    file: "20261027360000_facturacion_apagada_en_produccion.sql",
    removed: [
      "c_demo_min    constant uuid := 'de300000-d3a0-4000-8000-000000000000';",
      "c_demo_max    constant uuid := 'de300000-d3a0-4000-8000-ffffffffffff';",
      `if new.client_ref between c_demo_min and c_demo_max
         and public.is_admin()
         and (tg_op = 'INSERT' or new.created_at is distinct from old.created_at) then
        return null;
      end if;`,
    ],
  },
  create_order: {
    file: "20261028010000_comprobante_al_crear.sql",
    removed: ["and not (v_is_owner and public.is_demo_order(v_client_ref))"],
  },
};

const DROPPED = [
  ["is_demo_order", "drop function if exists public.is_demo_order(uuid);"],
  [
    "demo_set_delivery_locations",
    "drop function if exists public.demo_set_delivery_locations(jsonb);",
  ],
  [
    "demo_clear_delivery_locations",
    "drop function if exists public.demo_clear_delivery_locations(uuid[]);",
  ],
] as const;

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

const events = collectFunctionEvents(
  migrationFiles.map((file) => ({ file, sql: migrationText(file) }))
);

describe("F-18: la semilla R37 sale de la base (migración 20261028017000)", () => {
  it("la versión vigente de las tres funciones ya no nombra la marca ni las funciones de la semilla", () => {
    for (const name of Object.keys(REPLACED)) {
      expect(latestFunctionBody(name), name).not.toMatch(SEED);
      expect(bodyIn(F18, name), name).not.toMatch(SEED);
    }
  });

  it("cada cuerpo nuevo es el que reemplaza sin las líneas de la excepción, y nada más", () => {
    for (const [name, { file, removed }] of Object.entries(REPLACED)) {
      // La versión reemplazada es la última que define la función antes de F-18.
      const before = migrationFiles.filter(
        (f) =>
          f < F18 &&
          migrationText(f).includes(`create or replace function public.${name}(`)
      );
      expect(before.at(-1), name).toBe(file);
      let previous = code(bodyIn(file, name));
      for (const lines of removed) {
        const snippet = code(lines);
        expect(previous.split(snippet).length - 1, `${name}: ${snippet}`).toBe(1);
        previous = previous.replace(snippet, " ").replace(/\s+/g, " ");
      }
      expect(code(bodyIn(F18, name)), name).toBe(previous);
    }
  });

  it("borra is_demo_order y las dos ayudas de las ubicaciones, y ninguna migración posterior las vuelve a crear", () => {
    const sql = migrationText(F18);
    for (const [name, statement] of DROPPED) {
      expect(sql, name).toContain(statement);
      const history = functionHistory(events, name);
      expect(history.length, name).toBeGreaterThan(0);
      for (const sig of history) {
        expect(sig.definition, `${sig.key} sigue vigente`).toBeNull();
        expect(sig.dropped?.file, sig.key).toBe(F18);
      }
    }
    // Primero las funciones nuevas, después los borrados: ninguna versión
    // vigente llama a una función que ya no existe.
    const lastCreate = sql.lastIndexOf("create or replace function public.");
    for (const [, statement] of DROPPED)
      expect(sql.indexOf(statement)).toBeGreaterThan(lastCreate);
  });

  it("antes de cambiar nada exige receipt_claim y receipt_in_use (copia la create_order de F-85)", () => {
    const sql = migrationText(F18);
    const claim = sql.indexOf("to_regprocedure('public.receipt_claim(text)') is null");
    expect(claim).toBeGreaterThan(0);
    expect(sql).toContain("to_regprocedure('public.receipt_in_use(text)') is null");
    expect(claim).toBeLessThan(sql.indexOf("create or replace function public."));
  });

  it("los permisos siguen iguales y el comentario de create_order ya no exime a la semilla", () => {
    const sql = migrationText(F18);
    expect(sql).toContain(
      "revoke all on function public.orders_action_guard() from public, anon, authenticated;"
    );
    expect(sql).toContain(
      "revoke all on function public.orders_auto_invoice() from public, anon, authenticated;"
    );
    expect(sql).toContain(
      "revoke all on function public.create_order(jsonb, jsonb) from public;"
    );
    expect(sql).toContain(
      "grant execute on function public.create_order(jsonb, jsonb) to anon, authenticated;"
    );
    const [createOrder] = functionHistory(events, "create_order");
    const comment = createOrder.extras.findLast((e) => e.kind === "comment");
    // F-18 escribió el comentario sin la exención. Desde F-247 (pedido del
    // dueño del 28-oct, docs/41) una migración posterior lo vuelve a escribir
    // con su frase: el vigente ya no está en F-18, pero sigue sin la exención.
    expect(sql).toContain("Desde F-18 no hay excepción para la semilla.';");
    expect(comment?.file && comment.file >= F18).toBe(true);
    expect(comment?.text).toContain("Desde F-18 no hay excepción para la semilla.");
    expect(comment?.text).not.toContain("semilla de demostración del dueño");
  });
});
