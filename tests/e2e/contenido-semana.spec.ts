import { createHmac } from "node:crypto";
import { expect, test, type APIRequestContext } from "@playwright/test";
import { formatMoney } from "@/lib/utils";
import {
  acceptConfirmIfShown,
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  deleteTestRows,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  settle,
} from "./helpers";

/**
 * Marketing → Contenido con la Edge Function `ai-weekly` (H23b): con dos
 * publicaciones de la semana pasada, el dueño prepara la semana desde el
 * panel (en la pila local corre el proveedor simulado), aprueba una
 * propuesta, pide su guion y una variante. Solo en la CI (Supabase local
 * con `supabase functions serve`); limpia la competencia al final (la
 * semana queda: la base no la borra por la API) y, con el token de
 * service_role de abajo, el guion que escribió: el cupo es de 5 guiones por
 * semana, y en una base local que se reutiliza la sexta corrida de la misma
 * semana chocaba con él («quota»).
 *
 * El tope cuenta la semana real de Quito (ai_spent_this_week) y, desde la
 * fila 1.8, también el mes (ai_spent_this_month): en una base local que se
 * reutiliza, las corridas simuladas de otras pruebas suman y frenarían el
 * lote. Antes de empezar se borran las simuladas de esta semana y de este mes
 * con un token de service_role firmado con el secreto del Supabase local
 * (como rrhh.spec); sin el secreto no se toca nada. La segunda prueba pone
 * el tope mensual en 0 desde Configuración, ve que la línea del gasto dice
 * los cuatro montos de `ai_budget_status` (el mes en 0), ve el freno en
 * Contenido y lo deja como estaba.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const STAMP = Date.now();
const DAY_MS = 86_400_000;
const ECUADOR_UTC_OFFSET_H = 5;
let token = "";
let competitorId = "";
/** La propuesta a la que la prueba le pidió el guion (se le borra al final). */
let scriptedProposalId = "";

/** Lunes de esta semana en Quito, como lo calcula la función. */
function mondayOf(date: Date): string {
  const ec = new Date(date.getTime() - ECUADOR_UTC_OFFSET_H * 3_600_000);
  const day = (ec.getUTCDay() + 6) % 7;
  return new Date(ec.getTime() - day * DAY_MS).toISOString().slice(0, 10);
}
const shift = (key: string, days: number) =>
  new Date(Date.parse(`${key}T00:00:00Z`) + days * DAY_MS).toISOString().slice(0, 10);
const WEEK = mondayOf(new Date());

function headers() {
  return {
    apikey: KEY,
    Authorization: `Bearer ${token}`,
    "Content-Type": "application/json",
    Prefer: "return=representation",
  };
}

/** Un token de service_role firmado con el secreto del Supabase local; sin el secreto, nada. */
function serviceToken(): string {
  const secret = process.env.SUPABASE_JWT_SECRET;
  if (!secret) return "";
  const b64 = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const now = Math.floor(Date.now() / 1000);
  const head = b64({ alg: "HS256", typ: "JWT" });
  const body = b64({
    role: "service_role",
    iss: "supabase-demo",
    iat: now,
    exp: now + 300,
  });
  const sig = createHmac("sha256", secret).update(`${head}.${body}`).digest("base64url");
  return `${head}.${body}.${sig}`;
}

/**
 * Las corridas simuladas de esta semana y de este mes (solo existen en local
 * y en la CI): desde la fila 1.8 el tope mensual cuenta el mes calendario de
 * Quito, que puede empezar antes que la semana.
 */
async function clearSimulatedRuns(request: APIRequestContext) {
  const service = serviceToken();
  if (!service) return;
  const offset = `T${String(ECUADOR_UTC_OFFSET_H).padStart(2, "0")}:00:00Z`;
  // El lunes y el día 1 a las 00:00 de Quito, en UTC; el que sea antes.
  const quitoToday = new Date(Date.now() - ECUADOR_UTC_OFFSET_H * 3_600_000);
  const monthStart = `${quitoToday.toISOString().slice(0, 8)}01${offset}`;
  const weekStart = `${WEEK}${offset}`;
  const since = monthStart < weekStart ? monthStart : weekStart;
  const res = await request.delete(
    `${URL}/rest/v1/ai_runs?model=eq.simulado&created_at=gte.${since}`,
    { headers: { apikey: KEY, Authorization: `Bearer ${service}` } }
  );
  expect(res.ok(), await res.text()).toBe(true);
}

/** El tope mensual que había antes de la prueba del freno (para dejarlo igual). */
let monthlyCapBefore: unknown = null;

/**
 * Lee el tope mensual con la sesión del dueño, o lo deja como estaba con
 * service_role: desde B9.1 (S15) subir un tope pide la app del dueño, que la
 * prueba no tiene. Sin el secreto local, no lo toca.
 */
async function monthlyCap(request: APIRequestContext, value?: unknown) {
  if (value === undefined) {
    const res = await request.get(
      `${URL}/rest/v1/app_settings?key=eq.ai_monthly_budget_usd&select=value`,
      { headers: headers() }
    );
    return ((await res.json()) as { value: unknown }[])[0]?.value ?? null;
  }
  const service = serviceToken();
  if (!service) return;
  const res = await request.patch(
    `${URL}/rest/v1/app_settings?key=eq.ai_monthly_budget_usd`,
    {
      headers: {
        apikey: KEY,
        Authorization: `Bearer ${service}`,
        "Content-Type": "application/json",
      },
      data: { value },
    }
  );
  expect(res.ok(), "no se pudo dejar el tope mensual como estaba").toBe(true);
}

/** Lo gastado y los topes como los mira la base al frenar (ai_budget_status), con la sesión del dueño. */
async function budgetStatus(request: APIRequestContext) {
  const res = await request.post(`${URL}/rest/v1/rpc/ai_budget_status`, {
    headers: headers(),
    data: {},
  });
  const body = (await res.json()) as Record<string, unknown>;
  expect(body.ok, JSON.stringify(body)).toBe(true);
  return {
    spent: Number(body.spent),
    cap: Number(body.cap),
    monthSpent: Number(body.month_spent),
    monthCap: Number(body.month_cap),
  };
}

/** Una cuenta vigilada con dos publicaciones de la semana anterior. */
async function seed(request: APIRequestContext) {
  const login = await request.post(`${URL}/auth/v1/token?grant_type=password`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
  });
  token = (await login.json()).access_token ?? "";
  const competitor = await request.post(`${URL}/rest/v1/competitors`, {
    headers: headers(),
    data: {
      name: `Competencia e2e ${STAMP}`,
      platform: "instagram",
      handle: `e2e-${STAMP}`,
    },
  });
  competitorId = (await competitor.json())[0]?.id ?? "";
  expect(competitorId).not.toBe("");
  const from = shift(WEEK, -7);
  const posts = await request.post(`${URL}/rest/v1/competitor_posts`, {
    headers: headers(),
    data: [
      {
        competitor_id: competitorId,
        url: `https://www.instagram.com/p/e2e-${STAMP}-a/`,
        post_type: "video_corto",
        published_at: `${from}T18:00:00-05:00`,
        views: 2000,
        likes: 80,
        comments: 12,
        topic: "producto",
        hook_type: "pregunta",
        caption_public: "¿Con o sin ají? Cuéntanos.",
      },
      {
        competitor_id: competitorId,
        url: `https://www.instagram.com/p/e2e-${STAMP}-b/`,
        post_type: "foto",
        published_at: `${shift(WEEK, -2)}T12:00:00-05:00`,
        views: 500,
        likes: 20,
        comments: 3,
        topic: "lugar",
        hook_type: "antojo_visual",
        caption_public: "El patio al atardecer.",
      },
    ],
  });
  expect(posts.ok(), await posts.text()).toBe(true);
}

test.describe("el lote semanal desde el panel", () => {
  test.beforeAll(async ({ request }) => {
    test.skip(!HAS_ADMIN || !URL || !KEY, NO_ADMIN_REASON);
    await clearSimulatedRuns(request);
    await seed(request);
    monthlyCapBefore = await monthlyCap(request);
  });
  test.afterAll(async ({ request }) => {
    // R6b-2: por la API una cuenta no se borra (se archiva); se limpia con service_role.
    if (competitorId)
      await deleteTestRows(request, "competitors", `id=eq.${competitorId}`);
    if (!token) return;
    // El tope mensual vuelve a lo que era (6 de fábrica si no había valor),
    // aunque la prueba del freno haya fallado a la mitad.
    await monthlyCap(request, monthlyCapBefore ?? 6);
    // Las corridas frenadas de la prueba (costo 0) y el guion que escribió se
    // borran, solo en local y en la CI: el guion cuenta para el cupo de la semana.
    const service = serviceToken();
    if (service) {
      const auth = { apikey: KEY, Authorization: `Bearer ${service}` };
      await request.delete(
        `${URL}/rest/v1/ai_runs?status=eq.tope&week_start=eq.${WEEK}&created_at=gte.${new Date(STAMP).toISOString()}`,
        { headers: auth }
      );
      if (scriptedProposalId) {
        const res = await request.delete(
          `${URL}/rest/v1/proposal_scripts?proposal_id=eq.${scriptedProposalId}`,
          { headers: auth }
        );
        expect(res.ok(), await res.text()).toBe(true);
      }
    }
  });

  test("prepara la semana, aprueba, pide el guion y una variante", async ({ page }) => {
    test.setTimeout(150_000);
    await loginAdmin(page);
    await page.goto("/admin/marketing/contenido");
    await settle(page);
    // Si la semana ya existía (corridas anteriores en local), se rehace con
    // confirmación. Como el cuadro puede no aparecer, se acepta aquí si llega
    // (un manejador de locator también valdría: `toHaveURL` sí lo dispara; lo
    // que no lo dispara es `goto`, `waitForURL` o `waitForResponse`).
    await page.getByTestId("prepare-week").click();
    await acceptConfirmIfShown(page);
    await expect(page).toHaveURL(new RegExp(`semana=${WEEK}`), { timeout: 90_000 });
    await expect(page.getByTestId("weekly-brief")).toContainText("(simulado)", {
      timeout: 30_000,
    });
    // El gasto de la semana real y del mes, con sus topes, los mismos con que
    // frena la base (ai_budget_status con la sesión del dueño; fila 1.8).
    await expect(page.getByTestId("ai-budget")).toContainText(
      "Gasto de la IA esta semana"
    );
    await expect(page.getByTestId("ai-budget")).toContainText("este mes:");

    const pending = page
      .getByTestId("proposal-card")
      .filter({
        has: page
          .getByTestId("proposal-status")
          .getByText("Por decidir", { exact: true }),
      })
      .first();
    await expect(pending).toBeVisible();
    const id = (await pending.getAttribute("data-proposal-id")) ?? "";
    expect(id).not.toBe("");
    const card = page.locator(`[data-proposal-id="${id}"]`);
    await card.getByRole("button", { name: "Aprobar" }).click();
    await expect(page.getByText("Propuesta aprobada")).toBeVisible();

    scriptedProposalId = id;
    await card.getByTestId("write-script").click();
    await expect(page.getByText("Guion escrito.")).toBeVisible({ timeout: 60_000 });
    await expect(card.getByTestId("proposal-script")).toBeVisible();

    const variants = page.getByTestId("proposal-card").filter({ hasText: "Variante de" });
    const before = await variants.count();
    await card.getByTestId("request-variant").click();
    await expect(page.getByText("Variante agregada a la semana.")).toBeVisible({
      timeout: 60_000,
    });
    await expect(variants).toHaveCount(before + 1);
  });

  // B8.3: el historial. El dueño corrige una propuesta (queda la versión 2,
  // con la de la IA a la vista), la manda a producir, copia el prompt y, al
  // rehacer la semana, lo que no se decidió pasa a «Reemplazadas al rehacer»
  // en vez de borrarse; lo decidido sigue en el panel.
  test("edita una propuesta, ve sus versiones, la manda a producir y rehace sin perder nada", async ({
    page,
    context,
  }) => {
    test.setTimeout(180_000);
    await context.grantPermissions(["clipboard-read", "clipboard-write"]);
    await loginAdmin(page);
    await page.goto("/admin/marketing/contenido");
    await settle(page);
    await page.getByTestId("prepare-week").click();
    await acceptConfirmIfShown(page);
    await expect(page).toHaveURL(new RegExp(`semana=${WEEK}`), { timeout: 90_000 });
    await expect(page.getByTestId("weekly-brief")).toContainText("(simulado)", {
      timeout: 30_000,
    });
    const pending = page
      .getByTestId("proposal-card")
      .filter({
        has: page
          .getByTestId("proposal-status")
          .getByText("Por decidir", { exact: true }),
      })
      .first();
    const id = (await pending.getAttribute("data-proposal-id")) ?? "";
    expect(id).not.toBe("");
    const card = page.locator(`[data-proposal-id="${id}"]`);
    const title = `Corregida por el dueño ${STAMP}`;

    await card.getByTestId("edit-proposal").click();
    const editor = page.getByRole("dialog");
    await editor.getByTestId("edit-title").fill(title);
    await editor.getByTestId("edit-save").click();
    await expect(page.getByText("Guardado: queda la versión 2.")).toBeVisible();
    await expect(card).toContainText(title);
    await expect(card.getByTestId("proposal-edited")).toBeVisible();

    await card.getByTestId("proposal-versions").click();
    const versions = page.getByRole("dialog");
    await expect(versions.getByTestId("version-proposal-1")).toContainText("la IA");
    await expect(versions.getByTestId("version-proposal-2")).toContainText("el equipo");
    await expect(versions.getByTestId("version-proposal-2")).toContainText(
      "Cambió: Título"
    );
    await versions.getByRole("button", { name: "Cerrar" }).click();

    await card.getByRole("button", { name: "Aprobar" }).click();
    await expect(page.getByText("Propuesta aprobada")).toBeVisible();
    await card.getByRole("button", { name: "Marcar enviada" }).click();
    await expect(page.getByText("Marcada como enviada a producir")).toBeVisible();
    await expect(card.getByTestId("proposal-status")).toHaveText("Enviada");

    await card.getByTestId("copy-prompt").click();
    // El aviso entero: desde D88 (docs/09) una propuesta de video enviada
    // muestra la casilla «Este video se hizo con IA (por ejemplo, con el
    // prompt copiado)…», y con solo «Prompt copiado» la prueba chocaba con
    // ella cuando la primera «Por decidir» era un video (intermitente).
    await expect(
      page.getByText("Prompt copiado: pégalo en la herramienta que uses.")
    ).toBeVisible();
    const copied = await page.evaluate(() => navigator.clipboard.readText());
    expect(copied).toContain(`Título: ${title}`);

    // Rehacer: la enviada se queda; las que nadie decidió pasan al historial.
    await page.getByTestId("prepare-week").click();
    await acceptConfirmIfShown(page);
    await expect(page.getByTestId("proposals-superseded")).toBeVisible({
      timeout: 90_000,
    });
    await expect(page.locator(`[data-proposal-id="${id}"]`)).toContainText(title);
    await page.getByTestId("proposals-superseded").locator("summary").click();
    await expect(page.getByTestId("superseded-item").first()).toBeVisible();
  });

  // Fila 1.8: el tope mensual en Configuración → IA (B8.5; antes en Marketing; con el mensaje de
  // la base) y, con el mes en 0, la IA se frena y el panel dice por qué junto
  // al estado de la semana. Va después de la anterior, en el mismo archivo:
  // con el tope en 0, otra prueba que llamara a la IA a la vez se frenaría.
  test("con el tope mensual en cero la IA se frena y el panel dice por qué", async ({
    page,
    request,
  }) => {
    test.setTimeout(150_000);
    await loginAdmin(page);
    await page.goto("/admin/configuracion/ia");
    await settle(page);
    const field = page.locator("#ai_monthly_budget_usd");
    const form = page.locator("form", { has: field });
    await field.fill("6.01");
    await form.getByRole("button", { name: "Guardar" }).click();
    await expect(
      page.getByText("El tope mensual de la IA va de 0 a 6 dólares.")
    ).toBeVisible();
    await field.fill("0");
    await form.getByRole("button", { name: "Guardar" }).click();
    await expect(page.getByText("Configuración guardada")).toBeVisible();

    await page.goto(`/admin/marketing/contenido?semana=${WEEK}`);
    await settle(page);
    // La línea del gasto dice lo mismo con que frena la base: los cuatro
    // montos de ai_budget_status, cada uno en su lugar, y el mes en 0 (con el
    // tope en 0 nada puede gastar mientras tanto). D109: los formateadores
    // piden el idioma; la prueba corre en español.
    const status = await budgetStatus(request);
    expect(status.monthCap).toBe(0);
    await expect(page.getByTestId("ai-budget")).toHaveText(
      `Gasto de la IA esta semana: ${formatMoney(status.spent, "es")} de ${formatMoney(status.cap, "es")}` +
        ` · este mes: ${formatMoney(status.monthSpent, "es")} de ${formatMoney(0, "es")}`
    );
    await page.getByTestId("prepare-week").click();
    await acceptConfirmIfShown(page);
    // Si la semana ya estaba lista, se conserva y el aviso dice el tope; si no,
    // queda fallida. En los dos casos, el motivo queda junto al estado.
    await expect(page.getByTestId("ai-run-note")).toContainText("tope mensual", {
      timeout: 90_000,
    });

    // B9.1 (S15): volver a subirlo desde la pantalla pide la contraseña, el
    // código de la app y el motivo (el cuadro); la prueba no tiene la app, así
    // que cierra el cuadro y afterAll lo deja como estaba con service_role.
    await page.goto("/admin/configuracion/ia");
    await settle(page);
    await page.locator("#ai_monthly_budget_usd").fill("6");
    await page
      .locator("form", { has: page.locator("#ai_monthly_budget_usd") })
      .getByRole("button", { name: "Guardar" })
      .click();
    const strong = page.getByRole("dialog");
    await expect(strong.getByText("Cambiar un ajuste sensible")).toBeVisible();
    await strong.getByRole("button", { name: "No, volver" }).click();
    await expect(strong).toHaveCount(0);
  });
});
