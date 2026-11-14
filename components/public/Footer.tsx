import Link from "next/link";
import { Facebook, Instagram, Phone, MapPin, Clock } from "lucide-react";
import { getTranslations } from "next-intl/server";
import Logo from "@/components/brand/Logo";
import LanguageMenu from "@/components/LanguageMenu";
import { telHref } from "@/lib/legal";
import { whatsappHref } from "@/lib/whatsapp";
import { getBusiness } from "@/lib/business";
import { groupHours } from "@/lib/business-pure";
import { formatWeekdayName } from "@/lib/utils";
import { getLocale } from "next-intl/server";

const WEEKDAY_INDEX: Record<string, number> = {
  Sunday: 0,
  Monday: 1,
  Tuesday: 2,
  Wednesday: 3,
  Thursday: 4,
  Friday: 5,
  Saturday: 6,
};
/**
 * La página en Wikimedia Commons de la foto CC BY de la portada. La imagen
 * para compartir era otra foto de ahí; desde el 4-nov es el logo oficial.
 */
const HERO_PHOTO_SOURCE =
  "https://commons.wikimedia.org/wiki/File:Lamb_chops_on_the_barbecue_06.jpg";

export default async function Footer() {
  // Datos del negocio desde la base (H07). Si no responde, el respaldo mínimo
  // (DR43): el nombre y el WhatsApp; lo que falta no se muestra.
  const [t, business, locale] = await Promise.all([
    getTranslations("footer"),
    getBusiness(),
    getLocale(),
  ]);
  const groups = groupHours(business.hours);
  const closedDays = business.hours.filter((h) => h.closed).map((h) => h.weekday);
  const { facebook, instagram } = business.socials;
  const firstPhone = business.phones[0];
  const { line1, city } = business.address;
  const place = business.address.neighborhood ?? business.address.region ?? "";
  const spanLabel = (days: string[]) => {
    const names = days.map((d) => formatWeekdayName(WEEKDAY_INDEX[d], locale, "short"));
    return names.length > 1
      ? t("days_span", { from: names[0], to: names[names.length - 1] })
      : names[0];
  };
  return (
    <footer id="contacto" className="relative border-t border-ojo-line bg-ojo-black">
      <div className="mx-auto max-w-7xl px-5 md:px-8 py-16 md:py-24">
        <div className="grid gap-12 md:grid-cols-4">
          <div className="md:col-span-2">
            <Logo variant="stacked" size="md" />
            <p className="mt-6 max-w-md text-ojo-cream/70 leading-relaxed">
              {t("tagline")}
            </p>
            <div className="flex items-center gap-4 mt-8">
              {facebook && (
                <a
                  href={facebook}
                  target="_blank"
                  rel="noreferrer"
                  className="w-10 h-10 rounded-full border border-ojo-line hover:border-ojo-gold text-ojo-cream/70 hover:text-ojo-gold grid place-items-center transition-all"
                  aria-label="Facebook"
                >
                  <Facebook className="w-4 h-4" />
                </a>
              )}
              {instagram && (
                <a
                  href={instagram}
                  target="_blank"
                  rel="noreferrer"
                  className="w-10 h-10 rounded-full border border-ojo-line hover:border-ojo-gold text-ojo-cream/70 hover:text-ojo-gold grid place-items-center transition-all"
                  aria-label="Instagram"
                >
                  <Instagram className="w-4 h-4" />
                </a>
              )}
              {firstPhone && (
                <a
                  href={telHref(firstPhone)}
                  className="w-10 h-10 rounded-full border border-ojo-line hover:border-ojo-gold text-ojo-cream/70 hover:text-ojo-gold grid place-items-center transition-all"
                  aria-label={t("phone")}
                >
                  <Phone className="w-4 h-4" />
                </a>
              )}
            </div>
          </div>

          <div>
            {/* T6 (B9.4): h2 y no h3. En el primer paso de /pedido no hay otro
                h2 antes y el orden de los títulos se saltaba un nivel. */}
            <h2 className="text-sm tracking-[0.2em] uppercase text-ojo-gold mb-5">
              {t("visit")}
            </h2>
            <ul className="space-y-4 text-sm text-ojo-cream/70">
              {line1 && city && (
                <li className="flex gap-3">
                  <MapPin className="w-4 h-4 flex-none mt-0.5 text-ojo-gold" />
                  <span>
                    {line1}
                    <br />
                    {t("address_line_2", { neighborhood: place, city })}
                  </span>
                </li>
              )}
              {business.phones.map((phone) => (
                <li key={phone} className="flex gap-3">
                  <Phone className="w-4 h-4 flex-none mt-0.5 text-ojo-gold" />
                  <a href={telHref(phone)} className="hover:text-ojo-gold">
                    {phone}
                  </a>
                </li>
              ))}
              {/* DR43: sin teléfonos (la base no respondió), queda el WhatsApp. */}
              {!firstPhone && business.whatsapp && (
                <li className="flex gap-3">
                  <Phone className="w-4 h-4 flex-none mt-0.5 text-ojo-gold" />
                  <a
                    href={whatsappHref(business.whatsapp)}
                    target="_blank"
                    rel="noreferrer"
                    className="hover:text-ojo-gold"
                  >
                    {business.whatsapp}
                  </a>
                </li>
              )}
            </ul>
          </div>

          <div>
            {/* DR43: sin horario de la base no se inventa uno. */}
            {groups.length > 0 && (
              <>
                <h2 className="text-sm tracking-[0.2em] uppercase text-ojo-gold mb-5">
                  {t("hours")}
                </h2>
                <ul className="space-y-3 text-sm text-ojo-cream/70">
                  <li className="flex gap-3">
                    <Clock className="w-4 h-4 flex-none mt-0.5 text-ojo-gold" />
                    <div>
                      {groups.map((g) => (
                        <p key={g.days.join()}>
                          {t("hours_range", {
                            days: spanLabel([...g.days]),
                            opens: g.opens,
                            closes: g.closes,
                          })}
                        </p>
                      ))}
                      {closedDays.length > 0 && (
                        <p>
                          {t("closed_days", {
                            days: closedDays
                              .map((d) => formatWeekdayName(d, locale, "short"))
                              .join(", "),
                          })}
                        </p>
                      )}
                    </div>
                  </li>
                </ul>
              </>
            )}
            {/* Botón de idioma: mismo lugar en toda la web (docs/20) */}
            <div className="mt-6 pt-6 border-t border-ojo-line/60">
              <LanguageMenu align="left" direction="up" />
            </div>
            {/* Aviso de privacidad y términos: accesibles desde toda la web (LOPDP).
                DR30 (B9.4): cada uno con 24 px de alto para el dedo y más aire entre los dos. */}
            <div className="mt-4 flex flex-col items-start gap-3 text-xs">
              <Link
                href="/privacidad"
                className="inline-flex min-h-6 items-center py-1 text-ojo-cream/70 hover:text-ojo-gold"
              >
                {t("privacy")}
              </Link>
              <Link
                href="/terminos"
                className="inline-flex min-h-6 items-center py-1 text-ojo-cream/70 hover:text-ojo-gold"
              >
                {t("terms")}
              </Link>
            </div>
          </div>
        </div>

        <div className="mt-16 pt-8 border-t border-ojo-line/60 text-center text-xs text-ojo-muted">
          {t("copyright", { year: new Date().getFullYear() })}
          {/* La foto de la portada es CC BY: lleva su autor.
              El mismo gris del copyright (con transparencia no llegaba al contraste AA)
              y los títulos sin partirse en dos líneas. */}
          <p className="mt-2">
            {t.rich("photo_credits", {
              hero: (chunks) => (
                <a
                  href={HERO_PHOTO_SOURCE}
                  className="whitespace-nowrap underline-offset-2 hover:text-ojo-gold hover:underline"
                >
                  {chunks}
                </a>
              ),
            })}
          </p>
        </div>
      </div>
    </footer>
  );
}
