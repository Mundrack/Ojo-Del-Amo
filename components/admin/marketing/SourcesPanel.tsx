"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { DownloadCloud, Loader2 } from "lucide-react";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import type { SourceRun } from "@/lib/competition-pure";
import { collectSources } from "@/lib/services/competition";
import { formatDate } from "@/lib/utils";
import { sourceRunSummary } from "@/lib/source-runs-pure";

const PLATFORMS = ["youtube", "instagram"] as const;

/**
 * Fuentes oficiales (H24): la última recolección por red (YouTube por su
 * API de datos; Instagram por Business Discovery de Meta) y «Recolectar
 * ahora». Las claves se cargan en Configuración → Integraciones; sin clave,
 * la corrida queda anotada como «sin clave». El lunes corre sola antes del
 * lote de la IA.
 */
export default function SourcesPanel({ runs }: { runs: SourceRun[] }) {
  const t = useTranslations("admin.competition.sources");
  const locale = useLocale();
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const lastOf = (platform: string) => runs.find((r) => r.platform === platform) ?? null;

  async function collect() {
    setBusy(true);
    const { result, error } = await collectSources();
    setBusy(false);
    if (error) return toast.error(friendlyError(error));
    if (!result?.ok) return toast.error(result?.message ?? t("failed"));
    for (const run of result.runs ?? []) {
      const text = t("result", {
        platform: t(`platform.${run.platform}`),
        note: run.note,
      });
      if (run.status === "ok") toast.success(text);
      else toast.warning(text);
    }
    router.refresh();
  }

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="sources-panel"
    >
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="flex-1 min-w-0">
          <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
          <p className="mt-1 text-xs text-ojo-cream/70">{t("hint")}</p>
        </div>
        <button
          type="button"
          onClick={() => void collect()}
          disabled={busy}
          className="inline-flex items-center gap-2 rounded-full border border-ojo-gold/60 px-4 py-2 text-sm text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-50"
          data-testid="collect-sources"
        >
          {busy ? (
            <Loader2 className="w-4 h-4 animate-spin" aria-hidden />
          ) : (
            <DownloadCloud className="w-4 h-4" aria-hidden />
          )}
          {t("collect")}
        </button>
      </div>
      <ul className="grid gap-2 sm:grid-cols-2 text-sm" data-testid="sources-runs">
        {PLATFORMS.map((platform) => {
          const run = lastOf(platform);
          return (
            <li
              key={platform}
              className="rounded-2xl border border-ojo-line/60 p-3"
              data-platform={platform}
            >
              <p className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted">
                {t(`platform.${platform}`)}
              </p>
              {run ? (
                <>
                  <p className="text-ojo-cream/85">
                    {formatDate(run.started_at, locale)} · {t(`status.${run.status}`)}
                  </p>
                  <RunNote run={run} />
                </>
              ) : (
                <p className="text-ojo-cream/70">{t("never")}</p>
              )}
            </li>
          );
        })}
      </ul>
    </section>
  );
}

/** D110: la nota de una corrida; si salió bien, con sus números y su plural. */
function RunNote({ run }: { run: SourceRun }) {
  const t = useTranslations("admin.competition.sources");
  const summary = sourceRunSummary(run);
  if (!summary) {
    return run.note ? <p className="text-xs text-ojo-cream/70">{run.note}</p> : null;
  }
  return (
    <p className="text-xs text-ojo-cream/70">
      {t("summary", {
        simulated: summary.simulated ? "yes" : "no",
        accounts: summary.accounts,
        posts: summary.posts,
        inserted: summary.inserted,
        updated: summary.updated,
      })}
      {summary.extra.map((part) => ` · ${part}`).join("")}
    </p>
  );
}
