// El certificado que firma, dentro del .p12 (prueba real del SRI, 20-oct). Las firmas de Ecuador
// traen varios certificados (el de firmar, a veces otro para cifrar con su propia llave, y los de
// la entidad que la emite) y ec-sri-invoice-signer toma el primer certificado y la primera llave
// que encuentra. La primera factura de pruebas volvió «FIRMA INVALIDA: el certificado utilizado,
// no es del tipo firma digital» (error 39). Aquí se elige la llave cuyo certificado sirve para
// firmar y se arma una copia del .p12 con ese certificado primero y esa llave sola; detrás va la
// cadena de la entidad. Sin imports, para servir igual en Deno y en Node: node-forge lo pasa
// quien llama (npm:node-forge en las funciones, node-forge en tests/unit/sri-firma-p12.test.ts).

/** Un entero grande de node-forge (el módulo y el exponente de una llave RSA). */
interface BigIntegerLike {
  equals(other: BigIntegerLike): boolean;
}
interface RsaKeyLike {
  n: BigIntegerLike;
  e: BigIntegerLike;
}
interface CertificateLike {
  publicKey: unknown;
  getExtension(name: string): unknown;
}
interface BagLike {
  key?: unknown;
  cert?: CertificateLike;
}

/** Lo que este módulo usa de node-forge. */
export interface ForgeLike {
  asn1: {
    fromDer(bytes: string): unknown;
    toDer(asn1: unknown): { getBytes(): string };
  };
  util: { decode64(text: string): string; encode64(bytes: string): string };
  pkcs12: {
    pkcs12FromAsn1(
      asn1: unknown,
      password: string
    ): {
      getBags(filter: { bagType: string }): Record<string, BagLike[] | undefined>;
    };
    toPkcs12Asn1(
      key: unknown,
      certs: CertificateLike[],
      password: string,
      options: { algorithm: string }
    ): unknown;
  };
  pki: { oids: Record<string, string> };
}

/** El par que firma y la cadena, o por qué no se encontró. */
export type SigningPair =
  | { ok: true; key: RsaKeyLike; cert: CertificateLike; chain: CertificateLike[] }
  | { ok: false; reason: "no_key" | "no_signing_cert" };

function isRsaKey(key: unknown): key is RsaKeyLike {
  const k = key as Partial<RsaKeyLike> | null;
  return Boolean(k?.n && k?.e);
}

function isCa(cert: CertificateLike): boolean {
  const ext = cert.getExtension("basicConstraints") as { cA?: boolean } | null;
  return Boolean(ext?.cA);
}

/** true si el certificado declara que sirve para firmar (sin la extensión, no se descarta). */
function canSign(cert: CertificateLike): boolean {
  const usage = cert.getExtension("keyUsage") as {
    digitalSignature?: boolean;
    nonRepudiation?: boolean;
  } | null;
  return !usage || Boolean(usage.digitalSignature || usage.nonRepudiation);
}

/** ¿El certificado es de esta llave? Mismo módulo y exponente RSA. */
function matches(cert: CertificateLike, key: RsaKeyLike): boolean {
  return (
    isRsaKey(cert.publicKey) &&
    cert.publicKey.n.equals(key.n) &&
    cert.publicKey.e.equals(key.e)
  );
}

/**
 * Busca en el .p12 la llave privada que tiene un certificado de firma (no de autoridad, con
 * firma digital o no repudio) y devuelve ese par con la cadena de autoridades. Una clave
 * equivocada lanza, igual que en la librería.
 */
export function findSigningPair(
  forge: ForgeLike,
  p12Base64: string,
  password: string
): SigningPair {
  const p12 = forge.pkcs12.pkcs12FromAsn1(
    forge.asn1.fromDer(forge.util.decode64(p12Base64)),
    password
  );
  const bags = (type: string) => p12.getBags({ bagType: type })[type] ?? [];
  const keys = [
    ...bags(forge.pki.oids.pkcs8ShroudedKeyBag),
    ...bags(forge.pki.oids.keyBag),
  ]
    .map((b) => b.key)
    .filter(isRsaKey);
  if (keys.length === 0) return { ok: false, reason: "no_key" };
  const certs = bags(forge.pki.oids.certBag)
    .map((b) => b.cert)
    .filter((c): c is CertificateLike => Boolean(c));
  for (const key of keys) {
    const cert = certs.find((c) => !isCa(c) && canSign(c) && matches(c, key));
    if (cert)
      return { ok: true, key, cert, chain: certs.filter((c) => c !== cert && isCa(c)) };
  }
  return { ok: false, reason: "no_signing_cert" };
}

/**
 * Una copia del .p12, con la misma clave, en la que el primer certificado es el de firma y la
 * única llave es la suya: así ec-sri-invoice-signer firma con el par correcto. Si el archivo no
 * trae un par de firma reconocible, devuelve el original (la librería hace lo de siempre).
 */
export function signingPkcs12(
  forge: ForgeLike,
  p12Base64: string,
  password: string
): string {
  const pair = findSigningPair(forge, p12Base64, password);
  if (!pair.ok) return p12Base64;
  const rebuilt = forge.pkcs12.toPkcs12Asn1(
    pair.key,
    [pair.cert, ...pair.chain],
    password,
    {
      algorithm: "3des",
    }
  );
  return forge.util.encode64(forge.asn1.toDer(rebuilt).getBytes());
}
