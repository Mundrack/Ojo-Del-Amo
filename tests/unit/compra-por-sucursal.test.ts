import { readFileSync } from "node:fs";
import { describe, expect, it, vi } from "vitest";
import es from "@/messages/es.json";
import en from "@/messages/en.json";
import de from "@/messages/de.json";
import fr from "@/messages/fr.json";
import it_ from "@/messages/it.json";
import pt from "@/messages/pt.json";
import zh from "@/messages/zh.json";
import { defaultPurchaseBranch, parsePurchaseBranches } from "@/lib/purchases-pure";

/**
 * D117 (docs/09), con lo que pidió su verificación: «Nueva compra» elige a qué
 * sucursal entra la compra. Sin eso la compra iba siempre a la principal y
 * una sucursal de otro RUC no tenía cómo recibir stock (entre empresas no hay
 * traslado). La base decide quién compra dónde (`my_purchase_branches` y
 * `register_purchase` v7; lo prueba scripts/sql/verificar-stock-por-
 * sucursal.sql §6 y §9); aquí, que el panel lea la lista, proponga la
 * sucursal y la mande.
 */
const fake = vi.hoisted(() => ({
  calls: [] as { fn: string; args: unknown }[],
}));
vi.mock("@/lib/supabase/lazy-client", () => ({
  loadBrowserClient: async () => ({
    rpc: async (fn: string, args: unknown) => {
      fake.calls.push({ fn, args });
      return { data: { ok: true, purchase_id: "p1" }, error: null };
    },
  }),
}));

import { registerPurchase, type PurchaseInput } from "@/lib/services/purchases";

const MAIN = "6e3a97b0-5654-411c-b669-289a15b71bce";
const B = "7f4ba8c1-6765-422d-a77a-39ac26c82cdf";

const base: PurchaseInput = {
  itemName: "Cordero",
  inventoryItemId: null,
  quantity: 2,
  unit: "kg",
  unitPrice: 9.5,
  purchasedAt: "2026-11-04T15:00:00.000Z",
  notes: null,
  scope: "restaurante",
  applyStock: true,
};

describe("D117 · dónde puede entrar una compra", () => {
  it("lee la respuesta de my_purchase_branches y descarta lo que no sirve", () => {
    expect(
      parsePurchaseBranches({
        ok: true,
        branches: [
          { id: MAIN, name: "Matriz", is_default: true },
          { id: B, name: "Norte", is_default: false },
          { id: "no-es-uuid", name: "Mala" },
          { id: B },
        ],
      })
    ).toEqual([
      { id: MAIN, name: "Matriz", isDefault: true },
      { id: B, name: "Norte", isDefault: false },
    ]);
    expect(parsePurchaseBranches({ ok: false, error: "forbidden" })).toBeNull();
    expect(parsePurchaseBranches(null)).toBeNull();
  });

  it("propone la principal; quien compra solo en otra, esa; sin ninguna, ninguna", () => {
    const both = [
      { id: B, name: "Norte", isDefault: false },
      { id: MAIN, name: "Matriz", isDefault: true },
    ];
    expect(defaultPurchaseBranch(both)).toBe(MAIN);
    expect(defaultPurchaseBranch([both[0]])).toBe(B);
    expect(defaultPurchaseBranch([])).toBeNull();
  });
});

describe("D117 · la compra manda su sucursal", () => {
  it("con sucursal, p.branch_id; sin ella (el hogar, o si la base no respondió), nada: la base pone la principal", async () => {
    fake.calls.length = 0;
    await registerPurchase({ ...base, branchId: B });
    await registerPurchase(base);
    await registerPurchase({ ...base, scope: "hogar", branchId: null });
    const sent = fake.calls.map((c) => (c.args as { p: Record<string, unknown> }).p);
    expect(fake.calls.every((c) => c.fn === "register_purchase")).toBe(true);
    expect(sent[0].branch_id).toBe(B);
    expect("branch_id" in sent[1]).toBe(false);
    expect("branch_id" in sent[2]).toBe(false);
  });

  it("Gastos → Stock le pasa a «Nueva compra» las sucursales y el formulario manda la elegida", () => {
    const page = readFileSync("app/admin/(panel)/gastos/stock/page.tsx", "utf8");
    expect(page).toContain("listPurchaseBranches(supabase)");
    expect(page).toContain("<PurchaseForm branches={branches} />");
    const form = readFileSync("components/admin/PurchaseForm.tsx", "utf8");
    expect(form).toContain("branchId: household ? null : branchId,");
    expect(form).toMatch(
      /<PurchaseBranchField\s+branches=\{branches\}\s+value=\{branchId\}/
    );
  });

  it("los textos del selector están en los siete idiomas", () => {
    for (const [lang, tree] of Object.entries({ es, en, de, fr, it: it_, pt, zh })) {
      const purchases = (tree as { admin: { purchases: Record<string, unknown> } }).admin
        .purchases;
      expect(typeof purchases.branch, lang).toBe("string");
      expect(typeof purchases.branch_hint, lang).toBe("string");
    }
  });
});
