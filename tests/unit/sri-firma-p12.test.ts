import forge from "node-forge";
import { signInvoiceXml } from "ec-sri-invoice-signer";
import { SignedXml } from "xml-crypto";
import { DOMParser } from "@xmldom/xmldom";
import { describe, expect, it } from "vitest";
import {
  findSigningPair,
  signingPkcs12,
  type ForgeLike,
} from "@/supabase/functions/_shared/p12";

/**
 * Prueba real del SRI (20-oct): la primera factura de pruebas volvió «FIRMA INVALIDA: el
 * certificado utilizado, no es del tipo firma digital» porque ec-sri-invoice-signer firma con el
 * primer certificado del .p12, y las firmas de Ecuador traen varios. Estos .p12 se arman aquí
 * mismo (nunca se guardan) con llaves de 1024 bits, solo para que la prueba sea rápida.
 */
const PASSWORD = "clave-de-prueba";
const f = forge as unknown as ForgeLike;
const DAY_MS = 86_400_000;

type KeyPair = forge.pki.rsa.KeyPair;

function makeCert(opts: {
  cn: string;
  serial: string;
  keys: KeyPair;
  usage: Record<string, boolean>;
  ca?: boolean;
  issuer?: { cert: forge.pki.Certificate; keys: KeyPair };
}): forge.pki.Certificate {
  const cert = forge.pki.createCertificate();
  cert.publicKey = opts.keys.publicKey;
  cert.serialNumber = opts.serial;
  cert.validity.notBefore = new Date();
  cert.validity.notAfter = new Date(Date.now() + 365 * DAY_MS);
  cert.setSubject([{ name: "commonName", value: opts.cn }]);
  cert.setIssuer((opts.issuer?.cert ?? cert).subject.attributes);
  cert.setExtensions([
    { name: "basicConstraints", cA: Boolean(opts.ca) },
    { name: "keyUsage", ...opts.usage },
  ]);
  cert.sign((opts.issuer?.keys ?? opts.keys).privateKey, forge.md.sha256.create());
  return cert;
}

const caKeys = forge.pki.rsa.generateKeyPair(1024);
const signKeys = forge.pki.rsa.generateKeyPair(1024);
const encKeys = forge.pki.rsa.generateKeyPair(1024);
const ca = makeCert({
  cn: "AUTORIDAD DE PRUEBA",
  serial: "01",
  keys: caKeys,
  ca: true,
  usage: { keyCertSign: true, cRLSign: true },
});
const issuer = { cert: ca, keys: caKeys };
const signing = makeCert({
  cn: "FIRMA DE PRUEBA",
  serial: "02",
  keys: signKeys,
  issuer,
  usage: { digitalSignature: true, nonRepudiation: true },
});
const encryption = makeCert({
  cn: "CIFRADO DE PRUEBA",
  serial: "03",
  keys: encKeys,
  issuer,
  usage: { keyEncipherment: true, dataEncipherment: true },
});

function p12(key: forge.pki.rsa.PrivateKey, certs: forge.pki.Certificate[]): string {
  const asn1 = forge.pkcs12.toPkcs12Asn1(key, certs, PASSWORD, { algorithm: "3des" });
  return forge.util.encode64(forge.asn1.toDer(asn1).getBytes());
}

const der64 = (cert: forge.pki.Certificate) =>
  forge.util.encode64(forge.asn1.toDer(forge.pki.certificateToAsn1(cert)).getBytes());

const XML =
  '<?xml version="1.0" encoding="UTF-8"?><factura id="comprobante" version="1.1.0">' +
  "<infoTributaria><ambiente>1</ambiente></infoTributaria></factura>";

/** El certificado que la librería puso en la firma (KeyInfo). */
function signedWith(p12Base64: string): { cert: string; xml: string } {
  const xml = signInvoiceXml(XML, p12Base64, { pkcs12Password: PASSWORD });
  const cert = /<ds:X509Certificate>([^<]+)<\/ds:X509Certificate>/.exec(xml)?.[1] ?? "";
  return { cert: cert.replace(/\s/g, ""), xml };
}

function verifies(xml: string, cert: forge.pki.Certificate): boolean {
  const doc = new DOMParser().parseFromString(xml, "text/xml");
  const signature = doc.getElementsByTagNameNS(
    "http://www.w3.org/2000/09/xmldsig#",
    "Signature"
  )[0];
  const verifier = new SignedXml({ publicCert: forge.pki.certificateToPem(cert) });
  verifier.loadSignature(signature as unknown as Node);
  return verifier.checkSignature(xml);
}

describe("el certificado que firma dentro del .p12 (_shared/p12.ts)", () => {
  it("con la autoridad primero, la librería sola firma con ella; con signingPkcs12, con el de firma", () => {
    const original = p12(signKeys.privateKey, [ca, signing]);
    expect(signedWith(original).cert).toBe(der64(ca));
    const fixed = signedWith(signingPkcs12(f, original, PASSWORD));
    expect(fixed.cert).toBe(der64(signing));
    expect(verifies(fixed.xml, signing)).toBe(true);
  });

  it("un certificado de cifrado de otra llave delante tampoco engaña, y la cadena va detrás", () => {
    const original = p12(signKeys.privateKey, [encryption, signing, ca]);
    expect(signedWith(original).cert).toBe(der64(encryption));
    const pair = findSigningPair(f, original, PASSWORD);
    expect(pair.ok && der64(pair.cert as forge.pki.Certificate)).toBe(der64(signing));
    expect(pair.ok && pair.chain.map((c) => der64(c as forge.pki.Certificate))).toEqual([
      der64(ca),
    ]);
    const fixed = signedWith(signingPkcs12(f, original, PASSWORD));
    expect(fixed.cert).toBe(der64(signing));
    expect(verifies(fixed.xml, signing)).toBe(true);
  });

  it("con dos llaves, elige la que tiene un certificado de firma aunque venga segunda", () => {
    const bags: Record<string, { key?: unknown; cert?: forge.pki.Certificate }[]> = {
      [forge.pki.oids.pkcs8ShroudedKeyBag]: [
        { key: encKeys.privateKey },
        { key: signKeys.privateKey },
      ],
      [forge.pki.oids.certBag]: [{ cert: encryption }, { cert: ca }, { cert: signing }],
    };
    const fake: ForgeLike = {
      ...f,
      util: { decode64: (text) => text, encode64: (bytes) => bytes },
      asn1: { fromDer: (bytes) => bytes, toDer: () => ({ getBytes: () => "" }) },
      pkcs12: {
        ...f.pkcs12,
        pkcs12FromAsn1: () => ({
          getBags: ({ bagType }) => ({ [bagType]: bags[bagType] }),
        }),
      },
    };
    const pair = findSigningPair(fake, "x", PASSWORD);
    expect(pair.ok && pair.key).toBe(signKeys.privateKey);
    expect(pair.ok && der64(pair.cert as forge.pki.Certificate)).toBe(der64(signing));
  });

  it("una firma de un solo certificado firma igual que antes", () => {
    const original = p12(signKeys.privateKey, [signing]);
    expect(signedWith(signingPkcs12(f, original, PASSWORD)).cert).toBe(der64(signing));
  });

  it("sin un certificado de firma reconocible devuelve el archivo tal cual", () => {
    const original = p12(caKeys.privateKey, [ca]);
    expect(findSigningPair(f, original, PASSWORD)).toEqual({
      ok: false,
      reason: "no_signing_cert",
    });
    expect(signingPkcs12(f, original, PASSWORD)).toBe(original);
  });

  it("con la clave equivocada lanza, como la librería", () => {
    const original = p12(signKeys.privateKey, [ca, signing]);
    expect(() => signingPkcs12(f, original, "otra-clave")).toThrow();
  });
});
