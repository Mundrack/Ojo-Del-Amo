"use client";

import { useTranslations } from "next-intl";
import { scoreLabel, type ContentProposal, type ContentScript } from "@/lib/content-pure";
import { PROPOSAL_FORMATS, PROPOSAL_PLATFORMS } from "@/lib/content-history-pure";
import type { ProposalMediaItem } from "@/lib/content-media-pure";
import PostTextBlock from "./PostTextBlock";
import ProposalActions from "./ProposalActions";
import ProposalMedia from "./ProposalMedia";

const BADGE = "rounded-full border border-ojo-line px-2 py-0.5 text-ojo-cream/70";

/**
 * Una propuesta del lote semanal (H23a): qué grabar, por qué (con la
 * evidencia enlazada a la publicación pública), puntaje de la rúbrica, su
 * guion y, desde B8.3, si el equipo la corrigió. Desde D85, también la red
 * donde publicarla, el pilar, el CTA, la métrica de éxito, la razón de
 * negocio y el texto listo para pegar (`PostTextBlock`). Las decisiones, la
 * edición, las versiones y el prompt están en `ProposalActions`; las imágenes
 * con IA (B8.6), en `ProposalMedia`.
 */
export default function ProposalCard({
  proposal,
  script,
  media,
  posts,
  dishes,
}: {
  proposal: ContentProposal;
  script: ContentScript | null;
  media: ProposalMediaItem[];
  posts: Record<string, { url: string; account: string }>;
  dishes: { id: string; name: string }[];
}) {
  const t = useTranslations("admin.content");
  const label = scoreLabel(proposal.rubric_score);
  // D85: el nombre de cada red (una que no es de la lista, tal cual).
  const platformName = (p: string) =>
    (PROPOSAL_PLATFORMS as readonly string[]).includes(p) ? t(`platform.${p}`) : p;

  return (
    <article
      className="card-elevated rounded-3xl p-5 space-y-3"
      data-testid="proposal-card"
      data-proposal-id={proposal.id}
    >
      <div className="flex flex-wrap items-start justify-between gap-2">
        <h3 className="font-display text-lg text-ojo-cream">{proposal.title}</h3>
        <div className="flex gap-1.5 text-[10px] tracking-widest uppercase">
          {label && (
            <span className="rounded-full border border-ojo-gold/50 px-2 py-0.5 text-ojo-gold">
              {t(`labels.${label}`)}
            </span>
          )}
          <span className={BADGE} data-testid="proposal-status">
            {t(`status.${proposal.status}`)}
          </span>
          {proposal.variant_of && <span className={BADGE}>{t("variant_badge")}</span>}
          {proposal.origin === "reescritura" && (
            <span className={BADGE}>{t("origin.reescritura")}</span>
          )}
          {(proposal.edited || script?.edited) && (
            <span className={BADGE} data-testid="proposal-edited">
              {t("edited_badge")}
            </span>
          )}
        </div>
      </div>
      <p className="text-xs text-ojo-muted">
        {[
          // B8.3: el formato con su nombre (uno que no es de la lista, tal cual).
          proposal.format &&
            ((PROPOSAL_FORMATS as readonly string[]).includes(proposal.format)
              ? t(`format_option.${proposal.format}`)
              : proposal.format),
          proposal.effort && t("effort", { effort: proposal.effort }),
          proposal.best_time,
          proposal.dish,
        ]
          .filter(Boolean)
          .join(" · ")}
      </p>
      <div className="flex flex-wrap items-center gap-1.5 text-[10px] tracking-widest uppercase">
        {proposal.platforms.length > 0 ? (
          proposal.platforms.map((p) => (
            <span key={p} className={BADGE} data-testid="proposal-platform">
              {platformName(p)}
            </span>
          ))
        ) : (
          <span className="text-ojo-muted">{t("no_platform")}</span>
        )}
        {proposal.pillar && (
          <span className="text-ojo-muted normal-case tracking-normal text-xs">
            {t("pillar", { pillar: proposal.pillar })}
          </span>
        )}
      </div>
      {proposal.hook && (
        <p className="text-sm text-ojo-cream/85">{t("hook", { hook: proposal.hook })}</p>
      )}
      {proposal.script_outline && (
        <ol className="list-decimal pl-5 text-sm text-ojo-cream/75 space-y-0.5">
          {proposal.script_outline.split("\n").map((line, i) => (
            <li key={i}>{line}</li>
          ))}
        </ol>
      )}
      {proposal.cta && (
        <p className="text-xs text-ojo-cream/80">{t("cta", { cta: proposal.cta })}</p>
      )}
      {proposal.why && (
        <p className="text-xs text-ojo-cream/65 whitespace-pre-line">{proposal.why}</p>
      )}
      {proposal.business_reason && (
        <p className="text-xs text-ojo-muted">
          {t("business_reason", { reason: proposal.business_reason })}
        </p>
      )}
      {proposal.success_metric && (
        <p className="text-xs text-ojo-muted">
          {t("success_metric", { metric: proposal.success_metric })}
        </p>
      )}
      {proposal.evidence.length > 0 && (
        <p className="text-xs text-ojo-cream/70">
          {t("evidence")}{" "}
          {proposal.evidence.map((e, i) => {
            const post = e.post_id ? posts[e.post_id] : undefined;
            // D110: la métrica en el idioma del panel («comentarios», no «comments»).
            const metricKey = `evidence_metric.${e.metric}`;
            const metric = t.has(metricKey) ? t(metricKey) : e.metric;
            const text = `${post?.account ?? e.post_ref}: ${e.value} ${metric}`;
            return (
              <span key={i}>
                {i > 0 && " · "}
                {post ? (
                  <a
                    href={post.url}
                    target="_blank"
                    rel="noopener noreferrer"
                    className="text-ojo-gold underline"
                  >
                    {text}
                  </a>
                ) : (
                  text
                )}
              </span>
            );
          })}
        </p>
      )}
      {proposal.decline_reason && (
        <p className="text-xs text-ojo-ember">
          {t("declined", { reason: proposal.decline_reason })}
        </p>
      )}
      {script && (
        <div
          className="rounded-2xl border border-ojo-line/70 p-3 text-xs text-ojo-cream/80 space-y-1"
          data-testid="proposal-script"
        >
          <p className="text-[10px] tracking-widest uppercase text-ojo-gold">
            {t("script")}
          </p>
          {script.scenes.map((s, i) => (
            <p key={i}>
              {t("scene", { from: s.from_s, to: s.to_s, shot: s.shot })}
              {s.on_screen && ` · «${s.on_screen}»`}
            </p>
          ))}
          {script.caption && <p className="text-ojo-cream/70">{script.caption}</p>}
        </div>
      )}
      {proposal.post_text && <PostTextBlock text={proposal.post_text} media={media} />}
      <ProposalMedia proposal={proposal} script={script} media={media} />
      <ProposalActions proposal={proposal} script={script} dishes={dishes} />
    </article>
  );
}
