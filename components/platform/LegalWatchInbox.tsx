"use client";

import { useRef, useState } from "react";
import { useTranslations } from "next-intl";
import type { LegalDetection, LegalWatchCounts } from "@/lib/legal-params-pure";
import LegalWatchItem from "@/components/platform/LegalWatchItem";

const STATUSES = ["new", "triaged", "dismissed", "converted"] as const;
type StatusFilter = (typeof STATUSES)[number] | "open";

/**
 * La bandeja del vigilante normativo (G08): lo que encontró en las fuentes
 * oficiales, lo que no llegó y las fuentes caídas, de lo más grave a lo
 * menos. Por defecto, lo abierto (nuevo y revisado), que llega entero; de lo
 * cerrado, las últimas de la base. Los conteos son los de la base. Después de
 * decidir, el foco vuelve al título de la bandeja.
 */
export default function LegalWatchInbox({
  detections,
  counts,
  onDraft,
}: {
  detections: LegalDetection[];
  counts: LegalWatchCounts;
  onDraft: (d: LegalDetection) => void;
}) {
  const t = useTranslations("admin.platform.watch");
  const [filter, setFilter] = useState<StatusFilter>("open");
  const heading = useRef<HTMLHeadingElement>(null);
  const shown = detections.filter((d) =>
    filter === "open" ? d.status === "new" || d.status === "triaged" : d.status === filter
  );
  const closedFilter = filter === "dismissed" || filter === "converted";
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="watch-inbox"
    >
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <h2 ref={heading} tabIndex={-1} className="font-display text-xl text-ojo-cream">
          {t("title")}
        </h2>
        {counts.critical_open > 0 && (
          <p className="text-xs text-ojo-ember">
            {t("critical_open", { n: counts.critical_open })}
          </p>
        )}
      </div>
      <div
        className="flex flex-wrap gap-2 text-xs"
        role="group"
        aria-label={t("filter_label")}
      >
        {(["open", ...STATUSES] as StatusFilter[]).map((s) => (
          <button
            key={s}
            type="button"
            aria-pressed={filter === s}
            onClick={() => setFilter(s)}
            className={`h-8 px-3 rounded-full border ${
              filter === s
                ? "border-ojo-gold text-ojo-gold"
                : "border-ojo-line text-ojo-cream/70"
            }`}
          >
            {t(`filters.${s}`)}
          </button>
        ))}
      </div>
      {closedFilter && counts.closed > counts.closed_limit && (
        <p className="text-xs text-ojo-cream/70">
          {t("closed_limited", { n: counts.closed_limit, total: counts.closed })}
        </p>
      )}
      {shown.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("empty")}</p>
      ) : (
        <ul className="space-y-3">
          {shown.map((d) => (
            <LegalWatchItem
              key={d.id}
              d={d}
              onDraft={onDraft}
              onDecided={() => heading.current?.focus()}
            />
          ))}
        </ul>
      )}
    </section>
  );
}
