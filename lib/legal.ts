import { BRAND } from "@/lib/brand";
/**
 * Versión de la política de privacidad, plazos de conservación y el respaldo
 * mínimo de los datos del negocio (docs/12 Fase 4, LOPDP).
 *
 * DR43 (Q-B9.6, «mínimo fijo»): los datos del responsable del tratamiento
 * (razón social, RUC, dirección, teléfonos, horario, redes y correo de
 * privacidad) salen solo de la base (Configuración → Negocio). Si la base no
 * responde, la web muestra este respaldo: el nombre comercial y el WhatsApp,
 * que no se desactualizan. Lo demás se omite en vez de mostrar un dato viejo
 * (docs/00 E1 y E2).
 */
export const BUSINESS = {
  name: BRAND.name,
  whatsapp: "+593 98 620 4760",
} as const;

/**
 * Versión vigente de la política de privacidad y los términos (fecha de
 * publicación). Cambia cuando cambia el texto; se guarda en
 * `profiles.consent_version` y `orders.consent_version` como prueba de qué
 * aceptó cada persona (docs/02). D122: la del 2026-11-04 dice que los
 * servidores de Supabase están en Estados Unidos (antes, Canadá); la base la
 * sube en `20261104160000`, en la misma ventana (D81).
 */
export const PRIVACY_VERSION = "2026-11-04";

/** Días que se conservan los datos de contacto de un pedido cerrado. */
export const CONTACT_RETENTION_DAYS = 90;
/** Años que se conservan los datos de facturación (normativa tributaria). */
export const BILLING_RETENTION_YEARS = 7;

/** Enlace `tel:` con solo dígitos y el signo +. */
export function telHref(phone: string): string {
  return `tel:${phone.replace(/[^0-9+]/g, "")}`;
}
