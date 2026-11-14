#!/usr/bin/env node
/**
 * Importa las recetas de un CSV (B10.2, Q-B10.3: son 59 platos), con la
 * cuenta del dueño: `set_recipe` decide y valida en la base y nunca se usa la
 * clave `service_role`.
 *
 *   npm run recetas:importar -- recetas.csv             revisa y muestra el plan (no escribe)
 *   npm run recetas:importar -- recetas.csv --aplicar   además guarda plato por plato
 *   npm run recetas:importar -- --exportar recetas.csv  escribe las recetas de hoy, para editarlas
 *
 * El CSV lleva plato;insumo;cantidad;objetivo y, si hace falta, variante y
 * combo (F-133; `docs/dueno/guias/recetas.md`). Cada plato del archivo queda
 * con sus recetas completas (la del plato, las de sus variantes y la del
 * combo): lo que no esté en el archivo se le quita; un plato que no está en
 * el archivo no se toca. Entra
 * con ADMIN_EMAIL y ADMIN_PASSWORD de `.env.local` (o los pide) y el código
 * de la app autenticadora. Escribe en la base a la que apunte `.env.local`:
 * en producción, solo con el permiso del dueño.
 */
import { readFileSync, writeFileSync } from "node:fs";
import { createInterface } from "node:readline/promises";
import { stdin, stdout } from "node:process";
import { parseRecipeCsv } from "../lib/recipes-csv-pure.ts";
import {
  dishesWithoutRecipe,
  exportRecipeCsv,
  planRecipes,
} from "../lib/recipes-import-pure.ts";
import { signInAsAdmin } from "../lib/translate/menu-script.ts";
import { assertLocalOrAllowed } from "./solo-local.mjs";
import { adminSession, askHidden, endSession } from "./sesion-admin.mjs";

const args = process.argv.slice(2);
const exportTo = args.includes("--exportar")
  ? args[args.indexOf("--exportar") + 1]
  : null;
const apply = args.includes("--aplicar");
const file = exportTo ? null : args.find((a) => !a.startsWith("--"));
if (!exportTo && !file) {
  console.error(
    "Uso: npm run recetas:importar -- <recetas.csv> [--aplicar]  |  -- --exportar <recetas.csv>"
  );
  process.exit(1);
}
const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
const anonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
if (!url || !anonKey) {
  console.error(
    "Faltan NEXT_PUBLIC_SUPABASE_URL y NEXT_PUBLIC_SUPABASE_ANON_KEY (.env.local)."
  );
  process.exit(1);
}
// F-176 (regla B13): con --aplicar escribe las recetas; fuera del local, solo
// con --allow-remote. Ver el plan o exportar solo lee.
if (apply) assertLocalOrAllowed(url, args);

function fail(error) {
  throw new Error(error.message ?? String(error));
}

/** Los platos sin archivar, los insumos y las recetas de hoy. */
async function load(supabase) {
  const [dishes, inventory, recipes] = await Promise.all([
    supabase
      .from("menu_items")
      .select("id, name, is_active, target_batch, variants, combo_extra_price")
      .is("archived_at", null),
    supabase.from("inventory_items").select("id, name, unit").is("archived_at", null),
    supabase
      .from("recipes")
      .select(
        "menu_item_id, quantity_needed, variant_key, is_combo, inventory_items(name)"
      ),
  ]);
  for (const r of [dishes, inventory, recipes]) if (r.error) fail(r.error);
  const variantsOf = (d) =>
    (Array.isArray(d.variants) ? d.variants : []).map((v) => ({
      key: v.key,
      label: v.label,
    }));
  const labels = new Map(
    dishes.data.flatMap((d) => variantsOf(d).map((v) => [`${d.id}:${v.key}`, v.label]))
  );
  return {
    dishes: dishes.data.map((d) => ({
      id: d.id,
      name: d.name,
      active: d.is_active,
      targetBatch: d.target_batch ?? 0,
      variants: variantsOf(d),
      hasCombo: Number(d.combo_extra_price ?? 0) > 0,
    })),
    inventory: inventory.data,
    recipes: recipes.data.map((r) => ({
      menuItemId: r.menu_item_id,
      ingredient: r.inventory_items?.name ?? "",
      quantity: Number(r.quantity_needed),
      variant: r.variant_key
        ? (labels.get(`${r.menu_item_id}:${r.variant_key}`) ?? r.variant_key)
        : null,
      combo: r.is_combo,
    })),
  };
}

const quantity = (n) => String(n).replace(".", ",");
const rl = createInterface({ input: stdin, output: stdout });
const email = process.env.ADMIN_EMAIL ?? (await rl.question("Correo del dueño: "));
const password = process.env.ADMIN_PASSWORD ?? (await askHidden(rl, "Contraseña: "));
const { supabase, auth } = adminSession(url, anonKey);
try {
  await signInAsAdmin(auth, (q) => rl.question(q), email, password);
  const data = await load(supabase);
  if (exportTo) {
    writeFileSync(exportTo, exportRecipeCsv(data.dishes, data.recipes));
    console.log(
      `Recetas de hoy en ${exportTo} (${data.recipes.length} líneas de receta).`
    );
  } else {
    const parsed = parseRecipeCsv(readFileSync(file, "utf8"));
    const { plans, errors, warnings } = parsed.errors.length
      ? { plans: [], errors: parsed.errors, warnings: [] }
      : planRecipes(parsed.rows, data.dishes, data.inventory);
    for (const plan of plans) {
      const rows = plan.rows.map(
        (r) =>
          `${r.combo ? "combo: " : r.variant ? `${r.variant}: ` : ""}${r.ingredient} ${quantity(r.quantity_needed)} ${r.unit}`
      );
      console.log(`${plan.dish} (objetivo ${plan.targetBatch}): ${rows.join(" · ")}`);
    }
    for (const warning of warnings) console.log(`Aviso: ${warning}`);
    if (errors.length > 0) {
      for (const error of errors) console.error(error);
      console.error(`No se guardó nada: ${errors.length} líneas para corregir.`);
      process.exitCode = 1;
    } else if (!apply) {
      console.log(
        `${plans.length} platos listos. Para guardarlos: el mismo comando con --aplicar.`
      );
    } else {
      let saved = 0;
      for (const plan of plans) {
        const { data: result, error } = await supabase.rpc("set_recipe", {
          p_menu_item_id: plan.menuItemId,
          p_target_batch: plan.targetBatch,
          p_rows: plan.rows.map(
            ({ inventory_item_id, quantity_needed, variant_key, combo }) => ({
              inventory_item_id,
              quantity_needed,
              variant_key,
              combo,
            })
          ),
        });
        if (error || !result?.ok) {
          console.error(`${plan.dish}: ${result?.message ?? error?.message}`);
          process.exitCode = 1;
        } else saved += 1;
      }
      console.log(`${saved} de ${plans.length} platos guardados.`);
      const after = await load(supabase);
      const missing = dishesWithoutRecipe(
        after.dishes,
        new Set(after.recipes.map((r) => r.menuItemId))
      );
      console.log(
        missing.length === 0
          ? "Todos los platos activos tienen receta."
          : `Platos activos sin receta (${missing.length}): ${missing.join(", ")}.`
      );
    }
  }
} finally {
  rl.close();
  await endSession(supabase);
}
