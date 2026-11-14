/**
 * La prueba de conexión de cada integración (Configuración →
 * Integraciones). Pura salvo lo que llega por parámetro (`fetch` y la
 * verificación SMTP), así se prueba igual en Node.
 *
 * `rejected` = el proveedor dijo que la clave no sirve: no se guarda.
 * `ok` = conectada. Un corte de red no rechaza: se guarda y se anota.
 */
export interface CheckResult {
  ok: boolean;
  rejected: boolean;
  note: string;
}

type FetchLike = (url: string, init?: RequestInit) => Promise<Response>;

const HTTP_UNAUTHORIZED = 401;
const HTTP_SERVER_ERROR = 500;
const HTTP_FORBIDDEN = 403;
const denied = (status: number) =>
  status === HTTP_UNAUTHORIZED || status === HTTP_FORBIDDEN;

/** La clave de la IA: lista los modelos (no cuesta). */
export async function checkAnthropic(
  key: string,
  fetchImpl: FetchLike
): Promise<CheckResult> {
  try {
    const res = await fetchImpl("https://api.anthropic.com/v1/models?limit=1", {
      headers: { "x-api-key": key, "anthropic-version": "2023-06-01" },
    });
    if (res.ok) return { ok: true, rejected: false, note: "Conectada con Anthropic." };
    if (denied(res.status)) {
      return {
        ok: false,
        rejected: true,
        note: "Anthropic rechazó la clave: revisa que esté completa y activa.",
      };
    }
    return { ok: false, rejected: false, note: `Anthropic respondió ${res.status}.` };
  } catch {
    return { ok: false, rejected: false, note: "No se pudo llegar a Anthropic." };
  }
}

/** Resend: la clave y que el dominio del remitente esté verificado. */
export async function checkResend(
  key: string,
  sender: string,
  fetchImpl: FetchLike
): Promise<CheckResult> {
  const domain = sender.split("@")[1]?.toLowerCase() ?? "";
  try {
    const res = await fetchImpl("https://api.resend.com/domains", {
      headers: { Authorization: `Bearer ${key}` },
    });
    const body = (await res.json().catch(() => null)) as {
      name?: string;
      data?: { name?: string; status?: string }[];
    } | null;
    if (res.ok) {
      const found = (body?.data ?? []).find((d) => d.name?.toLowerCase() === domain);
      if (found?.status === "verified")
        return {
          ok: true,
          rejected: false,
          note: `Conectada; el dominio ${domain} está verificado.`,
        };
      return {
        ok: false,
        rejected: false,
        note: found
          ? `El dominio ${domain} todavía no está verificado en Resend.`
          : `Agrega y verifica el dominio ${domain} en Resend.`,
      };
    }
    // Una clave «solo envío» no puede listar dominios, pero sirve.
    if (body?.name === "restricted_api_key") {
      return {
        ok: true,
        rejected: false,
        note: "Clave válida (solo envío): no se pudo revisar el dominio.",
      };
    }
    if (denied(res.status)) {
      return {
        ok: false,
        rejected: true,
        note: "Resend rechazó la clave: revisa que esté completa y activa.",
      };
    }
    return { ok: false, rejected: false, note: `Resend respondió ${res.status}.` };
  } catch {
    return { ok: false, rejected: false, note: "No se pudo llegar a Resend." };
  }
}

/** SMTP: el servidor acepta el ingreso con el correo y su clave. */
export async function checkSmtp(
  verify: () => Promise<unknown>,
  host: string
): Promise<CheckResult> {
  try {
    await verify();
    return {
      ok: true,
      rejected: false,
      note: "Conectada: el servidor de correo aceptó el ingreso.",
    };
  } catch (e) {
    if ((e as { code?: string }).code === "EAUTH") {
      return {
        ok: false,
        rejected: true,
        note: "El correo rechazó el usuario o la contraseña de aplicación.",
      };
    }
    return { ok: false, rejected: false, note: `No se pudo conectar con ${host}.` };
  }
}

const HTTP_BAD_REQUEST = 400;
/** Un video público cualquiera: pedirlo cuesta 1 unidad de cuota y prueba la clave. */
const YOUTUBE_PROBE_VIDEO = "jNQXAC9IVRw";

/** YouTube (H24): una clave inválida o sin la API habilitada da 400 o 403. */
export async function checkYoutube(
  key: string,
  fetchImpl: FetchLike
): Promise<CheckResult> {
  try {
    const res = await fetchImpl(
      `https://www.googleapis.com/youtube/v3/videos?part=id&id=${YOUTUBE_PROBE_VIDEO}&key=${key}`
    );
    if (res.ok) return { ok: true, rejected: false, note: "Conectada con YouTube." };
    const body = (await res.json().catch(() => null)) as {
      error?: { message?: string };
    } | null;
    if (res.status === HTTP_BAD_REQUEST || denied(res.status)) {
      if (/quota/i.test(body?.error?.message ?? ""))
        return {
          ok: false,
          rejected: false,
          note: "YouTube: se agotó la cuota de hoy; la clave sirve.",
        };
      return {
        ok: false,
        rejected: true,
        note: "YouTube rechazó la clave: revisa que esté completa y que la API de datos v3 esté habilitada.",
      };
    }
    return { ok: false, rejected: false, note: `YouTube respondió ${res.status}.` };
  } catch {
    return { ok: false, rejected: false, note: "No se pudo llegar a YouTube." };
  }
}

/**
 * Google AI (Gemini, B8.5): lista los modelos (no cuesta, docs/16 §8). La
 * clave va en la cabecera, no en la dirección (no queda en ningún registro de
 * acceso). Google responde 400 a una clave inválida y 403 a una sin permiso
 * para la API de Gemini.
 */
export async function checkGoogleAi(
  key: string,
  fetchImpl: FetchLike
): Promise<CheckResult> {
  try {
    const res = await fetchImpl(
      "https://generativelanguage.googleapis.com/v1beta/models?pageSize=1",
      { headers: { "x-goog-api-key": key } }
    );
    if (res.ok) return { ok: true, rejected: false, note: "Conectada con Google AI." };
    if (res.status === HTTP_BAD_REQUEST || denied(res.status)) {
      return {
        ok: false,
        rejected: true,
        note: "Google rechazó la clave: revisa que esté completa y que tenga permiso para la API de Gemini.",
      };
    }
    return { ok: false, rejected: false, note: `Google respondió ${res.status}.` };
  } catch {
    return { ok: false, rejected: false, note: "No se pudo llegar a Google." };
  }
}

/** Meta (H24): la cuenta de Instagram de negocio responde con el token. */
export async function checkMeta(
  token: string,
  igUserId: string,
  fetchImpl: FetchLike
): Promise<CheckResult> {
  try {
    const res = await fetchImpl(
      `https://graph.facebook.com/v21.0/${igUserId}?fields=id,username&access_token=${token}`
    );
    if (res.ok) {
      const body = (await res.json().catch(() => null)) as { username?: string } | null;
      return {
        ok: true,
        rejected: false,
        note: `Conectada con Instagram${body?.username ? ` (@${body.username})` : ""}.`,
      };
    }
    if (res.status === HTTP_BAD_REQUEST || denied(res.status))
      return {
        ok: false,
        rejected: true,
        note: "Meta rechazó el token o el ID de la cuenta: revisa los dos.",
      };
    return { ok: false, rejected: false, note: `Meta respondió ${res.status}.` };
  } catch {
    return { ok: false, rejected: false, note: "No se pudo llegar a Meta." };
  }
}

/**
 * PayPhone (3b): no tiene una consulta gratis para probar el token; se pide
 * confirmar una transacción que no existe. Con un token bueno responde que no
 * existe (errorCode 20); con uno malo, 401.
 */
export async function checkPayphone(
  token: string,
  api: string,
  fetchImpl: FetchLike
): Promise<CheckResult> {
  try {
    const res = await fetchImpl(`${api}/api/button/V2/Confirm`, {
      method: "POST",
      headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
      body: JSON.stringify({ id: 0, clientTxId: "prueba-de-conexion" }),
    });
    if (denied(res.status))
      return {
        ok: false,
        rejected: true,
        note: "PayPhone rechazó el token: cópialo completo desde PayPhone Developer.",
      };
    if (res.status >= HTTP_SERVER_ERROR)
      return { ok: false, rejected: false, note: `PayPhone respondió ${res.status}.` };
    return { ok: true, rejected: false, note: "Conectada con PayPhone." };
  } catch {
    return { ok: false, rejected: false, note: "No se pudo llegar a PayPhone." };
  }
}
