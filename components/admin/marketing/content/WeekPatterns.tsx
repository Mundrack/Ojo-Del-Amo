import { getTranslations } from "next-intl/server";
import type { WeekPattern } from "@/lib/content-io-pure";

/**
 * Los patrones que vio la IA en la semana y su nota sobre la calidad de los
 * datos (D85; F-343): la IA los escribe en el resumen (`weekly_briefs`) y
 * antes no se mostraban. Cada patrón con por qué funciona y las
 * publicaciones del tablero que lo muestran (sus referencias, como `p07`).
 */
export default async function WeekPatterns({
  patterns,
  note,
}: {
  patterns: WeekPattern[];
  note: string | null;
}) {
  if (patterns.length === 0 && !note) return null;
  const t = await getTranslations("admin.content");
  return (
    <details className="card-elevated rounded-3xl p-5 md:p-6" data-testid="week-patterns">
      <summary className="cursor-pointer font-display text-lg text-ojo-cream">
        {t("patterns.title", { count: patterns.length })}
      </summary>
      <p className="mt-2 text-xs text-ojo-muted">{t("patterns.hint")}</p>
      {note && (
        <p className="mt-2 text-xs text-ojo-warn" data-testid="data-quality-note">
          {t("data_quality_note", { note })}
        </p>
      )}
      {patterns.length > 0 && (
        <ul className="mt-3 divide-y divide-ojo-line/50">
          {patterns.map((p, i) => (
            <li key={i} className="py-2 space-y-0.5" data-testid="pattern-item">
              <p className="text-sm text-ojo-cream">{p.pattern}</p>
              <p className="text-xs text-ojo-cream/70">
                {t("patterns.why", { why: p.why_it_works })}
              </p>
              {p.evidence.length > 0 && (
                <p className="text-xs text-ojo-muted">
                  {t("patterns.refs", { refs: p.evidence.join(", ") })}
                </p>
              )}
            </li>
          ))}
        </ul>
      )}
    </details>
  );
}
