import { describe, expect, it } from "vitest";
import es from "@/messages/es.json";
import { PRIVACY_VERSION } from "@/lib/legal";

/**
 * B11.1 (plan de cierre §7.4): la versión nueva de la política y los
 * términos no puede repetir las frases que hoy son falsas y tiene que contar
 * cada tema que el sistema ya hace. Mientras siga una versión de la v1, la
 * prueba comprueba lo contrario: que sus detectores encuentran las frases
 * viejas. Así, el día que llegue la versión nueva (`docs/48`), ya sabe qué
 * buscar.
 *
 * D122 (4-nov-2026): la v1 tiene dos versiones. La del 2026-11-04 es la del
 * 2026-10-09 con los servidores de Supabase en Estados Unidos en lugar de
 * Canadá (y las correcciones de D112); no es la versión nueva de §7.4.
 */
const V1_VERSIONS: readonly string[] = ["2026-10-09", "2026-11-04"];
const LAST_V1 = V1_VERSIONS[V1_VERSIONS.length - 1];

/** Lo que la versión vigente dice y ya no es cierto. */
const STALE = [
  {
    name: "el envío no está incluido",
    pattern: /costo de env[ií]o no est[áa] incluido/i,
  },
  {
    name: "la tarjeta todavía no está disponible",
    pattern: /tarjeta[^.]*a[úu]n no est[áa] disponible/i,
  },
  {
    name: "las reservas se confirman por WhatsApp",
    pattern: /reservas se confirman por WhatsApp/i,
  },
  {
    name: "no usamos tus datos para publicidad",
    pattern: /no usamos tus datos para publicidad/i,
  },
] as const;

/** Lo que la versión nueva tiene que contar (la lista mínima del plan). */
const TOPICS = [
  { name: "el comprobante de la transferencia", pattern: /comprobante/i },
  { name: "el anticipo de la reserva", pattern: /anticipo/i },
  {
    name: "los avisos con el teléfono bloqueado",
    pattern: /tel[ée]fono bloqueado|VAPID/i,
  },
  { name: "PayPhone, encargado del pago con tarjeta", pattern: /PayPhone/i },
  {
    name: "las alergias guardadas en la cuenta",
    pattern: /alergias?[^.]*cuenta|cuenta[^.]*alergias?/i,
  },
  { name: "el borrador del pedido en el teléfono", pattern: /borrador/i },
  { name: "las facturas se guardan 7 años", pattern: /\b7 años|siete años/i },
  // D122: la base de datos pasó de Canadá a Estados Unidos (us-east-1).
  {
    name: "la base de datos en Estados Unidos",
    pattern: /Supabase[^.]*Estados Unidos/i,
  },
] as const;

/** Todo el texto de la política y los términos en español, en una sola cadena. */
function legalText(): string {
  const parts: string[] = [];
  const walk = (value: unknown) => {
    if (typeof value === "string") parts.push(value);
    else if (Array.isArray(value)) value.forEach(walk);
    else if (value && typeof value === "object") Object.values(value).forEach(walk);
  };
  walk(es.legal.privacy);
  walk(es.legal.terms);
  return parts.join("\n");
}

const isNewVersion = PRIVACY_VERSION > LAST_V1;

describe("los textos legales (B11.1)", () => {
  const text = legalText();

  it.runIf(!isNewVersion)(
    "con una versión de la v1, los detectores encuentran las frases que se corrigen",
    () => {
      expect(V1_VERSIONS).toContain(PRIVACY_VERSION);
      const missing = STALE.filter((s) => !s.pattern.test(text)).map((s) => s.name);
      expect(missing).toEqual([]);
    }
  );

  it.runIf(isNewVersion)("la versión nueva ya no dice nada falso", () => {
    const found = STALE.filter((s) => s.pattern.test(text)).map((s) => s.name);
    expect(found).toEqual([]);
  });

  it.runIf(isNewVersion)("la versión nueva cuenta cada tema de §7.4", () => {
    const missing = TOPICS.filter((s) => !s.pattern.test(text)).map((s) => s.name);
    expect(missing).toEqual([]);
  });
});
