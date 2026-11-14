import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { runWeeklyBrief } from "@/lib/ai/brief";
import { createBudget } from "@/lib/ai/budget";
import {
  AI_MODEL,
  FALLBACK_MODEL,
  PER_CALL_CAP_USD,
  worstCaseUsd,
} from "@/lib/ai/models";
import { isProfileFilled, type BoardPost } from "@/lib/ai/payload";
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
  firstFormError,
  formToPayload,
  PROFILE_LIMITS,
  PROFILE_NETWORKS,
  profileToForm,
  type ProfileForm,
} from "@/lib/marketing-profile-pure";

/**
 * El perfil de marca (F-344, D87; migración 20261030030000): la IA nunca
 * recibe la plantilla con corchetes, el payload dice si el perfil está lleno,
 * las reglas del formulario son las de la base y un perfil lleno al máximo
 * cabe en el tope por llamada de cada paso.
 */
const MIGRATION = readFileSync(
  "supabase/migrations/20261030030000_perfil_de_marca.sql",
  "utf8"
);
const texts = loadSkillTexts(process.cwd());

/** Una constante entera de `update_marketing_profile`. */
function sqlInt(name: string): number {
  const m = MIGRATION.match(new RegExp(`\\b${name}\\s+constant int := (\\d+);`));
  if (!m) throw new Error(`falta ${name} en la migración`);
  return Number(m[1]);
}

const week = (profile: WeekInput["profile"]): WeekInput => ({
  week_start: "2026-10-26",
  posts: [],
  sales: [],
  coverage: [],
  profile,
  cap: 1,
  spent: 0,
});

const FORM: ProfileForm = {
  adjectives: [" cercano ", "", "directo"],
  example_yes: " Se armó a las 12:03. ",
  example_no: "",
  audience: "",
  niche: "  Parrilla de barrio ",
  pillars: "Detrás de la parrilla\n\n  El plato de la semana  \n",
  never_say: "",
  goals: "",
  networks: ["youtube", "instagram"],
  dishes: [
    { menu_item_id: "plato-1", why: " La que más piden " },
    { menu_item_id: "", why: "sin plato" },
  ],
  team_note: "",
};

describe("lo que recibe la IA con el perfil vacío", () => {
  it("es la nota «perfil vacío», sin corchetes de plantilla ni la tabla que no existe", () => {
    const note = profileOrFallback(null, texts.businessProfile);
    expect(typeof note).toBe("string");
    // La plantilla vieja traía «[sector]», «[por día]», «[hamburguesa insignia]»…
    expect(note).not.toMatch(/\[[^\]\n]{2,}\]/);
    expect(note).toMatch(/perfil de marca vacío/i);
    expect(note).toContain("Configuración → Marketing");
    expect(note).not.toContain("business_profiles");
  });

  it("basta un campo escrito para que el perfil cuente como lleno", () => {
    expect(isProfileFilled(null)).toBe(false);
    expect(isProfileFilled({ voice: {}, pillars: [] })).toBe(false);
    expect(isProfileFilled({ voice: { adjectives: [] }, audience: "   " })).toBe(false);
    expect(isProfileFilled(texts.businessProfile)).toBe(false);
    expect(isProfileFilled(["algo"])).toBe(false);
    expect(isProfileFilled({ niche: "Parrilla de barrio" })).toBe(true);
    expect(isProfileFilled({ voice: { tono: "cercano" } })).toBe(true);
    expect(isProfileFilled({ team: [{ note: "Grabamos los martes" }] })).toBe(true);
    expect(
      isProfileFilled({
        signature_dishes: [{ menu_item_id: "plato-1", name: "Oveja Negra" }],
      })
    ).toBe(true);
  });

  it("el payload dice si el perfil está lleno o si va la nota", () => {
    const empty = prepareWeek(week(null), texts.businessProfile).payload;
    expect(empty.data_quality.profile).toBe("vacio");
    expect(empty.profile).toBe(texts.businessProfile);
    // Antes de D87 solo contaban la voz y los pilares: el nicho y las redes se perdían.
    const filled = { niche: "Parrilla de barrio", active_networks: ["instagram"] };
    const full = prepareWeek(week(filled), texts.businessProfile).payload;
    expect(full.data_quality.profile).toBe("lleno");
    expect(full.profile).toEqual(filled);
  });

  it("al modelo no van los ids de la carta ni un teléfono o un correo escrito en el perfil", () => {
    const profile = {
      niche: "Parrilla de barrio",
      signature_dishes: [
        // Un uuid con 7 dígitos seguidos: la guardia lo tomaría por un teléfono.
        {
          menu_item_id: "12345678-0000-4000-8000-000000000001",
          name: "Oveja Negra",
          why: "La pedida",
        },
      ],
      team: [{ note: "Graba Ana (0991234567, ana@ejemplo.com) los martes" }],
    };
    const prepared = prepareWeek(week(profile), texts.businessProfile);
    expect(prepared.payload.profile).toEqual({
      niche: "Parrilla de barrio",
      signature_dishes: [{ name: "Oveja Negra", why: "La pedida" }],
      team: [{ note: "Graba Ana ([número], [correo]) los martes" }],
    });
    const system = buildSkills(
      texts,
      profileText(profileOrFallback(profile, "x"))
    ).strategist;
    expect(system).toContain("Oveja Negra");
    expect(system).not.toContain("0991234567");
    expect(system).not.toContain("12345678-0000");
    // El perfil de la base no se toca: lo que se limpia es la copia para el modelo.
    expect(profile.signature_dishes[0].menu_item_id).toBe(
      "12345678-0000-4000-8000-000000000001"
    );
  });
});

describe("las reglas del formulario son las de la base", () => {
  it("límites y redes iguales a las constantes de update_marketing_profile", () => {
    expect(PROFILE_LIMITS.adjectives).toEqual({
      items: sqlInt("c_adjectives_max"),
      min: sqlInt("c_adjective_min"),
      max: sqlInt("c_adjective_max"),
    });
    expect(PROFILE_LIMITS.example.max).toBe(sqlInt("c_example_max"));
    expect(PROFILE_LIMITS.audience.max).toBe(sqlInt("c_audience_max"));
    expect(PROFILE_LIMITS.niche.max).toBe(sqlInt("c_niche_max"));
    expect(PROFILE_LIMITS.pillars).toEqual({
      items: sqlInt("c_pillars_max"),
      min: sqlInt("c_pillar_min"),
      max: sqlInt("c_pillar_max"),
    });
    expect(PROFILE_LIMITS.never_say).toEqual({
      items: sqlInt("c_never_items"),
      min: sqlInt("c_never_min"),
      max: sqlInt("c_never_max"),
    });
    expect(PROFILE_LIMITS.goals).toEqual({
      items: sqlInt("c_goals_max"),
      min: sqlInt("c_goal_min"),
      max: sqlInt("c_goal_max"),
    });
    expect(PROFILE_LIMITS.dishes).toEqual({
      items: sqlInt("c_dishes_max"),
      whyMax: sqlInt("c_why_max"),
    });
    expect(PROFILE_LIMITS.team_note.max).toBe(sqlInt("c_team_note_max"));
    expect(MIGRATION).toContain(
      `c_networks       constant text[] := array[${PROFILE_NETWORKS.map((n) => `'${n}'`).join(", ")}];`
    );
    // La columna del nicho tiene el mismo tope que la RPC.
    expect(MIGRATION).toContain(
      `check (niche is null or char_length(niche) between 1 and ${PROFILE_LIMITS.niche.max})`
    );
  });

  it("lo que se manda va recortado, sin líneas vacías y con las redes en su orden", () => {
    expect(formToPayload(FORM)).toEqual({
      voice: {
        adjectives: ["cercano", "directo"],
        example_yes: "Se armó a las 12:03.",
        example_no: "",
      },
      audience: "",
      niche: "Parrilla de barrio",
      pillars: ["Detrás de la parrilla", "El plato de la semana"],
      never_say: [],
      goals: [],
      active_networks: ["instagram", "youtube"],
      signature_dishes: [{ menu_item_id: "plato-1", why: "La que más piden" }],
      team_note: "",
    });
  });

  it("el aviso marca el primer campo que la base rechazaría", () => {
    expect(firstFormError(FORM)).toBeNull();
    expect(
      firstFormError({ ...FORM, adjectives: ["Cercano", "cercano", ""] })
    ).toMatchObject({
      field: "adjectives",
    });
    expect(firstFormError({ ...FORM, adjectives: ["c", "", ""] })?.field).toBe(
      "adjectives"
    );
    // Dos emojis son dos caracteres para la base (char_length), aunque sean cuatro en UTF-16.
    expect(firstFormError({ ...FORM, adjectives: ["🍔🍔", "", ""] })).toBeNull();
    const seven = Array.from({ length: 7 }, (_, i) => `Pilar ${i}`).join("\n");
    expect(firstFormError({ ...FORM, pillars: seven })).toEqual({
      field: "pillars",
      key: "errors.pillars",
      values: { items: 6, min: 2, max: 80 },
    });
    expect(firstFormError({ ...FORM, niche: "n".repeat(501) })).toEqual({
      field: "niche",
      key: "errors.too_long",
      values: { max: 500 },
    });
    expect(
      firstFormError({
        ...FORM,
        dishes: [
          { menu_item_id: "plato-1", why: "" },
          { menu_item_id: "plato-1", why: "" },
        ],
      })?.field
    ).toBe("dishes");
    expect(
      firstFormError({
        ...FORM,
        dishes: [{ menu_item_id: "plato-1", why: "w".repeat(161) }],
      })?.field
    ).toBe("dish_why_0");
    expect(firstFormError({ ...FORM, team_note: "t".repeat(301) })?.field).toBe(
      "team_note"
    );
  });

  it("el formulario se arma desde la fila guardada y descarta lo que no sirve", () => {
    const form = profileToForm({
      voice: { adjectives: ["cercano"], example_yes: "Sí" },
      audience: null,
      niche: "Parrilla",
      pillars: ["Uno", 3],
      never_say: [],
      goals: ["Meta"],
      active_networks: ["facebook", "myspace"],
      signature_dishes: [
        { menu_item_id: "plato-1", name: "Plato", why: "Rico" },
        "basura",
      ],
      team: [{ note: "Martes" }],
    });
    expect(form).toMatchObject({
      adjectives: ["cercano", "", ""],
      example_yes: "Sí",
      audience: "",
      pillars: "Uno",
      goals: "Meta",
      networks: ["facebook"],
      dishes: [{ menu_item_id: "plato-1", why: "Rico" }],
      team_note: "Martes",
    });
    expect(profileToForm(null)).toMatchObject({ adjectives: ["", "", ""], dishes: [] });
  });
});

describe("un perfil lleno al máximo cabe en el tope por llamada", () => {
  const L = PROFILE_LIMITS;
  const words = (n: number) => "palabra ".repeat(n).slice(0, n);
  const list = (items: number, max: number) =>
    Array.from({ length: items }, (_, i) => `${i}${words(max - 1)}`);
  const maxProfile = {
    voice: {
      adjectives: list(L.adjectives.items, L.adjectives.max),
      example_yes: words(L.example.max),
      example_no: words(L.example.max),
    },
    audience: words(L.audience.max),
    niche: words(L.niche.max),
    pillars: list(L.pillars.items, L.pillars.max),
    never_say: list(L.never_say.items, L.never_say.max),
    goals: list(L.goals.items, L.goals.max),
    active_networks: [...PROFILE_NETWORKS],
    signature_dishes: Array.from({ length: L.dishes.items }, (_, i) => ({
      menu_item_id: `00000000-0000-4000-8000-00000000000${i}`,
      name: words(120),
      why: words(L.dishes.whyMax),
    })),
    team: [{ note: words(L.team_note.max) }],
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
      ...week(maxProfile),
      posts: Array.from({ length: 60 }, (_, i) => post(i)),
      sales: [{ menu_item_id: "m1", name: "Oveja Negra", units: 9, revenue: 81 }],
      cap: 100,
    };
    const prepared = prepareWeek(input, texts.businessProfile);
    expect(prepared.payload.data_quality.profile).toBe("lleno");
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
    // Con los ids de la carta en el payload, la guardia frenaba la semana entera (F-344).
    expect({ status: result.status, note: result.note }).toEqual({
      status: "listo",
      note: expect.any(String),
    });
    expect(await writeScript({ ...deps, proposal: result.proposals[0] })).toMatchObject({
      ok: true,
    });
    expect((await requestVariant({ ...deps, proposal: result.proposals[0] })).ok).toBe(
      true
    );
    for (const request of provider.calls)
      for (const model of [AI_MODEL, FALLBACK_MODEL])
        expect(
          worstCaseUsd(model, chars(request), request.maxTokens)
        ).toBeLessThanOrEqual(PER_CALL_CAP_USD);
  });
});
