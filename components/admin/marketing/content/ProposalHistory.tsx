import { getLocale, getTranslations } from "next-intl/server";
import type { IoEntry, WeekPattern } from "@/lib/content-io-pure";
import type { ContentProposal } from "@/lib/content-pure";
import { formatDate } from "@/lib/utils";
import RunIoList from "./RunIoList";
import WeekPatterns from "./WeekPatterns";

/**
 * El historial de la semana (B8.3, docs/16 §4), plegado debajo de las
 * propuestas: lo que la rúbrica rechazó, con su motivo, y lo que se reemplazó
 * al rehacer la semana. No se decide ni se edita; queda para aprender y para
 * mostrar qué propuso la IA. Desde D85 (F-343), también los patrones que vio
 * la IA con su nota de calidad y «Qué se envió y qué volvió» en cada corrida.
 */
export default async function ProposalHistory({
  rejected,
  superseded,
  patterns,
  dataQualityNote,
  io,
}: {
  rejected: ContentProposal[];
  superseded: ContentProposal[];
  patterns: WeekPattern[];
  dataQualityNote: string | null;
  io: IoEntry[];
}) {
  const history = rejected.length > 0 || superseded.length > 0;
  if (!history && !patterns.length && !dataQualityNote && !io.length) return null;
  const [t, locale] = await Promise.all([getTranslations("admin.content"), getLocale()]);
  const meta = (p: ContentProposal) =>
    [p.format, p.origin !== "resumen" && t(`origin.${p.origin}`), p.dish]
      .filter(Boolean)
      .join(" · ");
  const group = (
    kind: "rejected" | "superseded",
    list: ContentProposal[],
    detail: (p: ContentProposal) => string
  ) =>
    list.length > 0 && (
      <details
        className="card-elevated rounded-3xl p-5 md:p-6"
        data-testid={`proposals-${kind}`}
      >
        <summary className="cursor-pointer font-display text-lg text-ojo-cream">
          {t(`${kind}.title`, { count: list.length })}
        </summary>
        <p className="mt-2 text-xs text-ojo-muted">{t(`${kind}.hint`)}</p>
        <ul className="mt-3 divide-y divide-ojo-line/50">
          {list.map((p) => (
            <li key={p.id} className="py-2 space-y-0.5" data-testid={`${kind}-item`}>
              <p className="text-sm text-ojo-cream">{p.title}</p>
              {meta(p) && <p className="text-xs text-ojo-muted">{meta(p)}</p>}
              {p.hook && (
                <p className="text-xs text-ojo-cream/70">{t("hook", { hook: p.hook })}</p>
              )}
              <p className="text-xs text-ojo-warn">{detail(p)}</p>
            </li>
          ))}
        </ul>
      </details>
    );
  return (
    <section className="space-y-3">
      <WeekPatterns patterns={patterns} note={dataQualityNote} />
      {group("rejected", rejected, (p) =>
        t("rejected.reason", { reason: p.ai_rejected_reason ?? "" })
      )}
      {group("superseded", superseded, (p) =>
        [
          t("superseded.when", { when: formatDate(p.superseded_at ?? "", locale) }),
          p.ai_rejected_reason && t("rejected.reason", { reason: p.ai_rejected_reason }),
        ]
          .filter(Boolean)
          .join(" · ")
      )}
      <RunIoList entries={io} />
    </section>
  );
}
