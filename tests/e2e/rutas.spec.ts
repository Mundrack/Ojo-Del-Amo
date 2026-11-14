import { expect, test } from "@playwright/test";
import { ORDER_TYPES } from "@/lib/types";
import { HAS_ADMIN, loginAdmin, NO_ADMIN_REASON } from "./helpers";

/**
 * Rutas, errores y pantallas (H06d, docs/21; DR38): ninguna URL rara, red
 * caída ni dato malo deja a la persona ante una pantalla técnica o un
 * estado falso. Casos de docs/26 §6.1 parte C y de docs/27.
 */

test("/pedido/<no-uuid> responde la 404 de la casa con el enlace al inicio", async ({
  page,
}) => {
  const res = await page.goto("/pedido/abc");
  expect(res?.status()).toBe(404);
  await expect(page.getByRole("heading", { level: 1 })).toContainText(/no existe/i);
  await expect(page.getByRole("link", { name: "Ir al inicio" })).toHaveAttribute(
    "href",
    "/"
  );
});

// D112 (docs/09, hallazgo 98 de la revisión visual del 3-nov): cambia este
// caso. Antes pedía la mesa («cae a en restaurante», rutas-errores-9), pero en
// el pedido guiado eso saltaba la elección del tipo como si se hubiera
// elegido; ahora un tipo que no existe abre la elección, sin ninguno elegido.
// Lo que prueba (el flujo no queda a medias) no cambia.
test("un ?tipo= desconocido abre la elección del tipo y no deja el flujo a medias", async ({
  page,
}) => {
  await page.goto("/pedido?tipo=delivery");
  for (const type of ORDER_TYPES)
    await expect(page.getByTestId(`guided-type-${type}`)).toHaveAttribute(
      "aria-pressed",
      "false"
    );
  await expect(page.getByRole("button", { name: "Mesa 3", exact: true })).toHaveCount(0);
});

test("un enlace de recuperación vencido ofrece pedir otro en vez de «verificando» eterno", async ({
  page,
}) => {
  await page.goto(
    "/actualizar-contrasena#error=access_denied&error_code=otp_expired&error_description=Email+link+is+invalid+or+has+expired"
  );
  // Next también deja un role="alert" (el anunciador de rutas): se busca el texto.
  await expect(page.getByText(/venció|ya se usó/i)).toBeVisible();
  await expect(
    page.getByRole("link", { name: /pedir un enlace nuevo/i })
  ).toHaveAttribute("href", "/recuperar-contrasena");
});

test("si la consulta de seguimiento falla, «Mis pedidos» avisa en vez de decir que no hay pedidos", async ({
  page,
}) => {
  // Un pedido recordado en el dispositivo y la RPC caída (regla C11).
  await page.addInitScript(() => {
    window.localStorage.setItem(
      "ojo_tracked_orders",
      JSON.stringify([
        { id: "123e4567-e89b-12d3-a456-426614174000", at: new Date().toISOString() },
      ])
    );
  });
  await page.route("**/rest/v1/rpc/track_orders_v2", (route) =>
    route.fulfill({ status: 500, contentType: "application/json", body: "{}" })
  );
  await page.goto("/mis-pedidos");
  await expect(page.getByText(/No pudimos cargar tus pedidos/)).toBeVisible();
  await expect(page.getByText(/no tienes pedidos/i)).toHaveCount(0);
});

test.describe("celular", () => {
  test.use({ viewport: { width: 390, height: 844 } });

  test("el aviso de bienvenida no tapa el botón de seguir en el celular", async ({
    page,
  }) => {
    // El pie del pedido guiado (6.1) se detiene encima del aviso.
    await page.goto("/pedido?tipo=restaurante");
    await expect(page.getByTestId("welcome-notice")).toBeVisible();
    const button = page.getByTestId("guided-next");
    await expect(button).toBeVisible();
    // Lo que hay en el centro del botón es el propio botón: nada lo tapa.
    const uncovered = await button.evaluate((el) => {
      const r = el.getBoundingClientRect();
      const hit = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2);
      return hit !== null && el.contains(hit);
    });
    expect(uncovered).toBe(true);
  });
});

test("una ruta desconocida de /admin se queda en el panel, con su menú y su enlace al inicio", async ({
  page,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await loginAdmin(page);
  // El panel tiene un `loading.tsx` (Suspense): Next transmite el cascarón
  // con 200 antes de que la página llame a notFound(), así que aquí se
  // comprueba la pantalla, no el código HTTP. Para Google no cambia nada:
  // /admin es noindex y exige sesión.
  await page.goto("/admin/no-existe");
  await expect(page.getByRole("heading", { level: 1 })).toContainText(
    /no existe en el panel/i
  );
  // El menú lateral de escritorio sigue ahí (el enlace al logo solo existe en la barra móvil).
  await expect(page.getByRole("link", { name: "Órdenes", exact: true })).toBeVisible();
  await expect(
    page.getByRole("link", { name: /ir al inicio del panel/i })
  ).toHaveAttribute("href", "/admin");
});

test("/api/health dice que la app y la base están bien, sin datos y con caché corta (B4.3)", async ({
  request,
}) => {
  const res = await request.get("/api/health");
  expect(res.status()).toBe(200);
  expect(res.headers()["cache-control"]).toContain("s-maxage=30");
  const body = (await res.json()) as Record<string, unknown>;
  expect(body).toMatchObject({ ok: true, db: "ok" });
  expect(Object.keys(body).sort()).toEqual(["db", "ok", "time", "version"]);
});
