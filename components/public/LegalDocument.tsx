import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import { HUMAN_LOCALES } from "@/i18n/config";
import { PRIVACY_VERSION, telHref } from "@/lib/legal";
import { formatLongDateKey } from "@/lib/utils";
import { whatsappHref } from "@/lib/whatsapp";
import { getBusiness } from "@/lib/business";

type Kind = "privacy" | "terms";

/** Forma de `legal.<kind>.sections` en messages/*.json. */
interface Section {
  title: string;
  paragraphs: string[];
}

/**
 * Política de privacidad y términos (docs/12 Fase 4, LOPDP). El texto
 * vive en `messages/*.json`; los datos del responsable salen de la base
 * (Configuración → Negocio) y se omiten los que faltan, en vez de inventarlos
 * (DR43: si la base no responde, quedan el nombre y el WhatsApp).
 */
export default async function LegalDocument({ kind }: { kind: Kind }) {
  // Los datos del responsable y los plazos salen de la base (H07), con
  // respaldo en lib/legal.ts; la versión que se acepta sigue en el código.
  const [t, tc, tl, business, locale] = await Promise.all([
    getTranslations(`legal.${kind}`),
    getTranslations("legal.contact"),
    getTranslations("legal"),
    getBusiness(),
    getLocale(),
  ]);
  // Los idiomas que no revisó una persona salen de la traducción automática
  // (H10): se avisa y prevalece el español.
  const autoTranslated = !(HUMAN_LOCALES as readonly string[]).includes(locale);
  const sections = t.raw("sections") as Section[];
  const args = {
    days: business.retention.contactDays,
    years: business.retention.billingYears,
    // Hallazgo 100: la fecha escrita en el idioma; el identificador ISO es
    // el que se guarda como consentimiento (lib/legal.ts).
    version: formatLongDateKey(PRIVACY_VERSION, locale),
    business: business.tradeName,
  };
  const addressLine2 = [
    business.address.neighborhood,
    business.address.city,
    business.address.country,
  ]
    .filter(Boolean)
    .join(", ");
  const other = kind === "privacy" ? "/terminos" : "/privacidad";

  return (
    <article className="mx-auto max-w-3xl px-5 md:px-8">
      <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">{t("kicker")}</p>
      <h1 className="mt-4 font-display text-4xl md:text-5xl text-ojo-cream">
        {t("title")}
      </h1>
      <p className="mt-3 text-sm text-ojo-cream/70">{t("version", args)}</p>
      {autoTranslated && (
        <p
          data-testid="auto-translated"
          className="mt-4 rounded-xl border border-ojo-gold/30 bg-ojo-gold/5 px-4 py-3 text-sm text-ojo-cream/80"
        >
          {tl("auto_translated")}
        </p>
      )}
      <p className="mt-6 text-base text-ojo-cream/80 leading-relaxed">
        {t("intro", args)}
      </p>

      {sections.map((section, i) => (
        <section key={i} className="mt-10">
          <h2 className="font-display text-2xl text-ojo-cream">
            {t(`sections.${i}.title`, args)}
          </h2>
          {section.paragraphs.map((_, j) => (
            <p
              key={j}
              className="mt-3 text-sm md:text-base text-ojo-cream/75 leading-relaxed"
            >
              {t(`sections.${i}.paragraphs.${j}`, args)}
            </p>
          ))}
        </section>
      ))}

      <section className="mt-10 rounded-3xl border border-ojo-line p-6">
        <h2 className="font-display text-2xl text-ojo-cream">{tc("title")}</h2>
        <dl className="mt-4 grid gap-3 text-sm text-ojo-cream/80 sm:grid-cols-[auto_1fr]">
          <dt className="text-ojo-muted">{tc("responsible")}</dt>
          <dd>{business.legalName ?? business.tradeName}</dd>
          {business.ruc && (
            <>
              <dt className="text-ojo-muted">{tc("ruc")}</dt>
              <dd>{business.ruc}</dd>
            </>
          )}
          {/* DR43: lo que la base no dio (o si no respondió) se omite. */}
          {business.address.line1 && (
            <>
              <dt className="text-ojo-muted">{tc("address")}</dt>
              <dd>{[business.address.line1, addressLine2].filter(Boolean).join(", ")}</dd>
            </>
          )}
          {business.phones.length > 0 && (
            <>
              <dt className="text-ojo-muted">{tc("phone")}</dt>
              <dd className="flex flex-wrap gap-3">
                {business.phones.map((phone) => (
                  <a
                    key={phone}
                    href={telHref(phone)}
                    className="text-ojo-gold hover:underline"
                  >
                    {phone}
                  </a>
                ))}
              </dd>
            </>
          )}
          {business.whatsapp && (
            <>
              <dt className="text-ojo-muted">{tc("whatsapp")}</dt>
              <dd>
                <a
                  href={whatsappHref(business.whatsapp)}
                  target="_blank"
                  rel="noreferrer"
                  className="text-ojo-gold hover:underline"
                >
                  {business.whatsapp}
                </a>
              </dd>
            </>
          )}
          {business.privacyEmail && (
            <>
              <dt className="text-ojo-muted">{tc("email")}</dt>
              <dd>
                <a
                  href={`mailto:${business.privacyEmail}`}
                  className="text-ojo-gold hover:underline"
                >
                  {business.privacyEmail}
                </a>
              </dd>
            </>
          )}
        </dl>
        <p className="mt-4 text-xs text-ojo-cream/70">{tc("hint")}</p>
      </section>

      <p className="mt-10 text-sm text-ojo-cream/70">
        <Link href={other} className="text-ojo-gold hover:underline">
          {t("see_also")}
        </Link>
      </p>
    </article>
  );
}
