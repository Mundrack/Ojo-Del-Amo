import { expect, test } from "@playwright/test";
import { HAS_ADMIN, loginAdmin, NO_ADMIN_REASON, serviceRoleToken } from "./helpers";
import { undoList } from "./undo";

/**
 * Configuración → Facturación con más de una entidad legal (2026-10-20): el
 * selector aparece, la entidad elegida va en la URL (`?entidad=`) y su emisor
 * es el que se edita; «Pasar a producción» solo es de la principal (una
 * entidad de pruebas nunca pasa a producción). La segunda entidad se siembra
 * con service_role y se borra al final.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("con dos entidades legales, Configuración → Facturación deja elegir cuál se configura", async ({
  page,
  request,
}) => {
  const service = serviceRoleToken();
  test.skip(!HAS_ADMIN || !URL || !service, NO_ADMIN_REASON);
  const headers = {
    apikey: KEY,
    Authorization: `Bearer ${service}`,
    "Content-Type": "application/json",
  };
  const name = `zz e2e entidad ${Date.now()}`;
  const tenant = (
    await (
      await request.get(
        `${URL}/rest/v1/legal_entities?select=tenant_id&is_default=eq.true`,
        {
          headers,
        }
      )
    ).json()
  )[0]?.tenant_id as string;
  const created = await request.post(`${URL}/rest/v1/legal_entities`, {
    headers: { ...headers, Prefer: "return=representation" },
    data: { tenant_id: tenant, legal_name: name, is_default: false },
  });
  expect(created.status()).toBe(201);
  const id = (await created.json())[0].id as string;
  undo.push(async () => {
    await request.delete(`${URL}/rest/v1/legal_entities?id=eq.${id}`, { headers });
  });

  await loginAdmin(page);
  await page.goto("/admin/configuracion/facturacion");
  const picker = page.getByTestId("billing-entities");
  await expect(picker).toBeVisible();
  await expect(picker.getByRole("link", { name: /\(principal\)$/ })).toHaveAttribute(
    "aria-current",
    "page"
  );
  await picker.getByRole("link", { name, exact: true }).click();
  await expect(page).toHaveURL(new RegExp(`entidad=${id}`));
  await expect(picker.getByRole("link", { name, exact: true })).toHaveAttribute(
    "aria-current",
    "page"
  );
  await expect(page.getByTestId("billing-page")).toContainText(name);
  await expect(page.getByTestId("sri-production")).toHaveCount(0);
});
