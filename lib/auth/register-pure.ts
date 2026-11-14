/**
 * Registro de cuenta (H16 parte `app/(public)/registro/page.tsx`, docs/21):
 * validación del formulario, metadatos del signUp y traducción de los
 * errores de Auth a claves de `auth.register.*`. Módulo puro y probado.
 */
import { signupOptIns, type ConsentState } from "@/lib/loyalty-pure";
import { isValidCedula, isValidPhone, MIN_PASSWORD_LENGTH } from "@/lib/validation";

export interface RegisterForm {
  fullName: string;
  cedula: string;
  phone: string;
  email: string;
  password: string;
  /** Política y términos (obligatoria, sin marcar). */
  consent: boolean;
}

export const EMPTY_REGISTER_FORM: RegisterForm = {
  fullName: "",
  cedula: "",
  phone: "",
  email: "",
  password: "",
  consent: false,
};

export type RegisterFormError =
  | "name_required"
  | "phone_invalid"
  | "cedula_invalid"
  | "password_short"
  | "consent_required";

/** Primer problema del formulario, o null. Teléfono y cédula son opcionales (minimización). */
export function registerFormError(f: RegisterForm): RegisterFormError | null {
  if (!f.fullName.trim()) return "name_required";
  if (f.phone.trim() && !isValidPhone(f.phone)) return "phone_invalid";
  if (f.cedula.trim() && !isValidCedula(f.cedula)) return "cedula_invalid";
  if (f.password.length < MIN_PASSWORD_LENGTH) return "password_short";
  if (!f.consent) return "consent_required";
  return null;
}

/**
 * Metadatos del signUp. handle_new_user crea el perfil con ellos y
 * strip_auth_user_metadata quita de Auth el teléfono, la cédula y las
 * casillas opcionales (H06c, H16).
 */
export function signupMetadata(
  f: RegisterForm,
  optIns: ConsentState,
  privacyVersion: string
): Record<string, string | true> {
  return {
    full_name: f.fullName.trim(),
    ...(f.phone.trim() ? { phone: f.phone.trim() } : {}),
    ...(f.cedula.trim() ? { cedula: f.cedula.trim() } : {}),
    consent_version: privacyVersion,
    ...signupOptIns(optIns),
  };
}

export type SignupErrorKey =
  | "network"
  | "email_rate_limited"
  | "already_registered"
  | "profile_failed"
  | "password_requirements"
  | "email_invalid"
  | "failed";

/**
 * Clave del aviso para un error del signUp. `errorKey` es la clasificación
 * general (`lib/errors.ts`); el resto sale del texto de Supabase Auth.
 */
export function signupErrorKey(message: string, errorKey: string | null): SignupErrorKey {
  const m = message.toLowerCase();
  if (errorKey === "network") return "network";
  // En el registro, el 429 casi siempre es el límite de correos de Supabase.
  if (errorKey === "rate_limited") return "email_rate_limited";
  if (
    m.includes("already registered") ||
    m.includes("already been registered") ||
    m.includes("user already")
  ) {
    return "already_registered";
  }
  if (m.includes("database error")) return "profile_failed";
  if (m.includes("password")) return "password_requirements";
  if (m.includes("email")) return "email_invalid";
  return "failed";
}
