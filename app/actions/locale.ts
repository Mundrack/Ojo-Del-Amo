"use server";

import { cookies, headers } from "next/headers";
import { isLocale, LOCALE_COOKIE, localeCookieOptions } from "@/i18n/config";
import { isLocalHttp } from "@/lib/local-http";

/**
 * La cookie va `secure` en producción, salvo por http en la propia máquina
 * (T3, B9.4): ahí WebKit no la guardaba y el idioma no cambiaba. Lo decide el
 * `Origin` de la acción, que Next ya compara con el host.
 */
async function secureCookie(): Promise<boolean> {
  if (process.env.NODE_ENV !== "production") return false;
  const origin = (await headers()).get("origin");
  try {
    return !origin || !isLocalHttp(new URL(origin));
  } catch {
    return true;
  }
}

/** Guarda el idioma elegido en la cookie que lee `i18n/request.ts`. */
export async function setLocale(locale: string): Promise<void> {
  if (!isLocale(locale)) return;
  (await cookies()).set(LOCALE_COOKIE, locale, {
    ...localeCookieOptions,
    secure: await secureCookie(),
  });
}
