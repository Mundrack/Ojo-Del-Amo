import { describe, expect, it } from "vitest";
import es from "@/messages/es.json";
import { withoutPanelMessages } from "@/lib/i18n/panel-messages-pure";

/**
 * H33 (mensajes por página): la web pública manda al navegador todos sus
 * textos menos los del panel; el guardián de punta a punta está en
 * tests/e2e/rendimiento.spec.ts.
 */
describe("mensajes por página (H33)", () => {
  it("la web recibe todos los namespaces menos el del panel", () => {
    const web = withoutPanelMessages(es);
    expect("admin" in web).toBe(false);
    expect(Object.keys(web).sort()).toEqual(
      Object.keys(es)
        .filter((namespace) => namespace !== "admin")
        .sort()
    );
    expect(web.errors).toEqual(es.errors);
  });

  it("los textos del panel son la mayor parte del archivo", () => {
    const size = (m: unknown) => JSON.stringify(m).length;
    expect(size(withoutPanelMessages(es))).toBeLessThan(size(es) / 2);
  });
});
