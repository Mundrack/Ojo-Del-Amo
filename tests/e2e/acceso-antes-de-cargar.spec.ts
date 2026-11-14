import { expect, test } from "@playwright/test";

/**
 * Los formularios de acceso se envían con JavaScript. Si alguien tocaba el
 * botón antes de que la página terminara de cargar, el navegador hacía su
 * envío nativo, recargaba la misma página y se perdía lo escrito, sin aviso
 * (visto en producción el 15-oct). Ahora el botón nace deshabilitado en el
 * HTML del servidor (`useHydrated`) y se habilita al cargar.
 */
const PAGES = ["/login", "/registro", "/recuperar-contrasena"];

/** La etiqueta del botón de envío tal como la manda el servidor. */
function submitTag(html: string): string | undefined {
  return html.match(/<button[^>]*type="submit"[^>]*>/)?.[0];
}

for (const path of PAGES) {
  test(`${path}: el botón de envío espera a que la página cargue`, async ({
    page,
    request,
  }) => {
    const tag = submitTag(await (await request.get(path)).text());
    expect(tag, "el servidor manda el formulario").toBeDefined();
    expect(tag).toMatch(/\sdisabled(=""|\s|>)/);
    await page.goto(path);
    await expect(page.locator('button[type="submit"]').first()).toBeEnabled({
      timeout: 20_000,
    });
  });
}
