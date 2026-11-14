import { randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { expect, test, type APIRequestContext } from "@playwright/test";
import { AI_LABEL_LINE } from "@/lib/content-media-pure";
import {
  acceptConfirmIfShown,
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  deleteTestRows,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  NO_SERVICE_REASON,
  rpcAs,
  serviceRoleToken,
  session,
  settle,
} from "./helpers";
import { expectFits } from "./overflow";

/**
 * Las imágenes con IA (B8.6, docs/16 §8 y §14) con la Edge Function
 * `ai-media` simulada (en la pila local, sin clave de Google): una propuesta
 * elegida con su plato (la foto, en el bucket de la carta) y su guion con
 * prompts, sembrada con service_role en una semana de prueba lejana. El
 * dueño pide una imagen (vuelve lista, con su miniatura firmada), pide otra y
 * la descarta con motivo (el cuadro pregunta antes), intenta publicar sin la
 * casilla (el mensaje de la base), marca «El plato se ve igual al real» y la
 * etiqueta, y publica: el texto termina con la línea «Hecho con IA». Lo
 * gastado en imágenes sube. Lo sembrado se borra al final (la semana, con sus
 * propuestas, guiones e imágenes; los archivos; las corridas y el plato).
 *
 * D85 (F-343, F-345): la propuesta dice su red y trae el texto listo para
 * pegar («Copiar texto», con la línea «Hecho con IA» si hay imágenes); la
 * semana muestra los patrones que vio la IA y «Qué se envió y qué volvió»
 * (una copia sembrada con service_role por ai_save_run_io); cada imagen dice
 * cómo se hizo (la foto de entrada, el prompt, el modelo, el costo) y hasta
 * cuándo se conserva (90 días; publicada, 365); y el informe de la semana se
 * imprime sin la cabecera ni las pestañas. La copia cae con su corrida.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const STAMP = Date.now();
/** Una semana de prueba lejos de las de verdad: el panel la abre con ?semana=. */
const WEEK = "2024-03-04";
const TITLE = `Imagen e2e ${STAMP}`;
/** D85: el texto listo y lo que se le mandó a la IA en la corrida sembrada. */
const POST_TEXT = `Así sale el plato de la prueba ${STAMP}. #quito #comidaecuatoriana`;
const SENT = `Tablero de la prueba e2e ${STAMP}`;
const PATTERN = `Preguntas al final (prueba ${STAMP})`;
const PHOTO = readFileSync("tests/fixtures/plato-ia.png");
const photoPath = `platos/${randomUUID()}.png`;
let ownerToken = "";
let briefId = "";
let dishId = "";
let proposalId = "";
let runId = "";

const json = (token: string) => ({
  apikey: KEY,
  Authorization: `Bearer ${token}`,
  "Content-Type": "application/json",
});

/** El plato con su foto, la propuesta elegida con ese plato y su guion con dos prompts. */
async function seed(request: APIRequestContext, service: string) {
  const up = await request.post(`${URL}/storage/v1/object/menu-images/${photoPath}`, {
    headers: {
      apikey: KEY,
      Authorization: `Bearer ${service}`,
      "Content-Type": "image/png",
    },
    data: PHOTO,
  });
  expect(up.ok(), await up.text()).toBe(true);
  const dish = await request.post(`${URL}/rest/v1/menu_items`, {
    headers: { ...json(service), Prefer: "return=representation" },
    data: {
      name: `zz e2e plato ia ${STAMP}`,
      category: "entradas",
      price: 5,
      image_url: `${URL}/storage/v1/object/public/menu-images/${photoPath}`,
    },
  });
  expect(dish.ok(), await dish.text()).toBe(true);
  dishId = (await dish.json())[0]?.id ?? "";
  const asService = rpcAs(request, service);
  const saved = (await asService("ai_save_week", {
    p: {
      week_start: WEEK,
      status: "listo",
      summary_3_lines: "(prueba e2e de las imágenes)",
      evidence: [
        { pattern: PATTERN, evidence: ["p01"], why_it_works: "invitan a comentar" },
      ],
      data_quality_note: "Pocas publicaciones: tomar con cautela.",
      proposals: [
        {
          title: TITLE,
          effort: "bajo",
          rubric_score: 75,
          platforms: ["instagram"],
          post_text: POST_TEXT,
        },
      ],
      purchases: [],
    },
  })) as { ok: boolean; brief_id?: string };
  expect(saved.ok, JSON.stringify(saved)).toBe(true);
  briefId = saved.brief_id ?? "";
  const found = await request.get(
    `${URL}/rest/v1/marketing_proposals?brief_id=eq.${briefId}&title=eq.${encodeURIComponent(TITLE)}&select=id`,
    { headers: json(service) }
  );
  proposalId = ((await found.json()) as { id: string }[])[0]?.id ?? "";
  ownerToken = await session(request, ADMIN_EMAIL ?? "", ADMIN_PASSWORD ?? "");
  const asOwner = rpcAs(request, ownerToken);
  const chosen = await asOwner("ai_decide_proposal", {
    p_id: proposalId,
    p_decision: "aprobada",
    p_reason: null,
  });
  const linked = await asOwner("ai_edit_proposal", {
    p_id: proposalId,
    p: { menu_item_id: dishId },
  });
  const script = await asService("ai_save_script", {
    p: {
      proposal_id: proposalId,
      scenes: [
        { from_s: 0, to_s: 3, shot: "El plato", on_screen: "", voice: "" },
        { from_s: 3, to_s: 8, shot: "La mesa", on_screen: "", voice: "" },
      ],
      caption: "Texto de la prueba",
      hashtags: [],
      duration_s: 8,
      image_prompts: [
        { scene_index: 0, prompt: "El plato sobre la mesa de madera" },
        { scene_index: 1, prompt: "La mesa servida, luz de tarde" },
      ],
      video_prompt: "Video vertical del plato",
    },
  });
  expect([chosen, linked, script].map((r) => (r as { ok: boolean }).ok)).toEqual([
    true,
    true,
    true,
  ]);
  // D85: una corrida de la semana (ya anotada) con su copia, como la deja ai-weekly.
  const run = await request.post(`${URL}/rest/v1/ai_runs`, {
    headers: { ...json(service), Prefer: "return=representation" },
    data: { week_start: WEEK, step: "resumen", model: "simulado", status: "ok" },
  });
  expect(run.ok(), await run.text()).toBe(true);
  runId = ((await run.json()) as { id: string }[])[0]?.id ?? "";
  const copy = (await asService("ai_save_run_io", {
    p: {
      run_id: runId,
      payload: { step: "resumen", model: "simulado", effort: "low", prompt: SENT },
      response: {
        model: "simulado",
        outcome: "tool",
        input: { summary_3_lines: ["a", "b", "c"] },
      },
    },
  })) as { ok: boolean };
  expect(copy.ok, JSON.stringify(copy)).toBe(true);
}

test.describe("las imágenes con IA de una propuesta", () => {
  test.beforeAll(async ({ request }) => {
    test.skip(!HAS_ADMIN || !URL || !KEY, NO_ADMIN_REASON);
    const service = serviceRoleToken();
    test.skip(!service, NO_SERVICE_REASON);
    await seed(request, service ?? "");
  });
  test.afterAll(async ({ request }) => {
    const service = serviceRoleToken();
    if (!service) return;
    const files = briefId
      ? ((await (
          await request.get(
            `${URL}/rest/v1/proposal_media?proposal_id=eq.${proposalId}&select=storage_path`,
            { headers: json(service) }
          )
        ).json()) as { storage_path: string | null }[])
      : [];
    const paths = files.flatMap((f) => (f.storage_path ? [f.storage_path] : []));
    if (paths.length)
      await request.delete(`${URL}/storage/v1/object/marketing-media`, {
        headers: json(service),
        data: { prefixes: paths },
      });
    await request.delete(`${URL}/storage/v1/object/menu-images`, {
      headers: json(service),
      data: { prefixes: [photoPath] },
    });
    // Las corridas de las imágenes se anotan a la semana de su propuesta.
    await deleteTestRows(request, "ai_runs", `week_start=eq.${WEEK}`);
    if (briefId) await deleteTestRows(request, "weekly_briefs", `id=eq.${briefId}`);
    if (dishId) await deleteTestRows(request, "menu_items", `id=eq.${dishId}`);
  });

  test("la red, el texto listo, los patrones, lo enviado y lo recibido, y el informe (D85)", async ({
    page,
    context,
  }) => {
    test.setTimeout(90_000);
    await context.grantPermissions(["clipboard-read", "clipboard-write"]);
    await loginAdmin(page);
    await page.goto(`/admin/marketing/contenido?semana=${WEEK}`);
    await settle(page);
    const card = page.locator(`[data-proposal-id="${proposalId}"]`);
    await expect(card.getByTestId("proposal-platform")).toHaveText("Instagram");
    await expect(card.getByTestId("post-text")).toContainText(POST_TEXT);
    await card.getByTestId("copy-post-text").click();
    await expect(page.getByText("Texto copiado: pégalo en la red.")).toBeVisible();
    expect(await page.evaluate(() => navigator.clipboard.readText())).toBe(POST_TEXT);

    // Los patrones que vio la IA, con su nota sobre los datos.
    const patterns = page.getByTestId("week-patterns");
    await patterns.locator("summary").click();
    await expect(patterns).toContainText(PATTERN);
    await expect(patterns.getByTestId("data-quality-note")).toContainText(
      "Pocas publicaciones"
    );

    // Qué se envió y qué volvió: la corrida de la semana y, al abrirla, el prompt tal cual.
    const io = page.getByTestId("week-io");
    await io.locator("summary").click();
    const item = io.getByTestId("io-item");
    await expect(item).toHaveCount(1);
    await expect(item).toContainText("resumen");
    await item.getByTestId("io-open").click();
    await expect(item.getByTestId("io-sent")).toHaveText(SENT);
    await expect(item.getByTestId("io-received")).toContainText("summary_3_lines");

    // El informe de la semana: la propuesta con su red y su texto; al imprimir, sin cabecera.
    await page.getByTestId("content-print-link").click();
    await expect(page).toHaveURL(new RegExp(`/contenido/imprimir\\?semana=${WEEK}`));
    const sheet = page.getByTestId("content-print");
    await expect(sheet.getByTestId("print-proposal")).toContainText(TITLE);
    await expect(sheet.getByTestId("print-platforms")).toContainText("Instagram");
    await expect(sheet.getByTestId("print-post-text")).toContainText(POST_TEXT);
    await page.emulateMedia({ media: "print" });
    await expect(page.getByTestId("marketing-header")).toBeHidden();
    await expect(
      page.getByRole("button", { name: "Imprimir o guardar como PDF" })
    ).toBeHidden();
    await expect(sheet).toBeVisible();
    await page.emulateMedia({ media: "screen" });
  });

  test("pide una imagen, descarta otra, la confirma y publica con la etiqueta", async ({
    page,
    request,
  }) => {
    test.setTimeout(150_000);
    await loginAdmin(page);
    await page.goto(`/admin/marketing/contenido?semana=${WEEK}`);
    await settle(page);
    const card = page.locator(`[data-proposal-id="${proposalId}"]`);
    const media = card.getByTestId("proposal-media");
    await expect(media.getByTestId("request-image")).toHaveCount(2);

    // Una por escena: vuelve lista, con su miniatura (URL firmada del bucket privado).
    await media.getByTestId("request-image").first().click();
    await expect(page.getByText("Imagen lista.")).toBeVisible({ timeout: 60_000 });
    const tile = media.getByTestId("media-tile").first();
    await expect(tile).toHaveAttribute("data-status", "listo");
    const image = tile.getByTestId("media-image");
    await expect(image).toBeVisible();
    await expect
      .poll(() => image.evaluate((el) => (el as HTMLImageElement).naturalWidth))
      .toBeGreaterThan(0);
    // D85: cómo se hizo (la foto del plato con que se pidió, el prompt, el modelo, el costo)
    // y hasta cuándo se conserva (sin publicar, 90 días).
    const details = tile.getByTestId("media-details");
    await details.locator("summary").click();
    await expect(details.getByTestId("media-prompt")).toHaveText(
      "El plato sobre la mesa de madera"
    );
    await expect(details).toContainText("simulado");
    await expect
      .poll(() =>
        details
          .getByTestId("media-input-photo")
          .evaluate((el) => (el as HTMLImageElement).naturalWidth)
      )
      .toBeGreaterThan(0);
    await expect(details.getByTestId("media-keep")).toContainText("90 días");

    // La segunda se descarta con su motivo (el cuadro pregunta antes).
    await media.getByTestId("request-image").nth(1).click();
    await expect(media.getByTestId("media-tile")).toHaveCount(2, { timeout: 60_000 });
    const second = media.getByTestId("media-tile").nth(1);
    await expect(second).toHaveAttribute("data-status", "listo");
    await second.getByTestId("media-discard").click();
    await media.getByTestId("media-discard-reason").fill("El plato salió de otro color");
    await media.getByTestId("media-discard-confirm").click();
    await acceptConfirmIfShown(page);
    await expect(page.getByText("Imagen descartada.")).toBeVisible();
    await expect(media.getByTestId("media-tile")).toHaveCount(1);
    await media.getByTestId("media-discarded").locator("summary").click();
    await expect(media.getByTestId("media-discarded")).toContainText(
      "El plato salió de otro color"
    );

    // Publicar sin la casilla: el mensaje de la base, tal cual.
    await expect(media.getByTestId("media-missing")).toBeVisible();
    await card.getByRole("button", { name: "Marcar publicada" }).click();
    await expect(
      page.getByText(
        "Antes de publicar, confirma que cada imagen se ve igual al plato real (o descártala)."
      )
    ).toBeVisible();

    // La casilla y la etiqueta; al publicar, el texto termina con la línea.
    await tile.getByTestId("media-real").click();
    await expect(page.getByText("Imagen confirmada.")).toBeVisible();
    await expect(tile.getByTestId("media-real")).toBeChecked();
    await media.getByTestId("confirm-label").click();
    await expect(page.getByText("Etiqueta confirmada.")).toBeVisible();
    await expect(media.getByTestId("confirm-label")).toBeChecked();
    await expect(media.getByTestId("media-missing")).toHaveCount(0);
    await card.getByRole("button", { name: "Marcar publicada" }).click();
    await expect(card.getByTestId("proposal-status")).toHaveText("Publicada");
    await expect(card.getByTestId("proposal-script")).toContainText(AI_LABEL_LINE);
    // D85: lo publicado se conserva 365 días (y lo dice; el texto está aunque el pliegue se cierre).
    await expect(tile.getByTestId("media-keep")).toContainText("Publicada o video");
    // Lo publicado se ve sin botones.
    await expect(media.getByTestId("media-image")).toBeVisible();
    await expect(media.getByTestId("request-image")).toHaveCount(0);
    await expect(media.getByTestId("media-real")).toHaveCount(0);

    // Lo gastado en imágenes subió (lo mismo que muestra Configuración → IA).
    const status = (await rpcAs(request, ownerToken)("ai_budget_status", {})) as {
      image_spent?: number | string;
    };
    expect(Number(status.image_spent)).toBeGreaterThan(0);

    // En el celular (390 px) nada se sale de su caja.
    await page.setViewportSize({ width: 390, height: 844 });
    await page.reload();
    await settle(page);
    await expect(media).toBeVisible();
    await expectFits(
      page,
      "Imágenes con IA a 390 px",
      '[data-testid="proposal-media"] *'
    );
  });
});
