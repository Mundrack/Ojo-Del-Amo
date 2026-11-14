import { readdirSync, readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { MODULE_KEYS, parseModuleSwitches } from "@/lib/modules-pure";
import { receiptPathFromUrl } from "@/lib/receipts-pure";

/**
 * H14: la lista de módulos del navegador es la misma que la de
 * `set_module_switch` en la base (regla B12), lo que falte en la respuesta
 * cuenta como apagado, y la ruta del comprobante se saca de la referencia
 * guardada igual que `receipt_path` en SQL.
 */
const MIGRATIONS = readdirSync("supabase/migrations")
  .filter((f) => f.endsWith(".sql"))
  .sort()
  .map((f) => readFileSync(`supabase/migrations/${f}`, "utf8"));
/** La versión vigente de set_module_switch es la de la última migración que la define. */
const LATEST =
  MIGRATIONS.filter((sql) => sql.includes("function public.set_module_switch")).at(-1) ??
  "";
const ALL_SQL = MIGRATIONS.join(" ");

describe("interruptores por módulo", () => {
  it("la lista blanca de set_module_switch es la misma que MODULE_KEYS", () => {
    const inList = LATEST.match(/p_key not in \(([^)]+)\)/)?.[1] ?? "";
    const keys = inList.split(",").map((k) => k.trim().replace(/'/g, ""));
    expect(keys).toEqual([...MODULE_KEYS]);
    for (const key of MODULE_KEYS) expect(ALL_SQL).toContain(`('${key}', false)`);
  });
  it("lo que no venga en la respuesta cuenta como apagado", () => {
    expect(parseModuleSwitches({ module_mapa: true, module_envios: "true" })).toEqual({
      module_mapa: true,
      module_clientes: false,
      module_envios: false,
      module_facturacion: false,
      module_personalizacion: false,
      module_sucursales: false,
      module_caja: false,
      module_rrhh: false,
      module_declaraciones: false,
      module_activos: false,
      module_contabilidad: false,
    });
    expect(parseModuleSwitches(null).module_mapa).toBe(false);
  });
});

describe("ruta del comprobante", () => {
  // El host de producción (D122: pbfzrteqrbbbzzordvgp desde el 4-nov-2026).
  const host = "https://pbfzrteqrbbbzzordvgp.supabase.co";
  it("saca la ruta de la referencia guardada y rechaza otras formas", () => {
    expect(
      receiptPathFromUrl(
        `${host}/storage/v1/object/public/payment-receipts/2026-10-11/0a1b2c3d.png`
      )
    ).toBe("2026-10-11/0a1b2c3d.png");
    expect(
      receiptPathFromUrl(`${host}/storage/v1/object/public/menu-images/platos/x.webp`)
    ).toBeNull();
    expect(
      receiptPathFromUrl(
        `${host}/storage/v1/object/public/payment-receipts/../../otro.png`
      )
    ).toBeNull();
    expect(
      receiptPathFromUrl("https://otro.sitio/payment-receipts/2026-10-11/0a1b2c3d.png")
    ).toBeNull();
    expect(receiptPathFromUrl(null)).toBeNull();
  });
});
