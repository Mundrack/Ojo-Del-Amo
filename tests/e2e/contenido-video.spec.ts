import { expect, test, type APIRequestContext } from "@playwright/test";
import {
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
 * El video hecho se sube a 0 USD (D88, docs/16 §8): una propuesta elegida
 * con su guion (sin plato: el video no pide la foto), sembrada con
 * service_role en una semana de prueba lejana. El dueño intenta subir un
 * archivo que no es MP4 (el navegador lo frena sin llamar a la base), sube
 * un MP4 de prueba desmarcando «se hizo con IA» (el flujo pedir → subir →
 * cerrar; los bytes no son un video de verdad: la base mira el tipo y el
 * peso que dejó el almacén, no el códec), ve el cupo, intenta publicar sin
 * la casilla (el mensaje de la base, tal cual), la marca y publica sin que
 * se pida la etiqueta ni se agregue la línea «Hecho con IA». Lo sembrado se
 * borra al final (la semana con su propuesta, su guion y su medio, y el
 * archivo del bucket).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const STAMP = Date.now();
/** Una semana de prueba lejos de las de verdad (y de la de contenido-medios.spec.ts). */
const WEEK = "2024-03-11";
const TITLE = `Video e2e ${STAMP}`;
const CAPTION = "Texto de la prueba del video";
/** Unos bytes con la cabecera de un MP4 (ftyp): basta para el flujo, no para reproducirse. */
const MP4 = Buffer.from([
  0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x6d, 0x70, 0x34, 0x32, 0x00, 0x00,
  0x00, 0x00, 0x6d, 0x70, 0x34, 0x32, 0x69, 0x73, 0x6f, 0x6d,
]);
let ownerToken = "";
let briefId = "";
let proposalId = "";

const json = (token: string) => ({
  apikey: KEY,
  Authorization: `Bearer ${token}`,
  "Content-Type": "application/json",
});

/** La propuesta elegida (sin plato) y su guion con el prompt del video. */
async function seed(request: APIRequestContext, service: string) {
  const asService = rpcAs(request, service);
  const saved = (await asService("ai_save_week", {
    p: {
      week_start: WEEK,
      status: "listo",
      summary_3_lines: "(prueba e2e del video subido)",
      evidence: [],
      proposals: [{ title: TITLE, effort: "bajo", rubric_score: 75 }],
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
  const chosen = await rpcAs(request, ownerToken)("ai_decide_proposal", {
    p_id: proposalId,
    p_decision: "aprobada",
    p_reason: null,
  });
  const script = await asService("ai_save_script", {
    p: {
      proposal_id: proposalId,
      scenes: [{ from_s: 0, to_s: 8, shot: "El plato", on_screen: "", voice: "" }],
      caption: CAPTION,
      hashtags: [],
      duration_s: 8,
      image_prompts: [],
      video_prompt: "Video vertical del plato",
    },
  });
  expect([chosen, script].map((r) => (r as { ok: boolean }).ok)).toEqual([true, true]);
}

/** Los medios de la propuesta, leídos con service_role. */
async function mediaRows(request: APIRequestContext, service: string) {
  const res = await request.get(
    `${URL}/rest/v1/proposal_media?proposal_id=eq.${proposalId}&select=status,storage_path,made_with_ai,cost_usd`,
    { headers: json(service) }
  );
  return (await res.json()) as {
    status: string;
    storage_path: string | null;
    made_with_ai: boolean;
    cost_usd: number;
  }[];
}

test.describe("el video hecho de una propuesta", () => {
  test.beforeAll(async ({ request }) => {
    test.skip(!HAS_ADMIN || !URL || !KEY, NO_ADMIN_REASON);
    const service = serviceRoleToken();
    test.skip(!service, NO_SERVICE_REASON);
    await seed(request, service ?? "");
  });
  test.afterAll(async ({ request }) => {
    const service = serviceRoleToken();
    if (!service || !proposalId) return;
    const paths = (await mediaRows(request, service)).flatMap((m) =>
      m.storage_path ? [m.storage_path] : []
    );
    if (paths.length)
      await request.delete(`${URL}/storage/v1/object/marketing-media`, {
        headers: json(service),
        data: { prefixes: paths },
      });
    if (briefId) await deleteTestRows(request, "weekly_briefs", `id=eq.${briefId}`);
  });

  test("sube el video del equipo, lo confirma y publica sin la etiqueta", async ({
    page,
    request,
  }) => {
    test.setTimeout(120_000);
    const service = serviceRoleToken() ?? "";
    await loginAdmin(page);
    await page.goto(`/admin/marketing/contenido?semana=${WEEK}`);
    await settle(page);
    const card = page.locator(`[data-proposal-id="${proposalId}"]`);
    const media = card.getByTestId("proposal-media");
    const upload = media.getByTestId("video-upload");
    await expect(upload).toBeVisible();

    // Un archivo que no es MP4: lo frena el navegador y la base no recibe nada.
    await upload.getByTestId("video-file").setInputFiles({
      name: "plato.mov",
      mimeType: "video/quicktime",
      buffer: MP4,
    });
    await expect(page.getByText("El video tiene que ser un archivo MP4.")).toBeVisible();
    expect(await mediaRows(request, service)).toEqual([]);

    // El MP4 grabado por el equipo: listo, sin costo y con lo que se declaró.
    await upload.getByTestId("video-made-with-ai").uncheck();
    await upload.getByTestId("video-file").setInputFiles({
      name: "plato.mp4",
      mimeType: "video/mp4",
      buffer: MP4,
    });
    await expect(page.getByText("Video listo.")).toBeVisible({ timeout: 30_000 });
    const tile = media.getByTestId("video-tile");
    await expect(tile).toHaveAttribute("data-status", "listo");
    await expect(tile.getByTestId("video-origin")).toHaveText(
      "Video subido · grabado por el equipo"
    );
    await expect(tile.getByTestId("video-player")).toBeVisible();
    const rows = await mediaRows(request, service);
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({ status: "listo", made_with_ai: false });
    expect(Number(rows[0]?.cost_usd)).toBe(0);
    // Un video activo por propuesta.
    await expect(media.getByTestId("video-quota")).toBeVisible();

    // Publicar sin la casilla: el mensaje de la base, tal cual.
    await expect(media.getByTestId("media-missing")).toBeVisible();
    await card.getByRole("button", { name: "Marcar publicada" }).click();
    await expect(
      page.getByText(
        "Antes de publicar, confirma que el video se ve igual al plato real (o descártalo)."
      )
    ).toBeVisible();

    // Con la casilla, y sin IA, no se pide la etiqueta ni se agrega la línea.
    // La casilla muestra lo que guardó la base (`looks_real`), no se marca
    // sola al tocarla: `check()` exige el cambio en el acto y fallaba con
    // «did not change its state». Se toca, se espera la respuesta y se mira,
    // como la de la imagen en contenido-medios.spec.ts.
    await tile.getByTestId("video-real").click();
    await expect(page.getByText("Video confirmado.")).toBeVisible();
    await expect(tile.getByTestId("video-real")).toBeChecked();
    await expect(media.getByTestId("confirm-label")).toHaveCount(0);
    await expect(media.getByTestId("media-missing")).toHaveCount(0);
    await card.getByRole("button", { name: "Marcar publicada" }).click();
    await expect(card.getByTestId("proposal-status")).toHaveText("Publicada");
    await expect(card.getByTestId("proposal-script")).toContainText(CAPTION);
    await expect(card.getByTestId("proposal-script")).not.toContainText("Hecho con IA");
    // Lo publicado se ve sin botones.
    await expect(media.getByTestId("video-upload")).toHaveCount(0);
    await expect(media.getByTestId("video-real")).toHaveCount(0);

    // En el celular (390 px) nada se sale de su caja.
    await page.setViewportSize({ width: 390, height: 844 });
    await page.reload();
    await settle(page);
    await expect(media).toBeVisible();
    await expectFits(
      page,
      "El video subido a 390 px",
      '[data-testid="proposal-media"] *'
    );
  });
});
