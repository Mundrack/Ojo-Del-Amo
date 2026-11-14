import type { GlossaryTerm } from "./review-pure.ts";

/**
 * El glosario de la carta (B7.5 del plan de cierre): los términos que la
 * revisión 8.5 fijó por idioma (pedido, carta, mesa, reserva, comprobante,
 * factura, consumidor final…), tomados de claves de messages ya revisadas:
 * una sola fuente, como los alérgenos (`allergenGlossary`). Con los doce
 * alérgenos son 32 términos por idioma. Lo usan la revisión automática
 * (`revisar-traducciones.mjs`) y el prompt de la traducción con IA.
 *
 * Solo sustantivos y frases que no cambian con el género ni el tiempo:
 * «Cancelado» (annulé/annulée), «Cerrar» (cerrarlo) o «Pagar» (pagó)
 * darían falsos avisos.
 * Módulo puro y sin dependencias de afuera: va al espejo de Deno.
 */
export const TERM_KEYS = [
  "tracking.type.unknown", // Pedido
  "order.table_n", // Mesa {n}
  "menu.kicker", // La carta
  "guided.review.items", // Platos
  "order.type_reservation", // Reserva
  "guided.steps.comprobante", // Comprobante
  "checkout.invoice_title", // Factura
  "guided.billing.final_consumer", // Consumidor final
  "order.type_takeaway", // Para llevar
  "order.type_delivery", // A domicilio
  "categories.bebidas", // Bebidas
  "guided.dish.allergies", // Alergias
  "guided.dish.quantity", // Cantidad
  "order.pay_transfer", // Transferencia
  "tracking.status.on_the_way", // En camino
  "footer.phone", // Teléfono
  "order.address", // Dirección
  "checkout.bank_email", // Correo
  "guided.dish.ingredients", // Ingredientes
  "order.people", // Personas
] as const;

/**
 * Los idiomas en que la revisión exige el término tal cual. En alemán (las
 * palabras compuestas: «Bestellnummer» no contiene «Bestellung») y en chino
 * (las abreviaturas: «转账» por «银行转账») daría avisos falsos: ahí el
 * glosario va en el prompt y la lista negra sigue revisando.
 */
export const LITERAL_TERM_LOCALES: ReadonlySet<string> = new Set(["fr", "it", "pt"]);

/** El artículo del comienzo, que no es parte del término («La carte» → «carte»). */
const ARTICLES: Readonly<Record<string, RegExp>> = {
  es: /^(el|la|los|las)\s+/i,
  fr: /^(le|la|les)\s+|^l['’]/i,
  it: /^(il|lo|la|i|gli|le)\s+|^l['’]/i,
  de: /^(der|die|das)\s+/i,
  pt: /^(o|a|os|as)\s+/i,
};

/** El término de un texto: sin {variables} ni el artículo del comienzo. */
export function termOf(text: string, locale: string): string {
  const bare = text
    .replace(/\{[^}]*\}/g, " ")
    .replace(/\s+/g, " ")
    .trim();
  const article = ARTICLES[locale];
  return (article ? bare.replace(article, "") : bare).trim();
}

/**
 * El glosario de un idioma: por cada clave de `TERM_KEYS` revisada en ese
 * idioma (no anotada en `pendientes`), el término en español y el suyo.
 */
export function termGlossary(
  es: ReadonlyMap<string, string>,
  target: ReadonlyMap<string, string>,
  pending: Readonly<Record<string, string>>,
  locale: string
): GlossaryTerm[] {
  return TERM_KEYS.flatMap((key) => {
    const source = es.get(key);
    const text = target.get(key);
    if (!source || !text || pending[key] !== undefined) return [];
    const term = { es: termOf(source, "es"), target: termOf(text, locale) };
    return term.es && term.target ? [term] : [];
  });
}
