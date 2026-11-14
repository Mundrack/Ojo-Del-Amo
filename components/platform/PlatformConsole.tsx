"use client";

import { useEffect, useRef, useState } from "react";
import { useTranslations } from "next-intl";
import {
  draftPrefill,
  type DraftPrefill,
  type LegalDetection,
  type LegalParameter,
  type LegalSourceHealth,
  type LegalWatchCounts,
} from "@/lib/legal-params-pure";
import LegalWatchInbox from "@/components/platform/LegalWatchInbox";
import LegalSourcesHealth from "@/components/platform/LegalSourcesHealth";
import LegalParamDraftForm from "@/components/platform/LegalParamDraftForm";

/**
 * La consola del desarrollador (G07 y G08): la bandeja del vigilante, la
 * salud de las fuentes y el formulario del valor nuevo. «Pasar a borrador»
 * llena el formulario con la detección, menos el valor, lleva el foco a su
 * título y lo anuncia (teclado y lector de pantalla).
 */
export default function PlatformConsole({
  parameters,
  detections,
  counts,
  sources,
  lastRunAt,
  today,
  nowMs,
}: {
  parameters: LegalParameter[];
  detections: LegalDetection[];
  counts: LegalWatchCounts;
  sources: LegalSourceHealth[];
  lastRunAt: string | null;
  today: string;
  nowMs: number;
}) {
  const t = useTranslations("admin.platform.watch");
  const [prefill, setPrefill] = useState<DraftPrefill | null>(null);
  const formTitle = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    if (!prefill) return;
    formTitle.current?.scrollIntoView({ behavior: "smooth" });
    formTitle.current?.focus();
  }, [prefill]);
  return (
    <>
      <LegalWatchInbox
        detections={detections}
        counts={counts}
        onDraft={(d) => setPrefill(draftPrefill(d))}
      />
      <p className="sr-only" aria-live="polite">
        {prefill ? t("draft_filled") : ""}
      </p>
      <div id="legal-draft-form">
        <LegalParamDraftForm
          key={prefill?.detection_id ?? "nuevo"}
          parameters={parameters}
          prefill={prefill}
          titleRef={formTitle}
          onDone={() => setPrefill(null)}
        />
      </div>
      <LegalSourcesHealth
        sources={sources}
        lastRunAt={lastRunAt}
        today={today}
        nowMs={nowMs}
      />
    </>
  );
}
