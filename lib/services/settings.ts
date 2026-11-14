import type { Json } from "@/lib/database.types";
import { callRpc, failureMessage, type ServiceResult } from "@/lib/services/rpc";
import {
  strongRpc,
  withStrongAuth,
  type StrongActionResult,
  type StrongCredentials,
} from "@/lib/services/strong-auth";
import type { PaymentOptions } from "@/lib/types";

/**
 * Escrituras de Configuración desde el panel (H31b). Cada ajuste lo valida la
 * base (`set_app_setting` con `validate_app_setting`, `update_business_profile`,
 * `update_payment_settings`, `update_payment_options`, todas solo admin por
 * dentro). Quien llama usa `failureMessage` para mostrar el `message` del
 * servidor tal cual.
 *
 * `ServiceResult` y `failureMessage` viven en `rpc.ts` (D108); se reexportan
 * aquí porque medio panel los importa de este módulo. El código nuevo los
 * importa de `rpc.ts`.
 */
export { failureMessage, type ServiceResult };

/** Guarda un ajuste de `app_settings`; la base lo valida. */
export function setAppSetting(key: string, value: Json): Promise<ServiceResult> {
  return callRpc("set_app_setting", { p_key: key, p_value: value });
}

/** Guarda varios ajustes en orden y se detiene en el primero que la base rechace. */
export async function saveAppSettings(
  entries: ReadonlyArray<readonly [string, Json]>
): Promise<ServiceResult> {
  for (const [key, value] of entries) {
    const res = await setAppSetting(key, value);
    if (failureMessage(res) !== null) return res;
  }
  return { result: { ok: true }, error: null };
}

/**
 * S15 (B9.1): los mismos ajustes con la reautenticación fuerte y el motivo,
 * cuando la base respondió `reauth_required` (los plazos de conservación,
 * subir un tope de la IA o, desde D56, apagar la exigencia del código). Se
 * guardan todos con el cliente aislado: los que no cambiaron quedan igual.
 */
export async function saveAppSettingsStrong(
  entries: ReadonlyArray<readonly [string, Json]>,
  reason: string,
  credentials: StrongCredentials
): Promise<StrongActionResult> {
  return withStrongAuth(credentials, async (client) => {
    for (const [key, value] of entries) {
      const res = await strongRpc(client, "set_app_setting", {
        p_key: key,
        p_value: value,
        p_reason: reason,
      });
      if (failureMessage(res) !== null) return res;
    }
    return { result: { ok: true }, error: null };
  });
}

/**
 * F-164 (S15): la ficha del negocio con la reautenticación fuerte y el motivo,
 * cuando la base respondió `reauth_required` (cambió el RUC o la razón social,
 * que son los del emisor de las facturas).
 */
export async function updateBusinessProfileStrong(
  p: { [key: string]: Json },
  reason: string,
  credentials: StrongCredentials
): Promise<StrongActionResult> {
  return withStrongAuth(credentials, (client) =>
    strongRpc(client, "update_business_profile", { p: { ...p, reason } })
  );
}

/** Guarda la ficha y el horario del negocio (`update_business_profile`). */
export function updateBusinessProfile(p: Json): Promise<ServiceResult> {
  return callRpc("update_business_profile", { p });
}

/**
 * Guarda la decisión de un feriado (`save_holiday_hours`, D125): como los
 * demás feriados (`default`, borra la decisión), abrimos con su horario o
 * cerramos. La base valida que sea un feriado de los próximos 12 meses.
 */
export function saveHolidayHours(p: {
  day: string;
  mode: string;
  opens?: string;
  closes?: string;
}): Promise<ServiceResult> {
  return callRpc("save_holiday_hours", { p });
}

/** Guarda los datos para transferencias (`update_payment_settings`). */
export function updatePaymentSettings(p: Json): Promise<ServiceResult> {
  return callRpc("update_payment_settings", { p });
}

/**
 * D56 (F-335): la cuenta para transferencias con la reautenticación fuerte y
 * el motivo, cuando la base respondió `reauth_required` (cambió el banco, el
 * tipo, el número, el titular o su cédula de una cuenta ya guardada o, desde
 * D97, es la primera).
 */
export async function updatePaymentSettingsStrong(
  p: { [key: string]: Json },
  reason: string,
  credentials: StrongCredentials
): Promise<StrongActionResult> {
  return withStrongAuth(credentials, (client) =>
    strongRpc(client, "update_payment_settings", { p: { ...p, reason } })
  );
}

/**
 * Enciende o apaga formas de pago de la web (`update_payment_options`, 1.7):
 * llegan solo las claves que cambian. La base exige al dueño y la cuenta ya
 * guardada (`not_configured`); si sale bien, devuelve las tres como quedaron.
 */
export function updatePaymentOptions(p: Partial<PaymentOptions>): Promise<ServiceResult> {
  return callRpc("update_payment_options", { p });
}
