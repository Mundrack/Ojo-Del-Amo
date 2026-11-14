import { expect, test, type APIRequestContext } from "@playwright/test";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  NO_SERVICE_REASON,
  serviceRoleToken,
  session,
  settle,
} from "./helpers";

/**
 * Configuración → Marketing: el perfil de marca (F-344, D87). El formulario
 * con el aviso de perfil vacío; guardar un cambio abre el cuadro de la
 * reautenticación (la base respondió reauth_required) y sin él no cambia
 * nada; el aviso del navegador marca la lista que la base rechazaría; un
 * perfil sembrado se ve en la pantalla; y por la API nadie escribe la tabla
 * (D55). La reautenticación entera no se completa aquí: el factor TOTP del
 * admin de la CI es nuevo y la base lo rechaza por 24 horas (como
 * configuracion-ia.spec.ts). El perfil que hubiera se repone al final, con
 * service_role.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const ANON = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";

async function serviceRest(
  request: APIRequestContext,
  method: "get" | "post" | "delete",
  query: string,
  data?: object
) {
  const token = serviceRoleToken();
  return request[method](`${URL}/rest/v1/marketing_profile${query}`, {
    headers: {
      apikey: ANON,
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
      Prefer: "resolution=merge-duplicates,return=representation",
    },
    data,
  });
}

test.describe("Configuración → Marketing: el perfil de marca", () => {
  test.beforeEach(() => {
    test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
    test.skip(!serviceRoleToken(), NO_SERVICE_REASON);
  });

  let saved: Record<string, unknown>[] = [];
  test.beforeAll(async ({ request }) => {
    if (!HAS_ADMIN || !serviceRoleToken()) return;
    saved = (await (await serviceRest(request, "get", "?select=*")).json()) ?? [];
    await serviceRest(request, "delete", "?tenant_id=not.is.null");
  });
  test.afterAll(async ({ request }) => {
    if (!HAS_ADMIN || !serviceRoleToken()) return;
    await serviceRest(request, "delete", "?tenant_id=not.is.null");
    if (saved.length > 0) await serviceRest(request, "post", "", saved);
  });

  test("vacío avisa; guardar un cambio abre el cuadro y sin él no cambia nada", async ({
    page,
  }) => {
    await loginAdmin(page);
    await page.goto("/admin/configuracion/marketing");
    await settle(page);
    await expect(page.getByTestId("marketing-profile-form")).toBeVisible();
    await expect(page.getByTestId("marketing-profile-empty")).toBeVisible();
    await page.locator("#profile-adjective-0").fill("cercano");
    await page.locator("#profile-niche").fill("Parrilla de barrio e2e");
    await page.locator("#profile-pillars").fill("Detrás de la parrilla");
    await page.getByTestId("profile-network-facebook").check();
    await page.getByTestId("marketing-profile-save").click();
    const strong = page.getByRole("dialog");
    await expect(strong.getByText("Guardar el perfil de marca")).toBeVisible();
    await strong.getByRole("button", { name: "No, volver" }).click();
    await page.reload();
    await settle(page);
    await expect(page.locator("#profile-niche")).toHaveValue("");
    await expect(page.getByTestId("marketing-profile-empty")).toBeVisible();
  });

  test("el aviso del navegador marca la lista que la base rechazaría", async ({
    page,
  }) => {
    await loginAdmin(page);
    await page.goto("/admin/configuracion/marketing");
    await settle(page);
    await page
      .locator("#profile-pillars")
      .fill(Array.from({ length: 7 }, (_, i) => `Pilar ${i + 1}`).join("\n"));
    await page.getByTestId("marketing-profile-save").click();
    await expect(page.getByTestId("field-error")).toContainText("hasta 6");
    await expect(page.getByRole("dialog")).toHaveCount(0);
  });

  test("un perfil sembrado se ve; por la API el dueño no lo escribe (D55)", async ({
    page,
    request,
  }) => {
    const seeded = await serviceRest(request, "post", "", {
      voice: { adjectives: ["cercano", "directo"] },
      niche: "Parrilla sembrada e2e",
      active_networks: ["instagram", "facebook"],
      pillars: ["Detrás de la parrilla"],
    });
    expect(seeded.ok(), await seeded.text()).toBe(true);

    const token = await session(request, ADMIN_EMAIL ?? "", ADMIN_PASSWORD ?? "");
    const patch = await request.patch(
      `${URL}/rest/v1/marketing_profile?tenant_id=not.is.null`,
      {
        headers: {
          apikey: ANON,
          Authorization: `Bearer ${token}`,
          "Content-Type": "application/json",
        },
        data: { niche: "Por la API" },
      }
    );
    // Sin el privilegio de la tabla, PostgREST responde 401/403 (no un 200 con cero filas).
    expect(patch.status()).toBeGreaterThanOrEqual(400);

    await loginAdmin(page);
    await page.goto("/admin/configuracion/marketing");
    await settle(page);
    await expect(page.getByTestId("marketing-profile-empty")).toHaveCount(0);
    await expect(page.locator("#profile-niche")).toHaveValue("Parrilla sembrada e2e");
    await expect(page.locator("#profile-adjective-1")).toHaveValue("directo");
    await expect(page.getByTestId("profile-network-facebook")).toBeChecked();
    await expect(page.getByTestId("profile-network-tiktok")).not.toBeChecked();
  });
});
