/**
 * Web Push sin dependencias (6.9, docs/02 «Los avisos con el teléfono
 * bloqueado»): el cuerpo cifrado para el navegador (RFC 8291, aes128gcm) y
 * la firma del servidor (VAPID, RFC 8292, ES256), con Web Crypto. Lo usan la
 * Edge Function `push-order` (Deno) y las pruebas (Node), que lo comparan
 * con el ejemplo del RFC 8291, sección 5 y apéndice A.
 */

/** Bytes que Web Crypto acepta tal cual. */
export type Bytes = Uint8Array<ArrayBuffer>;

/** La suscripción que guardó el navegador (`PushSubscription.toJSON()`). */
export interface PushTarget {
  endpoint: string;
  /** La clave pública del navegador (P-256 sin comprimir), en base64url. */
  p256dh: string;
  /** El secreto de autenticación del navegador (16 bytes), en base64url. */
  auth: string;
}

/** El par VAPID del servidor, en base64url: la pública sin comprimir y la privada (d). */
export interface VapidKeys {
  publicKey: string;
  privateKey: string;
}

/** Tamaño de registro del cuerpo cifrado (RFC 8188): un aviso cabe en uno. */
const RECORD_SIZE = 4096;
/** Lo más largo que se cifra: el registro menos el delimitador y la etiqueta de AES-GCM. */
export const MAX_PAYLOAD_BYTES = RECORD_SIZE - 1 - 16;
/** La firma VAPID vale 12 horas (el RFC 8292 admite hasta 24). */
const VAPID_TTL_S = 12 * 3600;
const P256_PUBLIC_BYTES = 65;
const AUTH_SECRET_BYTES = 16;
const SALT_BYTES = 16;
const CEK_BYTES = 16;
const NONCE_BYTES = 12;
/** La marca de «último registro» que va al final del texto (RFC 8188). */
const LAST_RECORD = 2;

const subtle = globalThis.crypto.subtle;
const encoder = new TextEncoder();

/** base64url sin relleno, como lo usan Web Push y los JWT. */
export const b64url = {
  encode(bytes: Uint8Array): string {
    let text = "";
    for (const byte of bytes) text += String.fromCharCode(byte);
    return btoa(text).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  },
  decode(text: string): Bytes {
    const base = text.replace(/-/g, "+").replace(/_/g, "/");
    const raw = atob(base + "=".repeat((4 - (base.length % 4)) % 4));
    const out = new Uint8Array(raw.length);
    for (let i = 0; i < raw.length; i++) out[i] = raw.charCodeAt(i);
    return out;
  },
};

function concat(...parts: Uint8Array[]): Bytes {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const part of parts) {
    out.set(part, at);
    at += part.length;
  }
  return out;
}

async function hmac(key: Bytes, data: Bytes): Promise<Bytes> {
  const k = await subtle.importKey("raw", key, { name: "HMAC", hash: "SHA-256" }, false, [
    "sign",
  ]);
  return new Uint8Array(await subtle.sign("HMAC", k, data));
}

/** Una clave P-256 privada (d) con su pública sin comprimir, como JWK. */
function privateJwk(privateKey: string, publicKey: Bytes): JsonWebKey {
  return {
    kty: "EC",
    crv: "P-256",
    d: privateKey,
    x: b64url.encode(publicKey.slice(1, 33)),
    y: b64url.encode(publicKey.slice(33, P256_PUBLIC_BYTES)),
  };
}

/** Un par P-256 nuevo para VAPID (Configuración → Avisos lo pide una vez). */
export async function generateVapidKeys(): Promise<VapidKeys> {
  const pair = await subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, [
    "sign",
    "verify",
  ]);
  const jwk = await subtle.exportKey("jwk", pair.privateKey);
  const publicKey = new Uint8Array(await subtle.exportKey("raw", pair.publicKey));
  if (!jwk.d) throw new Error("La clave privada no se pudo exportar.");
  return { publicKey: b64url.encode(publicKey), privateKey: jwk.d };
}

/**
 * La clave del servidor para un aviso: nueva cada vez; las pruebas fijan la
 * del ejemplo del RFC.
 */
export interface ServerKey {
  privateKey: CryptoKey;
  publicKey: Bytes;
}

async function newServerKey(): Promise<ServerKey> {
  const pair = await subtle.generateKey({ name: "ECDH", namedCurve: "P-256" }, true, [
    "deriveBits",
  ]);
  return {
    privateKey: pair.privateKey,
    publicKey: new Uint8Array(await subtle.exportKey("raw", pair.publicKey)),
  };
}

/** Una clave de servidor fija (pruebas): la privada (d) y la pública, en base64url. */
export async function importServerKey(
  privateKey: string,
  publicKey: string
): Promise<ServerKey> {
  const pub = b64url.decode(publicKey);
  return {
    privateKey: await subtle.importKey(
      "jwk",
      privateJwk(privateKey, pub),
      { name: "ECDH", namedCurve: "P-256" },
      false,
      ["deriveBits"]
    ),
    publicKey: pub,
  };
}

/** Las claves de una suscripción, o un error claro si no tienen forma (base64url y largo). */
function subscriptionKeys(target: Pick<PushTarget, "p256dh" | "auth">) {
  const invalid = () => new Error("La suscripción no tiene claves válidas.");
  let uaPublic: Bytes;
  let authSecret: Bytes;
  try {
    uaPublic = b64url.decode(target.p256dh);
    authSecret = b64url.decode(target.auth);
  } catch {
    throw invalid();
  }
  if (uaPublic.length !== P256_PUBLIC_BYTES || authSecret.length !== AUTH_SECRET_BYTES)
    throw invalid();
  return { uaPublic, authSecret };
}

/**
 * El cuerpo cifrado de un aviso (RFC 8291 con aes128gcm, RFC 8188): sal,
 * tamaño de registro, la clave pública del servidor y el texto cifrado.
 * La sal y la clave del servidor son nuevas cada vez; las pruebas las fijan.
 */
export async function encryptPayload(
  plaintext: Bytes,
  target: Pick<PushTarget, "p256dh" | "auth">,
  fixed?: { salt: Bytes; serverKey: ServerKey }
): Promise<Bytes> {
  if (plaintext.length > MAX_PAYLOAD_BYTES)
    throw new Error("El aviso es demasiado largo.");
  const { uaPublic, authSecret } = subscriptionKeys(target);
  const salt =
    fixed?.salt ?? globalThis.crypto.getRandomValues(new Uint8Array(SALT_BYTES));
  const server = fixed?.serverKey ?? (await newServerKey());
  const uaKey = await subtle.importKey(
    "raw",
    uaPublic,
    { name: "ECDH", namedCurve: "P-256" },
    false,
    []
  );
  const ecdhSecret = new Uint8Array(
    await subtle.deriveBits({ name: "ECDH", public: uaKey }, server.privateKey, 256)
  );
  // RFC 8291 §3.3 y §3.4: la clave de entrada combina el secreto ECDH con el del navegador.
  const prkKey = await hmac(authSecret, ecdhSecret);
  const keyInfo = concat(
    encoder.encode("WebPush: info\0"),
    uaPublic,
    server.publicKey,
    new Uint8Array([1])
  );
  const ikm = await hmac(prkKey, keyInfo);
  const prk = await hmac(salt, ikm);
  const cek = (
    await hmac(prk, encoder.encode("Content-Encoding: aes128gcm\0\x01"))
  ).slice(0, CEK_BYTES);
  const nonce = (await hmac(prk, encoder.encode("Content-Encoding: nonce\0\x01"))).slice(
    0,
    NONCE_BYTES
  );
  const key = await subtle.importKey("raw", cek, "AES-GCM", false, ["encrypt"]);
  const cipher = new Uint8Array(
    await subtle.encrypt(
      { name: "AES-GCM", iv: nonce },
      key,
      concat(plaintext, new Uint8Array([LAST_RECORD]))
    )
  );
  const header = new Uint8Array(SALT_BYTES + 4 + 1 + server.publicKey.length);
  header.set(salt, 0);
  new DataView(header.buffer).setUint32(SALT_BYTES, RECORD_SIZE);
  header[SALT_BYTES + 4] = server.publicKey.length;
  header.set(server.publicKey, SALT_BYTES + 5);
  return concat(header, cipher);
}

/**
 * La cabecera `Authorization` de VAPID (RFC 8292): un JWT ES256 para el
 * origen del servicio de push, con vencimiento y contacto, y la clave pública.
 */
export async function vapidAuthorization(
  endpoint: string,
  keys: VapidKeys,
  subject: string,
  nowSeconds: number = Math.floor(Date.now() / 1000)
): Promise<string> {
  const json = (value: unknown) => b64url.encode(encoder.encode(JSON.stringify(value)));
  const unsigned = `${json({ typ: "JWT", alg: "ES256" })}.${json({
    aud: new URL(endpoint).origin,
    exp: nowSeconds + VAPID_TTL_S,
    sub: subject,
  })}`;
  const signingKey = await subtle.importKey(
    "jwk",
    privateJwk(keys.privateKey, b64url.decode(keys.publicKey)),
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"]
  );
  // Web Crypto firma con r||s (64 bytes): ya es el formato de un JWS.
  const signature = new Uint8Array(
    await subtle.sign(
      { name: "ECDSA", hash: "SHA-256" },
      signingKey,
      encoder.encode(unsigned)
    )
  );
  return `vapid t=${unsigned}.${b64url.encode(signature)}, k=${keys.publicKey}`;
}

/**
 * Lo que hace el navegador al recibir un aviso (pruebas y `push-simulado`):
 * descifra el cuerpo con su clave privada (d), su pública y su secreto.
 */
export async function decryptPayload(
  body: Bytes,
  receiver: { privateKey: string; p256dh: string; auth: string }
): Promise<Bytes> {
  const salt = body.slice(0, SALT_BYTES);
  const idLength = body[SALT_BYTES + 4];
  const serverPublic = body.slice(SALT_BYTES + 5, SALT_BYTES + 5 + idLength);
  const cipher = body.slice(SALT_BYTES + 5 + idLength);
  const uaPublic = b64url.decode(receiver.p256dh);
  const uaPrivate = await subtle.importKey(
    "jwk",
    privateJwk(receiver.privateKey, uaPublic),
    { name: "ECDH", namedCurve: "P-256" },
    false,
    ["deriveBits"]
  );
  const serverKey = await subtle.importKey(
    "raw",
    serverPublic,
    { name: "ECDH", namedCurve: "P-256" },
    false,
    []
  );
  const ecdhSecret = new Uint8Array(
    await subtle.deriveBits({ name: "ECDH", public: serverKey }, uaPrivate, 256)
  );
  const prkKey = await hmac(b64url.decode(receiver.auth), ecdhSecret);
  const ikm = await hmac(
    prkKey,
    concat(encoder.encode("WebPush: info\0"), uaPublic, serverPublic, new Uint8Array([1]))
  );
  const prk = await hmac(salt, ikm);
  const cek = (
    await hmac(prk, encoder.encode("Content-Encoding: aes128gcm\0\x01"))
  ).slice(0, CEK_BYTES);
  const nonce = (await hmac(prk, encoder.encode("Content-Encoding: nonce\0\x01"))).slice(
    0,
    NONCE_BYTES
  );
  const key = await subtle.importKey("raw", cek, "AES-GCM", false, ["decrypt"]);
  const padded = new Uint8Array(
    await subtle.decrypt({ name: "AES-GCM", iv: nonce }, key, cipher)
  );
  // El texto termina en el delimitador (2), quizá seguido de ceros de relleno.
  let end = padded.length - 1;
  while (end >= 0 && padded[end] === 0) end--;
  if (end < 0 || padded[end] !== LAST_RECORD)
    throw new Error("Falta el delimitador del aviso.");
  return padded.slice(0, end);
}

/**
 * Lo que comprueba el servicio de push (pruebas y `push-simulado`): la
 * cabecera `vapid t=…, k=…` trae un JWT ES256 firmado con esa clave, para
 * este origen y vigente (hasta 24 horas). Devuelve la clave pública, o null.
 */
export async function verifyVapid(
  authorization: string,
  audience: string,
  nowSeconds: number = Math.floor(Date.now() / 1000)
): Promise<string | null> {
  const match = /^vapid t=([\w-]+)\.([\w-]+)\.([\w-]+), k=([\w-]+)$/.exec(
    authorization.trim()
  );
  if (!match) return null;
  const [, header, claims, signature, publicKey] = match;
  try {
    const key = await subtle.importKey(
      "raw",
      b64url.decode(publicKey),
      { name: "ECDSA", namedCurve: "P-256" },
      false,
      ["verify"]
    );
    const signed = await subtle.verify(
      { name: "ECDSA", hash: "SHA-256" },
      key,
      b64url.decode(signature),
      encoder.encode(`${header}.${claims}`)
    );
    const body = JSON.parse(new TextDecoder().decode(b64url.decode(claims))) as {
      aud?: unknown;
      exp?: unknown;
      sub?: unknown;
    };
    const fresh =
      typeof body.exp === "number" &&
      body.exp > nowSeconds &&
      body.exp <= nowSeconds + 24 * 3600;
    return signed && body.aud === audience && fresh && typeof body.sub === "string"
      ? publicKey
      : null;
  } catch {
    return null;
  }
}

type FetchLike = (url: string, init?: RequestInit) => Promise<Response>;

/** Lo que se espera al servicio de push antes de rendirse. */
const TIMEOUT_MS = 10_000;

/**
 * Manda un aviso: cifra, firma y POST al servicio de push. Devuelve su
 * estado HTTP (201 entregado; 404 o 410: la suscripción ya no existe).
 */
export async function sendPush(
  target: PushTarget,
  payload: unknown,
  keys: VapidKeys,
  options: { subject: string; ttlSeconds: number; fetchImpl?: FetchLike }
): Promise<number> {
  const body = await encryptPayload(encoder.encode(JSON.stringify(payload)), target);
  const res = await (options.fetchImpl ?? fetch)(target.endpoint, {
    method: "POST",
    headers: {
      Authorization: await vapidAuthorization(target.endpoint, keys, options.subject),
      "Content-Encoding": "aes128gcm",
      "Content-Type": "application/octet-stream",
      TTL: String(options.ttlSeconds),
      Urgency: "high",
    },
    body,
    signal: AbortSignal.timeout(TIMEOUT_MS),
  });
  await res.body?.cancel();
  return res.status;
}
