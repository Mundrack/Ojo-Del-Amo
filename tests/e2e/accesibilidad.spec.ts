import AxeBuilder from "@axe-core/playwright";
import { expect, test, type Page } from "@playwright/test";
import { HAS_ADMIN, loginAdmin, NO_ADMIN_REASON, settle } from "./helpers";

/**
 * H33 (A11Y-01 a 05 de docs/11, regla E7): axe-core revisa las reglas de
 * WCAG 2.1 A y AA en la web y en el panel, con los dos temas. Es el mismo
 * motor que usa Lighthouse para su nota de accesibilidad.
 *
 * Sin excepciones desde B9.4: el dueño aprobó los cinco ajustes visuales de
 * DR30 (el dorado del tema claro, los grises del texto de apoyo, el
 * subrayado de los enlaces dentro de un texto, la zona de toque del pie y el
 * título de la portada sin animación), y desde T11 también se piden las
 * reglas nuevas de WCAG 2.2 AA (`wcag22aa`). Desde B9.4, además, el aviso de
 * un campo con error en los formularios del panel (marca, mensaje y foco).
 */
const WCAG = ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"];
// La entrada más larga (Hero) termina a los 2,6 s de hidratar; queda margen.
// Es la única espera fija que queda a propósito (docs/43 §5): Framer Motion
// no deja ninguna marca al terminar y la opacidad se anima también con
// `prefers-reduced-motion`.
const ANIMATIONS_MS = 3500;
const PUBLIC_PAGES = [
  "/",
  "/menu",
  "/pedido",
  "/mis-pedidos",
  "/privacidad",
  "/login",
  "/registro",
];
const ADMIN_PAGES = [
  "/admin",
  "/admin/ordenes",
  "/admin/menu",
  "/admin/inventario",
  "/admin/finanzas",
  "/admin/marketing",
  // Mapa por sectores (2026-10-15): chips, el aviso, la tabla con sus botones y el mapa.
  "/admin/marketing/sectores",
  "/admin/configuracion",
  // G02b: cajas y el tablero del árbol (el tablero solo si el módulo está encendido).
  "/admin/gerencia/sucursales",
  // 2.3: el historial de órdenes (filtros y tabla).
  "/admin/gerencia/ordenes",
  // 3.2: Gerencia → Facturación (grupos, filtros y la lista).
  "/admin/gerencia/facturacion",
];

type Theme = "light" | "dark";

async function useTheme(page: Page, theme: Theme) {
  await page.addInitScript((t) => {
    try {
      localStorage.setItem("theme", t);
    } catch {
      /* sin almacenamiento: queda el tema claro */
    }
  }, theme);
}

/** Violaciones de una página, resumidas como «ruta · regla · elemento». */
async function violationsOn(page: Page, path: string): Promise<string[]> {
  await page.goto(path);
  // Lote 6 (r4): el margen se cuenta desde que React toma la página, como
  // dice ANIMATIONS_MS, no desde el «load».
  await settle(page);
  // Las entradas animadas pasan por opacidades intermedias: axe mediría un
  // contraste que nadie ve. Se espera a que terminen.
  await page.waitForTimeout(ANIMATIONS_MS);
  const { violations } = await new AxeBuilder({ page }).withTags(WCAG).analyze();
  return violations.flatMap((v) =>
    v.nodes.map((n) => `${path} · ${v.id} · ${n.target.join(" ")}`)
  );
}

for (const theme of ["light", "dark"] as const) {
  test(`la web pública cumple WCAG 2.2 AA según axe (tema ${theme})`, async ({
    page,
  }) => {
    test.setTimeout(90_000);
    await useTheme(page, theme);
    const found: string[] = [];
    for (const path of PUBLIC_PAGES) found.push(...(await violationsOn(page, path)));
    expect(found).toEqual([]);
  });

  test(`el panel cumple WCAG 2.2 AA según axe (tema ${theme})`, async ({ page }) => {
    test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
    test.setTimeout(120_000);
    await useTheme(page, theme);
    await loginAdmin(page);
    const found: string[] = [];
    for (const path of ADMIN_PAGES) found.push(...(await violationsOn(page, path)));
    expect(found).toEqual([]);
  });
}

/**
 * B9.4 (regla F2): un formulario del panel que valida en el navegador marca
 * el campo, deja el aviso debajo (enlazado con `aria-describedby`) y le da el
 * foco; corregirlo lo borra. El foco entra en la ventana al abrirla. No se
 * guarda nada: la ventana se cierra con Esc sin enviar.
 */
const FIELD_ERROR_FORMS = [
  // D110: el botón pasó de «Nuevo item» a «Nuevo insumo».
  { path: "/admin/inventario", open: "Nuevo insumo", submit: "Agregar" },
  { path: "/admin/menu", open: "Nuevo plato", submit: "Crear plato" },
];

for (const theme of ["light", "dark"] as const) {
  test(`un campo del panel con error queda marcado, con su aviso, y recibe el foco (tema ${theme})`, async ({
    page,
  }) => {
    test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
    test.setTimeout(90_000);
    await useTheme(page, theme);
    await loginAdmin(page);
    for (const form of FIELD_ERROR_FORMS) {
      await page.goto(form.path);
      await settle(page);
      await page.getByRole("button", { name: form.open, exact: true }).click();
      const dialog = page.getByRole("dialog");
      await expect(dialog.locator(":focus")).toHaveCount(1);
      await dialog.getByRole("button", { name: form.submit, exact: true }).click();
      const field = page.locator(":focus");
      await expect(field).toHaveAttribute("aria-invalid", "true");
      const describedBy = await field.getAttribute("aria-describedby");
      await expect(page.locator(`[id="${describedBy}"]`)).toHaveText("Nombre requerido");
      // Con el aviso a la vista, la ventana también cumple (el contraste del rojo).
      const { violations } = await new AxeBuilder({ page })
        .include('[role="dialog"]')
        .withTags(WCAG)
        .analyze();
      expect(violations.map((v) => `${form.path} · ${v.id}`)).toEqual([]);
      await field.pressSequentially("Prueba");
      await expect(dialog.locator('[aria-invalid="true"]')).toHaveCount(0);
      await expect(dialog.getByTestId("field-error")).toHaveCount(0);
      await page.keyboard.press("Escape");
      await expect(dialog).toBeHidden();
    }
  });
}
