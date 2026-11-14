/**
 * Configuración → IA, los topes de la IA (H21; el tope mensual desde la fila
 * 1.8 de la fase 2; los de imágenes y video y la pestaña propia desde B8.5):
 * los topes de cada campo, iguales a `validate_app_setting` (regla B12), y
 * qué campos muestra el formulario. Claude va hasta 1,50 USD por semana y 6
 * por mes; las imágenes, 0,50 por semana, y el video, 4 por mes, aparte
 * (Q-B8.2). Se separó de `competition-pure.ts` (el tablero de la competencia)
 * al llegar el mensual. Los días de la compra sugerida se editan en
 * Configuración → Operación desde D98 (`PURCHASE_KEYS` de `operation-pure.ts`).
 */

/** Los topes de cada campo; el orden es el de los campos en el formulario. */
export const AI_SETTINGS_LIMITS = {
  ai_weekly_budget_usd: { min: 0, max: 1.5, step: 0.01 },
  ai_monthly_budget_usd: { min: 0, max: 6, step: 0.01 },
  // B8.5: los medios con IA (Gemini), con sus topes aparte de los de Claude.
  ai_image_weekly_budget_usd: { min: 0, max: 0.5, step: 0.01 },
  ai_video_monthly_budget_usd: { min: 0, max: 4, step: 0.01 },
} as const;
export type AiSettingKey = keyof typeof AI_SETTINGS_LIMITS;
/** Las claves numéricas del formulario, en su orden. */
export const AI_SETTING_KEYS = Object.keys(AI_SETTINGS_LIMITS) as AiSettingKey[];
/** H23b: a quién avisar por correo cuando la semana queda lista (vacío = nadie). */
export const AI_NOTIFY_KEY = "ai_notify_email";
/**
 * B8.5: los ajustes de lista, con sus opciones (las de `validate_app_setting`):
 * cómo se hace el video (copiando el prompt o por la API, Q-B8.1 a) y el
 * tamaño de las imágenes.
 */
export const AI_CHOICE_SETTINGS = {
  ai_video_mode: ["copiar_prompt", "api"],
  ai_image_size: ["1K", "2K"],
} as const;
export type AiChoiceKey = keyof typeof AI_CHOICE_SETTINGS;
/** Las claves de lista, en su orden. */
export const AI_CHOICE_KEYS = Object.keys(AI_CHOICE_SETTINGS) as AiChoiceKey[];

/** Lo que el formulario muestra y guarda: solo lo que la base devolvió. */
export interface AiSettingsInitial {
  /** El valor de cada campo leído de `app_settings`; los que faltan no se muestran ni se mandan. */
  values: Partial<Record<AiSettingKey, string>>;
  /** B8.5: los ajustes de lista leídos; como los números, los que faltan no se muestran. */
  choices: Partial<Record<AiChoiceKey, string>>;
  /** El correo de avisos; `null` si no vino (no se muestra ni se manda). */
  notifyEmail: string | null;
}

/**
 * Los campos del formulario a partir de lo que la página leyó de
 * `app_settings` (las claves que faltan no vienen). Cada clave la siembra su
 * migración, así que una que falta es una base sin esa migración (la web
 * publicada antes que `20261015060000`: la base respondería «Clave de
 * configuración desconocida.» y el guardado pararía ahí, sin los otros topes
 * ni el correo) o una lectura que falló. En los dos casos el campo no
 * se muestra ni se manda, en vez de ofrecer un valor de fábrica que pise el
 * real (regla C11; docs/28 §3.20: el código nuevo funciona con el esquema
 * viejo). Un valor null se muestra vacío: la clave existe.
 */
export function aiSettingsFrom(
  values: Partial<Record<string, unknown>>
): AiSettingsInitial {
  const read = (key: string) =>
    values[key] === undefined ? null : String(values[key] ?? "");
  return {
    values: Object.fromEntries(
      AI_SETTING_KEYS.flatMap((key) => {
        const value = read(key);
        return value === null ? [] : [[key, value]];
      })
    ),
    choices: Object.fromEntries(
      AI_CHOICE_KEYS.flatMap((key) => {
        const value = read(key);
        return value === null ? [] : [[key, value]];
      })
    ),
    notifyEmail: read(AI_NOTIFY_KEY),
  };
}
