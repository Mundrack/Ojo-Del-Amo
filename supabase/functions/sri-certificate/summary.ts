/**
 * Resumen de un certificado de firma (H25): lo que se muestra y se guarda
 * como metadatos. Puro y sin dependencias: lo usan la Edge Function (Deno) y
 * las pruebas unitarias (Node). Nunca incluye la clave privada.
 */
export interface CertificateSummary {
  subject: string;
  issuer: string;
  serialDecimal: string;
  fingerprint: string;
  validFrom: string;
  expiresOn: string;
  ruc: string | null;
}

/** El número de serie va en decimal en la firma XAdES (docs/22 §3.6). */
export function hexToDecimal(hex: string): string {
  const clean = hex.replace(/[^0-9a-f]/gi, "");
  if (!clean) return "0";
  return BigInt(`0x${clean}`).toString(10);
}

/** El primer número de 13 dígitos que termina en 001 (un RUC), o null. */
export function findRuc(text: string): string | null {
  return text.match(/(?<![0-9])[0-9]{10}001(?![0-9])/)?.[0] ?? null;
}

/** Fecha `AAAA-MM-DD` en UTC. */
const isoDate = (d: Date) => d.toISOString().slice(0, 10);

export function certificateSummary(input: {
  subject: string;
  issuer: string;
  serialHex: string;
  notBefore: Date;
  notAfter: Date;
  fingerprint: string;
  rawText: string;
}): CertificateSummary {
  return {
    subject: input.subject,
    issuer: input.issuer,
    serialDecimal: hexToDecimal(input.serialHex),
    fingerprint: input.fingerprint,
    validFrom: isoDate(input.notBefore),
    expiresOn: isoDate(input.notAfter),
    ruc: findRuc(`${input.subject} ${input.rawText}`),
  };
}
