import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { deletionNotice } from "@/lib/account-deletion-pure";
import { latestFunctionBody } from "./migraciones";

/**
 * F-369: «Eliminar mi cuenta» dice la verdad sobre las facturas. La base ya
 * devolvía `invoices_notice` cuando quedan facturas (se conservan 7 años por
 * obligación tributaria, `docs/22` §2.8) y la web no lo mostraba; el texto de
 * la tarjeta prometía que todo quedaba sin los datos personales.
 */
const LOCALES = ["es", "en", "de", "fr", "it", "pt", "zh"] as const;
const PANEL = readFileSync("components/public/AccountPanel.tsx", "utf8");
const NOTICE =
  "Tus facturas electrónicas se conservan 7 años por obligación tributaria, ya sin vínculo con tu cuenta.";

describe("el aviso de las facturas al eliminar la cuenta (F-369)", () => {
  it("es el que redactó la base, solo si salió bien y lo trae", () => {
    expect(deletionNotice({ ok: true, invoices_kept: 2, invoices_notice: NOTICE })).toBe(
      NOTICE
    );
    expect(deletionNotice({ ok: true, invoices_notice: `  ${NOTICE} ` })).toBe(NOTICE);
    expect(
      deletionNotice({ ok: true, invoices_kept: 0, invoices_notice: null })
    ).toBeNull();
    expect(deletionNotice({ ok: true, invoices_notice: "   " })).toBeNull();
    expect(deletionNotice({ ok: false, invoices_notice: NOTICE })).toBeNull();
    expect(deletionNotice(null)).toBeNull();
    expect(deletionNotice("texto")).toBeNull();
  });

  it("la base lo sigue devolviendo con ese texto, y la web lo muestra tal cual", () => {
    expect(latestFunctionBody("delete_my_account")).toContain(`'${NOTICE}'`);
    expect(PANEL).toContain("const notice = deletionNotice(result);");
    expect(PANEL).toContain("if (notice) toast.info(notice");
  });

  it("el texto de la tarjeta nombra las facturas en los 7 idiomas", () => {
    for (const l of LOCALES) {
      const messages = JSON.parse(readFileSync(`messages/${l}.json`, "utf8")) as {
        account: { delete_hint: string };
      };
      expect(messages.account.delete_hint, l).toMatch(
        /factur|fatur|invoice|Rechnung|fattur|发票/i
      );
      expect(messages.account.delete_hint, l).toMatch(/7/);
    }
  });
});
