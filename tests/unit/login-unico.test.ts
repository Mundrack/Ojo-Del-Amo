import { describe, expect, it } from "vitest";
import { destinationAfterLogin, isPanelRole, loginEmail } from "@/lib/login-pure";
import { BRAND } from "@/lib/brand";

describe("Login único (G01)", () => {
  it("el admin va al panel, o a la pantalla del panel que pidió", () => {
    expect(destinationAfterLogin("admin", "/pedido")).toBe("/admin");
    expect(destinationAfterLogin("admin", null)).toBe("/admin");
    expect(destinationAfterLogin("admin", "/admin/ordenes?f=1")).toBe(
      "/admin/ordenes?f=1"
    );
  });

  it("el cliente vuelve a donde estaba y nunca entra al panel", () => {
    expect(destinationAfterLogin("cliente", "/mis-pedidos")).toBe("/mis-pedidos");
    expect(destinationAfterLogin("cliente", null)).toBe("/pedido");
    expect(destinationAfterLogin("cliente", "/admin")).toBe("/");
    expect(destinationAfterLogin(null, "/admin/datos")).toBe("/");
  });

  it("un next externo o raro se ignora (sin open redirect)", () => {
    expect(destinationAfterLogin("cliente", "https://otro.sitio")).toBe("/pedido");
    expect(destinationAfterLogin("admin", "//otro.sitio/admin")).toBe("/admin");
    expect(destinationAfterLogin("cliente", "/administrador")).toBe("/administrador");
  });

  it("solo los roles del panel entran: el dueño y, desde G03, el personal", () => {
    expect(isPanelRole("admin")).toBe(true);
    expect(isPanelRole("personal")).toBe(true);
    expect(isPanelRole("cliente")).toBe(false);
    expect(isPanelRole(null)).toBe(false);
    expect(destinationAfterLogin("personal", "/admin/ordenes")).toBe("/admin/ordenes");
    expect(destinationAfterLogin("personal", "/mis-pedidos")).toBe("/admin");
  });

  it("«Admin» es el correo del admin de la marca; lo demás va tal cual", () => {
    expect(loginEmail(" Admin ")).toBe(`admin@${BRAND.adminEmailDomain}`);
    expect(loginEmail("ana@correo.com ")).toBe("ana@correo.com");
  });
});
