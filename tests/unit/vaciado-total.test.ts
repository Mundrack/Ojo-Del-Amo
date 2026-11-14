import { readFileSync, readdirSync } from "node:fs";
import { describe, expect, it } from "vitest";

/**
 * El vaciado total de producción (decisión del dueño, 27-oct-2026): toda
 * tabla que crean las migraciones está en una sola lista (conservar, vaciar o
 * solo la cuenta del dueño), así que una tabla nueva no se vacía ni se salva
 * sin que alguien la clasifique. Lo demás (el TRUNCATE, las cuentas y las
 * comprobaciones) lo ensaya `vaciado-prod.mjs` sin --confirmar, que corre todo
 * y lo deshace.
 */
const sql = readFileSync("scripts/sql/vaciado-total.sql", "utf8");

function lista(accion: string): string[] {
  const m = sql.match(
    new RegExp(`select t, '${accion}' from unnest\\(array\\[([\\s\\S]*?)\\]\\) t`)
  );
  if (!m) throw new Error(`no está la lista ${accion}`);
  return [...m[1].matchAll(/'([a-z_0-9]+)'/g)].map((x) => x[1]);
}

const creadas = new Set(
  readdirSync("supabase/migrations")
    .filter((f) => f.endsWith(".sql"))
    .flatMap((f) =>
      [
        ...readFileSync(`supabase/migrations/${f}`, "utf8").matchAll(
          /create table (?:if not exists )?(?:public\.)?([a-z_0-9]+)/gi
        ),
      ].map((x) => x[1].toLowerCase())
    )
);

describe("el vaciado total de producción", () => {
  const conservar = lista("conservar");
  const vaciar = lista("vaciar");
  const soloDueno = lista("solo_dueno");
  const todas = [...conservar, ...vaciar, ...soloDueno];

  it("cada tabla de las migraciones está en una sola lista", () => {
    expect(new Set(todas).size).toBe(todas.length);
    expect([...creadas].filter((t) => !todas.includes(t))).toEqual([]);
    expect(todas.filter((t) => !creadas.has(t))).toEqual([]);
  });

  it("se queda lo que eligió el dueño: la empresa, el local y la configuración", () => {
    for (const t of [
      "business_profile",
      "legal_entities",
      "sri_issuer_settings",
      "sri_emission_points",
      "sri_signing_certificates",
      "branches",
      "delivery_zones",
      "app_settings",
      "ledger_accounts",
      "legal_parameters",
    ]) {
      expect(conservar).toContain(t);
    }
    expect(soloDueno).toEqual([
      "profiles",
      "platform_admins",
      "staff_roles",
      "panel_access_signals",
    ]);
  });

  it("se va lo demás: pedidos, carta, personal, contabilidad y bitácora", () => {
    for (const t of [
      "orders",
      "menu_items",
      "electronic_invoices",
      "employees",
      "journal_entries",
      "audit_log",
    ]) {
      expect(vaciar).toContain(t);
    }
  });

  it("solo con LIMPIAR, y comprueba lo que quedó antes de confirmar", () => {
    expect(sql).toContain("c_palabra constant text := 'LIMPIAR'");
    expect(sql).toContain("Tablas sin clasificar");
    expect(sql).toContain("quedó con % filas: no se borra nada");
    expect(sql).toContain("cambió (% → %): no se borra nada");
    expect(sql).toContain("Las cuentas no quedaron solo con la del dueño");
  });
});
