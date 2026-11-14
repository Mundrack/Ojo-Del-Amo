/**
 * Enlaces de WhatsApp (H17: sale de `lib/legal.ts`). Sin API ni costo: solo
 * `wa.me`, que abre la app del teléfono o WhatsApp Web con el mensaje listo.
 */

const ECUADOR_PREFIX = "593";
/** Celular ecuatoriano escrito en local: 0 + 9 dígitos. */
const LOCAL_MOBILE = /^0\d{9}$/;

/** Número para `wa.me`: solo dígitos y, si viene en formato local, con el 593. */
export function waNumber(phone: string): string {
  const digits = phone.replace(/[^0-9]/g, "");
  return LOCAL_MOBILE.test(digits) ? ECUADOR_PREFIX + digits.slice(1) : digits;
}

/** Enlace de WhatsApp al número, con el código del país. */
export function whatsappHref(phone: string): string {
  return `https://wa.me/${waNumber(phone)}`;
}

/** Enlace con el mensaje ya escrito (codificado para la URL). */
export function whatsappMessageHref(phone: string, text: string): string {
  return `${whatsappHref(phone)}?text=${encodeURIComponent(text)}`;
}
