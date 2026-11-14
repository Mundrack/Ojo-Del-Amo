import { expect, test } from "@playwright/test";
import {
  acceptConfirms,
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
} from "./helpers";

/**
 * Datos personales → «Borrar los comprobantes» (H08, docs/21): un comprobante
 * huérfano entra a la cola con `discard_receipt` y el botón del panel lo
 * borra del bucket (desde SQL no se puede). Solo en la CI: usa el Supabase
 * local y deja todo limpio. Desde H14 el bucket es privado: la existencia del
 * archivo se comprueba como el admin, y la URL pública ya no abre.
 */
const PNG_BASE64 =
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==";

test("el botón del panel borra de Storage un comprobante que estaba en la cola", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
  test.skip(!url || !key, "Necesita la URL y la clave pública del Supabase local.");

  // 1) Un visitante sube un comprobante a la ruta que la base le reservó
  //    (F-174: sin reservarla, la policy del bucket no deja subir)…
  const slot = await request.post(`${url}/rest/v1/rpc/reserve_receipt_upload`, {
    headers: { apikey: key, "Content-Type": "application/json" },
    data: { p_mime: "image/png" },
  });
  const objectPath = String((await slot.json()).path ?? "");
  expect(objectPath).toMatch(/^\d{4}-\d{2}-\d{2}\/[0-9a-f]{32}\.png$/);
  const upload = await request.post(
    `${url}/storage/v1/object/payment-receipts/${objectPath}`,
    {
      headers: { apikey: key, "Content-Type": "image/png" },
      data: Buffer.from(PNG_BASE64, "base64"),
    }
  );
  expect(upload.ok()).toBe(true);
  // …y su pedido se rechaza: el comprobante va a la cola.
  const discard = await request.post(`${url}/rest/v1/rpc/discard_receipt`, {
    headers: { apikey: key, "Content-Type": "application/json" },
    data: { p_path: objectPath },
  });
  expect((await discard.json()).ok).toBe(true);
  // Bucket privado (H14): la URL pública no abre; el admin sí ve el archivo.
  const publicUrl = `${url}/storage/v1/object/public/payment-receipts/${objectPath}`;
  expect((await request.get(publicUrl)).status()).toBeGreaterThanOrEqual(400);
  const session = await request.post(`${url}/auth/v1/token?grant_type=password`, {
    headers: { apikey: key, "Content-Type": "application/json" },
    data: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
  });
  const token = (await session.json()).access_token as string;
  const asAdmin = () =>
    request.get(`${url}/storage/v1/object/authenticated/payment-receipts/${objectPath}`, {
      headers: { apikey: key, Authorization: `Bearer ${token}` },
    });
  expect((await asAdmin()).status()).toBe(200);

  // 2) El admin borra la cola desde el panel. «Borrar los comprobantes»
  // pregunta desde G02b; el cuadro se acepta solo. El botón y el aviso ya no
  // dicen «Storage» ni «del bucket» (D113, docs/09: cambia el texto visible,
  // no lo que se prueba).
  await loginAdmin(page);
  await acceptConfirms(page);
  await page.goto("/admin/datos");
  await expect(page.getByText(objectPath)).toBeVisible();
  await page.getByRole("button", { name: "Borrar los comprobantes" }).click();
  // B7.6: el aviso dice el plural bien («1 comprobante borrado», no «comprobante(s)»).
  await expect(page.getByText("1 comprobante borrado", { exact: true })).toBeVisible({
    timeout: 20_000,
  });

  // 3) El archivo ya no existe en el bucket.
  await expect.poll(async () => (await asAdmin()).status()).not.toBe(200);
});
