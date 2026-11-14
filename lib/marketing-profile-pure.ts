/**
 * El perfil de marca en Configuración → Marketing (F-344, D87): el
 * formulario y sus reglas. La base vuelve a validar todo
 * (`update_marketing_profile`, regla B12) y decide si pide la
 * reautenticación; aquí solo se arma lo que se manda y se avisa antes del
 * viaje.
 */

/** Las redes en las que puede publicar el negocio, en el orden en que las guarda la base. */
export const PROFILE_NETWORKS = ["instagram", "tiktok", "facebook", "youtube"] as const;
export type ProfileNetwork = (typeof PROFILE_NETWORKS)[number];

/**
 * Gemelas de las constantes de `update_marketing_profile` (migración
 * 20261030030000); `marketing-perfil.test.ts` las compara con la migración.
 */
export const PROFILE_LIMITS = {
  adjectives: { items: 3, min: 2, max: 30 },
  example: { max: 200 },
  audience: { max: 2000 },
  niche: { max: 500 },
  pillars: { items: 6, min: 2, max: 80 },
  never_say: { items: 10, min: 2, max: 120 },
  goals: { items: 5, min: 3, max: 160 },
  dishes: { items: 5, whyMax: 160 },
  team_note: { max: 300 },
} as const;

/** Las listas que se escriben «una por línea». */
export const PROFILE_LISTS = ["pillars", "never_say", "goals"] as const;

/** Un plato de la carta que se puede elegir como insignia (lo carga el servidor). */
export interface ProfileDishOption {
  id: string;
  name: string;
}

/** Un plato insignia en el formulario: el plato de la carta y por qué. */
export interface ProfileDishRow {
  menu_item_id: string;
  why: string;
}

export interface ProfileForm {
  /** Siempre tres casillas; las vacías no se mandan. */
  adjectives: string[];
  example_yes: string;
  example_no: string;
  audience: string;
  niche: string;
  pillars: string;
  never_say: string;
  goals: string;
  networks: ProfileNetwork[];
  dishes: ProfileDishRow[];
  team_note: string;
}

/** La fila de `marketing_profile` como la lee el panel (las listas llegan como JSON). */
export interface ProfileRow {
  voice: unknown;
  audience: string | null;
  niche: string | null;
  pillars: unknown;
  never_say: unknown;
  goals: unknown;
  active_networks: unknown;
  signature_dishes: unknown;
  team: unknown;
}

/**
 * Lo que recibe `update_marketing_profile` (sin el motivo, que pone el
 * cuadro). Un `type` y no una interfaz: así vale como `Json` al mandarlo.
 */
export type ProfilePayload = {
  voice: { adjectives: string[]; example_yes: string; example_no: string };
  audience: string;
  niche: string;
  pillars: string[];
  never_say: string[];
  goals: string[];
  active_networks: string[];
  signature_dishes: { menu_item_id: string; why: string }[];
  team_note: string;
};

/** Un aviso del formulario: el campo y la clave del texto con sus valores. */
export interface ProfileFormError {
  field: string;
  key: string;
  values?: Record<string, number>;
}

/** Largo en caracteres como lo cuenta la base (`char_length`), no en UTF-16. */
const length = (s: string): number => [...s].length;

const texts = (value: unknown): string[] =>
  Array.isArray(value) ? value.filter((v): v is string => typeof v === "string") : [];

const record = (value: unknown): Record<string, unknown> =>
  value && typeof value === "object" && !Array.isArray(value)
    ? (value as Record<string, unknown>)
    : {};

const textOf = (value: unknown): string => (typeof value === "string" ? value : "");

/** Las líneas con texto de un área «una por línea». */
export function lines(text: string): string[] {
  return text
    .split("\n")
    .map((l) => l.trim())
    .filter(Boolean);
}

/** El formulario a partir de la fila guardada (o vacío si no hay). */
export function profileToForm(row: ProfileRow | null): ProfileForm {
  const voice = record(row?.voice);
  const adjectives = texts(voice.adjectives).slice(0, PROFILE_LIMITS.adjectives.items);
  const networks = texts(row?.active_networks).filter((n): n is ProfileNetwork =>
    (PROFILE_NETWORKS as readonly string[]).includes(n)
  );
  const rawDishes: unknown = row?.signature_dishes;
  const dishes = (Array.isArray(rawDishes) ? rawDishes : [])
    .map(record)
    .filter((d) => typeof d.menu_item_id === "string")
    .map((d) => ({ menu_item_id: d.menu_item_id as string, why: textOf(d.why) }));
  const rawTeam: unknown = row?.team;
  const team = Array.isArray(rawTeam) ? rawTeam : [];
  return {
    adjectives: [0, 1, 2].map((i) => adjectives[i] ?? ""),
    example_yes: textOf(voice.example_yes),
    example_no: textOf(voice.example_no),
    audience: row?.audience ?? "",
    niche: row?.niche ?? "",
    pillars: texts(row?.pillars).join("\n"),
    never_say: texts(row?.never_say).join("\n"),
    goals: texts(row?.goals).join("\n"),
    networks,
    dishes,
    team_note: textOf(record(team[0]).note),
  };
}

/** Lo que se manda: textos recortados, listas sin líneas vacías y las redes en su orden. */
export function formToPayload(form: ProfileForm): ProfilePayload {
  return {
    voice: {
      adjectives: form.adjectives.map((a) => a.trim()).filter(Boolean),
      example_yes: form.example_yes.trim(),
      example_no: form.example_no.trim(),
    },
    audience: form.audience.trim(),
    niche: form.niche.trim(),
    pillars: lines(form.pillars),
    never_say: lines(form.never_say),
    goals: lines(form.goals),
    active_networks: PROFILE_NETWORKS.filter((n) => form.networks.includes(n)),
    signature_dishes: form.dishes
      .filter((d) => d.menu_item_id)
      .map((d) => ({ menu_item_id: d.menu_item_id, why: d.why.trim() })),
    team_note: form.team_note.trim(),
  };
}

/** ¿Hay dos iguales sin mirar mayúsculas (como `marketing_text_list`)? */
const hasRepeated = (items: string[]): boolean =>
  new Set(items.map((i) => i.toLowerCase())).size !== items.length;

/** La primera lista que no cumple sus límites, como la rechazaría la base. */
function listError(
  field: string,
  items: string[],
  limits: { items: number; min: number; max: number }
): ProfileFormError | null {
  const bad =
    items.length > limits.items ||
    items.some((i) => length(i) < limits.min || length(i) > limits.max) ||
    hasRepeated(items);
  return bad ? { field, key: `errors.${field}`, values: { ...limits } } : null;
}

/** El primer campo que la base rechazaría, para avisar antes del viaje; null si todo sirve. */
export function firstFormError(form: ProfileForm): ProfileFormError | null {
  const p = formToPayload(form);
  const L = PROFILE_LIMITS;
  const tooLong = (field: string, value: string, max: number): ProfileFormError | null =>
    length(value) > max ? { field, key: "errors.too_long", values: { max } } : null;
  const dishIds = p.signature_dishes.map((d) => d.menu_item_id);
  return (
    listError("adjectives", p.voice.adjectives, L.adjectives) ??
    tooLong("example_yes", p.voice.example_yes, L.example.max) ??
    tooLong("example_no", p.voice.example_no, L.example.max) ??
    tooLong("audience", p.audience, L.audience.max) ??
    tooLong("niche", p.niche, L.niche.max) ??
    listError("pillars", p.pillars, L.pillars) ??
    listError("never_say", p.never_say, L.never_say) ??
    listError("goals", p.goals, L.goals) ??
    (dishIds.length > L.dishes.items || new Set(dishIds).size !== dishIds.length
      ? { field: "dishes", key: "errors.dishes", values: { items: L.dishes.items } }
      : null) ??
    p.signature_dishes
      .map((d, i) => tooLong(`dish_why_${i}`, d.why, L.dishes.whyMax))
      .find(Boolean) ??
    tooLong("team_note", p.team_note, L.team_note.max)
  );
}
