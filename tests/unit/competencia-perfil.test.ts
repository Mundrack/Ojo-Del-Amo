import { describe, expect, it } from "vitest";
import { runWeeklyBrief } from "@/lib/ai/brief";
import { createBudget } from "@/lib/ai/budget";
import {
  AI_MODEL,
  FALLBACK_MODEL,
  PER_CALL_CAP_USD,
  worstCaseUsd,
} from "@/lib/ai/models";
import { competitorsForModel, type CompetitorProfileInput } from "@/lib/ai/competitors";
import type { BoardPost } from "@/lib/ai/payload";
import { personalDataIn } from "@/lib/ai/privacy";
import type { AiRequest } from "@/lib/ai/provider";
import { writeScript } from "@/lib/ai/scripts";
import { simulatedProvider } from "@/lib/ai/simulated";
import { loadSkillTexts } from "@/lib/ai/skills";
import { buildSkills } from "@/lib/ai/skills-pure";
import { toolDefinition } from "@/lib/ai/tool-schema";
import { requestVariant } from "@/lib/ai/variant";
import {
  prepareWeek,
  profileOrFallback,
  profileText,
  type WeekInput,
} from "@/lib/ai/weekly";
import {
  COMPETITOR_PROFILE_LIMITS,
  firstProfileFormError,
  PRICE_RANGES,
  profileFormFrom,
  profileFormToPayload,
  RATING_SOURCES,
  type CompetitorProfileForm,
} from "@/lib/competitor-profile-pure";
import { PROFILE_LIMITS, PROFILE_NETWORKS } from "@/lib/marketing-profile-pure";
import { canOpen, sectionOf } from "@/lib/panel-sections-pure";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * Las fichas de la competencia (D87; migración 20261030032000): el
 * formulario sigue las reglas de `save_competitor_profile`, el modelo recibe
 * las fichas limpias y sin las notas, un lote con las fichas al máximo cabe
 * en el tope por llamada, y `ai_week_input` de las fichas es la versión
 * anterior más la clave nueva (así, si otro frente la cambia antes, la
 * prueba exige armarla sobre la suya en vez de pisarla).
 */
const MIGRATION_FILE = "20261030032000_fichas_de_la_competencia.sql";
const MIGRATION = migrationText(MIGRATION_FILE);
const WEEK_INPUT_HEAD = "create or replace function public.ai_week_input(";
/**
 * D87 (y D83: la segunda migración se arma sobre la primera): la migración
 * que define `ai_week_input` justo antes que la de las fichas, en el orden en
 * que se aplican. En lote2/u3 es la v3 (`20261015060000`); con el frente u2
 * integrado, la de la fecha de venta (`20261030025000`, D86). Antes de la
 * verificación del 3-nov la prueba comparaba con la v3 fija, y la v4 habría
 * pisado en silencio el cambio de u2.
 */
const PREVIOUS = migrationFiles
  .filter((f) => f < MIGRATION_FILE && migrationText(f).includes(WEEK_INPUT_HEAD))
  .at(-1);
const TODAY = "2026-11-03";
const texts = loadSkillTexts(process.cwd());

/** Una constante de `save_competitor_profile` (entera o numérica). */
function sqlConst(name: string): number {
  const m = MIGRATION.match(
    new RegExp(`\\b${name}\\s+constant (?:int|numeric) := (\\d+);`)
  );
  if (!m) throw new Error(`falta ${name} en la migración`);
  return Number(m[1]);
}

/** Un arreglo de textos de una constante `text[]` de la RPC. */
function sqlArray(name: string): string[] {
  const m = MIGRATION.match(
    new RegExp(`\\b${name}\\s+constant text\\[\\] := array\\[([^\\]]+)\\];`)
  );
  if (!m) throw new Error(`falta ${name} en la migración`);
  return [...m[1].matchAll(/'([^']+)'/g)].map((x) => x[1]);
}

/** El cuerpo de `ai_week_input` en una migración dada (hasta su primer `revoke`). */
function weekInputIn(sql: string): string {
  const start = sql.lastIndexOf(WEEK_INPUT_HEAD);
  const end = sql.indexOf("\nrevoke", start);
  return sql.slice(start, end);
}

/** El código sin las líneas que son solo comentario y con los espacios juntos. */
const code = (sql: string) =>
  sql
    .split("\n")
    .filter((l) => !/^\s*--/.test(l))
    .join("\n")
    .replace(/\s+/g, " ")
    .trim();

const FORM: CompetitorProfileForm = {
  sector: "  La Carolina ",
  cuisine: "Hamburguesas",
  price_range: "medio",
  typical_price: "9,50",
  dishes: [
    { name: " Doble queso ", price: "8.75" },
    { name: "", price: "3" },
    { name: "Costillas", price: "" },
  ],
  apps: " App uno , App dos,, ",
  rating: "4.6",
  rating_count: "812",
  rating_source: "google",
  positioning: " La parrilla del barrio ",
  notes: "",
  observed_on: "2026-11-02",
};

describe("las reglas del formulario son las de save_competitor_profile", () => {
  it("rangos, fuentes y límites iguales a la migración", () => {
    expect([...PRICE_RANGES]).toEqual(sqlArray("c_price_ranges"));
    expect([...RATING_SOURCES]).toEqual(sqlArray("c_rating_sources"));
    // Los CHECK de la tabla dicen lo mismo que la RPC.
    expect(MIGRATION).toContain(
      `price_range in (${PRICE_RANGES.map((r) => `'${r}'`).join(", ")})`
    );
    expect(MIGRATION).toContain(
      `rating_source in (${RATING_SOURCES.map((r) => `'${r}'`).join(", ")})`
    );
    const L = COMPETITOR_PROFILE_LIMITS;
    expect(L.label.max).toBe(sqlConst("c_label_max"));
    expect(L.positioning.max).toBe(sqlConst("c_positioning_max"));
    expect(L.notes.max).toBe(sqlConst("c_notes_max"));
    expect(L.price).toEqual({
      max: sqlConst("c_price_max"),
      scale: sqlConst("c_price_scale"),
    });
    expect(L.dishes).toEqual({
      items: sqlConst("c_dishes_max"),
      nameMax: sqlConst("c_dish_name_max"),
    });
    expect(L.apps).toEqual({
      items: sqlConst("c_apps_max"),
      min: sqlConst("c_app_min"),
      max: sqlConst("c_app_max"),
    });
    expect(L.rating).toEqual({
      min: sqlConst("c_rating_min"),
      max: sqlConst("c_rating_max"),
      scale: sqlConst("c_rating_scale"),
    });
    expect(L.ratingCount.max).toBe(sqlConst("c_rating_count_max"));
    expect(MIGRATION).toContain(`char_length(sector) between 1 and ${L.label.max}`);
    expect(MIGRATION).toContain(`char_length(notes) between 1 and ${L.notes.max}`);
    expect(MIGRATION).toContain(`typical_price_usd between 0 and ${L.price.max}`);
  });

  it("lo que se manda va recortado, con los números convertidos y sin platos vacíos", () => {
    expect(profileFormToPayload("c-1", FORM)).toEqual({
      competitor_id: "c-1",
      sector: "La Carolina",
      cuisine: "Hamburguesas",
      price_range: "medio",
      typical_price_usd: 9.5,
      signature_dishes: [
        { name: "Doble queso", price_usd: 8.75 },
        { name: "Costillas", price_usd: null },
      ],
      delivery_apps: ["App uno", "App dos"],
      rating: 4.6,
      rating_count: 812,
      rating_source: "google",
      positioning: "La parrilla del barrio",
      notes: "",
      observed_on: "2026-11-02",
    });
    expect(
      profileFormToPayload("c-1", {
        ...FORM,
        price_range: "",
        rating: "",
        rating_source: "",
      })
    ).toMatchObject({ price_range: null, rating: null, rating_source: null });
  });

  it("el aviso marca el primer campo que la base rechazaría", () => {
    const field = (patch: Partial<CompetitorProfileForm>) =>
      firstProfileFormError({ ...FORM, ...patch }, TODAY)?.field ?? null;
    expect(firstProfileFormError(FORM, TODAY)).toBeNull();
    expect(field({ sector: "s".repeat(121) })).toBe("sector");
    expect(field({ typical_price: "9.555" })).toBe("typical_price");
    expect(field({ typical_price: "abc" })).toBe("typical_price");
    expect(field({ typical_price: "501" })).toBe("typical_price");
    expect(
      field({
        dishes: [
          { name: "Uno", price: "" },
          { name: "uno", price: "" },
        ],
      })
    ).toBe("dishes");
    expect(field({ dishes: [{ name: "Uno", price: "-1" }] })).toBe("dish_price_0");
    expect(field({ apps: "A" })).toBe("apps");
    expect(field({ apps: "Uno, uno" })).toBe("apps");
    expect(field({ rating: "5.5" })).toBe("rating");
    expect(field({ rating: "4.65" })).toBe("rating");
    expect(field({ rating_source: "" })).toBe("rating_source");
    expect(field({ rating: "", rating_count: "3", rating_source: "" })).toBe(
      "rating_count"
    );
    expect(field({ rating_count: "2.5" })).toBe("rating_count");
    expect(field({ observed_on: "2026-11-04" })).toBe("observed_on");
    expect(field({ observed_on: "03/11/2026" })).toBe("observed_on");
    const empty = profileFormFrom(null, TODAY);
    expect(firstProfileFormError(empty, TODAY)).toEqual({
      field: "sector",
      key: "errors.empty",
    });
  });

  it("el formulario se arma desde la ficha guardada y, sin ficha, con la fecha de hoy", () => {
    expect(
      profileFormFrom(
        {
          competitor_id: "c-1",
          sector: "Norte",
          cuisine: null,
          price_range: "caro",
          typical_price_usd: 9.5,
          signature_dishes: [
            { name: "Doble", price_usd: 8.75 },
            { price_usd: 3 },
            "basura",
          ],
          delivery_apps: ["App uno", 3],
          rating: 4.6,
          rating_count: null,
          rating_source: "yelp",
          positioning: null,
          notes: "Abre domingos",
          observed_on: "2026-10-30",
          updated_at: "2026-10-30T12:00:00Z",
        },
        TODAY
      )
    ).toEqual({
      sector: "Norte",
      cuisine: "",
      price_range: "",
      typical_price: "9.5",
      dishes: [{ name: "Doble", price: "8.75" }],
      apps: "App uno",
      rating: "4.6",
      rating_count: "",
      rating_source: "",
      positioning: "",
      notes: "Abre domingos",
      observed_on: "2026-10-30",
    });
    expect(profileFormFrom(null, TODAY).observed_on).toBe(TODAY);
  });
});

/** Una ficha como la manda `ai_week_input` v5 (D87: al integrar el lote 2a pasó de v4 a v5). */
const card = (
  i: number,
  patch: Partial<CompetitorProfileInput> = {}
): CompetitorProfileInput => ({
  name: `Marca ${i}`,
  platform: "instagram",
  sector: "La Carolina",
  cuisine: "Parrilla",
  price_range: "medio",
  typical_price_usd: 9.5,
  signature_dishes: [{ name: "Doble queso", price_usd: 8.75 }],
  delivery_apps: ["App uno"],
  rating: 4.6,
  rating_count: 812,
  rating_source: "google",
  positioning: "La parrilla del barrio",
  observed_on: "2026-10-30",
  ...patch,
});

const week = (competitors?: CompetitorProfileInput[]): WeekInput => ({
  week_start: "2026-11-02",
  posts: [],
  sales: [],
  coverage: [],
  profile: null,
  cap: 1,
  spent: 0,
  competitor_profiles: competitors,
});

describe("lo que recibe la IA de la competencia", () => {
  // D87 (al integrar el lote 2a, 3-nov): el modelo ve hasta 8 fichas, no 10,
  // para que el lote al máximo quepa en el tope por llamada con D85.
  it("las fichas van limpias, recortadas a 8 y con la fecha tal cual", () => {
    const prepared = prepareWeek(
      week([
        card(0, {
          sector: "Pedidos al 0991234567",
          positioning: "Escríbenos a marca@ejemplo.com",
          // numeric de la base puede llegar como texto.
          typical_price_usd: "9.50" as unknown as number,
        }),
        ...Array.from({ length: 11 }, (_, i) => card(i + 1)),
      ]),
      texts.businessProfile
    ).payload;
    expect(prepared.competitors).toHaveLength(8);
    expect(prepared.data_quality.competitor_profiles).toBe(8);
    expect(prepared.competitors[0]).toEqual({
      account: "Marca 0",
      platform: "instagram",
      sector: "Pedidos al [número]",
      cuisine: "Parrilla",
      price_range: "medio",
      typical_price_usd: 9.5,
      dishes: [{ name: "Doble queso", price_usd: 8.75 }],
      apps: ["App uno"],
      rating: 4.6,
      rating_count: 812,
      rating_source: "google",
      positioning: "Escríbenos a [correo]",
      observed_on: "2026-10-30",
    });
    // Una ficha normal no dispara la guardia de datos personales (la fecha no es un número largo).
    expect(personalDataIn(prepared)).toEqual([]);
  });

  // D87: solo cambia el nombre de la versión (al integrar el lote 2a la de las fichas es la v5).
  it("una base sin ai_week_input v5 no manda fichas y el lote sigue", () => {
    const prepared = prepareWeek(week(undefined), texts.businessProfile).payload;
    expect(prepared.competitors).toEqual([]);
    expect(prepared.data_quality.competitor_profiles).toBe(0);
  });

  it("de cada ficha van a lo sumo 5 platos y 5 apps; las notas no existen en el payload", () => {
    const [c] = competitorsForModel([
      card(0, {
        signature_dishes: Array.from({ length: 10 }, (_, i) => ({ name: `Plato ${i}` })),
        delivery_apps: Array.from({ length: 8 }, (_, i) => `App ${i}`),
        ...({ notes: "privado" } as object),
      }),
    ]);
    expect(c.dishes).toHaveLength(5);
    expect(c.apps).toHaveLength(5);
    expect(JSON.stringify(c)).not.toContain("privado");
  });
});

describe("un lote con el perfil y las fichas al máximo cabe en el tope por llamada", () => {
  const words = (n: number) => "palabra ".repeat(n).slice(0, n);
  const L = COMPETITOR_PROFILE_LIMITS;
  const maxCard = (i: number): CompetitorProfileInput => ({
    name: `${i}${words(119)}`,
    platform: "instagram",
    sector: words(L.label.max),
    cuisine: words(L.label.max),
    price_range: "alto",
    typical_price_usd: L.price.max,
    signature_dishes: Array.from({ length: L.dishes.items }, (_, j) => ({
      name: `${j}${words(L.dishes.nameMax - 1)}`,
      price_usd: L.price.max,
    })),
    delivery_apps: Array.from(
      { length: L.apps.items },
      (_, j) => `${j}${words(L.apps.max - 1)}`
    ),
    rating: L.rating.max,
    rating_count: L.ratingCount.max,
    rating_source: "tripadvisor",
    positioning: words(L.positioning.max),
    observed_on: "2026-10-30",
  });
  const PL = PROFILE_LIMITS;
  const list = (items: number, max: number) =>
    Array.from({ length: items }, (_, i) => `${i}${words(max - 1)}`);
  const maxProfile = {
    voice: {
      adjectives: list(PL.adjectives.items, PL.adjectives.max),
      example_yes: words(PL.example.max),
      example_no: words(PL.example.max),
    },
    audience: words(PL.audience.max),
    niche: words(PL.niche.max),
    pillars: list(PL.pillars.items, PL.pillars.max),
    never_say: list(PL.never_say.items, PL.never_say.max),
    goals: list(PL.goals.items, PL.goals.max),
    active_networks: [...PROFILE_NETWORKS],
    signature_dishes: Array.from({ length: PL.dishes.items }, (_, i) => ({
      menu_item_id: `00000000-0000-4000-8000-00000000000${i}`,
      name: words(120),
      why: words(PL.dishes.whyMax),
    })),
    team: [{ note: words(PL.team_note.max) }],
  };
  const post = (i: number): BoardPost => ({
    id: `post-${i}`,
    competitor: `marca-${i % 8}`,
    platform: "instagram",
    is_own: i % 10 === 0,
    post_type: "video_corto",
    published_at: "2026-10-07T18:00:00+00:00",
    views: 1000 + i,
    likes: 50 + i,
    comments: 5 + i,
    shares: null,
    saves: null,
    topic: "producto",
    hook_type: "pregunta",
    tone: "cercano",
    engagement: 100 + i,
    is_outlier: i % 7 === 0,
    caption_public: "Texto público de la marca con el plato del día. "
      .repeat(9)
      .slice(0, 400),
  });
  const chars = (r: AiRequest) =>
    r.system.length + r.prompt.length + JSON.stringify(toolDefinition(r.tool)).length;

  it("resumen, crítico, guion y variante, también en el modelo de respaldo", async () => {
    const input: WeekInput = {
      ...week(Array.from({ length: 20 }, (_, i) => maxCard(i))),
      profile: maxProfile,
      posts: Array.from({ length: 60 }, (_, i) => post(i)),
      sales: [{ menu_item_id: "m1", name: "Oveja Negra", units: 9, revenue: 81 }],
      cap: 100,
    };
    const prepared = prepareWeek(input, texts.businessProfile);
    // D87 (al integrar el lote 2a): 8 fichas, no 10 (ver MAX_COMPETITORS).
    expect(prepared.payload.data_quality.competitor_profiles).toBe(8);
    const skills = buildSkills(
      texts,
      profileText(profileOrFallback(input.profile, texts.businessProfile))
    );
    const provider = simulatedProvider(prepared.payload);
    const deps = {
      provider,
      budget: createBudget(100, 0),
      skills,
      payload: prepared.payload,
      refs: prepared.refs,
    };
    const result = await runWeeklyBrief(deps);
    expect(result.status).toBe("listo");
    expect(await writeScript({ ...deps, proposal: result.proposals[0] })).toMatchObject({
      ok: true,
    });
    expect((await requestVariant({ ...deps, proposal: result.proposals[0] })).ok).toBe(
      true
    );
    expect(provider.calls.length).toBeGreaterThan(0);
    for (const request of provider.calls)
      for (const model of [AI_MODEL, FALLBACK_MODEL])
        expect(
          worstCaseUsd(model, chars(request), request.maxTokens)
        ).toBeLessThanOrEqual(PER_CALL_CAP_USD);
  });
});

describe("ai_week_input de las fichas (20261030032000)", () => {
  it("es la versión anterior más la clave competitor_profiles, y nada más", () => {
    expect(PREVIOUS).toBeDefined();
    const previous = code(weekInputIn(migrationText(PREVIOUS ?? "")));
    const v4 = code(weekInputIn(MIGRATION));
    const added = code(
      MIGRATION.slice(
        MIGRATION.indexOf("    'competitor_profiles', coalesce(("),
        MIGRATION.indexOf(
          "    'cap', public.ai_weekly_cap(),",
          MIGRATION.indexOf("'competitor_profiles'")
        )
      )
    );
    const constant = code("  c_competitor_profiles constant integer := 20;");
    expect(added.length).toBeGreaterThan(0);
    expect(v4.replace(` ${added}`, "").replace(` ${constant}`, "")).toBe(previous);
  });

  it("la versión vigente conserva la clave de las fichas sin las notas (para la integración con otros frentes)", () => {
    const vigente = latestFunctionBody("ai_week_input");
    expect(vigente).toContain("'competitor_profiles', coalesce((");
    expect(vigente).toMatch(/c\.active and c\.archived_at is null and not c\.is_own/);
    expect(vigente).not.toContain("cp.notes");
  });
});

describe("las fichas las ve y las llena solo el dueño", () => {
  it("Marketing solo se abre al dueño, el mismo que la RLS deja leer y la RPC deja guardar", () => {
    // CompetitorProfilesPanel muestra «Llenar ficha» sin preguntar quién
    // mira porque Marketing (y con él Competencia) solo se le abre al dueño
    // (`my_permissions().admin` = `is_admin()`). Si Marketing se abre al
    // personal (DR34), el panel tiene que esconder el formulario a quien no
    // es dueño: la base no le da las fichas y le respondería `forbidden`.
    const marketing = sectionOf("/admin/marketing");
    expect(marketing?.staff).toBe(false);
    expect(
      marketing && canOpen({ admin: false, permissions: ["marketing.view"] }, marketing)
    ).toBe(false);
    expect(MIGRATION).toContain(
      "using ((select public.is_admin()) and tenant_id = public.current_tenant_id());"
    );
    expect(MIGRATION).toMatch(
      /if not public\.is_admin\(\) then\s+return jsonb_build_object\('ok', false, 'error', 'forbidden'/
    );
  });
});
