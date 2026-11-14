import { getLocale, getTranslations } from "next-intl/server";
import type { ContentWeek } from "@/lib/content";
import type { ContentProposal, ContentScript } from "@/lib/content-pure";
import { PROPOSAL_FORMATS, PROPOSAL_PLATFORMS } from "@/lib/content-history-pure";
import { AI_LABEL_LINE, readyImages } from "@/lib/content-media-pure";
import { formatDateKey } from "@/lib/utils";

const SHEET =
  "card-elevated rounded-3xl p-6 md:p-8 space-y-3 text-sm text-ojo-cream/85 print:rounded-none print:p-0 print:text-black print:shadow-none print:break-inside-avoid";
const LABEL = "text-[10px] tracking-widest uppercase text-ojo-gold print:text-black/60";

/**
 * El contenido de una semana para imprimir o guardar como PDF (D85; pedido
 * del 28-oct: informes que se guarden como PDF): el resumen, los patrones
 * que vio la IA con su nota de calidad y cada propuesta vigente con su red,
 * su formato, el texto listo para pegar, el guion y las imágenes con IA
 * listas (con la línea «Hecho con IA»). Sin botones: lo que se imprime es lo
 * que se decidió, no la copia de lo enviado a la IA (esa queda en el panel).
 */
export default async function ContentPrintSheet({ data }: { data: ContentWeek }) {
  const [t, locale] = await Promise.all([getTranslations("admin.content"), getLocale()]);
  const week = data.week;
  if (!week) return null;
  const scriptOf = (id: string) => data.scripts.find((s) => s.proposal_id === id) ?? null;
  return (
    <div className="space-y-6 print:space-y-4" data-testid="content-print">
      <section className={SHEET}>
        <h1 className="font-display text-2xl text-ojo-cream print:text-black">
          {t("print.title", { week: formatDateKey(week.week_start, locale) })}
        </h1>
        <p className="text-xs text-ojo-muted print:text-black/60">
          {t(`brief_status.${week.status}`)}
        </p>
        <ol className="list-decimal pl-5 space-y-1">
          {week.summary.map((line, i) => (
            <li key={i}>{line}</li>
          ))}
        </ol>
        {week.data_quality_note && (
          <p className="text-xs">
            {t("data_quality_note", { note: week.data_quality_note })}
          </p>
        )}
        {week.patterns.length > 0 && (
          <div className="space-y-1">
            <p className={LABEL}>
              {t("patterns.title", { count: week.patterns.length })}
            </p>
            <ul className="list-disc pl-5 space-y-1 text-xs">
              {week.patterns.map((p, i) => (
                <li key={i}>
                  {p.pattern} · {t("patterns.why", { why: p.why_it_works })}
                  {p.evidence.length > 0 &&
                    ` · ${t("patterns.refs", { refs: p.evidence.join(", ") })}`}
                </li>
              ))}
            </ul>
          </div>
        )}
      </section>
      {data.proposals.length === 0 ? (
        <p className="text-sm text-ojo-cream/70 print:text-black">{t("no_proposals")}</p>
      ) : (
        data.proposals.map((p) => (
          <ProposalSheet key={p.id} proposal={p} script={scriptOf(p.id)} data={data} />
        ))
      )}
    </div>
  );
}

/** Una propuesta en el informe: lo que hay que producir, por qué y el texto listo. */
async function ProposalSheet({
  proposal: p,
  script,
  data,
}: {
  proposal: ContentProposal;
  script: ContentScript | null;
  data: ContentWeek;
}) {
  const t = await getTranslations("admin.content");
  const format =
    p.format &&
    ((PROPOSAL_FORMATS as readonly string[]).includes(p.format)
      ? t(`format_option.${p.format}`)
      : p.format);
  const platforms = p.platforms.length
    ? p.platforms
        .map((x) =>
          (PROPOSAL_PLATFORMS as readonly string[]).includes(x) ? t(`platform.${x}`) : x
        )
        .join(", ")
    : t("no_platform");
  const images = readyImages(data.media[p.id] ?? []).filter((m) => m.url);
  return (
    <article className={SHEET} data-testid="print-proposal">
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <h2 className="font-display text-xl text-ojo-cream print:text-black">
          {p.title}
        </h2>
        <p className="text-xs text-ojo-muted print:text-black/60">
          {t(`status.${p.status}`)}
        </p>
      </div>
      <p className="text-xs" data-testid="print-platforms">
        {[platforms, format, p.best_time, p.dish].filter(Boolean).join(" · ")}
      </p>
      {p.pillar && <p className="text-xs">{t("pillar", { pillar: p.pillar })}</p>}
      {p.hook && <p>{t("hook", { hook: p.hook })}</p>}
      {p.script_outline && (
        <ol className="list-decimal pl-5 space-y-0.5">
          {p.script_outline.split("\n").map((line, i) => (
            <li key={i}>{line}</li>
          ))}
        </ol>
      )}
      {p.cta && <p className="text-xs">{t("cta", { cta: p.cta })}</p>}
      {p.why && <p className="text-xs whitespace-pre-line">{p.why}</p>}
      {p.business_reason && (
        <p className="text-xs">{t("business_reason", { reason: p.business_reason })}</p>
      )}
      {p.success_metric && (
        <p className="text-xs">{t("success_metric", { metric: p.success_metric })}</p>
      )}
      {p.evidence.length > 0 && (
        <p className="text-xs">
          {t("evidence")}{" "}
          {p.evidence
            .map((e) => {
              const post = e.post_id ? data.posts[e.post_id] : undefined;
              return `${post?.account ?? e.post_ref}: ${e.value} ${e.metric}`;
            })
            .join(" · ")}
        </p>
      )}
      {p.post_text && (
        <div className="space-y-1" data-testid="print-post-text">
          <p className={LABEL}>{t("post_text.title")}</p>
          <p className="whitespace-pre-line break-words">{p.post_text}</p>
        </div>
      )}
      {script && (
        <div className="space-y-1 text-xs">
          <p className={LABEL}>{t("script")}</p>
          {script.scenes.map((s, i) => (
            <p key={i}>
              {t("scene", { from: s.from_s, to: s.to_s, shot: s.shot })}
              {s.on_screen && ` · «${s.on_screen}»`}
            </p>
          ))}
          {script.caption && <p className="whitespace-pre-line">{script.caption}</p>}
          {script.hashtags.length > 0 && <p>{script.hashtags.join(" ")}</p>}
        </div>
      )}
      {images.length > 0 && (
        <div className="space-y-2">
          <p className={LABEL}>{t("print.images")}</p>
          <div className="grid grid-cols-3 gap-2">
            {images.map((m) => (
              // La miniatura firmada de vida corta: se imprime al abrir la página.
              // eslint-disable-next-line @next/next/no-img-element
              <img
                key={m.id}
                src={m.url ?? ""}
                alt={t("media.alt", { scene: (m.scene_index ?? 0) + 1 })}
                className="aspect-[4/5] w-full rounded-lg object-cover print:break-inside-avoid"
              />
            ))}
          </div>
          <p className="text-xs">{AI_LABEL_LINE}</p>
        </div>
      )}
    </article>
  );
}
