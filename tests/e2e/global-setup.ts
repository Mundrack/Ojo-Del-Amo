import {
  ALL_DAY_HOURS,
  businessPayload,
  CARD_ONLINE,
  driftMessage,
  isAllDay,
  isLocalSupabase,
  PAYMENT_SWITCHES,
  pickSwitches,
  restoreSwitches,
  rpcFailure,
  switchDrift,
  type HoursRow,
  type OwnerCall,
  type Switches,
} from "./estado-global";
import { serviceRoleToken } from "./helpers";

/**
 * Lote 6 (r4): al empezar la corrida se anotan los módulos y las formas de
 * pago, también la tarjeta en línea tal como está guardada; al terminar (la
 * función que devuelve, que Playwright corre como teardown global) se
 * comparan. Lo que quedó cambiado se devuelve con la sesión del dueño, se
 * mira la respuesta de cada RPC y la corrida falla diciendo qué fue y si se
 * pudo devolver (`estado-global.ts`). Sin la base local ni el admin, no hace
 * nada; sin el secreto del Supabase local, no mira la tarjeta en línea.
 *
 * D123 (docs/09): el público pide solo dentro del horario y la corrida crea
 * pedidos y reservas de la web a cualquier hora. Lo que se prueba no es el
 * horario (eso es `horario-de-pedidos.spec.ts` y la suite SQL): mientras
 * corre, el local abre todo el día y al terminar vuelve el horario de antes.
 * Solo contra el Supabase local (B13); sin sus siete días no se toca.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const EMAIL = process.env.ADMIN_EMAIL ?? "";
const PASSWORD = process.env.ADMIN_PASSWORD ?? "";

/** Una RPC con el token dado (anon si no hay); el JSON, o null si no llegó uno. */
async function rpc(fn: string, data: object, token: string = KEY): Promise<unknown> {
  const res = await fetch(`${URL}/rest/v1/rpc/${fn}`, {
    method: "POST",
    headers: {
      apikey: KEY,
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify(data),
  });
  return res.json().catch(() => null);
}

/** `payment_settings.card_online` guardado (service_role), o nada sin fila o sin secreto. */
async function cardOnline(): Promise<Switches> {
  const token = serviceRoleToken();
  if (!token) return {};
  const res = await fetch(
    `${URL}/rest/v1/payment_settings?id=eq.1&select=${CARD_ONLINE}`,
    {
      headers: { apikey: KEY, Authorization: `Bearer ${token}` },
    }
  );
  const rows = (await res.json().catch(() => null)) as Record<string, unknown>[] | null;
  return pickSwitches(Array.isArray(rows) ? rows[0] : null, [CARD_ONLINE]);
}

async function snapshot(): Promise<{ modules: Switches; payments: Switches }> {
  const modules = (await rpc("get_module_switches", {})) as { data?: Switches } | null;
  const payments = (await rpc("get_payment_options", {})) as Record<
    string,
    unknown
  > | null;
  return {
    modules: modules?.data ?? {},
    // Sin la fila de pagos (`transfer` falso) no hay nada que devolver.
    payments:
      payments?.transfer === true
        ? { ...pickSwitches(payments, PAYMENT_SWITCHES), ...(await cardOnline()) }
        : {},
  };
}

/** La sesión del dueño, o null si no entra. */
async function ownerToken(): Promise<string | null> {
  const res = await fetch(`${URL}/auth/v1/token?grant_type=password`, {
    method: "POST",
    headers: { apikey: KEY, "Content-Type": "application/json" },
    body: JSON.stringify({ email: EMAIL, password: PASSWORD }),
  });
  const body = (await res.json().catch(() => null)) as { access_token?: string } | null;
  return body?.access_token ?? null;
}

/** Las RPC del dueño, o null si no entra (sin token no se llama a nada). */
async function ownerCall(): Promise<OwnerCall | null> {
  const token = await ownerToken();
  return token ? (fn, data) => rpc(fn, data, token) : null;
}

/** Las filas de una tabla que el dueño lee por REST, o [] si no llegaron. */
async function ownerRows<T>(path: string, token: string): Promise<T[]> {
  const res = await fetch(`${URL}/rest/v1/${path}`, {
    headers: { apikey: KEY, Authorization: `Bearer ${token}` },
  });
  const rows = (await res.json().catch(() => null)) as T[] | null;
  return Array.isArray(rows) ? rows : [];
}

/**
 * D123: abre el local todo el día y devuelve cómo dejar el horario como
 * estaba (el motivo si no se pudo, o null), o null si no se tocó: fuera del
 * Supabase local, sin la sesión del dueño, sin los siete días o si ya abre
 * todo el día.
 */
async function openAllDay(): Promise<(() => Promise<string | null>) | null> {
  if (!isLocalSupabase(URL)) return null;
  const token = await ownerToken().catch(() => null);
  if (!token) return null;
  const [row] = await ownerRows<Record<string, unknown>>(
    "business_profile?select=*",
    token
  );
  const hours = await ownerRows<HoursRow>(
    "business_hours?select=weekday,opens_at,closes_at,closed&order=weekday",
    token
  );
  if (!row || hours.length !== ALL_DAY_HOURS.length || isAllDay(hours)) return null;
  const before = businessPayload(row, hours);
  const opened = rpcFailure(
    await rpc(
      "update_business_profile",
      { p: { ...before, hours: ALL_DAY_HOURS } },
      token
    )
  );
  if (opened) throw new Error(`D123: no se pudo abrir el local todo el día: ${opened}`);
  // La corrida dura más que la sesión: se vuelve a entrar para devolverlo.
  return async () => {
    const again = await ownerToken().catch(() => null);
    if (!again) return "sin la sesión del dueño";
    return rpcFailure(await rpc("update_business_profile", { p: before }, again));
  };
}

export default async function globalSetup() {
  if (!URL || !KEY || !EMAIL || !PASSWORD) return undefined;
  const before = await snapshot();
  const restoreHours = await openAllDay();
  return async () => {
    const hoursFailure = restoreHours ? await restoreHours() : null;
    const after = await snapshot();
    const modules = switchDrift(before.modules, after.modules);
    const payments = switchDrift(before.payments, after.payments);
    const hoursMessage = hoursFailure
      ? `D123: el horario no volvió a como estaba (${hoursFailure}): devuélvelo en Configuración → Negocio.`
      : null;
    if (!modules.length && !payments.length) {
      if (hoursMessage) throw new Error(hoursMessage);
      return;
    }
    const call = await ownerCall().catch(() => null);
    const failures = await restoreSwitches(modules, payments, call);
    const message = driftMessage(modules, payments, failures) ?? "";
    throw new Error(hoursMessage ? `${message}\n${hoursMessage}` : message);
  };
}
