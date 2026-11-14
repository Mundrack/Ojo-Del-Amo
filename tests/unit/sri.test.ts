import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { daysUntil, invoiceNumber, hasSalesInvoice } from "@/lib/sri-pure";
import { accessKeyCheckDigit, invoiceAmounts, isValidAccessKey } from "./oraculos-sri";
import {
  certificateSummary,
  findRuc,
  hexToDecimal,
} from "@/supabase/functions/sri-certificate/summary";

/** Las claves de `scripts/sql/verificar-sri.sql`: la misma lista que prueba el SQL. */
function sqlFixtures(): [string, number][] {
  const sql = readFileSync(join(process.cwd(), "scripts/sql/verificar-sri.sql"), "utf8");
  return [...sql.matchAll(/\('([0-9]{1,48})', ([0-9])\)/g)].map((m) => [
    m[1],
    Number(m[2]),
  ]);
}

const MIGRATION = (() => {
  const dir = join(process.cwd(), "supabase/migrations");
  const file = readdirSync(dir).find((f) =>
    f.endsWith("_h25_sri_emisor_y_numeracion.sql")
  );
  return readFileSync(join(dir, file ?? ""), "utf8");
})();

describe("Clave de acceso del SRI (H25)", () => {
  it("el ejemplo de la ficha da 6 y los dos que la ficha trae mal dan 0 y 5", () => {
    expect(accessKeyCheckDigit("41261533")).toBe(6);
    expect(accessKeyCheckDigit("040320130117681535300011001501000000008123456781")).toBe(
      0
    );
    expect(accessKeyCheckDigit("211120240117600132100011001001000001117123456781")).toBe(
      5
    );
  });

  it("la gemela en TypeScript da lo mismo que el SQL en todas las claves fijas", () => {
    const fixtures = sqlFixtures();
    expect(fixtures.length).toBeGreaterThanOrEqual(25);
    for (const [digits, expected] of fixtures) {
      expect(accessKeyCheckDigit(digits), digits).toBe(expected);
    }
    // Las fijas cubren los casos raros: residuo 11 → 0 y 10 → 1.
    const digits = new Set(fixtures.map(([, d]) => d));
    expect(digits.has(0) && digits.has(1)).toBe(true);
  });

  it("una clave de 49 dígitos se valida con su último dígito", () => {
    const key48 = sqlFixtures()[3][0];
    const key = key48 + String(accessKeyCheckDigit(key48));
    expect(isValidAccessKey(key)).toBe(true);
    expect(isValidAccessKey(key.slice(0, 48) + String((Number(key[48]) + 1) % 10))).toBe(
      false
    );
    expect(isValidAccessKey("123")).toBe(false);
    expect(() => accessKeyCheckDigit("12a")).toThrow();
  });

  it("el número visible es estab-ptoEmi-secuencial", () => {
    expect(invoiceNumber("001", "002", 81)).toBe("001-002-000000081");
  });

  it("Órdenes reconoce la factura de venta por su etiqueta; «sin comprobante» no cuenta (3.2)", () => {
    expect(
      hasSalesInvoice({
        invoice_badge: { number: "001-002-000000007", status: "autorizada", doc: "01" },
      })
    ).toBe(true);
    expect(hasSalesInvoice({ invoice_badge: { status: "sin_comprobante" } })).toBe(false);
    expect(hasSalesInvoice({ invoice_badge: null })).toBe(false);
    expect(hasSalesInvoice({})).toBe(false);
  });
});

describe("Montos de la factura (H25, docs/22 §3.9)", () => {
  it("2 hamburguesas de USD 8,50 al 15 %: base 14,78, IVA 2,22 y total 17,00", () => {
    const r = invoiceAmounts([{ quantity: 2, grossTotal: 17, rate: 15 }]);
    expect(r.lines[0].unitPrice).toBe(7.391304);
    expect(r.subtotal).toBe(14.78);
    expect(r.tax).toBe(2.22);
    expect(r.total).toBe(17);
  });

  it("un día del 8 % manteniendo el precio de carta: base 15,74 e IVA 1,26", () => {
    const r = invoiceAmounts([{ quantity: 2, grossTotal: 17, rate: 8 }]);
    expect(r.lines[0].unitPrice).toBe(7.87037);
    expect(r.subtotal).toBe(15.74);
    expect(r.tax).toBe(1.26);
    expect(r.total).toBe(17);
  });

  it("los totales son la suma exacta de las líneas", () => {
    const r = invoiceAmounts([
      { quantity: 1, grossTotal: 12.5, rate: 15 },
      { quantity: 3, grossTotal: 4.5, rate: 0 },
    ]);
    expect(r.subtotal).toBe(r.lines[0].base + r.lines[1].base);
    expect(r.tax).toBe(r.lines[0].tax);
  });

  it("los días de aviso de la firma", () => {
    expect(daysUntil("2026-11-11", "2026-10-12")).toBe(30);
    expect(daysUntil("2026-10-11", "2026-10-12")).toBe(-1);
  });
});

describe("La firma y la base (H25)", () => {
  it("el número de serie va en decimal y el RUC se encuentra en el titular", () => {
    expect(hexToDecimal("0x1F")).toBe("31");
    expect(hexToDecimal("01a2")).toBe("418");
    expect(findRuc("CN=PRUEBA, serialNumber=9999999999001")).toBe("9999999999001");
    expect(findRuc("sin ruc 12345")).toBeNull();
    const s = certificateSummary({
      subject: "CN=X",
      issuer: "CN=CA",
      serialHex: "ff",
      notBefore: new Date("2026-01-01T00:00:00Z"),
      notAfter: new Date("2028-03-12T00:00:00Z"),
      fingerprint: "ab",
      rawText: "",
    });
    expect(s).toMatchObject({ serialDecimal: "255", expiresOn: "2028-03-12", ruc: null });
  });

  it("la firma solo la leen service_role y la Edge Function; nunca va a una tabla en claro", () => {
    for (const fn of [
      "store_signing_certificate(uuid, text, text, jsonb, uuid)",
      "signing_certificate_for(uuid)",
    ]) {
      expect(MIGRATION).toContain(
        `revoke all on function public.${fn} from public, anon, authenticated;`
      );
      expect(MIGRATION).toContain(
        `grant execute on function public.${fn} to service_role;`
      );
    }
    expect(MIGRATION).toMatch(/vault\.create_secret\(p_p12_base64/);
    expect(MIGRATION).not.toMatch(/p12_base64\s+text not null/);
  });

  it("la numeración bloquea la fila del punto de emisión y nunca usa una secuencia", () => {
    expect(MIGRATION).toMatch(/from public\.sri_emission_points[\s\S]{0,200}for update;/);
    expect(MIGRATION).not.toMatch(/create sequence/i);
  });
});
