/**
 * Clientes frecuentes (H16, docs/21): las dos finalidades opcionales del
 * consentimiento, el estado vigente que se lee de `customer_consents`, las
 * casillas del registro y el miembro del local que devuelven las RPC.
 * Módulo puro: lo usan Mi cuenta, el registro, el checkout y el panel.
 */

/** Finalidades, en el orden en que se muestran (igual que el CHECK de la base). */
export const CONSENT_PURPOSES = ["cliente_frecuente", "contacto_promociones"] as const;
export type ConsentPurpose = (typeof CONSENT_PURPOSES)[number];
export type ConsentState = Record<ConsentPurpose, boolean>;

/** Sin marcar por defecto: nada se autoriza sin una acción de la persona. */
export const NO_CONSENTS: ConsentState = {
  cliente_frecuente: false,
  contacto_promociones: false,
};

/** ¿Es una de las finalidades de consentimiento conocidas? */
export function isConsentPurpose(value: unknown): value is ConsentPurpose {
  return (
    typeof value === "string" && (CONSENT_PURPOSES as readonly string[]).includes(value)
  );
}

export interface ConsentRow {
  purpose: string;
  withdrawn_at: string | null;
}

/** Finalidades vigentes (sin fecha de retiro) a partir de las filas del titular. */
export function activeConsents(
  rows: readonly ConsentRow[] | null | undefined
): ConsentState {
  const state = { ...NO_CONSENTS };
  for (const row of rows ?? []) {
    if (isConsentPurpose(row.purpose) && row.withdrawn_at === null)
      state[row.purpose] = true;
  }
  return state;
}

/** ¿Hay algo que retirar? Con el módulo apagado, las casillas solo se ven si lo hay. */
export function hasAnyConsent(state: ConsentState): boolean {
  return CONSENT_PURPOSES.some((p) => state[p]);
}

/**
 * Metadatos del signUp: solo las casillas marcadas. La base las convierte en
 * consentimientos (handle_new_user) y las quita de Auth.
 */
export function signupOptIns(state: ConsentState): {
  loyalty_optin?: true;
  promotions_optin?: true;
} {
  return {
    ...(state.cliente_frecuente ? { loyalty_optin: true as const } : {}),
    ...(state.contacto_promociones ? { promotions_optin: true as const } : {}),
  };
}

/** Miembro del programa en el local, con la cédula ya enmascarada por la base. */
export interface LoyaltyMember {
  id: string;
  name: string;
  cedula: string;
  promotions: boolean;
}

/** Miembro que devuelven `register_loyalty_member` y `find_loyalty_member`; null si falta algo. */
export function parseLoyaltyMember(value: unknown): LoyaltyMember | null {
  if (!value || typeof value !== "object") return null;
  const m = value as Record<string, unknown>;
  if (
    typeof m.id !== "string" ||
    typeof m.name !== "string" ||
    typeof m.cedula !== "string"
  ) {
    return null;
  }
  return { id: m.id, name: m.name, cedula: m.cedula, promotions: m.promotions === true };
}

/**
 * Claves de `app_settings` de Configuración → Marketing (H16). Topes iguales
 * a `validate_app_setting` (regla B12): la base es la que decide.
 */
export const LOYALTY_NUMBER_KEYS = [
  "loyalty_window_months",
  "mkt_k_min",
  // H19: cuántos pedidos en el rango hacen «frecuente» a alguien.
  "mkt_frequent_min_orders",
] as const;
export type LoyaltyNumberKey = (typeof LOYALTY_NUMBER_KEYS)[number];
export const LOYALTY_VERSION_KEY = "loyalty_consent_version";
export const LOYALTY_SETTING_KEYS = [
  LOYALTY_VERSION_KEY,
  ...LOYALTY_NUMBER_KEYS,
] as const;

export const LOYALTY_LIMITS: Record<LoyaltyNumberKey, { min: number; max: number }> = {
  loyalty_window_months: { min: 6, max: 36 },
  mkt_k_min: { min: 3, max: 20 },
  mkt_frequent_min_orders: { min: 2, max: 50 },
};

export const LOYALTY_DEFAULTS: Record<LoyaltyNumberKey, number> = {
  loyalty_window_months: 24,
  mkt_k_min: 3,
  mkt_frequent_min_orders: 3,
};

export type LoyaltySettings = Record<(typeof LOYALTY_SETTING_KEYS)[number], string>;

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

/** Valores para el formulario a partir de las filas de `app_settings`. */
export function loyaltySettingsFrom(
  rows: readonly { key: string; value: unknown }[]
): LoyaltySettings {
  const valueOf = (key: string) => rows.find((r) => r.key === key)?.value;
  const version = valueOf(LOYALTY_VERSION_KEY);
  return {
    [LOYALTY_VERSION_KEY]:
      typeof version === "string" && DATE_RE.test(version) ? version : "",
    loyalty_window_months: String(
      valueOf("loyalty_window_months") ?? LOYALTY_DEFAULTS.loyalty_window_months
    ),
    mkt_k_min: String(valueOf("mkt_k_min") ?? LOYALTY_DEFAULTS.mkt_k_min),
    mkt_frequent_min_orders: String(
      valueOf("mkt_frequent_min_orders") ?? LOYALTY_DEFAULTS.mkt_frequent_min_orders
    ),
  };
}
