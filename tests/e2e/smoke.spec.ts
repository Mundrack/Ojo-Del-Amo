import { expect, test, type Page } from "@playwright/test";

// Pruebas de humo: la app construida responde, las páginas clave cargan y las
// protecciones de la Fase 1 están activas. No crean datos. El navegador pide
// español (playwright.config.ts), así que el sitio arranca en español.

test("la portada carga con el título del restaurante", async ({ page }) => {
  await page.goto("/");
  await expect(page).toHaveTitle(/El Ojo del Amo/);
  await expect(page.locator("body")).toContainText(/Ojo del Amo/i);
});

test("la carta muestra platos con su botón de ordenar", async ({ page }) => {
  await page.goto("/menu");
  await expect(page.getByRole("heading", { level: 1 })).toContainText(/selección/i);
  await expect(page.getByRole("link", { name: "Ordenar" }).first()).toBeVisible();
});

/** Abre la bolita de idioma (H03) y elige un idioma por su nombre nativo. */
async function chooseLanguage(page: Page, name: "English" | "Español") {
  await page.getByRole("button", { name: "Idioma / Language" }).first().click();
  await page.getByRole("menuitemradio", { name }).click();
}

test("la bolita de idioma abre la lista y cambia la web al inglés y de vuelta", async ({
  page,
}) => {
  await page.goto("/");
  await expect(page.locator("html")).toHaveAttribute("lang", "es-EC");
  const bubble = page.getByRole("button", { name: "Idioma / Language" }).first();
  await expect(bubble).toBeVisible();
  await expect(bubble).toHaveAttribute("aria-haspopup", "menu");
  // Solo el globo: el botón no muestra texto.
  await expect(bubble).toHaveText("");

  await bubble.click();
  await expect(page.getByRole("menuitemradio", { name: "Español" })).toHaveAttribute(
    "aria-checked",
    "true"
  );
  await page.keyboard.press("Escape");
  await expect(page.getByRole("menu")).toHaveCount(0);

  await chooseLanguage(page, "English");
  await expect(page.locator("html")).toHaveAttribute("lang", "en-US");
  await expect(page.getByRole("heading", { level: 1 })).toContainText(/the house of/i);

  // El idioma elegido se recuerda en las demás páginas (cookie NEXT_LOCALE).
  await page.goto("/menu");
  await expect(page.getByRole("heading", { level: 1 })).toContainText(/selection/i);
  await expect(page.getByRole("link", { name: "Order" }).first()).toBeVisible();

  await chooseLanguage(page, "Español");
  await expect(page.locator("html")).toHaveAttribute("lang", "es-EC");
  await expect(page.getByRole("heading", { level: 1 })).toContainText(/selección/i);
});

test("el panel sin sesión lleva al login único y vuelve al panel (G01)", async ({
  page,
}) => {
  await page.goto("/admin");
  await expect(page).toHaveURL(/\/login\?next=%2Fadmin$/);
  await expect(page.getByRole("button", { name: "Ingresar", exact: true })).toBeVisible();
});

test("el login no sigue redirecciones externas en ?next=", async ({ page }) => {
  await page.goto("/login?next=https://otro.sitio.example");
  await expect(page.getByRole("link", { name: /crear una/i })).toHaveAttribute(
    "href",
    /^\/registro\?next=%2Fpedido$/
  );
});

test("las cabeceras de seguridad de la Fase 1 están presentes", async ({ request }) => {
  const res = await request.get("/");
  expect(res.ok()).toBe(true);
  const headers = res.headers();
  expect(headers["content-security-policy"]).toContain("frame-ancestors 'none'");
  expect(headers["x-frame-options"]).toBe("DENY");
  expect(headers["x-content-type-options"]).toBe("nosniff");
  expect(headers["referrer-policy"]).toBe("strict-origin-when-cross-origin");
});

test("HSTS y Permissions-Policy llegan como las define next.config.ts, también en el panel", async ({
  request,
}) => {
  // Hallazgo pruebas-16 (docs/26): abrir geolocation o camera en H15/H29
  // sin tocar esta prueba la pondría en rojo.
  const headers = (await request.get("/")).headers();
  expect(headers["strict-transport-security"]).toBe(
    "max-age=63072000; includeSubDomains; preload"
  );
  expect(headers["permissions-policy"]).toContain("camera=()");
  expect(headers["permissions-policy"]).toContain("geolocation=(self)");
  const admin = (await request.get("/admin/login", { maxRedirects: 0 })).headers();
  expect(admin["content-security-policy"]).toContain("frame-ancestors 'none'");
  expect(admin["strict-transport-security"]).toBe(headers["strict-transport-security"]);
  expect(admin["permissions-policy"]).toBe(headers["permissions-policy"]);
});

test("la política de privacidad y los términos existen en ambos idiomas", async ({
  page,
}) => {
  await page.goto("/privacidad");
  await expect(page.getByRole("heading", { level: 1 })).toContainText(/privacidad/i);
  await expect(page.locator("body")).toContainText(/Responsable del tratamiento/);
  await chooseLanguage(page, "English");
  await expect(page.getByRole("heading", { level: 1 })).toContainText(/privacy policy/i);
  await page.goto("/terminos");
  await expect(page.getByRole("heading", { level: 1 })).toContainText(
    /terms of service/i
  );
  await chooseLanguage(page, "Español");
  await expect(page.locator("html")).toHaveAttribute("lang", "es-EC");
});

test("el registro exige aceptar la política con una casilla sin marcar", async ({
  page,
}) => {
  await page.goto("/registro");
  // Solo la visible: mientras llega el streaming, React puede tener la copia oculta.
  const box = page.locator('[data-testid="consent-checkbox"]:visible');
  await expect(box).toBeVisible();
  await expect(box).not.toBeChecked();
  await expect(
    page.locator("form").getByRole("link", { name: /política de privacidad/i })
  ).toHaveAttribute("href", "/privacidad");
});

// ── SEO (H02, docs/21) ──────────────────────────────────────────────────────

test("sitemap.xml responde XML con URLs absolutas y solo páginas públicas", async ({
  request,
}) => {
  const res = await request.get("/sitemap.xml");
  expect(res.status()).toBe(200);
  expect(res.headers()["content-type"]).toContain("xml");
  const xml = await res.text();
  expect(xml).toContain("<urlset");
  const locs = [...xml.matchAll(/<loc>([^<]+)<\/loc>/g)].map((m) => m[1]);
  expect(locs.length).toBeGreaterThanOrEqual(4);
  for (const loc of locs) expect(loc).toMatch(/^https:\/\//);
  expect(locs.some((l) => l.endsWith("/menu"))).toBe(true);
  expect(xml).not.toMatch(/\/admin|\/login|\/registro|\/mis-pedidos/);
});

test("robots.txt permite el rastreo y declara el sitemap", async ({ request }) => {
  const res = await request.get("/robots.txt");
  expect(res.status()).toBe(200);
  expect(res.headers()["content-type"]).toContain("text/plain");
  const text = await res.text();
  expect(text).toMatch(/Allow: \//);
  expect(text).toMatch(/Sitemap: https:\/\/.+\/sitemap\.xml/);
  expect(text).not.toMatch(/Disallow: \/\s*$/m);
});

test("las páginas públicas llevan canonical e imagen para compartir", async ({
  page,
}) => {
  await page.goto("/menu");
  await expect(page.locator('link[rel="canonical"]')).toHaveAttribute("href", /\/menu$/);
  await expect(page.locator('meta[property="og:image"]').first()).toHaveAttribute(
    "content",
    /\/og-default\.jpg$/
  );
  await page.goto("/pedido?item=x");
  await expect(page.locator('link[rel="canonical"]')).toHaveAttribute(
    "href",
    /\/pedido$/
  );
});

test("la cuenta, el login y el seguimiento quedan fuera de Google", async ({
  page,
  request,
}) => {
  await page.goto("/login");
  await expect(page.locator('meta[name="robots"]')).toHaveAttribute("content", /noindex/);
  await page.goto("/pedido/00000000-0000-0000-0000-000000000000");
  await expect(page.locator('meta[name="robots"]')).toHaveAttribute(
    "content",
    /noindex, nofollow/
  );
  const admin = await request.get("/admin/login", { maxRedirects: 0 });
  expect(admin.headers()["x-robots-tag"]).toBe("noindex, nofollow");
});

test("sin cookie, Google recibe español aunque pida inglés", async ({ request }) => {
  const res = await request.get("/", {
    headers: { "accept-language": "en-US,en;q=0.9" },
  });
  expect(await res.text()).toMatch(/<html[^>]*lang="es-EC"/);
});

test("la carta en caché da a cada visitante su idioma (H33)", async ({ request }) => {
  // La caché guarda los platos sin traducir; el idioma se aplica en cada
  // petición. Inglés, después sin cookie y otra vez inglés: nunca se mezclan.
  const menuIn = async (cookie?: string) =>
    (await request.get("/menu", { headers: cookie ? { cookie } : {} })).text();
  expect(await menuIn("NEXT_LOCALE=en")).toMatch(/<html[^>]*lang="en-US"/);
  const spanish = await menuIn();
  expect(spanish).toMatch(/<html[^>]*lang="es-EC"/);
  expect(spanish).toContain("Nuestra");
  const english = await menuIn("NEXT_LOCALE=en");
  expect(english).toContain("Our");
  expect(english).not.toContain("Nuestra");
});

test("la portada publica la ficha Restaurant en JSON-LD válido", async ({ page }) => {
  await page.goto("/");
  const raw = await page
    .locator('script[type="application/ld+json"]')
    .first()
    .textContent();
  const data = JSON.parse(raw ?? "{}");
  expect(data["@type"]).toBe("Restaurant");
  expect(data.name).toBe("El Ojo del Amo");
  expect(data.hasMenu).toMatch(/\/menu$/);
});

test("una ruta que no existe muestra la 404 en español", async ({ page }) => {
  const res = await page.goto("/esta-ruta-no-existe");
  expect(res?.status()).toBe(404);
  await expect(page.getByRole("heading", { level: 1 })).toContainText(/no existe/i);
});

test("Googlebot recibe el título y la descripción dentro del <head>", async ({
  request,
}) => {
  const res = await request.get("/menu", {
    headers: {
      "user-agent":
        "Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)",
    },
  });
  const html = await res.text();
  const headEnd = html.indexOf("</head>");
  for (const marker of ["<title>", 'name="description"', 'rel="canonical"']) {
    const at = html.indexOf(marker);
    expect(at, marker).toBeGreaterThan(-1);
    expect(at, marker).toBeLessThan(headEnd);
  }
});

// ── Aviso al entrar y panel (H03) ───────────────────────────────────────────

test("al entrar sale el aviso de términos y se recuerda al aceptarlo", async ({
  page,
}) => {
  await page.goto("/");
  const notice = page.getByTestId("welcome-notice");
  await expect(notice).toBeVisible();
  await expect(notice).toHaveAttribute("data-nosnippet", "");
  await expect(
    notice.getByRole("link", { name: /términos del servicio/i })
  ).toHaveAttribute("href", "/terminos");
  await notice.getByRole("button", { name: "Aceptar" }).click();
  await expect(notice).toBeHidden();
  await page.reload();
  await expect(page.getByTestId("welcome-notice")).toHaveCount(0);
});

test.describe("navegador en inglés sin idioma elegido", () => {
  test.use({ locale: "en-US" });

  test("sugiere el inglés sin cambiar lo que recibe Google", async ({ page }) => {
    await page.goto("/");
    await expect(page.locator("html")).toHaveAttribute("lang", "es-EC");
    await page
      .getByTestId("welcome-notice")
      .getByRole("button", { name: "English" })
      .click();
    await expect(page.locator("html")).toHaveAttribute("lang", "en-US");
  });
});

test("el login único (también el del panel) tiene la bolita de idioma y el botón de tema", async ({
  page,
}) => {
  // G01: /admin/login lleva al login de todos, que vuelve al panel al entrar.
  await page.goto("/admin/login");
  await expect(page).toHaveURL(/\/login\?next=%2Fadmin$/);
  await expect(page.getByRole("button", { name: /modo oscuro/i }).first()).toBeVisible();
  await chooseLanguage(page, "English");
  await expect(page.getByRole("heading", { level: 1 })).toHaveText("Your account");
  await chooseLanguage(page, "Español");
  await expect(page.getByRole("heading", { level: 1 })).toHaveText("Tu cuenta");
});

// ── Next 16 (H06) ────────────────────────────────────────────────────────────

test("la CSP servida es la de lib/csp.ts, con el nonce de la petición (H32)", async ({
  request,
}) => {
  const { originOf, pageCsp } = await import("../../lib/csp");
  const { isLocalHttp } = await import("../../lib/local-http");
  const response = await request.get("/");
  const served = response.headers()["content-security-policy"] ?? "";
  const nonce = served.match(/'nonce-([^']+)'/)?.[1] ?? "";
  // T3: por http en la propia máquina, sin upgrade-insecure-requests (F-141).
  const expected = pageCsp(
    {
      supabaseOrigin: originOf(process.env.NEXT_PUBLIC_SUPABASE_URL),
      isDev: false,
      localHttp: isLocalHttp(new URL(response.url())),
    },
    nonce,
    "/"
  );
  expect(nonce).not.toBe("");
  expect(served).toBe(expected);
  expect(served).not.toMatch(/script-src[^;]*'unsafe-inline'/);
});

test("el idioma servido va en Content-Language y el sitemap no pasa por la sesión", async ({
  request,
}) => {
  // Desde H10 la cabecera lleva la etiqueta BCP 47, igual que <html lang>.
  expect((await request.get("/")).headers()["content-language"]).toBe("es-EC");
  const sitemap = await request.get("/sitemap.xml");
  expect(sitemap.status()).toBe(200);
  // El proxy solo agrega Content-Language donde corre: el sitemap queda fuera.
  expect(sitemap.headers()["content-language"]).toBeUndefined();
});
