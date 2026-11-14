import { expect, test, type Page } from "@playwright/test";
import { PRIVACY_VERSION } from "@/lib/legal";
import { CONSENT_STORAGE_KEY } from "@/lib/legal-consent-pure";
import {
  addDish,
  fillContact,
  nextStep,
  openDish,
  pickTable,
  startOrder,
} from "./guided";
import { settle } from "./helpers";
import { expectFits } from "./overflow";

/**
 * El pedido guiado (6.1, docs/42) en 4 anchos: un teléfono pequeño (360), el
 * iPhone del dueño (390), una tableta (768) y una PC (1440). En cada paso,
 * ningún texto se sale de su caja ni la página se desliza de lado (el dueño
 * lo pidió el 21-oct). Recorre la mesa hasta «Confirmar pedido» sin tocarlo,
 * y los pasos propios de la reserva y del domicilio: no crea datos. Desde
 * 6.6 (B6.2), «Confirmar» con los términos ya aceptados en el teléfono.
 */
const DISH = "Rack de Cordero";
/** Un nombre de 40 letras, el tope de una cuenta (6.1 B). */
const LONG_NAME = "Familia Pérez de los Ríos y Compañía Ltd";
const DAY_MS = 86_400_000;
const WIDTHS = [
  { width: 360, height: 740 },
  { width: 390, height: 844 },
  { width: 768, height: 1024 },
  { width: 1440, height: 900 },
] as const;

/** Valor de un `datetime-local` en hora de Ecuador, en dos días, a las 13:00. */
function reservationInput(): string {
  const day = new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/Guayaquil",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(new Date(Date.now() + 2 * DAY_MS));
  return `${day}T13:00`;
}

for (const viewport of WIDTHS) {
  test.describe(`pedido guiado a ${viewport.width} px`, () => {
    test.use({ viewport });

    test("en la mesa, de la carta a «Confirmar pedido»: nada se sale", async ({
      page,
    }) => {
      await startOrder(page, "restaurante");
      await expectFits(page, "la mesa");
      await pickTable(page, 3);
      await expectFits(page, "la carta");
      await openDish(page, DISH);
      await expectFits(page, "el plato");
      await addDish(page);
      await nextStep(page);
      await expect(page.getByTestId("guided-review")).toBeVisible();
      await expectFits(page, "tu pedido");
      await nextStep(page);
      await page.getByRole("button", { name: "Efectivo" }).first().click();
      await expectFits(page, "el pago");
      await nextStep(page);
      await page.getByTestId("guided-billing-invoice").click();
      await expectFits(page, "el comprobante con factura");
      await page.getByTestId("guided-billing-cf").click();
      await nextStep(page);
      await fillContact(page, "Prueba e2e anchos", "0991234567");
      await expectFits(page, "confirmar");
      await expect(page.getByTestId("guided-next")).toContainText("Confirmar pedido");
      // No se confirma: la prueba no crea pedidos.
    });

    test("la reserva con 8 cuentas de nombre largo, hasta confirmar: nada se sale", async ({
      page,
    }) => {
      await startOrder(page, "reserva", "?tipo=reserva");
      await page.getByTestId("guided-reservation-at").fill(reservationInput());
      await nextStep(page);
      await fillContact(page, LONG_NAME, "0991234567");
      await nextStep(page);
      // 6.1 B: cuentas separadas, las 8, con nombres de 40 letras.
      await page.getByTestId("guided-accounts-split").click();
      const more = page.getByRole("button", { name: "Una cuenta más" });
      while (await more.isEnabled()) await more.click();
      const names = page.getByTestId("guided-account-name");
      await expect(names).toHaveCount(8);
      for (let i = 1; i < 8; i += 1)
        await names.nth(i).fill(`${LONG_NAME.slice(0, 38)} ${i}`);
      await expectFits(page, "las cuentas");
      await nextStep(page);
      await expect(page.getByTestId("guided-ordering-for")).toBeVisible();
      await expectFits(page, "la carta con «Pidiendo para»");
      await openDish(page, DISH);
      await addDish(page);
      await nextStep(page);
      await expect(page.getByTestId("guided-review-account")).toHaveCount(8);
      await expectFits(page, "tu pedido por cuenta");
      await nextStep(page);
      await page.getByTestId("guided-advance-mitad").click();
      await expectFits(page, "el anticipo");
      await nextStep(page);
      await expectFits(page, "el comprobante de las cuentas");
      await nextStep(page);
      await expect(page.getByTestId("guided-confirm")).toBeVisible();
      await expectFits(page, "confirmar la reserva");
      // No se confirma: la prueba no crea reservas.
    });

    test("los pasos de la reserva y del domicilio: nada se sale", async ({ page }) => {
      await startOrder(page, "reserva");
      await page.getByRole("button", { name: "20", exact: true }).click();
      await expectFits(page, "la reserva");
      // La marca de la hidratación (settle), no la red en silencio (lote 6, r4).
      await page.goto("/pedido?tipo=domicilio");
      await settle(page);
      await expect(page.getByTestId("guided-address")).toBeVisible();
      await expectFits(page, "el domicilio");
      await page.goto("/pedido?tipo=para_llevar");
      await settle(page);
      await expect(page.getByTestId("guided-name")).toBeVisible();
      await expectFits(page, "para llevar");
    });
  });
}

/** Llega a «Confirmar pedido» en la mesa, sin confirmar (no crea pedidos). */
async function toConfirm(page: Page) {
  await startOrder(page, "restaurante");
  await pickTable(page, 3);
  await openDish(page, DISH);
  await addDish(page);
  await nextStep(page); // carta → tu pedido
  await nextStep(page); // tu pedido → pago
  await page.getByRole("button", { name: "Efectivo" }).first().click();
  await nextStep(page); // pago → comprobante
  await page.getByTestId("guided-billing-cf").click();
  await nextStep(page); // comprobante → confirmar
  await expect(page.getByTestId("guided-confirm")).toBeVisible();
}

test.describe("los términos una vez, sin cuenta (6.6, B6.2)", () => {
  test("con la versión vigente aceptada en este teléfono: «Ya aceptaste…» y sin casilla", async ({
    page,
  }) => {
    await page.addInitScript(
      ([key, value]) => window.localStorage.setItem(key, value),
      [
        CONSENT_STORAGE_KEY,
        JSON.stringify({ version: PRIVACY_VERSION, at: "2026-10-20T15:00:00.000Z" }),
      ]
    );
    await toConfirm(page);
    await expect(page.getByTestId("consent-accepted")).toContainText(PRIVACY_VERSION);
    await expect(page.getByTestId("consent-checkbox")).toHaveCount(0);
    // No se confirma: la prueba no crea pedidos.
  });

  test("con una versión anterior: el aviso, «Qué cambió» y la casilla", async ({
    page,
  }) => {
    await page.addInitScript(
      ([key, value]) => window.localStorage.setItem(key, value),
      [
        CONSENT_STORAGE_KEY,
        JSON.stringify({ version: "2026-01-01", at: "2026-01-02T15:00:00.000Z" }),
      ]
    );
    await toConfirm(page);
    await expect(page.getByTestId("consent-changed")).toContainText("2026-01-01");
    await expect(page.getByTestId("consent-checkbox")).toBeVisible();
    await expect(page.getByTestId("consent-accepted")).toHaveCount(0);
  });
});

/**
 * F-244 (web, 29-oct): la carta pública marca «Agotado» lo que la base da
 * por agotado (`menu_sold_out`, sin cantidades). La regla y sus casos los
 * prueba `verificar-platos-agotados.sql` §6; aquí se fija la respuesta de la
 * base para un plato de la carta y se mira la pantalla: la tarjeta no se
 * abre y, por un enlace directo, la hoja dice «Agotado» y no deja agregar.
 * No toca el inventario ni crea pedidos.
 */
test.describe("«Agotado» en la carta pública (F-244)", () => {
  const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
  const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";

  test("un plato agotado sale «Agotado» en la carta y por enlace no se agrega", async ({
    page,
    request,
  }) => {
    test.skip(!URL || !KEY, "Necesita el Supabase local (la carta y la RPC).");
    // La web (anon) lee la lista de verdad: {ok: true, sold_out: [...]}.
    const real = await (
      await request.post(`${URL}/rest/v1/rpc/menu_sold_out`, {
        headers: { apikey: KEY, "Content-Type": "application/json" },
        data: {},
      })
    ).json();
    expect(real.ok).toBe(true);
    expect(Array.isArray(real.sold_out)).toBe(true);
    const [dish] = (await (
      await request.get(
        `${URL}/rest/v1/menu_items?select=id&is_active=eq.true&name=eq.${encodeURIComponent(DISH)}`,
        { headers: { apikey: KEY } }
      )
    ).json()) as { id: string }[];
    expect(dish?.id, "el plato de la carta existe").toBeTruthy();
    await page.route("**/rest/v1/rpc/menu_sold_out", (route) =>
      route.fulfill({ json: { ok: true, sold_out: [dish.id] } })
    );

    await startOrder(page, "restaurante");
    await pickTable(page, 3);
    const card = page.getByTestId("guided-dish-card").filter({ hasText: DISH }).first();
    await expect(card.getByTestId("guided-dish-sold-out")).toHaveText("Agotado");
    await expect(card).toBeDisabled();

    // Desde /menu el plato llega por enlace: la hoja se abre igual, avisa y no agrega.
    // Sin startOrder: el aviso de términos ya se aceptó arriba en esta misma
    // página y se recuerda (H03, smoke.spec.ts «se recuerda al aceptarlo»), así
    // que esperarlo otra vez dejaba la prueba colgada hasta su tiempo límite.
    // Y con el nombre, como el enlace de /menu (MenuBrowser.tsx,
    // `?item=<nombre>`, que lee findWantedItem): con el id no se abría nada.
    await page.goto(`/pedido?tipo=restaurante&item=${encodeURIComponent(DISH)}`);
    await pickTable(page, 3);
    await expect(page.getByTestId("guided-dish")).toBeVisible();
    await expect(page.getByTestId("guided-dish-sheet-sold-out")).toHaveText("Agotado");
    await expect(page.getByTestId("guided-dish-left")).toHaveText("Agotado");
    await expect(page.getByTestId("guided-add")).toBeDisabled();
  });
});
