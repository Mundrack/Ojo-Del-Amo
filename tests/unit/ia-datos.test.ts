import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import {
  AI_CHOICE_SETTINGS,
  AI_SETTINGS_LIMITS,
  type AiSettingKey,
} from "@/lib/ai-settings-pure";
import {
  EMPTY_POST_FORM,
  HOOK_TYPES,
  parseBoardRange,
  parseCoverageWeeks,
  PLATFORMS,
  POST_TYPES,
  postFormError,
  postFromForm,
  suggestLabels,
  toCompetitor,
  TONES,
  TOPICS,
} from "@/lib/competition-pure";

/**
 * Módulo de IA, parte de datos (H21): las listas cerradas son las mismas en
 * la skill, en la migración y en el panel; las reglas de etiquetas (DR24),
 * el rango del tablero, la ventana de cobertura y el formulario de captura.
 */
const MIGRATION = readFileSync(
  "supabase/migrations/20261011120000_h21_ia_datos.sql",
  "utf8"
);
const SKILL = readFileSync("ai/skills/competitor-analysis/SKILL.md", "utf8");
const sqlList = (values: readonly string[]) => values.map((v) => `'${v}'`).join(", ");
const skillList = (values: readonly string[]) => values.map((v) => `\`${v}\``).join(", ");

describe("listas cerradas: skill = migración = panel", () => {
  it.each([
    ["post_type", POST_TYPES],
    ["topic", TOPICS],
    ["hook_type", HOOK_TYPES],
    ["tone", TONES],
  ] as const)("%s", (field, values) => {
    expect(SKILL).toContain(`| \`${field}\` | ${skillList(values)} |`);
    expect(MIGRATION.replace(/\s+/g, " ")).toContain(sqlList(values));
  });

  it("las redes son las de la migración y una cuenta con otra red se descarta", () => {
    expect(MIGRATION).toContain(`platform in (${sqlList(PLATFORMS)})`);
    const row = { id: "1", name: "X", handle: "x", is_own: false, active: true };
    expect(toCompetitor({ ...row, platform: "tiktok" })?.platform).toBe("tiktok");
    expect(toCompetitor({ ...row, platform: "myspace" })).toBeNull();
  });

  // D98 (docs/09, F-340): el plazo de reposición y el margen de la compra
  // sugerida se mudaron a Configuración → Operación (PURCHASE_KEYS de
  // operation-pure.ts); sus topes y su semilla los compara
  // compra-sugerida-en-operacion.test.ts. Antes esta prueba los leía de
  // AI_SETTINGS_LIMITS y llamaba «Configuración → Marketing» a la pestaña
  // que, desde B8.5, es Configuración → IA.
  it("los topes de Configuración → IA son los de validate_app_setting", () => {
    const { ai_weekly_budget_usd: b, ai_monthly_budget_usd: m } = AI_SETTINGS_LIMITS;
    // El tope de la IA se movió a la base el 2026-10-15: de 0 a ai_weekly_cap_max().
    // El mensual (fila 1.8) va igual, de 0 a ai_monthly_cap_max(); la última
    // versión de validate_app_setting está en su migración y conserva el semanal.
    const CAP_MIGRATION = readFileSync(
      "supabase/migrations/20261015040000_ia_tope_en_la_base.sql",
      "utf8"
    );
    const MONTHLY_MIGRATION = readFileSync(
      "supabase/migrations/20261015060000_ia_topes_mensual.sql",
      "utf8"
    );
    const MEDIA_MIGRATION = readFileSync(
      "supabase/migrations/20261026030000_ia_proveedor_google_topes.sql",
      "utf8"
    );
    for (const sql of [CAP_MIGRATION, MONTHLY_MIGRATION])
      expect(sql).toContain(
        `public.try_numeric(v) between ${b.min} and public.ai_weekly_cap_max()`
      );
    expect(CAP_MIGRATION).toMatch(
      new RegExp(`ai_weekly_cap_max\\(\\)[\\s\\S]*?select ${b.max}::numeric;`)
    );
    expect(MONTHLY_MIGRATION).toContain(
      `public.try_numeric(v) between ${m.min} and public.ai_monthly_cap_max()`
    );
    expect(MONTHLY_MIGRATION).toMatch(
      new RegExp(`ai_monthly_cap_max\\(\\)[\\s\\S]*?select ${m.max}::numeric;`)
    );
    // Con centavos: sin el paso, el navegador solo acepta enteros.
    expect(b.step).toBe(0.01);
    expect(m.step).toBe(0.01);
    // Cada valor de fábrica lo siembra una migración (el mensual, la suya):
    // el formulario muestra solo lo que la base devolvió (aiSettingsFrom)…
    const SEEDED: Record<AiSettingKey, number> = {
      ai_weekly_budget_usd: 1,
      ai_monthly_budget_usd: 6,
      ai_image_weekly_budget_usd: 0.5,
      ai_video_monthly_budget_usd: 0,
    };
    for (const [key, value] of Object.entries(SEEDED)) {
      expect(`${MIGRATION}\n${MONTHLY_MIGRATION}\n${MEDIA_MIGRATION}`).toContain(
        `('${key}', '${value}'::jsonb)`
      );
    }
    // B8.5: los topes de los medios, iguales a los de la base (0 a 0,50 y 0 a 4),
    // y las opciones de las listas.
    const { ai_image_weekly_budget_usd: img, ai_video_monthly_budget_usd: vid } =
      AI_SETTINGS_LIMITS;
    expect(MEDIA_MIGRATION).toContain(
      `public.try_numeric(v) between ${img.min} and public.ai_image_weekly_cap_max()`
    );
    expect(MEDIA_MIGRATION).toMatch(
      new RegExp(`ai_image_weekly_cap_max\\(\\)[\\s\\S]*?select ${img.max}::numeric;`)
    );
    expect(MEDIA_MIGRATION).toContain(
      `public.try_numeric(v) between ${vid.min} and public.ai_video_monthly_cap_max()`
    );
    expect(MEDIA_MIGRATION).toMatch(
      new RegExp(`ai_video_monthly_cap_max\\(\\)[\\s\\S]*?select ${vid.max}::numeric;`)
    );
    for (const options of Object.values(AI_CHOICE_SETTINGS))
      expect(MEDIA_MIGRATION).toContain(
        `v in (${options.map((o) => `'${o}'`).join(", ")})`
      );
    // …y el del mensual es el mismo que usa la base cuando no hay valor (ai_monthly_cap).
    expect(MONTHLY_MIGRATION).toMatch(
      new RegExp(
        `'ai_monthly_budget_usd'\\),\\s*${SEEDED.ai_monthly_budget_usd}\\), 0\\)`
      )
    );
  });
});

describe("reglas de etiquetas (DR24, sin IA)", () => {
  it("sugieren promoción, proceso, pregunta, urgencia y humor por el texto", () => {
    expect(suggestLabels("¡2x1 en hamburguesas solo hoy!")).toEqual({
      topic: "promocion",
      hook_type: "oferta",
      tone: "urgente",
    });
    expect(suggestLabels("Así preparamos el cordero a la parrilla")).toMatchObject({
      topic: "proceso",
      hook_type: "proceso_en_marcha",
    });
    expect(suggestLabels("¿Con o sin cebolla? jaja")).toEqual({
      hook_type: "pregunta",
      tone: "humor",
    });
    expect(suggestLabels("Etiqueta a quien te debe un almuerzo")).toEqual({
      hook_type: "etiqueta",
    });
    expect(suggestLabels("")).toEqual({});
  });
});

describe("rango, ventana y formulario", () => {
  const now = new Date("2026-10-11T15:00:00Z");

  it("el tablero mira los últimos 7 días, ordena y recorta a un año", () => {
    expect(parseBoardRange({}, now)).toEqual({ from: "2026-10-05", to: "2026-10-11" });
    expect(parseBoardRange({ from: "2026-10-09", to: "2026-10-01" }, now)).toEqual({
      from: "2026-10-01",
      to: "2026-10-09",
    });
    expect(parseBoardRange({ from: "2020-01-01", to: "2026-10-11" }, now).from).toBe(
      "2025-10-11"
    );
    expect(parseBoardRange({ from: "2026-02-30" }, now).from).toBe("2026-10-05");
  });

  it("la ventana de cobertura va de 1 a 12 semanas y por defecto son 4", () => {
    expect(parseCoverageWeeks({ semanas: "8" })).toBe(8);
    expect(parseCoverageWeeks({ semanas: "0" })).toBe(4);
    expect(parseCoverageWeeks({ semanas: "x" })).toBe(4);
    expect(parseCoverageWeeks({})).toBe(4);
  });

  it("el formulario exige cuenta, https, fecha y números enteros", () => {
    const ok = {
      ...EMPTY_POST_FORM,
      competitorId: "c1",
      url: "https://instagram.com/p/abc",
      publishedAt: "2026-10-10T19:30",
      likes: "120",
      comments: "14",
      views: "",
    };
    expect(postFormError(ok)).toBeNull();
    expect(postFormError({ ...ok, competitorId: "" })).toBe("competitor_required");
    expect(postFormError({ ...ok, url: "http://x.com" })).toBe("url_invalid");
    expect(postFormError({ ...ok, publishedAt: "" })).toBe("date_required");
    expect(postFormError({ ...ok, likes: "1.200" })).toBe("number_invalid");
    expect(postFromForm(ok)).toMatchObject({
      published_at: "2026-10-10T19:30:00-05:00",
      likes: 120,
      comments: 14,
      views: null,
      topic: null,
    });
  });
});
