"use client";

import { useState } from "react";
import Link from "next/link";
import { useLocale, useTranslations } from "next-intl";
import { FileText, Pencil, Printer } from "lucide-react";
import type { Competitor } from "@/lib/competition-pure";
import {
  profileFormFrom,
  type CompetitorProfileRow,
} from "@/lib/competitor-profile-pure";
import { formatDateKey } from "@/lib/utils";
import CompetitorProfileForm from "./CompetitorProfileForm";

/**
 * Las fichas de la competencia (D87): por cada cuenta vigilada de la
 * competencia (activa o en pausa, sin archivar) su ficha, o «Sin ficha
 * todavía», y el informe para imprimir o guardar en PDF. Se llena a mano:
 * sin búsqueda web, sin scraping y sin IA (DR24). La IA recibe las fichas
 * de las cuentas activas en el lote semanal, sin las notas. «Llenar ficha»
 * no pregunta quién mira porque Marketing solo se le abre al dueño
 * (`PANEL_SECTIONS`, `staff: false`), el mismo que la RLS deja leer y la
 * RPC deja guardar; si Marketing se abre al personal (DR34), esta lista
 * tiene que esconder el formulario (competencia-perfil.test.ts lo avisa).
 */
export default function CompetitorProfilesPanel({
  competitors,
  profiles,
  today,
  reportHref,
}: {
  competitors: Competitor[];
  profiles: CompetitorProfileRow[];
  today: string;
  /** El informe con el mismo rango del tablero. */
  reportHref: string;
}) {
  const t = useTranslations("admin.competition.profile");
  const locale = useLocale();
  const [open, setOpen] = useState<string | null>(null);
  const accounts = competitors.filter((c) => !c.is_own && !c.archived_at);
  const byId = new Map(profiles.map((p) => [p.competitor_id, p]));

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="competitor-profiles"
    >
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
          <p className="mt-1 text-xs text-ojo-cream/70">{t("hint")}</p>
        </div>
        <Link
          href={reportHref}
          className="inline-flex items-center gap-2 h-10 px-5 rounded-full border border-ojo-line hover:border-ojo-gold text-sm text-ojo-cream/85"
          data-testid="competition-report-link"
        >
          <Printer className="w-4 h-4" aria-hidden /> {t("report")}
        </Link>
      </div>
      {accounts.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("no_accounts")}</p>
      ) : (
        <ul className="divide-y divide-ojo-line/50">
          {accounts.map((c) => {
            const row = byId.get(c.id) ?? null;
            return (
              <li
                key={c.id}
                className="py-3 space-y-3"
                data-testid="competitor-profile-row"
              >
                <div className="flex flex-wrap items-center justify-between gap-3">
                  <div>
                    <p className="text-sm text-ojo-cream">{c.name}</p>
                    <p className="text-[11px] text-ojo-muted">
                      {row
                        ? t("has_profile", {
                            date: formatDateKey(row.observed_on, locale),
                          })
                        : t("no_profile")}
                    </p>
                  </div>
                  {open !== c.id && (
                    <button
                      type="button"
                      onClick={() => setOpen(c.id)}
                      className="inline-flex items-center gap-1.5 rounded-full border border-ojo-line hover:border-ojo-gold px-3 py-1.5 text-xs text-ojo-cream/85"
                      data-testid="competitor-profile-open"
                    >
                      {row ? (
                        <Pencil className="w-3.5 h-3.5" aria-hidden />
                      ) : (
                        <FileText className="w-3.5 h-3.5" aria-hidden />
                      )}
                      {row ? t("edit") : t("fill")}
                    </button>
                  )}
                </div>
                {open === c.id && (
                  <CompetitorProfileForm
                    competitorId={c.id}
                    name={c.name}
                    initial={profileFormFrom(row, today)}
                    today={today}
                    onClose={() => setOpen(null)}
                  />
                )}
              </li>
            );
          })}
        </ul>
      )}
    </section>
  );
}
