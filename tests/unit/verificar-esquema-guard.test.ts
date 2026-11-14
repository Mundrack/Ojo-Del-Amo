import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { PRIVACY_VERSION } from "@/lib/legal";
import { migrationFiles, migrationText } from "./migraciones";

/**
 * Regla B13 (docs/00, H06b): el script de verificación nunca borra ni pisa
 * filas que no sean suyas fuera del Supabase local. Esta prueba lee el
 * script y falla si vuelve a aparecer un borrado sin id o si desaparecen
 * las guardias (hallazgos pruebas-11 y pruebas-12 de docs/26).
 */
const script = readFileSync("scripts/verificar-esquema.mjs", "utf8");
/** La versión de la política que siembra una migración en app_settings, o null. */
const PRIVACY_SEED = /\('privacy_version',\s*'"(\d{4}-\d{2}-\d{2})"'::jsonb\)/;

describe("verificar-esquema.mjs es seguro fuera del Supabase local (B13)", () => {
  it("no borra pedidos de clientes eliminados sin el id del pedido de la suite", () => {
    const deletes = [
      ...script.matchAll(/customer_name=eq\.Cliente%20eliminado[^`]*/g),
    ].map((m) => m[0]);
    expect(deletes.length).toBeGreaterThan(0);
    for (const d of deletes) expect(d).toContain("&id=eq.");
  });

  it("tiene la guardia --allow-remote y limpia en un finally", () => {
    expect(script).toContain('process.argv.includes("--allow-remote")');
    expect(script).toMatch(/finally\s*\{[\s\S]*cleanup\(\)/);
  });

  // F-331 (lote 2b): lo que la suite crea no se queda en una base que dura.
  it("borra en su finally los roles y las fichas que crea §8r, sus motorizados y la cuenta de G06", () => {
    const g09 = script.slice(
      script.indexOf("8r. Ficha del empleado (G09)"),
      script.indexOf('section("8q. Parámetros legales')
    );
    const cleanup = g09.slice(g09.lastIndexOf("} finally {"));
    // Los roles «gerente» y «fichas», con delete_role, después de las cuentas.
    expect(g09.match(/rrhhRoleIds\.push\(/g)).toHaveLength(2);
    expect(cleanup).toMatch(
      /for \(const token of tokens\) await deleteTestAccount\(token\);[\s\S]*for \(const id of rrhhRoleIds\)\s*await rpc\("delete_role"/
    );
    // Las fichas, por id y con sus documentos; terminarlas con un PATCH (sin
    // retention_until) solo si el borrado no pasó.
    expect(cleanup).toContain('await rest("DELETE", `employees?id=${list}`');
    expect(cleanup).toMatch(/employee_documents\?employee_id=\$\{list\}/);
    expect(cleanup).toMatch(
      /if \(gone\.status >= 300\)[\s\S]{0,300}status: "terminated"/
    );
    expect(cleanup.split('status: "terminated"').length - 1).toBe(1);
    // §8e: el motorizado de la suite, con service_role, ya sin envíos.
    expect(script).toMatch(
      /for \(const id of drivers\)\s*await rest\("DELETE", `delivery_drivers\?id=eq\.\$\{id\}`/
    );
    // §8b no vacía la lista de cuentas por borrar: deja la de G06 para la limpieza.
    expect(script).not.toMatch(/^\s*signupTokens = \[\];$/m);
  });

  it("restaura el stock y la receta que usa en vez de dejarlos en 0", () => {
    expect(script).not.toMatch(
      /body:\s*\{\s*quantity:\s*0\s*\}\s*,?\s*\}\s*\);\s*\n\s*const left/
    );
    expect(script).toContain("origQty");
    expect(script).toContain("origRecipe");
  });
});

describe("versión de la política: código y base dicen lo mismo", () => {
  // D122: la versión ya no la fija solo 20261010090000 (2026-10-09); la sube
  // 20261104160000 (2026-11-04). Manda la última migración que la siembra.
  it("app_settings.privacy_version de la última migración que la fija = PRIVACY_VERSION", () => {
    const seeds = migrationFiles
      .map((file) => ({ file, m: migrationText(file).match(PRIVACY_SEED) }))
      .filter((s) => s.m);
    expect(seeds.map((s) => s.file)).toContain(
      "20261010090000_h06b_auditoria2_endurecimiento.sql"
    );
    expect(seeds.at(-1)?.m?.[1]).toBe(PRIVACY_VERSION);
  });

  it("verify:schema manda la misma versión que la web (D122)", () => {
    expect(script).toContain(`const CONSENT = "${PRIVACY_VERSION}";`);
  });
});

// D113 (revisión visual del 3-nov): en la base del dueño quedaban la
// dirección «VERIF … matriz/local» del emisor y el presupuesto «VERIF …
// prueba» del mes. La suite guarda lo de antes y lo deja como estaba.
describe("verificar-esquema.mjs deja el emisor y el presupuesto como estaban (B13, D113)", () => {
  const vigente = readFileSync(
    "supabase/migrations/20261029320000_facturacion_emisor_produccion_y_tarifas.sql",
    "utf8"
  );
  const saveIssuer = vigente.slice(
    vigente.indexOf("create or replace function public.save_sri_issuer"),
    vigente.indexOf(
      "end $$;",
      vigente.indexOf("create or replace function public.save_sri_issuer")
    )
  );

  it("restaura cada columna que save_sri_issuer reescribe", () => {
    const update = saveIssuer.slice(
      saveIssuer.indexOf("on conflict (legal_entity_id) do update set")
    );
    const rewritten = [...update.matchAll(/(\w+) = excluded\.\1/g)].map((m) => m[1]);
    expect(rewritten.length).toBeGreaterThan(5);
    const list = /const ISSUER_RESTORE_FIELDS = \[([^\]]+)\]/.exec(script)?.[1] ?? "";
    const fields = [...list.matchAll(/"(\w+)"/g)].map((m) => m[1]);
    expect([...fields].sort()).toEqual([...rewritten].sort());
  });

  it("guarda el emisor y el establecimiento antes de §8o y los restaura en la limpieza", () => {
    const o8 = script.slice(script.indexOf('section("8o. Facturación (H25)'));
    expect(o8.indexOf("origIssuer =")).toBeGreaterThan(0);
    expect(o8.indexOf("origIssuer =")).toBeLessThan(o8.indexOf("setIssuerDoc()"));
    expect(o8.indexOf("origEstablishment =")).toBeLessThan(
      o8.indexOf('"save_sri_establishment"')
    );
    const cleanup = script.slice(script.indexOf("async function cleanup()"));
    expect(cleanup).toMatch(
      /if \(origIssuer\) \{[\s\S]*?rest\("PATCH", `sri_issuer_settings\?legal_entity_id=eq\./
    );
    expect(cleanup).toMatch(
      /if \(origEstablishment\) \{[\s\S]*?rest\("PATCH", `sri_establishments\?id=eq\./
    );
  });

  it("§8t deja el presupuesto de ventas del mes como estaba", () => {
    const t8 = script.slice(
      script.indexOf("8t. Finanzas avanzadas (H35)"),
      script.indexOf("8u. Personalización por ingredientes (H28)")
    );
    expect(t8.indexOf("const budgetBefore")).toBeLessThan(t8.indexOf('"save_budget"'));
    expect(t8).toMatch(
      /budgetBefore\s*\?\s*await rest\("PATCH", `finance_budgets\?id=eq\./
    );
    expect(t8).toMatch(
      /: await rest\(\s*"DELETE",\s*`finance_budgets\?month=eq\.\$\{mesFin\}&kind=eq\.sales&notes=eq\./
    );
  });
});

// D113: tres e2e que dejaban sus restos en una base que dura (escritas, no
// corridas: las corre E11).
describe("las e2e dejan lo suyo (B13, D113)", () => {
  const spec = (name: string) => readFileSync(`tests/e2e/${name}`, "utf8");

  it("fuentes.spec borra las corridas que anotó", () => {
    const after = spec("fuentes.spec.ts").split("test.afterAll(")[1] ?? "";
    expect(after).toContain('"source_runs"');
    expect(after).toContain("started_at=gte.${new Date(STAMP).toISOString()}");
  });

  it("finanzas-avanzadas.spec borra su presupuesto de junio de 2025, por sus cifras", () => {
    const text = spec("finanzas-avanzadas.spec.ts");
    expect(text).toMatch(
      /test\.afterAll\([\s\S]*deleteTestRows\(request, "finance_budgets", BUDGET_FILTER\)/
    );
    expect(text).toContain("month=eq.2025-06-01&notes=is.null");
    expect(text).toContain("kind.eq.sales,amount.eq.1234.50");
    expect(text).toContain("kind.eq.expenses,amount.eq.300.00");
  });

  it("imagenes.spec vuelve a poner la foto también si la prueba se pasa de tiempo", () => {
    const text = spec("imagenes.spec.ts");
    expect(text).toMatch(
      /test\.afterAll\(async \(\{ request \}\) => \{\s*if \(before\) await restoreDishPhoto\(request, before\);/
    );
  });
});
