import { getLocale, getTranslations } from "next-intl/server";
import type { Competitor } from "@/lib/competition-pure";
import type { CompetitorProfileRow } from "@/lib/competitor-profile-pure";
import type { ProfileRow } from "@/lib/marketing-profile-pure";
import { formatDateKey, formatMoney } from "@/lib/utils";

const TEXT = "text-ojo-cream/85 print:text-black";
const MUTED = "text-ojo-muted print:text-black/70";
const RULE = "border-ojo-line/50 print:border-black/20";

const names = (value: unknown, key = "name"): string[] =>
  (Array.isArray(value) ? value : [])
    .map((v) =>
      typeof v === "string"
        ? v
        : v && typeof v === "object"
          ? (v as Record<string, unknown>)[key]
          : null
    )
    .filter((v): v is string => typeof v === "string" && v.trim() !== "");

/**
 * El informe de la competencia para imprimir o guardar en PDF (D87; plan
 * maestro §9.4, punto 5): la marca propia (nicho, redes y platos insignia
 * del perfil de marca) y la ficha de cada cuenta vigilada de la
 * competencia. Lo de abajo (las publicaciones del rango) lo pinta
 * `CompetitionReportPosts`. Todo con colores de imprenta: en papel no hay
 * fondo oscuro.
 */
export default async function CompetitionReport({
  range,
  own,
  competitors,
  profiles,
}: {
  range: { from: string; to: string };
  own: ProfileRow | null;
  competitors: Competitor[];
  profiles: CompetitorProfileRow[];
}) {
  const [t, tNet, tRanges, tSources, locale] = await Promise.all([
    getTranslations("admin.competition.report"),
    getTranslations("admin.config.marketing.profile.network"),
    getTranslations("admin.competition.profile.price_ranges"),
    getTranslations("admin.competition.profile.rating_sources"),
    getLocale(),
  ]);
  const byId = new Map(profiles.map((p) => [p.competitor_id, p]));
  const accounts = competitors.filter((c) => !c.is_own && !c.archived_at);
  const networks = names(own?.active_networks).map((n) => tNet(n));
  const dishes = names(own?.signature_dishes);
  const dash = "—";

  return (
    <div className="space-y-8 text-sm" data-testid="competition-report">
      <header className={`border-b pb-4 ${RULE}`}>
        <h1 className="font-display text-3xl text-ojo-cream print:text-black">
          {t("title")}
        </h1>
        <p className={`mt-1 ${TEXT}`}>
          {t("range", {
            from: formatDateKey(range.from, locale),
            to: formatDateKey(range.to, locale),
          })}
        </p>
        <p className={`mt-1 text-xs ${MUTED}`}>{t("source_note")}</p>
      </header>

      <section className="space-y-2">
        <h2 className="font-display text-xl text-ojo-cream print:text-black">
          {t("own_title")}
        </h2>
        {own?.niche || networks.length > 0 || dishes.length > 0 ? (
          <dl className={`grid gap-2 sm:grid-cols-[12rem_1fr] ${TEXT}`}>
            <dt className={MUTED}>{t("niche")}</dt>
            <dd>{own?.niche || dash}</dd>
            <dt className={MUTED}>{t("networks")}</dt>
            <dd>{networks.join(", ") || dash}</dd>
            <dt className={MUTED}>{t("own_dishes")}</dt>
            <dd>{dishes.join(", ") || dash}</dd>
          </dl>
        ) : (
          <p className={TEXT}>{t("own_empty")}</p>
        )}
      </section>

      <section className="space-y-3">
        <h2 className="font-display text-xl text-ojo-cream print:text-black">
          {t("profiles_title")}
        </h2>
        {accounts.length === 0 && <p className={TEXT}>{t("no_accounts")}</p>}
        {accounts.map((c) => {
          const p = byId.get(c.id);
          const apps = names(p?.delivery_apps);
          const signature = (Array.isArray(p?.signature_dishes) ? p.signature_dishes : [])
            .map((d) => d as { name?: unknown; price_usd?: unknown })
            .filter((d) => typeof d.name === "string")
            .map((d) =>
              typeof d.price_usd === "number"
                ? `${d.name as string} (${formatMoney(d.price_usd, locale)})`
                : (d.name as string)
            );
          return (
            <article
              key={c.id}
              className={`border-b pb-3 break-inside-avoid ${RULE}`}
              data-testid="competition-report-profile"
            >
              <h3 className="font-display text-lg text-ojo-cream print:text-black">
                {c.name} · <span className={`text-sm ${MUTED}`}>@{c.handle}</span>
              </h3>
              {!p ? (
                <p className={MUTED}>{t("no_profile")}</p>
              ) : (
                <dl className={`mt-1 grid gap-1 sm:grid-cols-[12rem_1fr] ${TEXT}`}>
                  <dt className={MUTED}>{t("sector")}</dt>
                  <dd>{[p.sector, p.cuisine].filter(Boolean).join(" · ") || dash}</dd>
                  <dt className={MUTED}>{t("prices")}</dt>
                  <dd>
                    {[
                      p.price_range ? tRanges(p.price_range) : null,
                      p.typical_price_usd === null
                        ? null
                        : t("typical_price", {
                            price: formatMoney(p.typical_price_usd, locale),
                          }),
                    ]
                      .filter(Boolean)
                      .join(" · ") || dash}
                  </dd>
                  <dt className={MUTED}>{t("dishes")}</dt>
                  <dd>{signature.join(", ") || dash}</dd>
                  <dt className={MUTED}>{t("apps")}</dt>
                  <dd>{apps.join(", ") || dash}</dd>
                  <dt className={MUTED}>{t("rating")}</dt>
                  <dd>
                    {p.rating === null
                      ? dash
                      : t(
                          p.rating_count === null ? "rating_value" : "rating_value_count",
                          {
                            rating: p.rating,
                            count: p.rating_count ?? 0,
                            source: p.rating_source ? tSources(p.rating_source) : dash,
                          }
                        )}
                  </dd>
                  <dt className={MUTED}>{t("positioning")}</dt>
                  <dd>{p.positioning || dash}</dd>
                  <dt className={MUTED}>{t("notes")}</dt>
                  <dd className="whitespace-pre-line">{p.notes || dash}</dd>
                  <dt className={MUTED}>{t("observed_on")}</dt>
                  <dd>{formatDateKey(p.observed_on, locale)}</dd>
                </dl>
              )}
            </article>
          );
        })}
      </section>
    </div>
  );
}
