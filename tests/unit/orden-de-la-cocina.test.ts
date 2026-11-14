import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { KITCHEN_META, nextKitchen } from "@/components/admin/order-card/order-card-meta";
import { ORDER_FIELDS } from "@/lib/admin-orders-pure";
import { ORDER_TYPES, type OrderStatus } from "@/lib/types";
import {
  collectFunctionEvents,
  functionHistory,
} from "../../scripts/sql-vigente-pure.mjs";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D52 (F-263, 30-oct): el orden de la cocina vive también en la base. La
 * migración 20261030110000 suma `order_kitchen_next`, la tabla del paso
 * siguiente por tipo, y `orders_action_guard` v11 la exige por la API. Esta
 * prueba no necesita base: lee las migraciones y compara la tabla de la base
 * con la de la tarjeta (`nextKitchen`), celda por celda, para que la regla no
 * se duplique en dos versiones distintas. Y D95 (F-267): la revisión de los
 * platos que la tarjeta manda en su precondición. Lo que hace la base lo
 * prueba `scripts/sql/verificar-columnas-protegidas.sql` §8 y §9.
 *
 * D118 (lote 6, 4-nov): la migración 20261104130000 vuelve a definir
 * `orders_action_guard` (la v12 es esta v11 con el bloque de Envíos, y la
 * cuida `envio-por-el-despacho.test.ts`). Con la regla de D83, esta prueba
 * fija el lugar de la v11 en la cadena (entre la v10 y la v12) y que el
 * comentario de D52 siga en el vigente; lo demás no cambia.
 */
const NEW = "20261030110000_orden_de_la_cocina_en_la_base.sql";
/** La v10 del guardián (F-18). */
const BEFORE = "20261028017000_semilla_r37_fuera.sql";
/** La v12 del guardián (D118), que copia la v11. */
const NEXT = "20261104130000_domicilio_con_envios_sale_por_el_despacho.sql";

/** Los seis estados de cocina (las claves de la tarjeta, una por cada `OrderStatus`). */
const STATUSES = Object.keys(KITCHEN_META) as OrderStatus[];

/** El bloque de D52, tal cual está en la v11 (sin sus comentarios). */
const D52_BLOCK = `if new.status is distinct from old.status and old.status <> 'cancelada' then
    v_next := public.order_kitchen_next(old.status, old.order_type);
    if new.status is distinct from v_next then
      if v_next is null then
        raise exception 'Un pedido entregado ya no cambia de estado desde aquí. Si falta entregar algo, usa «Más» → «Volver a la cocina».'
          using errcode = 'P0001';
      end if;
      raise exception 'La cocina va en orden: un pedido % pasa de «%» a «%», no a «%». Para lo demás (cancelar, volver a la cocina, despachar o «No lo retiraron») usa «Más».',
        c_types ->> old.order_type::text, c_labels ->> old.status::text,
        c_labels ->> v_next::text, c_labels ->> new.status::text
        using errcode = 'P0001';
    end if;
  end if;`;

/** Lo único que cambia en `orders_action_guard` (sin contar comentarios), en orden. */
const CHANGES: [before: string, after: string][] = [
  [
    "as $$ begin if current_user <> 'authenticated' then",
    `as $$ declare
  c_labels constant jsonb := '{"nueva": "Nueva", "preparando": "Preparando", "motorizado": "En camino", "retirada": "Lista para retirar", "entregado": "Entregada"}';
  c_types  constant jsonb := '{"restaurante": "en mesa", "para_llevar": "para llevar", "domicilio": "a domicilio", "reserva": "de reserva"}';
  v_next   public.order_status;
begin if current_user <> 'authenticated' then`,
  ],
  [
    "if new.not_picked_up_at is distinct from old.not_picked_up_at then",
    `${D52_BLOCK}
  if new.not_picked_up_at is distinct from old.not_picked_up_at then`,
  ],
];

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

/** El cuerpo de antes con los cambios aplicados (cada «antes» aparece una vez). */
function applied(body: string, changes: [string, string][]): string {
  let out = code(body);
  for (const [before, after] of changes) {
    const snippet = code(before);
    expect(out.split(snippet).length - 1, snippet).toBe(1);
    out = out.replace(snippet, () => code(after));
  }
  return out;
}

/** Las migraciones que definen una función, en orden. */
function definitions(name: string): string[] {
  return migrationFiles.filter((f) =>
    migrationText(f).includes(`create or replace function public.${name}(`)
  );
}

/** La tabla de `order_kitchen_next`: estado → tipo (o «*», cualquiera) → paso siguiente. */
function kitchenTable(): Record<string, Record<string, string>> {
  const literal = /'(\{"nueva"[\s\S]*?\})'::jsonb/.exec(
    latestFunctionBody("order_kitchen_next")
  )?.[1];
  expect(literal, "el literal JSON de order_kitchen_next").toBeTruthy();
  return JSON.parse(literal ?? "{}") as Record<string, Record<string, string>>;
}

const events = collectFunctionEvents(
  migrationFiles.map((file) => ({ file, sql: migrationText(file) }))
);

describe("order_kitchen_next (D52): la tabla de la base es la de la tarjeta", () => {
  it("cada estado y cada tipo dan el mismo paso siguiente que nextKitchen", () => {
    const table = kitchenTable();
    expect(STATUSES).toHaveLength(6);
    for (const status of STATUSES)
      for (const type of ORDER_TYPES) {
        const fromDb = table[status]?.[type] ?? table[status]?.["*"] ?? null;
        expect(fromDb, `${status} · ${type}`).toBe(nextKitchen(status, type));
      }
  });

  it("la tabla solo nombra estados y tipos que existen", () => {
    const table = kitchenTable();
    for (const [status, row] of Object.entries(table)) {
      expect(STATUSES, status).toContain(status);
      for (const [type, next] of Object.entries(row)) {
        expect(["*", ...ORDER_TYPES], `${status} · ${type}`).toContain(type);
        expect(STATUSES, `${status} · ${type} → ${next}`).toContain(next);
      }
    }
  });

  it("es de la migración nueva, con search_path fijo, sin public ni anon y con authenticated (la llama el guardián del PATCH)", () => {
    const [sig, ...others] = functionHistory(events, "order_kitchen_next");
    expect(others).toHaveLength(0);
    expect(sig.definition?.file).toBe(NEW);
    const body = latestFunctionBody("order_kitchen_next");
    expect(body).toContain("set search_path = public");
    expect(body).not.toMatch(/security definer/i);
    const sql = migrationText(NEW);
    expect(sql).toContain(
      "revoke all on function public.order_kitchen_next(public.order_status, public.order_type) from public, anon;"
    );
    expect(sql).toContain(
      "grant execute on function public.order_kitchen_next(public.order_status, public.order_type) to authenticated;"
    );
    // El guardián es SECURITY INVOKER: corre como quien manda el PATCH.
    expect(latestFunctionBody("orders_action_guard")).toContain("security invoker");
  });
});

describe("orders_action_guard v11 (D52): la cocina avanza en orden por la API", () => {
  it("la v11 va entre la v10 de F-18 y la v12 de D118 (D83)", () => {
    const files = definitions("orders_action_guard");
    const at = files.indexOf(NEW);
    expect(files.slice(at - 1, at + 2)).toEqual([BEFORE, NEW, NEXT]);
  });

  it("es la v10 con el bloque declare y el bloque de D52, y nada más", () => {
    expect(code(bodyIn(NEW, "orders_action_guard"))).toBe(
      applied(bodyIn(BEFORE, "orders_action_guard"), CHANGES)
    );
  });

  it("el bloque de D52 va después de «Volver a la cocina» (F-46) y antes de «No retirado»", () => {
    const body = code(latestFunctionBody("orders_action_guard"));
    const reopen = body.indexOf(
      "if new.status = 'preparando' and old.status in ('entregado', 'retirada', 'motorizado') then"
    );
    const d52 = body.indexOf(code(D52_BLOCK));
    const notPicked = body.indexOf(
      "if new.not_picked_up_at is distinct from old.not_picked_up_at then"
    );
    expect(reopen).toBeGreaterThan(0);
    expect(d52).toBeGreaterThan(reopen);
    expect(notPicked).toBeGreaterThan(d52);
  });

  it("las reglas de la v10 siguen con 42501 y las dos nuevas son P0001", () => {
    const count = (sql: string, errcode: string) =>
      sql.split(`using errcode = '${errcode}'`).length - 1;
    const before = bodyIn(BEFORE, "orders_action_guard");
    const after = bodyIn(NEW, "orders_action_guard");
    expect(count(after, "42501")).toBe(count(before, "42501"));
    expect(count(before, "P0001")).toBe(0);
    expect(count(after, "P0001")).toBe(2);
  });

  it("mismos permisos y el mismo disparador (no se vuelve a crear)", () => {
    const sql = migrationText(NEW);
    expect(sql).toContain(
      "revoke all on function public.orders_action_guard() from public, anon, authenticated;"
    );
    expect(sql).not.toMatch(/create\s+trigger\s+trg_orders_action_guard/i);
    // D83: el comentario vigente es el de la v12 (D118) y sigue diciendo el de D52.
    const [guard] = functionHistory(events, "orders_action_guard");
    const comment = guard.extras.findLast((e) => e.kind === "comment");
    expect(comment?.file).toBe(NEXT);
    expect(comment?.text).toContain("D52 (F-263, 30-oct)");
    expect(sql).toContain("comment on function public.orders_action_guard() is");
  });
});

/**
 * D95 (F-267): la revisión de los platos. La misma migración suma
 * `orders.items_revision` y el disparador que la sube; la tarjeta la manda en
 * la precondición. Lo que hace la base lo prueba la §9 de la suite.
 */
describe("orders.items_revision (D95): la revisión de los platos", () => {
  it("la columna nace en 0, no negativa y sin reescribir lo que ya existe", () => {
    expect(migrationText(NEW)).toMatch(
      /alter table public\.orders\s+add column if not exists items_revision integer not null default 0\s+check \(items_revision >= 0\);/
    );
  });

  it("la sube un disparador interno, SECURITY DEFINER y con search_path fijo", () => {
    const sql = migrationText(NEW);
    const body = latestFunctionBody("orders_items_revision_bump");
    expect(body).toMatch(
      /returns trigger\s+language plpgsql\s+security definer\s+set search_path = public/
    );
    expect(sql).toContain(
      "revoke all on function public.orders_items_revision_bump() from public, anon, authenticated;"
    );
    // Lo que es solo dinero de la línea no la sube; una línea que cambia de
    // pedido sube los dos.
    expect(code(body)).toContain(
      "c_money constant text[] := array['prepaid', 'unit_price', 'subtotal'];"
    );
    expect(code(body)).toContain(
      "if tg_op = 'UPDATE' and old.order_id is distinct from new.order_id then"
    );
  });

  it("corre al insertar o cambiar una línea y al insertar un ajuste, nunca al borrar", () => {
    const sql = migrationText(NEW);
    const triggers = [...sql.matchAll(/create trigger (\w+)\s+([^;]+);/g)].map((m) => ({
      name: m[1],
      def: code(m[2]),
    }));
    expect(triggers.map((t) => t.name)).toEqual([
      "trg_order_items_revision",
      "trg_order_adjustments_revision",
    ]);
    expect(triggers[0].def).toBe(
      "after insert or update on public.order_items for each row execute function public.orders_items_revision_bump()"
    );
    expect(triggers[1].def).toBe(
      "after insert on public.order_adjustments for each row execute function public.orders_items_revision_bump()"
    );
    for (const t of triggers) {
      expect(t.def, t.name).not.toMatch(/delete/i);
      expect(sql, t.name).toContain(`drop trigger if exists ${t.name} on public.`);
    }
  });

  it("el panel la lee con la orden y la manda en la precondición de la cocina", () => {
    expect(ORDER_FIELDS).toContain("items_revision");
    const service = readFileSync("lib/services/order-admin.ts", "utf8");
    expect(service).toMatch(
      /\.eq\("id", orderId\)\s+\.eq\("status", from\)\s+\.eq\("items_revision", seenRevision\)/
    );
    expect(readFileSync("lib/order-flow/use-order-card.ts", "utf8")).toMatch(
      /updateOrderStatus\(\s*order\.id,\s*order\.status,\s*to,\s*order\.items_revision\s*\)/
    );
  });
});
