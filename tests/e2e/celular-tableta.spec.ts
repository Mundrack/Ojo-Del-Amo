import { expect, test, type Locator, type Page } from "@playwright/test";
import {
  addDish,
  fillContact,
  nextStep,
  openDish,
  pickTable,
  startOrder,
} from "./guided";
import { CONFIG_SECTIONS } from "@/lib/config-sections";
import {
  acceptNotice,
  createTestDishes,
  deleteTestDishes,
  deleteTestOrders,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  NO_SERVICE_REASON,
  ownerRpc,
  settle,
} from "./helpers";
import { expectMoreMenuInView, openMoreMenu } from "./more-menu";
import { expectFits } from "./overflow";

/**
 * Celular y tableta (fila 2.1 del plan de la fase 2, docs/07): las pantallas
 * que más usa el dueño en un teléfono (390 × 844, su iPhone), en una tableta
 * vertical (820 × 1180) y en una horizontal (1180 × 820), las tres táctiles
 * (`hasTouch`), y una PC con ratón (1366 × 768) para el caso inverso.
 *
 * Comprueba que la página nunca se desliza de lado; que al abrir una ventana
 * el fondo no se mueve y se libera al cerrarla (vuelve a donde estaba, o
 * arriba si se cambió de página); que una ventana que el ancho esconde se
 * cierra al girar o agrandar la pantalla; que el botón de seguir (cada paso
 * del pedido guiado, nueva orden) está dentro de lo visible y nada lo tapa;
 * que con puntero táctil los campos tienen letra de 16 px (sin zoom del
 * iPhone) y los botones miden 44 px, y con ratón conservan su tamaño; y que
 * el aviso de bienvenida no tapa las tarjetas del tipo de pedido, el botón de
 * seguir, el final de la página ni el resumen pegado de la carta (6.1).
 *
 * Puntero grueso: con Playwright 1.64 y su Chromium, `hasTouch: true` hace
 * que se cumpla `(pointer: coarse)` (y `hover: none`); en cambio
 * `Emulation.setEmulatedMedia` con `pointer` se ignora sin error. Por eso las
 * tabletas son táctiles y cada medición de toque lo confirma antes
 * (`expectCoarsePointer`). Firefox y WebKit no se prueban.
 *
 * Sin esperas fijas: lo que se anima se espera hasta que quede quieto
 * (`expectSettled`) y la rueda, hasta que el navegador procesó su evento
 * (`wheelAt`). No crea datos: el pedido se recorre hasta «Confirmar pedido»
 * sin tocarlo y «Nueva orden» se cierra sin guardar. La excepción es F-487
 * (5-nov): el menú «Más» de un ticket con dos platos, al pie de la pantalla,
 * abre hacia arriba y no lo recorta la tarjeta; su pedido y su plato de
 * prueba se borran al terminar. El panel, solo en la CI (Supabase local); la
 * web pública corre en cualquier lado.
 */
const DISH = "Rack de Cordero";
const PHONE = { width: 390, height: 844 };
const TABLET_PORTRAIT = { width: 820, height: 1180 };
const TABLET_LANDSCAPE = { width: 1180, height: 820 };
const DESKTOP = { width: 1366, height: 768 };
/** Desde aquí (`lg` de Tailwind) la carta lleva el resumen al lado y el panel no tiene cajón. */
const LG = 1024;
/** Desde aquí (`md`) la portada muestra el indicador «Descubre». */
const MD = 768;
/** Medidas mínimas con puntero táctil (`--ojo-tap-min` y `--ojo-field-font-min`). */
const MIN_TAP_PX = 44;
const MIN_FIELD_FONT_PX = 16;
/** `top-24` (6rem): donde queda pegado el resumen de la carta en PC (StepMenu). */
const SUMMARY_STICKY_TOP_PX = 96;
/** Redondeo del navegador en las medidas, en px. */
const ROUNDING_PX = 1;
/** Cuánto se baja la página antes de abrir una ventana y cuánto empuja la rueda. */
const SCROLLED_PX = 400;
/** En el panel, poco: «Nueva orden» está arriba y tiene que seguir a la vista. */
const PANEL_SCROLLED_PX = 80;
/** Las 13 pestañas de Configuración, una tras otra (B6.4). */
const CONFIG_TIMEOUT_MS = 120_000;
const WHEEL_PX = 800;
/** Un punto sobre el velo (o la cabecera del cajón), lejos del contenido de la ventana. */
const WHEEL_POINT = { x: 10, y: 10 };
/** Cuántas pantallas de alto tiene el relleno que alarga una página corta del panel. */
const FILLER_SCREENS = 3;
/** Distancia al borde de los puntos que revisa `expectUncovered` (dentro aunque sea redondo). */
const EDGE_INSET_PX = 3;
/** La categoría con más platos de la carta de la base (Bebidas, 11). */
const TALL_CATEGORY = "bebidas";
/** El precio del plato de prueba del ticket de F-487 (USD; no se cobra). */
const TICKET_DISH_PRICE = 5;
/** Los cuatro caminos del pedido guiado (las tarjetas del primer paso). */
const ORDER_TYPES = ["restaurante", "para_llevar", "domicilio", "reserva"] as const;

/** Nombres accesibles de la interfaz en español (messages/es.json). */
const SUMMARY_NAME = "Tu pedido";
const DRAWER_NAME = "Administración";

/**
 * Teléfonos de 320 a 430 px de ancho: el dueño pidió que se vea bien en
 * cualquier teléfono, no en un modelo (15-oct). 320 es el más angosto que
 * sigue en uso; 430, el más ancho antes de una tableta.
 */
const PHONES = [
  { width: 320, height: 568 },
  { width: 360, height: 800 },
  PHONE,
  { width: 430, height: 932 },
];

const SIZES = [
  ...PHONES.map((viewport) => ({ name: `teléfono de ${viewport.width} px`, viewport })),
  { name: "tableta vertical", viewport: TABLET_PORTRAIT },
  { name: "tableta horizontal", viewport: TABLET_LANDSCAPE },
] as const;

// ── Ayudas ──────────────────────────────────────────────────────────────────

/** La página entera no se desliza de lado (lo que no cabe se desliza en su caja). */
async function expectNoSideScroll(page: Page, where: string) {
  const { scroll, client } = await page.evaluate(() => ({
    scroll: document.documentElement.scrollWidth,
    client: document.documentElement.clientWidth,
  }));
  expect(scroll, `${where}: ${scroll}px de ancho en ${client}px`).toBeLessThanOrEqual(
    client + ROUNDING_PX
  );
}

function pageScrollY(page: Page) {
  return page.evaluate(() => Math.round(window.scrollY));
}

/** Baja la página sin la animación suave del <html>. */
async function scrollPageTo(page: Page, top: number) {
  await page.evaluate((y) => window.scrollTo({ top: y, behavior: "instant" }), top);
}

/**
 * Baja la página a `top` y comprueba que bajó: una prueba de «vuelve a donde
 * estaba» no prueba nada si la página nunca se movió.
 */
async function scrollDownTo(page: Page, top: number): Promise<number> {
  await scrollPageTo(page, top);
  await expect.poll(() => pageScrollY(page), { message: "la página bajó" }).toBe(top);
  return top;
}

/**
 * Alarga la página con un relleno al final del <body>, fuera de React: así
 * se puede bajar aunque la base de la CI tenga pocas órdenes. Sobrevive a la
 * navegación del lado del cliente, lo que sirve para ver si la página nueva
 * abre arriba.
 */
async function makePageTall(page: Page) {
  await page.evaluate((screens) => {
    const filler = document.createElement("div");
    filler.dataset.testid = "e2e-filler";
    filler.style.height = `${screens * window.innerHeight}px`;
    document.body.append(filler);
  }, FILLER_SCREENS);
}

/** Dónde se ve el <h1> de la página: si el fondo se moviera, cambiaría. */
function headingTop(page: Page) {
  return page.evaluate(
    () => document.querySelector("h1")?.getBoundingClientRect().top ?? 0
  );
}

/** true si el elemento no se movió ni cambió de tamaño en dos cuadros seguidos. */
function isSettled(target: Locator) {
  return target.evaluate(
    (el) =>
      new Promise<boolean>((resolve) => {
        const a = el.getBoundingClientRect();
        requestAnimationFrame(() =>
          requestAnimationFrame(() => {
            const b = el.getBoundingClientRect();
            resolve(a.top === b.top && a.left === b.left && a.height === b.height);
          })
        );
      })
  );
}

/** Espera a que una ventana termine de entrar (resorte o zoom), sin tiempo fijo. */
async function expectSettled(target: Locator, what: string) {
  await expect
    .poll(() => isSettled(target), { message: `${what} quedó quieta` })
    .toBe(true);
}

/**
 * Mueve la rueda sobre (x, y) y espera a que el navegador haya procesado el
 * evento (dos cuadros después de recibirlo): lo que la rueda iba a mover ya
 * empezó a moverse.
 */
/**
 * T3 (B9.4): en WebKit con pantalla de celular Playwright no tiene rueda (ahí
 * se desplaza con el dedo, que no emula). Lo de la rueda queda en Chromium; en
 * WebKit se comprueba el bloqueo (overflow y position) y la vuelta al lugar.
 */
function canWheel(page: Page): boolean {
  return page.context().browser()?.browserType().name() !== "webkit";
}

async function wheelAt(page: Page, x: number, y: number) {
  type Waiting = Window & { __e2eWheel?: Promise<void> };
  await page.evaluate(() => {
    (window as Waiting).__e2eWheel = new Promise<void>((resolve) =>
      window.addEventListener(
        "wheel",
        () => requestAnimationFrame(() => requestAnimationFrame(() => resolve())),
        { once: true, capture: true, passive: true }
      )
    );
  });
  await page.mouse.move(x, y);
  await page.mouse.wheel(0, WHEEL_PX);
  await page.evaluate(() => (window as Waiting).__e2eWheel);
}

function lockState(page: Page) {
  return page.evaluate(() => ({
    html: getComputedStyle(document.documentElement).overflow,
    body: getComputedStyle(document.body).position,
  }));
}

/**
 * Con una ventana abierta: el fondo está bloqueado, no queda nada que
 * desplazar, la rueda sobre el velo no lo mueve y el <h1> sigue donde estaba.
 */
async function expectBackgroundStill(page: Page, topBefore: number) {
  expect(await lockState(page), "el fondo queda bloqueado").toEqual({
    html: "hidden",
    body: "fixed",
  });
  const room = await page.evaluate(
    () => document.documentElement.scrollHeight - document.documentElement.clientHeight
  );
  expect(room, "con el fondo bloqueado no hay nada que desplazar").toBeLessThanOrEqual(
    ROUNDING_PX
  );
  expect(await headingTop(page), "abrir no mueve el fondo").toBeCloseTo(topBefore, 0);
  if (!canWheel(page)) return;
  await wheelAt(page, WHEEL_POINT.x, WHEEL_POINT.y);
  expect(await headingTop(page), "la rueda no mueve el fondo").toBeCloseTo(topBefore, 0);
}

/** Al cerrar, el fondo se libera y la página vuelve a la altura de antes. */
async function expectBackgroundReleased(page: Page, scrolledBefore: number) {
  await expect.poll(async () => (await lockState(page)).body).not.toBe("fixed");
  await expect.poll(() => pageScrollY(page)).toBe(Math.round(scrolledBefore));
}

/** El elemento cabe entero dentro de la pantalla. */
async function expectFullyVisible(target: Locator, what: string) {
  await expect(target, what).toBeInViewport({ ratio: 1 });
}

/** Las medidas táctiles solo valen si el navegador dice que el puntero es grueso. */
async function expectCoarsePointer(page: Page) {
  const coarse = await page.evaluate(() => matchMedia("(pointer: coarse)").matches);
  expect(coarse, "hasTouch emula (pointer: coarse)").toBe(true);
}

/** Ningún campo visible tiene letra de menos de 16 px (el iPhone haría zoom). */
async function expectFieldFonts(scope: Locator) {
  await expectCoarsePointer(scope.page());
  const small = await scope.evaluate((root, min) => {
    const fields = root.querySelectorAll<HTMLElement>(
      'input:not([type="checkbox"]):not([type="radio"]):not([type="hidden"]):not([type="file"]), select, textarea'
    );
    return [...fields]
      .filter((f) => f.getClientRects().length > 0)
      .map((f) => ({
        field: f.outerHTML.slice(0, 80),
        px: parseFloat(getComputedStyle(f).fontSize),
      }))
      .filter((f) => f.px < min);
  }, MIN_FIELD_FONT_PX);
  expect(small, "campos con menos de 16 px").toEqual([]);
}

/** Todos los botones visibles del bloque miden al menos 44 px de alto. */
async function expectTapHeights(scope: Locator) {
  await expectCoarsePointer(scope.page());
  const short = await scope.evaluate((root, min) => {
    return [...root.querySelectorAll<HTMLElement>("button")]
      .filter((b) => b.getClientRects().length > 0 && !b.closest(".maplibregl-map"))
      .map((b) => ({
        button: (b.getAttribute("aria-label") ?? b.textContent ?? "").trim().slice(0, 40),
        px: b.getBoundingClientRect().height,
      }))
      .filter((b) => b.px + 0.5 < min);
  }, MIN_TAP_PX);
  expect(short, "botones de menos de 44 px").toEqual([]);
}

/**
 * Nada tapa el elemento: en su centro y junto a sus cuatro bordes (a 3 px,
 * dentro aunque sea redondo) lo que hay es el propio elemento. Ve también un
 * tapado parcial.
 */
async function expectUncovered(target: Locator, what: string) {
  const covered = await target.evaluate((el, inset) => {
    const r = el.getBoundingClientRect();
    const cx = r.left + r.width / 2;
    const cy = r.top + r.height / 2;
    const points = {
      centro: [cx, cy],
      arriba: [cx, r.top + inset],
      abajo: [cx, r.bottom - inset],
      izquierda: [r.left + inset, cy],
      derecha: [r.right - inset, cy],
    } as const;
    return Object.entries(points)
      .filter(([, [x, y]]) => {
        const hit = document.elementFromPoint(x, y);
        return hit === null || !el.contains(hit);
      })
      .map(([name]) => name);
  }, EDGE_INSET_PX);
  expect(covered, `${what} queda a la vista (puntos tapados)`).toEqual([]);
}

/** El resumen del pedido pegado de la carta en PC (el `<aside>` con nombre). */
function desktopSummary(page: Page) {
  return page.getByRole("complementary", { name: SUMMARY_NAME });
}

/** Dónde empieza el resumen pegado (su panel; el `<aside>` es la celda de la grilla). */
async function stickySummaryTop(page: Page) {
  const box = await desktopSummary(page).locator(":scope > div").boundingBox();
  return Math.round(box?.y ?? 0);
}

/** Mesa 3 y a la carta del pedido guiado (6.1), con el aviso ya aceptado. */
async function toMenu(page: Page) {
  await startOrder(page, "restaurante");
  await pickTable(page, 3);
}

/** La tarjeta del plato de prueba en la carta. */
function dishCard(page: Page) {
  return page.getByTestId("guided-dish-card").filter({ hasText: DISH }).first();
}

// ── Web pública ─────────────────────────────────────────────────────────────

for (const size of SIZES) {
  const wide = size.viewport.width >= LG;

  test.describe(`web pública en ${size.name} (${size.viewport.width}×${size.viewport.height})`, () => {
    test.use({ viewport: size.viewport, hasTouch: true });

    test("inicio, carta y pedido no se deslizan de lado; toque de 44 px y campos de 16 px", async ({
      page,
    }) => {
      await page.goto("/");
      await acceptNotice(page);
      await expectNoSideScroll(page, "inicio");
      // En el teléfono las cifras llegan hasta abajo: «Descubre» se les encimaba.
      if (size.viewport.width < MD)
        await expect(page.getByText("Descubre", { exact: true })).toBeHidden();
      await page.goto("/menu");
      await expectNoSideScroll(page, "carta");
      await page.goto("/pedido");
      await expectNoSideScroll(page, "pedido");
      await expectTapHeights(page.getByRole("main"));
      // Un paso con campos: la dirección y quién recibe.
      await page.goto("/pedido?tipo=domicilio");
      // Mientras llega el streaming, React puede tener una copia oculta de la
      // página: solo la que se ve (como `onScreen` de ordenes.spec, B6.8).
      await expect(page.locator('[data-testid="guided-address"]:visible')).toBeVisible();
      await expectNoSideScroll(page, "pedido a domicilio");
      await expectFieldFonts(page.getByRole("main"));
      await expectTapHeights(page.getByRole("main"));
    });

    test("el aviso de bienvenida no tapa el tipo de pedido ni el botón de seguir", async ({
      page,
    }) => {
      await page.goto("/pedido");
      await expect(page.getByTestId("welcome-notice")).toBeVisible();
      for (const type of ORDER_TYPES) {
        const card = page.getByTestId(`guided-type-${type}`);
        // La página reserva el alto del aviso: lo de abajo se alcanza desplazando.
        await card.scrollIntoViewIfNeeded();
        await expectUncovered(card, type);
      }
      await page.goto("/pedido?tipo=restaurante");
      await expect(page.getByTestId("welcome-notice")).toBeVisible();
      await expectUncovered(page.getByTestId("guided-next"), "el botón de seguir");
    });

    test("al final de /pedido, el aviso no tapa el pie de la página", async ({
      page,
    }) => {
      await page.goto("/pedido");
      const notice = page.getByTestId("welcome-notice");
      await expect(notice).toBeVisible();
      await scrollPageTo(page, 1_000_000);
      const footer = page.getByRole("contentinfo");
      const bottomOf = async (target: Locator) => {
        const box = await target.boundingBox();
        return box ? box.y + box.height : Infinity;
      };
      const noticeTop = async () => (await notice.boundingBox())?.y ?? -Infinity;
      await expect
        .poll(async () => (await bottomOf(footer)) - (await noticeTop()), {
          message: "el pie termina antes del aviso",
        })
        .toBeLessThanOrEqual(ROUNDING_PX);
      // Y sin el aviso, el último enlace del pie se puede tocar.
      await acceptNotice(page);
      await scrollPageTo(page, 1_000_000);
      await expectUncovered(footer.getByRole("link").last(), "el último enlace del pie");
    });

    test("la pantalla del plato deja el fondo quieto y «Agregar» a la vista", async ({
      page,
    }) => {
      await toMenu(page);
      await makePageTall(page);
      const card = dishCard(page);
      // Al centro de la pantalla: el clic no tiene que volver a desplazar la página.
      await card.evaluate((el) =>
        el.scrollIntoView({ block: "center", behavior: "instant" })
      );
      const scrolled = await pageScrollY(page);
      const top = await headingTop(page);
      await card.click();
      const sheet = page.getByTestId("guided-dish");
      await expect(sheet).toBeVisible();
      await expectFullyVisible(sheet.getByTestId("guided-add"), "«Agregar al pedido»");
      await expectSettled(sheet, "la pantalla del plato");
      await expectFieldFonts(sheet);
      await expectTapHeights(sheet);
      await expectBackgroundStill(page, top);
      await page.keyboard.press("Escape");
      await expect(sheet).toBeHidden();
      await expectBackgroundReleased(page, scrolled);
    });

    test("cada paso deja el botón de seguir a la vista hasta confirmar (sin confirmar)", async ({
      page,
    }) => {
      await toMenu(page);
      await openDish(page, DISH);
      await addDish(page);
      const next = page.getByTestId("guided-next");
      await expectFullyVisible(next, "seguir desde la carta");
      await nextStep(page);
      await expect(page.getByTestId("guided-review")).toBeVisible();
      await expectFullyVisible(next, "seguir desde «Tu pedido»");
      await expectTapHeights(page.getByRole("main"));
      await nextStep(page);
      await page.getByRole("button", { name: "Efectivo" }).first().click();
      await expectFullyVisible(next, "seguir desde el pago");
      await nextStep(page);
      await page.getByTestId("guided-billing-cf").click();
      await expectFullyVisible(next, "seguir desde el comprobante");
      await nextStep(page);
      await fillContact(page, "Prueba e2e celular", "0991234567");
      await expectFieldFonts(page.getByRole("main"));
      await expectTapHeights(page.getByRole("main"));
      await expectFullyVisible(next, "«Confirmar pedido»");
      await expect(next).toContainText("Confirmar pedido");
      await expectNoSideScroll(page, "confirmar");
      // No se confirma: la prueba no crea pedidos.
    });

    if (wide) {
      test("en la carta, el resumen queda pegado y el botón de seguir no queda bajo el aviso", async ({
        page,
      }) => {
        // Sin aceptar el aviso: es el caso que la tableta horizontal no veía.
        await page.goto("/pedido?tipo=restaurante");
        const notice = page.getByTestId("welcome-notice");
        await expect(notice).toBeVisible();
        await pickTable(page, 3);
        await openDish(page, DISH);
        await addDish(page);
        // Una categoría con muchos platos: la columna es alta y el resumen se pega.
        await page
          .locator(`[data-testid="guided-category-${TALL_CATEGORY}"]:visible`)
          .click();
        await makePageTall(page);
        await scrollDownTo(page, SCROLLED_PX);
        await expect
          .poll(() => stickySummaryTop(page), {
            message: "el resumen quedó pegado arriba",
          })
          .toBe(SUMMARY_STICKY_TOP_PX);
        await expect(desktopSummary(page).getByText(DISH)).toBeVisible();
        await expect(notice).toBeVisible();
        const next = page.getByTestId("guided-next");
        await expectFullyVisible(next, "el botón de seguir con el aviso a la vista");
        await expectUncovered(next, "el botón de seguir con el aviso a la vista");
      });
    }
  });
}

test.describe("teléfono: escribir en un campo", () => {
  test.use({ viewport: PHONE, hasTouch: true });

  test("el aviso de bienvenida se aparta mientras se escribe y vuelve al salir", async ({
    page,
  }) => {
    await page.goto("/pedido?tipo=domicilio");
    const notice = page.getByTestId("welcome-notice");
    await expect(notice).toBeVisible();
    await page.getByTestId("guided-address").focus();
    await expect(notice).toBeHidden();
    await page.getByRole("heading", { level: 1 }).click();
    await expect(notice).toBeVisible();
    await expectUncovered(
      notice.getByRole("button", { name: "Aceptar" }),
      "«Aceptar» del aviso"
    );
  });
});

test.describe("web pública: ventanas que el ancho esconde", () => {
  test.use({ hasTouch: true });

  test("el menú del celular se cierra al girar la tableta y la página vuelve a desplazarse", async ({
    page,
  }) => {
    await page.setViewportSize(TABLET_PORTRAIT);
    await page.goto("/");
    await acceptNotice(page);
    const scrolled = await scrollDownTo(page, SCROLLED_PX);
    await page.getByRole("banner").getByRole("button", { name: "Abrir menú" }).click();
    const close = page.getByRole("button", { name: "Cerrar", exact: true });
    await expect(close).toBeVisible();
    expect((await lockState(page)).body).toBe("fixed");
    // De lado, 1180 px ≥ lg: el menú y su botón desaparecen (`lg:hidden`). Desde
    // el pedido guiado (6.1) el menú de tres rayas llega hasta la tableta
    // vertical: entre md y lg los enlaces de escritorio no cabían.
    await page.setViewportSize(TABLET_LANDSCAPE);
    await expect(close).toBeHidden();
    await expectBackgroundReleased(page, scrolled);
    if (!canWheel(page)) return;
    await wheelAt(page, TABLET_LANDSCAPE.width / 2, TABLET_LANDSCAPE.height / 2);
    await expect
      .poll(() => pageScrollY(page), { message: "la rueda vuelve a bajar la página" })
      .toBeGreaterThan(scrolled);
  });

  test("la pantalla del plato sigue entera al girar la tableta", async ({ page }) => {
    await page.setViewportSize(TABLET_PORTRAIT);
    await toMenu(page);
    await openDish(page, DISH);
    const sheet = page.getByTestId("guided-dish");
    expect((await lockState(page)).body).toBe("fixed");
    // Horizontal: el plato pasa a dos columnas y «Agregar» sigue a la vista.
    await page.setViewportSize(TABLET_LANDSCAPE);
    await expectSettled(sheet, "la pantalla del plato");
    await expectFullyVisible(sheet.getByTestId("guided-add"), "«Agregar al pedido»");
    await expectNoSideScroll(page, "el plato de lado");
    await page.keyboard.press("Escape");
    await expect(sheet).toBeHidden();
    await expect.poll(async () => (await lockState(page)).body).not.toBe("fixed");
  });
});

test.describe("PC con ratón (1366 × 768)", () => {
  test.use({ viewport: DESKTOP });
  test.skip(
    ({ browserName }) => browserName === "webkit",
    "WebKit corre con el iPhone (tacto, T3): la PC con ratón la cubre Chromium"
  );

  test("los botones conservan su tamaño de diseño", async ({ page }) => {
    await page.goto("/pedido");
    await acceptNotice(page);
    const fine = await page.evaluate(() => matchMedia("(pointer: fine)").matches);
    expect(fine, "sin hasTouch el puntero es fino").toBe(true);
    // «Ordenar» de la barra de arriba: 36 px de diseño; con el dedo serían 44.
    // El botón dorado, no el «Ordenar» del menú de texto (el que lleva aria-label).
    const order = page
      .getByRole("banner")
      .getByRole("link", { name: "Ordenar" })
      .and(page.locator("[aria-label]"));
    const orderHeight = (await order.boundingBox())?.height ?? 0;
    expect(orderHeight).toBeGreaterThan(0);
    expect(orderHeight, "«Ordenar» no crece en la PC").toBeLessThan(MIN_TAP_PX);
  });
});

// ── Panel ───────────────────────────────────────────────────────────────────

/** Toda tabla visible está en una caja que se desliza de lado (o cabe). */
async function expectTablesSlide(page: Page, where: string) {
  const stuck = await page.evaluate(() =>
    [...document.querySelectorAll("table")]
      .filter((t) => t.getClientRects().length > 0)
      .filter((t) => {
        for (
          let el = t.parentElement;
          el && el !== document.body;
          el = el.parentElement
        ) {
          const x = getComputedStyle(el).overflowX;
          if (x === "auto" || x === "scroll") return false;
        }
        return t.getBoundingClientRect().right > document.documentElement.clientWidth;
      })
      .map((t) => t.outerHTML.slice(0, 80))
  );
  expect(stuck, `${where}: tablas que se salen de la pantalla`).toEqual([]);
}

/**
 * La caja que desplaza la carta de «Nueva orden» (la ventana entera en el
 * teléfono, la columna de la carta desde `md`): su posición, cuánto puede
 * bajar y el centro de su parte visible.
 */
function cartaScroller(search: Locator) {
  return search.evaluate((input) => {
    let el: HTMLElement | null = input.parentElement;
    while (el && !/(auto|scroll)/.test(getComputedStyle(el).overflowY))
      el = el.parentElement;
    if (!el) return null;
    const r = el.getBoundingClientRect();
    const top = Math.max(r.top, 0);
    const bottom = Math.min(r.bottom, window.innerHeight);
    return {
      scrollTop: el.scrollTop,
      room: el.scrollHeight - el.clientHeight,
      x: r.left + r.width / 2,
      y: (top + bottom) / 2,
    };
  });
}

/** Baja la caja de la carta `px` sin rueda (WebKit con pantalla de celular, T3). */
function scrollCartaBy(search: Locator, px: number) {
  return search.evaluate((input, delta) => {
    let el: HTMLElement | null = input.parentElement;
    while (el && !/(auto|scroll)/.test(getComputedStyle(el).overflowY))
      el = el.parentElement;
    el?.scrollBy({ top: delta, behavior: "instant" });
  }, px);
}

for (const size of SIZES) {
  const drawer = size.viewport.width < LG;

  test.describe(`panel en ${size.name} (${size.viewport.width}×${size.viewport.height})`, () => {
    test.use({ viewport: size.viewport, hasTouch: true });

    test("Órdenes (cocina), Caja, Inventario, Menú y el historial no se deslizan de lado", async ({
      page,
    }) => {
      test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
      await loginAdmin(page);
      for (const path of [
        "/admin/ordenes",
        "/admin/gerencia/caja",
        "/admin/inventario",
        // B6.4: las pantallas que el dueño más usa desde el celular (punto 17).
        "/admin/menu",
        // B6.5: el historial de Órdenes en Gerencia (con la siembra de B5).
        "/admin/gerencia/ordenes",
      ]) {
        await page.goto(path);
        await page.waitForLoadState("load");
        await expectNoSideScroll(page, path);
        await expectTablesSlide(page, path);
        await expectFieldFonts(page.locator("body"));
        await expectTapHeights(page.locator("body"));
      }
    });

    // B6.4 (punto 17 del dueño): Configuración desde el celular. Las pestañas
    // ya son un selector por grupos (fila 2.2); aquí, que ningún formulario se
    // deslice de lado ni deje un texto fuera de su caja.
    test("Configuración: ninguna pestaña se desliza de lado ni deja textos fuera", async ({
      page,
    }) => {
      test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
      test.setTimeout(CONFIG_TIMEOUT_MS);
      await loginAdmin(page);
      for (const section of CONFIG_SECTIONS) {
        const path = `/admin/configuracion${section.slug ? `/${section.slug}` : ""}`;
        await page.goto(path);
        await page.waitForLoadState("load");
        await expect(page.locator('[data-testid="config-tabs"]:visible')).toBeVisible();
        await expectNoSideScroll(page, path);
        await expectFits(page, path, "body *");
        await expectFieldFonts(page.locator("body"));
      }
    });

    test("Nueva orden: el fondo queda quieto y el botón de seguir siempre a la vista", async ({
      page,
    }) => {
      test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
      await loginAdmin(page);
      await page.goto("/admin/ordenes");
      await settle(page);
      await makePageTall(page);
      const scrolled = await scrollDownTo(page, PANEL_SCROLLED_PX);
      const top = await headingTop(page);
      // Sin el desplazamiento previo de Playwright: en tableta la barra fija de
      // arriba tapa el botón con la página bajada y el clic subiría la página
      // antes de abrir, así que la prueba no mediría el bloqueo.
      await page
        .getByRole("button", { name: "Nueva orden" })
        .first()
        .dispatchEvent("click");
      const dialog = page.getByRole("dialog", { name: "Nueva orden" });
      await expect(dialog).toBeVisible();
      // 6.1 C: por los pasos guiados hasta la carta; el pie lleva «Seguir».
      await dialog.getByTestId("guided-type-para_llevar").click();
      await dialog.getByPlaceholder("Nombre").fill("Prueba e2e anchos");
      const next = dialog.getByTestId("panel-order-next");
      await expectFullyVisible(next, "«Ver la carta»");
      await next.click();
      // La carta baja al llegar a ella (lazy-steps): se mide ya con los platos.
      await expect(dialog.getByTestId("guided-dish-card").first()).toBeVisible();
      await expectSettled(dialog, "«Nueva orden»");
      // Bajar por la carta dentro de la ventana la desplaza y no esconde el pie.
      // La carta de la semilla (unos 50 platos) nunca cabe entera.
      const search = dialog.getByPlaceholder("Buscar en el menú...");
      // La carta guiada muestra una categoría por vez: la búsqueda de una
      // letra trae muchos platos, que en ningún tamaño caben enteros.
      await search.fill("a");
      await expect(dialog.getByTestId("panel-order-found")).toBeVisible();
      const before = await cartaScroller(search);
      expect(before, "la carta tiene una caja que se desplaza").not.toBeNull();
      if (!before) return;
      expect(before.room, "la carta no cabe entera").toBeGreaterThan(ROUNDING_PX);
      if (canWheel(page)) await wheelAt(page, before.x, before.y);
      // WebKit (T3): sin rueda, la caja de la carta baja como con el dedo.
      else await scrollCartaBy(search, WHEEL_PX);
      await expect
        .poll(async () => (await cartaScroller(search))?.scrollTop ?? 0, {
          message: "la rueda bajó la carta",
        })
        .toBeGreaterThan(before.scrollTop);
      await expectFullyVisible(next, "el botón de seguir tras bajar por la carta");
      await expectFieldFonts(dialog);
      await expectTapHeights(dialog.getByTestId("new-order-footer"));
      await expectBackgroundStill(page, top);
      await page.keyboard.press("Escape");
      await expect(dialog).toBeHidden();
      await expectBackgroundReleased(page, scrolled);
    });

    // D110: el botón pasó de «Nuevo item» a «Nuevo insumo».
    test("Inventario: «Nuevo insumo» deja «Agregar» en un pie a la vista", async ({
      page,
    }) => {
      test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
      await loginAdmin(page);
      await page.goto("/admin/inventario");
      await page.getByRole("button", { name: "Nuevo insumo", exact: true }).click();
      const dialog = page.getByRole("dialog", { name: "Nuevo insumo de inventario" });
      await expect(dialog).toBeVisible();
      await expectFullyVisible(
        dialog.getByRole("button", { name: "Agregar", exact: true }),
        "«Agregar»"
      );
      await expectSettled(dialog, "«Nuevo insumo»");
      await expectFieldFonts(dialog);
      await expectTapHeights(dialog);
      await page.keyboard.press("Escape");
      await expect(dialog).toBeHidden();
    });

    // F-487 (5-nov, la dueña): con platos agregados «Más» suma opciones y la
    // tarjeta tapaba «Cancelar pedido». Con el botón al pie de la pantalla el
    // menú abre hacia arriba y cada opción se ve entera.
    test("el menú «Más» de un ticket con dos platos se ve entero al pie de la pantalla", async ({
      page,
      request,
    }) => {
      test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
      const tag = `zz e2e menu mas ${size.viewport.width} ${Date.now()}`;
      try {
        const [dish] = await createTestDishes(request, tag, [TICKET_DISH_PRICE]);
        expect(dish, NO_SERVICE_REASON).toBeTruthy();
        if (!dish) return;
        const rpc = await ownerRpc(request);
        const created = (await rpc("create_order", {
          p_order: {
            customer_name: tag,
            order_type: "restaurante",
            table_number: 1,
            payment_method: "efectivo",
            status: "preparando",
          },
          p_items: [{ menu_item_id: dish.id, quantity: 2 }],
        })) as { ok?: boolean; order_id?: string };
        expect(created.ok).toBe(true);
        await loginAdmin(page);
        await page.goto(`/admin/ordenes?pedido=${created.order_id}`);
        const view = page.locator('[data-testid="single-order"]:visible');
        await expect(view).toBeVisible();
        await makePageTall(page);
        const more = view.getByTestId("order-more").getByRole("button").first();
        await more.evaluate((el) => el.scrollIntoView({ block: "end" }));
        // Desde 430 px el panel no se desplaza con la ventana y el botón
        // quedaba arriba, con lugar debajo: el menú abría hacia abajo, entero
        // (bien), y la prueba no medía el caso. Un espacio antes de la tarjeta
        // lo deja al pie de la pantalla en cualquier ancho.
        await more.evaluate((el) => {
          const card = el.closest('[data-testid="single-order"]');
          const gap = Math.floor(
            window.innerHeight - el.getBoundingClientRect().bottom - 4
          );
          if (!card?.parentElement || gap <= 0) return;
          const spacer = document.createElement("div");
          spacer.dataset.testid = "e2e-spacer";
          spacer.style.height = `${gap}px`;
          card.parentElement.insertBefore(spacer, card);
        });
        await expect(more).toBeInViewport({ ratio: 1 });
        const menu = await openMoreMenu(page, view, { stay: true });
        await expect(menu).toHaveAttribute("data-side", "up");
        await expect(
          menu.getByRole("menuitem", { name: "Cancelar pedido" })
        ).toBeVisible();
        await expectMoreMenuInView(menu);
        await expectNoSideScroll(page, "con el menú «Más» abierto");
        await page.keyboard.press("Escape");
        await expect(menu).toBeHidden();
      } finally {
        await deleteTestOrders(request, `customer_name=eq.${encodeURIComponent(tag)}`);
        await deleteTestDishes(request, tag);
      }
    });

    if (!drawer) {
      test("el menú lateral queda fijo", async ({ page }) => {
        test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
        await loginAdmin(page);
        await expect(page.getByRole("button", { name: "Abrir menú" })).toBeHidden();
        await expect(
          page.getByRole("link", { name: "Órdenes", exact: true })
        ).toBeVisible();
      });
    } else {
      test("el menú es un cajón: ventana con foco y Esc, deja quieto el fondo y lo devuelve", async ({
        page,
      }) => {
        test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
        await loginAdmin(page);
        await page.goto("/admin/ordenes");
        await makePageTall(page);
        const scrolled = await scrollDownTo(page, SCROLLED_PX);
        const top = await headingTop(page);
        const open = page.getByRole("button", { name: "Abrir menú" });
        await open.click();
        const panel = page.getByRole("dialog", { name: DRAWER_NAME });
        await expect(panel).toBeVisible();
        await expectSettled(panel, "el cajón");
        // El foco entra (al botón de cerrar) y Tab no sale de la ventana.
        await expect(
          panel.getByRole("button", { name: "Cerrar", exact: true })
        ).toBeFocused();
        await page.keyboard.press("Shift+Tab");
        await expect(panel.locator(":focus")).toHaveCount(1);
        await expect(
          panel.getByRole("link", { name: "Órdenes", exact: true })
        ).toBeVisible();
        await expectFullyVisible(
          panel.getByRole("button", { name: "Cerrar sesión" }),
          "«Cerrar sesión» del cajón"
        );
        await expectTapHeights(panel);
        await expectBackgroundStill(page, top);
        await page.keyboard.press("Escape");
        await expect(panel).toBeHidden();
        await expect(open, "el foco vuelve a «Abrir menú»").toBeFocused();
        await expectBackgroundReleased(page, scrolled);
      });

      test("todo enlace del cajón lo cierra y la página nueva abre arriba", async ({
        page,
      }) => {
        test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
        await loginAdmin(page);
        const panel = page.getByRole("dialog", { name: DRAWER_NAME });
        // «Mi ficha» (otra página del panel) y el logo (la web pública).
        for (const { link, url } of [
          { link: "Mi ficha", url: /\/admin\/mi-ficha$/ },
          { link: "Ir a la web pública", url: /\/$/ },
        ]) {
          await page.goto("/admin/ordenes");
          await settle(page);
          await makePageTall(page);
          await scrollDownTo(page, SCROLLED_PX);
          await page.getByRole("button", { name: "Abrir menú" }).click();
          await expect(panel).toBeVisible();
          await panel.getByRole("link", { name: link }).click();
          // La página nueva se arma en el servidor: con la laptop cargada (WebKit
          // y la app a la vez) pasa de los 5 s de siempre.
          await expect(page).toHaveURL(url, { timeout: 15_000 });
          await expect(panel).toBeHidden();
          await expect.poll(async () => (await lockState(page)).body).not.toBe("fixed");
          // El relleno sigue ahí: si volviera a la altura vieja, se notaría.
          await expect
            .poll(() => pageScrollY(page), {
              message: `${link}: la página nueva abre arriba`,
            })
            .toBe(0);
        }
      });

      if (size.viewport === TABLET_PORTRAIT) {
        test("el cajón se cierra al pasar a horizontal y el fondo se libera", async ({
          page,
        }) => {
          test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
          await loginAdmin(page);
          await page.goto("/admin/ordenes");
          await makePageTall(page);
          const scrolled = await scrollDownTo(page, SCROLLED_PX);
          await page.getByRole("button", { name: "Abrir menú" }).click();
          const panel = page.getByRole("dialog", { name: DRAWER_NAME });
          await expect(panel).toBeVisible();
          // 1180 px ≥ lg: el cajón no existe y el menú queda fijo a la izquierda.
          await page.setViewportSize(TABLET_LANDSCAPE);
          await expect(panel).toBeHidden();
          await expectBackgroundReleased(page, scrolled);
          await expect(
            page.getByRole("link", { name: "Órdenes", exact: true })
          ).toBeVisible();
        });
      }
    }
  });
}
