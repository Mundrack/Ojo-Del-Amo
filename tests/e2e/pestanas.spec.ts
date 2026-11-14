import { expect, test, type Locator, type Page } from "@playwright/test";
import { HAS_ADMIN, loginAdmin, NO_ADMIN_REASON } from "./helpers";

/**
 * Pestañas que no se esconden (fila 2.2 del plan de la fase 2). Antes, en
 * Configuración se escondían 2 pestañas en 1280 px, 5 en 1024 px y en el
 * celular solo se veían 3, sin señal de que había más. Ahora: en la PC y la
 * tableta bajan a otra fila (máximo 2 filas en laptop y 3 en tableta) y en el
 * celular hay un selector con la lista completa. Solo en la CI (Supabase
 * local); no escribe nada en la base.
 */
const PHONE = { width: 390, height: 844 };
const TABLET = { width: 1024, height: 768 };
/** Tableta en vertical: con el menú lateral, al contenido le quedan ~27rem. */
const TABLET_PORTRAIT = { width: 820, height: 1180 };
const LAPTOP = { width: 1280, height: 800 };
const MAX_ROWS_TABLET = 3;
const MAX_ROWS_LAPTOP = 2;
/**
 * Elegir en el selector espera a que el servidor arme la pantalla: con los
 * datos que dejan las demás pruebas, Anual → Vacaciones tarda unos 4 s en la
 * base local (más que los 5 s por defecto cuando la máquina está cargada).
 */
const NAV_TIMEOUT_MS = 20_000;

/** Configuración en sus cuatro grupos, en el orden en que se ven. */
const CONFIG_GROUPS: { group: string; tabs: [string, string][] }[] = [
  {
    group: "El negocio",
    tabs: [
      ["Negocio", "/admin/configuracion"],
      ["Operación", "/admin/configuracion/operacion"],
      ["Envíos", "/admin/configuracion/envios"],
    ],
  },
  {
    group: "Cobros y facturas",
    tabs: [
      ["Pagos", "/admin/configuracion/pagos"],
      ["Facturación", "/admin/configuracion/facturacion"],
    ],
  },
  {
    group: "Clientes",
    tabs: [
      ["Marketing", "/admin/configuracion/marketing"],
      ["Datos y retención", "/admin/configuracion/datos"],
      ["Avisos", "/admin/configuracion/avisos"],
    ],
  },
  {
    group: "Sistema",
    tabs: [
      ["Módulos", "/admin/configuracion/modulos"],
      ["Seguridad", "/admin/configuracion/seguridad"],
      ["Idiomas", "/admin/configuracion/idiomas"],
      ["Integraciones", "/admin/configuracion/integraciones"],
      ["IA", "/admin/configuracion/ia"],
      ["Automatizaciones", "/admin/configuracion/automatizaciones"],
    ],
  },
];
const CONFIG_TABS = CONFIG_GROUPS.flatMap((g) => g.tabs);

/** Las ocho secciones con pestañas y su barra (la activa es la de la ruta). */
const SECTIONS: { path: string; testId: string }[] = [
  { path: "/admin/activos", testId: "assets-tabs" },
  { path: "/admin/configuracion", testId: "config-tabs" },
  { path: "/admin/contabilidad", testId: "accounting-tabs" },
  { path: "/admin/finanzas", testId: "finance-tabs" },
  { path: "/admin/gastos/stock", testId: "expenses-tabs" },
  { path: "/admin/gerencia", testId: "management-tabs" },
  { path: "/admin/marketing", testId: "marketing-tabs" },
  { path: "/admin/rrhh", testId: "hr-tabs" },
];

/**
 * Solo lo visible: el streaming de React puede dejar un momento una copia
 * oculta de cada bloque y el modo estricto falla con las dos («copia
 * oculta» en docs/10).
 */
const onScreen = (page: Page, testId: string) =>
  page.getByTestId(testId).filter({ visible: true });

/** La dirección exacta, con o sin consulta. */
const urlOf = (path: string) =>
  new RegExp(`${path.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}(\\?.*)?$`);

/** Cuántas filas ocupan las pestañas visibles de una barra. */
function tabRows(nav: Locator): Promise<number> {
  return nav.evaluate((el) => {
    const tops = new Set<number>();
    for (const a of el.querySelectorAll("a")) {
      const box = a.getBoundingClientRect();
      if (box.width > 0) tops.add(Math.round(box.top));
    }
    return tops.size;
  });
}

/** true si ninguna pestaña queda fuera de la barra ni de la pantalla. */
function nothingHidden(nav: Locator): Promise<boolean> {
  return nav.evaluate((el) => {
    const width = document.documentElement.clientWidth;
    const links = [...el.querySelectorAll("a")].map((a) => a.getBoundingClientRect());
    return (
      el.scrollWidth <= el.clientWidth &&
      links.length > 0 &&
      links.every((box) => box.width > 0 && box.left >= 0 && box.right <= width)
    );
  });
}

/** true si la página no se desplaza de lado. */
function noSideScroll(page: Page): Promise<boolean> {
  return page.evaluate(
    () => document.documentElement.scrollWidth <= document.documentElement.clientWidth
  );
}

test.describe("celular", () => {
  test.use({ viewport: PHONE });

  test("Configuración se recorre entera con el selector, con sus cuatro grupos", async ({
    page,
  }) => {
    test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
    test.setTimeout(120_000);
    await loginAdmin(page);
    await page.goto("/admin/configuracion");
    const nav = onScreen(page, "config-tabs");
    // Las filas de la PC no se ven: el selector es la única vía y no esconde nada.
    await expect(nav.getByRole("link")).toHaveCount(0);
    const select = onScreen(page, "config-tabs-select");
    await expect(select).toBeVisible();
    // El selector tiene su nombre visible (la etiqueta encima).
    await expect(select).toHaveAccessibleName("Pestañas de Configuración");
    await expect(select).toHaveValue("/admin/configuracion");
    const groups = select.locator("optgroup");
    await expect(groups).toHaveCount(CONFIG_GROUPS.length);
    for (const [i, { group, tabs }] of CONFIG_GROUPS.entries()) {
      await expect(groups.nth(i)).toHaveAttribute("label", group);
      await expect(groups.nth(i).locator("option")).toHaveText(
        tabs.map(([name]) => name)
      );
    }
    expect(await noSideScroll(page)).toBe(true);

    // Cada pestaña se alcanza desde el selector y queda elegida al llegar.
    for (const [, href] of [...CONFIG_TABS.slice(1), CONFIG_TABS[0]]) {
      await onScreen(page, "config-tabs-select").selectOption(href);
      await expect(page).toHaveURL(urlOf(href), { timeout: NAV_TIMEOUT_MS });
      await expect(onScreen(page, "config-tabs-select")).toHaveValue(href);
    }
  });

  test("las demás secciones, las subpestañas y los filtros de Órdenes también usan el selector", async ({
    page,
  }) => {
    test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
    test.setTimeout(120_000);
    await loginAdmin(page);
    for (const { path, testId } of SECTIONS) {
      await page.goto(path);
      const select = onScreen(page, `${testId}-select`);
      await expect(select, path).toBeVisible();
      await expect(select, path).toHaveValue(path);
      expect(await select.locator("option").count(), path).toBeGreaterThan(1);
      await expect(onScreen(page, testId).getByRole("link"), path).toHaveCount(0);
    }

    // Subpestañas de RRHH: las tres vistas de «Anual y salidas».
    await page.goto("/admin/rrhh/anual");
    const annual = onScreen(page, "annual-views-select");
    await expect(annual.locator("option")).toHaveText([
      "Salidas",
      "Vacaciones",
      "Utilidades",
    ]);
    await annual.selectOption({ label: "Vacaciones" });
    await expect(page).toHaveURL(/\/admin\/rrhh\/anual\?vista=vacaciones$/, {
      timeout: NAV_TIMEOUT_MS,
    });

    // Subpestañas de Finanzas: los periodos del Contraste.
    await page.goto("/admin/finanzas/comparativo");
    const modes = onScreen(page, "compare-modes-select");
    await expect(modes.locator("option")).toHaveCount(7);
    await modes.selectOption({ label: "7 días" });
    await expect(page).toHaveURL(/\/admin\/finanzas\/comparativo\?modo=7d$/, {
      timeout: NAV_TIMEOUT_MS,
    });

    // Filtros de Órdenes: la lista completa (con Reservas, 6.1 B), y elegir uno filtra.
    await page.goto("/admin/ordenes");
    const filters = onScreen(page, "orders-filters-select");
    await expect(filters.locator("option")).toHaveCount(10);
    await expect(filters.locator("option").last()).toHaveText(/^Reservas/);
    await expect(filters).toHaveValue("/admin/ordenes");
    await filters.selectOption({ label: "Sin pagar" });
    await expect(page).toHaveURL(/\/admin\/ordenes\?estado=sin_pagar$/, {
      timeout: NAV_TIMEOUT_MS,
    });
    await expect(onScreen(page, "orders-filters-select")).toHaveValue(
      "/admin/ordenes?estado=sin_pagar"
    );
    expect(await noSideScroll(page)).toBe(true);
  });
});

test.describe("tableta", () => {
  test.use({ viewport: TABLET });

  test("Configuración: las 14 pestañas a la vista en sus grupos, sin deslizar, y la activa marcada", async ({
    page,
  }) => {
    test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
    await loginAdmin(page);
    await page.goto("/admin/configuracion");
    const nav = onScreen(page, "config-tabs");
    await expect(nav.getByRole("link")).toHaveCount(CONFIG_TABS.length);
    for (const { group, tabs } of CONFIG_GROUPS) {
      const box = nav.getByRole("group", { name: group });
      await expect(box).toBeVisible();
      for (const [name, href] of tabs) {
        await expect(box.getByRole("link", { name, exact: true })).toHaveAttribute(
          "href",
          href
        );
      }
    }
    expect(await nothingHidden(nav)).toBe(true);
    expect(await noSideScroll(page)).toBe(true);
    expect(await tabRows(nav)).toBeLessThanOrEqual(MAX_ROWS_TABLET);

    // Una sola activa, con aria-current, y se mueve al cambiar de pestaña.
    await expect(nav.locator('[aria-current="page"]')).toHaveCount(1);
    await expect(nav.getByRole("link", { name: "Negocio", exact: true })).toHaveAttribute(
      "aria-current",
      "page"
    );
    await nav.getByRole("link", { name: "Automatizaciones", exact: true }).click();
    await expect(page).toHaveURL(urlOf("/admin/configuracion/automatizaciones"), {
      timeout: NAV_TIMEOUT_MS,
    });
    await expect(
      nav.getByRole("link", { name: "Automatizaciones", exact: true })
    ).toHaveAttribute("aria-current", "page");
    await expect(nav.locator('[aria-current="page"]')).toHaveCount(1);
    await expect(
      nav.getByRole("link", { name: "Negocio", exact: true })
    ).not.toHaveAttribute("aria-current", "page");
  });
});

for (const [size, viewport, maxRows] of [
  ["laptop", LAPTOP, MAX_ROWS_LAPTOP],
  ["tableta", TABLET, MAX_ROWS_TABLET],
] as const) {
  test(`${size}: las ocho secciones y los filtros de Órdenes no esconden nada (máximo ${maxRows} filas)`, async ({
    page,
  }) => {
    test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
    test.setTimeout(120_000);
    await page.setViewportSize(viewport);
    await loginAdmin(page);
    const bars = [...SECTIONS, { path: "/admin/ordenes", testId: "orders-filters" }];
    for (const { path, testId } of bars) {
      await page.goto(path);
      const nav = onScreen(page, testId);
      await expect(nav.getByRole("link").first(), path).toBeVisible();
      await expect(onScreen(page, `${testId}-select`), path).toBeHidden();
      expect(await nothingHidden(nav), path).toBe(true);
      expect(await tabRows(nav), path).toBeLessThanOrEqual(maxRows);
      await expect(nav.locator('[aria-current="page"]'), path).toHaveCount(1);
    }
  });
}

// Con el menú del panel en cajón bajo `lg` (fila 2.1), la tableta en vertical
// tiene todo el ancho: Configuración muestra sus cuatro grupos en filas (el
// selector queda para cuando la barra mide menos de 36rem, como en el celular).
test("tableta en vertical: ninguna barra pasa de 3 filas, tampoco la de Configuración", async ({
  page,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  await page.setViewportSize(TABLET_PORTRAIT);
  await loginAdmin(page);
  await page.goto("/admin/configuracion");
  await expect(onScreen(page, "config-tabs-select")).toBeHidden();
  await expect(onScreen(page, "config-tabs").getByRole("link")).toHaveCount(
    CONFIG_TABS.length
  );
  const bars = [...SECTIONS, { path: "/admin/ordenes", testId: "orders-filters" }];
  for (const { path, testId } of bars) {
    await page.goto(path);
    const nav = onScreen(page, testId);
    await expect(nav.getByRole("link").first(), path).toBeVisible();
    expect(await nothingHidden(nav), path).toBe(true);
    expect(await tabRows(nav), path).toBeLessThanOrEqual(MAX_ROWS_TABLET);
  }
  expect(await noSideScroll(page)).toBe(true);
});
