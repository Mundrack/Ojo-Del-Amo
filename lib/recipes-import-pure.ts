import {
  csvCell,
  normalizeName,
  parseCombo,
  parseQuantity,
  type RecipeCsvRow,
} from "./recipes-csv-pure.ts";

/**
 * El importador de recetas (B10.2, Q-B10.3): con las filas del CSV que llena
 * el dueño (plato, insumo, cantidad y, si quiere, objetivo, variante y
 * combo; `lib/recipes-csv-pure.ts`) arma lo que se manda a `set_recipe`,
 * plato por plato. Desde F-133 una fila puede ser de la receta propia de una
 * variante (Doble, Triple…) o de lo que agrega el combo. Puro: lo usa
 * `scripts/importar-recetas.mjs` y lo prueba `tests/unit/recetas-importar.test.ts`.
 * Los nombres se comparan sin mayúsculas, tildes ni espacios de más; la base
 * vuelve a validar todo.
 */

/** Una variante de un plato: su clave en la base y la etiqueta que se ve. */
export interface VariantRef {
  key: string;
  label: string;
}

/** Un plato de la carta (los archivados no entran). */
export interface DishRef {
  id: string;
  name: string;
  active: boolean;
  targetBatch: number;
  /** F-133: sus variantes (Normal, Doble…). */
  variants?: VariantRef[];
  /** F-133: si tiene combo (lo que agrega el combo se puede cargar). */
  hasCombo?: boolean;
}

/** Un insumo del inventario. */
export interface InventoryRef {
  id: string;
  name: string;
  unit: string;
}

/** La receta de un plato tal como va a `set_recipe`. */
export interface RecipePlan {
  menuItemId: string;
  dish: string;
  targetBatch: number;
  rows: {
    inventory_item_id: string;
    quantity_needed: number;
    /** F-133: la variante de la receta propia; null, la del plato. */
    variant_key: string | null;
    /** F-133: si es de lo que agrega el combo. */
    combo: boolean;
    ingredient: string;
    unit: string;
    /** La etiqueta de la variante, para mostrar el plan. */
    variant: string | null;
  }[];
}

/** Cuántas sugerencias se dan para un nombre que no existe. */
const MAX_SUGGESTIONS = 3;

/** Busca un nombre; si no está, hasta tres parecidos para el mensaje. */
function lookup<T extends { name: string }>(
  items: T[],
  name: string
): { found: T | null; ambiguous: boolean; suggestions: string[] } {
  const wanted = normalizeName(name);
  const matches = items.filter((item) => normalizeName(item.name) === wanted);
  if (matches.length === 1)
    return { found: matches[0], ambiguous: false, suggestions: [] };
  if (matches.length > 1) return { found: null, ambiguous: true, suggestions: [] };
  const suggestions = items
    .filter((item) => {
      const other = normalizeName(item.name);
      return other.includes(wanted) || wanted.includes(other);
    })
    .slice(0, MAX_SUGGESTIONS)
    .map((item) => item.name);
  return { found: null, ambiguous: false, suggestions };
}

function notFound(
  kind: string,
  name: string,
  line: number,
  suggestions: string[]
): string {
  const hint =
    suggestions.length > 0
      ? ` ¿Quisiste decir ${suggestions.map((s) => `«${s}»`).join(", ")}?`
      : "";
  return `Línea ${line}: no hay ${kind} «${name}».${hint}`;
}

/**
 * La variante y el combo de una fila (F-133): la variante por su clave o su
 * etiqueta; el combo, solo en un plato con combo y sin variante. Un error en
 * vez del resultado si algo no corresponde.
 */
function rowPart(
  row: RecipeCsvRow,
  dish: DishRef
): { variant: VariantRef | null; combo: boolean } | string {
  let variant: VariantRef | null = null;
  if (row.variant !== "") {
    const wanted = normalizeName(row.variant);
    variant =
      (dish.variants ?? []).find(
        (v) => normalizeName(v.key) === wanted || normalizeName(v.label) === wanted
      ) ?? null;
    if (!variant) {
      const own = (dish.variants ?? []).map((v) => `«${v.label}»`).join(", ");
      return `Línea ${row.line}: «${row.variant}» no es una variante de «${dish.name}»${own ? ` (las suyas: ${own})` : ""}.`;
    }
  }
  const combo = parseCombo(row.combo);
  if (combo === null)
    return `Línea ${row.line}: en «combo» va «sí» o nada, no «${row.combo}».`;
  if (combo && variant)
    return `Línea ${row.line}: lo que agrega el combo es uno solo para «${dish.name}», sin variante.`;
  if (combo && !dish.hasCombo) return `Línea ${row.line}: «${dish.name}» no tiene combo.`;
  return { variant, combo };
}

/**
 * El plan: agrupa por plato, busca cada nombre en la carta y en el
 * inventario y junta los errores (un nombre que no existe o que se repite,
 * una cantidad que no sirve, una variante o un combo que no corresponden, un
 * insumo dos veces en la misma receta, dos objetivos distintos). Un plato sin
 * ningún insumo en el archivo no se toca; sin objetivo, se queda con el que
 * tiene. Un objetivo nuevo sin la receta en el archivo no se puede guardar
 * solo (`set_recipe` reemplaza todas las recetas del plato): queda como aviso.
 */
export function planRecipes(
  rows: RecipeCsvRow[],
  dishes: DishRef[],
  inventory: InventoryRef[]
): { plans: RecipePlan[]; errors: string[]; warnings: string[] } {
  const errors: string[] = [];
  const plans = new Map<string, RecipePlan>();
  const targets = new Map<string, number>();
  const named = new Map<string, DishRef>();
  for (const row of rows) {
    if (row.dish === "") {
      if (row.ingredient !== "" || row.quantity !== "")
        errors.push(`Línea ${row.line}: falta el plato.`);
      continue;
    }
    const dishMatch = lookup(dishes, row.dish);
    const dish = dishMatch.found;
    if (!dish) {
      errors.push(
        dishMatch.ambiguous
          ? `Línea ${row.line}: hay más de un plato «${row.dish}»; cámbiale el nombre a uno en la carta.`
          : notFound("un plato", row.dish, row.line, dishMatch.suggestions)
      );
      continue;
    }
    named.set(dish.id, dish);
    if (row.target !== "") {
      const value = Number(row.target.trim());
      const target = Number.isInteger(value) && value >= 0 ? value : null;
      const previous = targets.get(dish.id);
      if (target === null)
        errors.push(
          `Línea ${row.line}: el objetivo «${row.target}» no es un entero de 0 o más.`
        );
      else if (previous !== undefined && previous !== target)
        errors.push(
          `Línea ${row.line}: «${dish.name}» tiene dos objetivos distintos (${previous} y ${target}).`
        );
      else targets.set(dish.id, target);
    }
    if (row.ingredient === "" && row.quantity === "") continue;
    const itemMatch = lookup(inventory, row.ingredient);
    const item = itemMatch.found;
    if (!item) {
      errors.push(
        itemMatch.ambiguous
          ? `Línea ${row.line}: hay más de un insumo «${row.ingredient}» en el inventario.`
          : notFound("un insumo", row.ingredient, row.line, itemMatch.suggestions)
      );
      continue;
    }
    const quantity = parseQuantity(row.quantity);
    if (quantity === null) {
      errors.push(
        `Línea ${row.line}: la cantidad «${row.quantity}» no es un número mayor que 0.`
      );
      continue;
    }
    const part = rowPart(row, dish);
    if (typeof part === "string") {
      errors.push(part);
      continue;
    }
    const variantKey = part.variant?.key ?? null;
    const plan = plans.get(dish.id) ?? {
      menuItemId: dish.id,
      dish: dish.name,
      targetBatch: dish.targetBatch,
      rows: [],
    };
    if (
      plan.rows.some(
        (r) =>
          r.inventory_item_id === item.id &&
          r.variant_key === variantKey &&
          r.combo === part.combo
      )
    ) {
      errors.push(`Línea ${row.line}: «${item.name}» está dos veces en «${dish.name}».`);
      continue;
    }
    plan.rows.push({
      inventory_item_id: item.id,
      quantity_needed: quantity,
      variant_key: variantKey,
      combo: part.combo,
      ingredient: item.name,
      unit: item.unit,
      variant: part.variant?.label ?? null,
    });
    plans.set(dish.id, plan);
  }
  const warnings: string[] = [];
  for (const [id, target] of targets) {
    const plan = plans.get(id);
    if (plan) plan.targetBatch = target;
    else {
      const dish = named.get(id);
      if (dish && dish.targetBatch !== target)
        warnings.push(
          `«${dish.name}»: el objetivo ${target} no se guarda sin su receta en el archivo (se queda en ${dish.targetBatch}).`
        );
    }
  }
  return { plans: [...plans.values()], errors, warnings };
}

/** Los platos activos que siguen sin receta (el control de stock no los descuenta). */
export function dishesWithoutRecipe(
  dishes: DishRef[],
  withRecipe: Set<string>
): string[] {
  return dishes.filter((d) => d.active && !withRecipe.has(d.id)).map((d) => d.name);
}

/**
 * El CSV con las recetas de hoy, para editarlo y volver a importarlo: una
 * línea por insumo (con su variante o «sí» en combo) y, de un plato activo
 * sin receta, una línea vacía.
 */
export function exportRecipeCsv(
  dishes: DishRef[],
  recipes: {
    menuItemId: string;
    ingredient: string;
    quantity: number;
    variant?: string | null;
    combo?: boolean;
  }[]
): string {
  const lines = ["plato;insumo;cantidad;objetivo;variante;combo"];
  for (const dish of dishes.filter((d) => d.active)) {
    const own = recipes.filter((r) => r.menuItemId === dish.id);
    if (own.length === 0) lines.push(`${csvCell(dish.name)};;;${dish.targetBatch};;`);
    for (const r of own)
      lines.push(
        [
          csvCell(dish.name),
          csvCell(r.ingredient),
          String(r.quantity).replace(".", ","),
          dish.targetBatch,
          csvCell(r.variant ?? ""),
          r.combo ? "sí" : "",
        ].join(";")
      );
  }
  return `${lines.join("\n")}\n`;
}
