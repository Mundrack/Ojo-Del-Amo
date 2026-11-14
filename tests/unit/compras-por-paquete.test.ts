import { describe, expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";
import {
  purchaseUnitFor,
  purchaseUnitOptions,
  purchaseUnitPayload,
  stockQuantityFor,
} from "@/lib/purchase-rules-pure";
import { UNITS } from "@/lib/purchase-catalog";

/**
 * D128 (5-nov, la dueña): el queso se usa en lonjas y se compra en paquetes;
 * el té helado, en cucharadas y fundas. Migración 20261105120000: lo prueba
 * verificar-gastos-y-compras.sql §5 contra la base; aquí, lo que «Nueva
 * compra» anticipa y que cada función copiada es la anterior con sus
 * bloques, y nada más (D83).
 */
const FILE = "20261105120000_compras_por_paquete.sql";

/** El cuerpo de una función en una migración, hasta el cierre de su cuerpo ($tag$;). */
function bodyIn(file: string, name: string): string {
  const sql = migrationText(file);
  const start = sql.lastIndexOf(`create or replace function public.${name}(`);
  if (start < 0) throw new Error(`${file} no define ${name}`);
  const tag = /\nas (\$[a-z]*\$)\n/.exec(sql.slice(start));
  if (!tag) throw new Error(`${name}: sin cuerpo en ${file}`);
  const close = sql.indexOf(`${tag[1]};`, start + tag.index + tag[0].length);
  return sql.slice(start, close + tag[1].length + 1);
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

const COPIED: Record<string, { before: string; changes: [string, string][] }> = {
  register_purchase: {
    before: "20261104120000_stock_por_sucursal_saldos_y_consumos.sql",
    changes: [
      [
        `  v_item_unit text;
  v_item_name text;
`,
        `  v_item_unit text;
  v_item_name text;
  -- D128: la unidad de compra del insumo (el paquete) y cuánto trae, y el
  -- factor con que esta compra entra al stock (1 si va en la unidad del insumo).
  v_item_pu   text;
  v_item_pf   numeric;
  v_factor    numeric := 1;
`,
      ],
      [
        `  -- D89 (F-318): ligada a un insumo (elegido o hallado por su nombre, sume
  -- o no al stock), la compra va en la unidad del insumo: hoy no hay
  -- conversiones, y 3 «unidad» no son 3 kg.
  if v_inv is not null then
    select i.unit, i.name into v_item_unit, v_item_name from public.inventory_items i where i.id = v_inv;
    if found and v_item_unit is distinct from v_unit then
      return jsonb_build_object('ok', false, 'error', 'invalid_unit',
        'message', format('«%s» se lleva en %s: la compra va en esa unidad (hoy no hay conversiones).',
                          left(v_item_name, 60), v_item_unit));
    end if;
  end if;`,
        `  -- D89 (F-318): ligada a un insumo (elegido o hallado por su nombre, sume
  -- o no al stock), la compra va en la unidad del insumo: 3 «unidad» no son
  -- 3 kg. D128 (5-nov): o en su unidad de compra (el paquete), que entra al
  -- stock por su factor (2 paquetes de 12 lonjas son 24 lonjas).
  if v_inv is not null then
    select i.unit, i.name, i.purchase_unit, i.purchase_factor
      into v_item_unit, v_item_name, v_item_pu, v_item_pf
      from public.inventory_items i where i.id = v_inv;
    if found and v_item_pu is not null and v_unit = v_item_pu then
      v_factor := v_item_pf;
    elsif found and v_item_unit is distinct from v_unit then
      return jsonb_build_object('ok', false, 'error', 'invalid_unit',
        'message', case when v_item_pu is null
          then format('«%s» se lleva en %s: la compra va en esa unidad.', left(v_item_name, 60), v_item_unit)
          else format('«%s» se compra en %s (%s %s cada uno) o en %s.', left(v_item_name, 60), v_item_pu,
                      trim_scale(v_item_pf), v_item_unit, v_item_unit) end);
    end if;
  end if;`,
      ],
      [
        `  insert into public.purchases (item_name, inventory_item_id, quantity, unit, unit_price, purchased_at, notes, scope, stock_applied,
                                branch_id)
  values (v_name, v_inv, v_qty, v_unit, v_price, v_at, nullif(trim(coalesce(p->>'notes', '')), ''),
          v_scope::public.expense_scope, v_apply, v_branch)`,
        `  -- D128: el factor queda congelado en la compra (anularla después de
  -- cambiar el del insumo devuelve lo que entró).
  insert into public.purchases (item_name, inventory_item_id, quantity, unit, unit_price, purchased_at, notes, scope, stock_applied,
                                branch_id, stock_factor)
  values (v_name, v_inv, v_qty, v_unit, v_price, v_at, nullif(trim(coalesce(p->>'notes', '')), ''),
          v_scope::public.expense_scope, v_apply, v_branch, v_factor)`,
      ],
      [
        `    -- H34: la entrada al precio de la compra (si es 0, no mueve el promedio).
    v_move := public.inventory_apply(v_inv, 'compra', v_qty, v_price, null, v_pid, null, v_at, v_branch);`,
        `    -- H34: la entrada al precio de la compra (si es 0, no mueve el promedio).
    -- D128: en la unidad del insumo: la cantidad por el factor y el costo
    -- por unidad del insumo (el total de la compra no cambia).
    v_move := public.inventory_apply(v_inv, 'compra', v_qty * v_factor, v_price / v_factor, null, v_pid, null, v_at,
                                     v_branch);`,
      ],
      [
        `                       'stock_applied', v_apply, 'branch_id', v_branch));`,
        `                       'stock_applied', v_apply, 'branch_id', v_branch,
                       'stock_factor', v_factor, 'stock_quantity', v_qty * v_factor));`,
      ],
      [
        `  return jsonb_build_object('ok', true, 'purchase_id', v_pid, 'inventory_item_id', v_inv, 'scope', v_scope,
    'avg_cost', v_move->'avg_cost');`,
        `  return jsonb_build_object('ok', true, 'purchase_id', v_pid, 'inventory_item_id', v_inv, 'scope', v_scope,
    'avg_cost', v_move->'avg_cost', 'stock_quantity', v_qty * v_factor);`,
      ],
    ],
  },
  void_purchase: {
    before: "20261104120000_stock_por_sucursal_saldos_y_consumos.sql",
    changes: [
      [
        `  v_move     jsonb;
begin
`,
        `  v_move     jsonb;
  -- D128: lo que entró al stock (la cantidad por el factor congelado) y su costo.
  v_in       numeric;
  v_cost     numeric;
begin
`,
      ],
      [
        `  if v_p.voided_at is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa compra ya está anulada.');
  end if;
`,
        `  if v_p.voided_at is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa compra ya está anulada.');
  end if;
  v_in := v_p.quantity * v_p.stock_factor;
  v_cost := v_p.unit_price / v_p.stock_factor;
`,
      ],
      [
        `      v_short := v_stock < v_p.quantity;
      if least(v_stock, v_p.quantity) > 0 then
        v_move := public.inventory_apply(v_p.inventory_item_id, 'compra', -least(v_stock, v_p.quantity), v_p.unit_price, null,`,
        `      v_short := v_stock < v_in;
      if least(v_stock, v_in) > 0 then
        v_move := public.inventory_apply(v_p.inventory_item_id, 'compra', -least(v_stock, v_in), v_cost, null,`,
      ],
      [
        `                             'total', v_p.total, 'scope', v_p.scope, 'stock_adjusted', v_adjusted,
                             'reason', v_reason));`,
        `                             'total', v_p.total, 'scope', v_p.scope, 'stock_adjusted', v_adjusted,
                             'stock_factor', v_p.stock_factor, 'reason', v_reason));`,
      ],
    ],
  },
  delete_purchase: {
    before: "20261104120000_stock_por_sucursal_saldos_y_consumos.sql",
    changes: [
      [
        `  v_move     jsonb;
begin
`,
        `  v_move     jsonb;
  -- D128: lo que entró al stock (la cantidad por el factor congelado).
  v_in       numeric;
begin
`,
      ],
      [
        `  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'La compra ya no existe.');
  end if;
`,
        `  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'La compra ya no existe.');
  end if;
  v_in := v_p.quantity * v_p.stock_factor;
`,
      ],
      [
        `      v_short := v_stock < v_p.quantity;
      if least(v_stock, v_p.quantity) > 0 then
        v_move := public.inventory_apply(v_p.inventory_item_id, 'ajuste', -least(v_stock, v_p.quantity), null, null,`,
        `      v_short := v_stock < v_in;
      if least(v_stock, v_in) > 0 then
        v_move := public.inventory_apply(v_p.inventory_item_id, 'ajuste', -least(v_stock, v_in), null, null,`,
      ],
    ],
  },
};

describe("D128 · cada función copiada es la anterior con sus bloques", () => {
  for (const [name, { before, changes }] of Object.entries(COPIED)) {
    it(`${name}: la vigente es la de ${FILE.slice(0, 14)} y la anterior, la de ${before.slice(0, 14)}`, () => {
      const chain = migrationFiles.filter((f) =>
        migrationText(f).includes(`create or replace function public.${name}(`)
      );
      expect(chain.slice(-2)).toEqual([before, FILE]);
      expect(code(latestFunctionBody(name))).toBe(code(bodyIn(FILE, name)));
    });
    it(`${name}: es la anterior con sus ${changes.length} cambio(s), y nada más`, () => {
      let expected = code(bodyIn(before, name));
      for (const [from, to] of changes) {
        expect(expected.split(code(from)).length - 1, from).toBe(1);
        expected = expected.replace(code(from), () => code(to));
      }
      expect(code(bodyIn(FILE, name))).toBe(expected);
    });
  }

  it("las columnas nacen con su check y el factor de la compra es 1 por omisión", () => {
    const sql = migrationText(FILE);
    expect(sql).toContain(
      "check (purchase_factor is null or (purchase_factor > 0 and purchase_factor <= 100000))"
    );
    expect(sql).toContain("(purchase_unit is null) = (purchase_factor is null)");
    expect(sql).toContain(
      "add column if not exists stock_factor numeric(12,4) not null default 1"
    );
  });
});

const QUESO = { unit: "lonja", purchase_unit: "paquete", purchase_factor: 12 };

describe("D128 · lo que «Nueva compra» anticipa", () => {
  it("un insumo por paquete se compra en paquete o en su unidad; uno sin paquete, solo en la suya", () => {
    expect(purchaseUnitOptions(QUESO)).toEqual(["paquete", "lonja"]);
    expect(purchaseUnitOptions({ unit: "kg" })).toEqual(["kg"]);
    expect(purchaseUnitOptions(null)).toBeNull();
    expect(purchaseUnitFor(QUESO, "paquete")).toBe("paquete");
    expect(purchaseUnitFor(QUESO, "kg")).toBe("lonja");
    expect(purchaseUnitFor({ unit: "kg" }, "unidad")).toBe("kg");
  });

  it("2 paquetes de 12 son 24 lonjas; en lonjas, lo mismo que se escribe", () => {
    expect(stockQuantityFor(QUESO, "paquete", 2)).toBe(24);
    expect(stockQuantityFor(QUESO, "lonja", 3)).toBe(3);
    expect(stockQuantityFor(null, "kg", 2)).toBe(2);
  });

  it("la unidad de compra: las dos o ninguna, otra unidad y un factor mayor que 0", () => {
    expect(purchaseUnitPayload("lonja", "", "")).toEqual({
      ok: true,
      purchase_unit: null,
      purchase_factor: null,
    });
    expect(purchaseUnitPayload("lonja", "paquete", "12")).toEqual({
      ok: true,
      purchase_unit: "paquete",
      purchase_factor: 12,
    });
    expect(purchaseUnitPayload("lonja", "lonja", "12")).toEqual({
      ok: false,
      field: "purchase_unit",
    });
    expect(purchaseUnitPayload("lonja", "paquete", "0")).toEqual({
      ok: false,
      field: "purchase_factor",
    });
    expect(purchaseUnitPayload("lonja", "paquete", "")).toEqual({
      ok: false,
      field: "purchase_factor",
    });
  });

  it("«cucharada» está entre las unidades", () => {
    expect(UNITS).toContain("cucharada");
  });
});
