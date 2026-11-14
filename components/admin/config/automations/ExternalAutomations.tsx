import { getLocale, getTranslations } from "next-intl/server";
import { Cloud, Laptop } from "lucide-react";
import {
  EXTERNAL_AUTOMATIONS,
  GITHUB_MINUTES_BACK,
  githubPaused,
} from "@/lib/automation-list-pure";
import { formatDateKey } from "@/lib/utils";

/**
 * Las automatizaciones que viven fuera de la base (fila 2.5): el respaldo
 * nocturno de GitHub, el de la laptop del dueño y el vigilante normativo. Se
 * muestran para tener todo junto, sin botones: se cambian donde viven
 * (`.github/workflows/` y el Programador de tareas de Windows, docs/08).
 */
export default async function ExternalAutomations({ nowMs }: { nowMs: number }) {
  const [t, locale] = await Promise.all([
    getTranslations("admin.config.automations.external"),
    getLocale(),
  ]);
  const paused = githubPaused(new Date(nowMs));
  return (
    <section
      aria-labelledby="automations-external"
      data-testid="automations-external"
      className="card-elevated rounded-3xl p-5 md:p-6"
    >
      <h2 id="automations-external" className="font-display text-xl text-ojo-cream">
        {t("title")}
      </h2>
      <p className="mt-1 text-xs text-ojo-cream/70">{t("hint")}</p>
      <ul className="mt-2 divide-y divide-ojo-line/60">
        {EXTERNAL_AUTOMATIONS.map((a) => (
          <li key={a.key} className="py-4" data-testid="external-automation">
            <h3 className="text-sm font-medium text-ojo-cream">{t(`${a.key}.title`)}</h3>
            <p className="mt-1 text-xs text-ojo-cream/70">{t(`${a.key}.description`)}</p>
            <p className="mt-2 flex items-center gap-1.5 text-sm text-ojo-cream/85">
              {a.where === "github" ? (
                <Cloud className="w-4 h-4 flex-none text-ojo-gold" aria-hidden />
              ) : (
                <Laptop className="w-4 h-4 flex-none text-ojo-gold" aria-hidden />
              )}
              {t(`${a.key}.when`)} · {t(`where.${a.where}`)}
            </p>
            {a.where === "github" && paused && (
              <p className="mt-1 pl-5 text-xs text-ojo-warn">
                {t("github_paused", { date: formatDateKey(GITHUB_MINUTES_BACK, locale) })}
              </p>
            )}
          </li>
        ))}
      </ul>
    </section>
  );
}
