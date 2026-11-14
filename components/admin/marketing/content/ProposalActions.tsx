"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import {
  Check,
  Clapperboard,
  ClipboardCopy,
  FileText,
  History,
  Loader2,
  PenLine,
  Send,
  Sparkles,
  X,
} from "lucide-react";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import {
  allowedDecisions,
  type ContentProposal,
  type ContentScript,
  type ProposalDecision,
} from "@/lib/content-pure";
import { PROPOSAL_PLATFORMS, proposalPrompt } from "@/lib/content-history-pure";
import {
  decideProposal,
  requestProposalVariant,
  writeProposalScript,
} from "@/lib/services/content";
import ProposalEditor from "./ProposalEditor";
import ProposalVersions from "./ProposalVersions";
import ScriptEditor from "./ScriptEditor";

const ICON = {
  aprobada: Check,
  enviada: Clapperboard,
  publicada: Send,
  descartada: X,
} as const;
const BUTTON =
  "inline-flex items-center gap-1.5 rounded-full border border-ojo-line hover:border-ojo-gold px-3 py-1.5 text-xs text-ojo-cream/85 disabled:opacity-50";
/** Lo que el equipo todavía edita (lo mismo que deja `ai_edit_proposal`). */
const EDITABLE = new Set(["propuesta", "aprobada", "enviada"]);

/**
 * Los botones de una propuesta (H23a, H23b y B8.3): el guion y la variante
 * por la Edge Function, las decisiones (descartar pide motivo), editar la
 * propuesta o su guion, ver sus versiones y copiar el prompt para producirla
 * con otra herramienta (0 USD). La base valida todo; su mensaje se muestra
 * tal cual.
 */
export default function ProposalActions({
  proposal,
  script,
  dishes,
}: {
  proposal: ContentProposal;
  script: ContentScript | null;
  dishes: { id: string; name: string }[];
}) {
  const t = useTranslations("admin.content");
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [reason, setReason] = useState("");
  const [discarding, setDiscarding] = useState(false);
  const [open, setOpen] = useState<"proposal" | "script" | "versions" | null>(null);

  async function decide(decision: ProposalDecision) {
    if (decision === "descartada" && !discarding) return setDiscarding(true);
    setBusy(true);
    const { result, error } = await decideProposal(
      proposal.id,
      decision,
      decision === "descartada" ? reason : null
    );
    setBusy(false);
    if (error) return toast.error(friendlyError(error));
    if (!result?.ok) {
      toast.error(result?.message ?? t("failed"));
      if (result?.error === "invalid_state") router.refresh();
      return;
    }
    toast.success(t(`decided.${decision}`));
    setDiscarding(false);
    router.refresh();
  }

  // H23b: el guion de lo aprobado y una variante, por la Edge Function (con cupo).
  async function ask(kind: "script" | "variant") {
    setBusy(true);
    const { result, error } = await (kind === "script"
      ? writeProposalScript(proposal.id)
      : requestProposalVariant(proposal.id));
    setBusy(false);
    // Aunque falle, pudo gastar (una variante pagada que no pasó la rúbrica):
    // la línea del gasto de la semana se vuelve a leer siempre.
    router.refresh();
    if (error) return toast.error(friendlyError(error));
    if (!result?.ok) return toast.error(result?.message ?? t("failed"));
    toast.success(t(kind === "script" ? "script_written" : "variant_added"));
  }

  async function copyPrompt() {
    const text = proposalPrompt(proposal, script, {
      intro: t("prompt.intro"),
      title: t("prompt.title"),
      format: t("prompt.format"),
      hook: t("prompt.hook"),
      outline: t("prompt.outline"),
      best_time: t("prompt.best_time"),
      dish: t("prompt.dish"),
      // D85: las redes y el texto listo para pegar.
      platforms: t("prompt.platforms"),
      platform: (key) =>
        (PROPOSAL_PLATFORMS as readonly string[]).includes(key)
          ? t(`platform.${key}`)
          : key,
      post_text: t("prompt.post_text"),
      script: t("prompt.script"),
      scene: (s) =>
        [
          t("prompt.scene", { from: s.from_s, to: s.to_s, shot: s.shot }),
          s.on_screen && `${t("prompt.on_screen")}: «${s.on_screen}»`,
          s.voice && `${t("prompt.voice")}: «${s.voice}»`,
        ]
          .filter(Boolean)
          .join(" · "),
      caption: t("prompt.caption"),
      hashtags: t("prompt.hashtags"),
      duration: (seconds) => t("prompt.duration", { seconds }),
      video_prompt: t("prompt.video_prompt"),
      image_prompt: (scene) => t("prompt.image_prompt", { scene }),
    });
    try {
      await navigator.clipboard.writeText(text);
      toast.success(t("prompt.copied"));
    } catch {
      toast.error(t("prompt.copy_failed"));
    }
  }

  const canScript = proposal.status === "aprobada" && !script;
  const canVariant = proposal.status !== "descartada";
  const canEdit = EDITABLE.has(proposal.status);
  const canEditScript =
    !!script && (proposal.status === "aprobada" || proposal.status === "enviada");
  const decisions = allowedDecisions(proposal.status);
  const button = (
    testId: string,
    label: string,
    Icon: typeof Check,
    onClick: () => void
  ) => (
    <button
      type="button"
      disabled={busy}
      onClick={onClick}
      className={BUTTON}
      data-testid={testId}
    >
      <Icon className="w-3.5 h-3.5" aria-hidden />
      {label}
    </button>
  );

  return (
    <>
      <div className="flex flex-wrap items-center gap-2 pt-1">
        {canScript &&
          button("write-script", t("write_script"), FileText, () => void ask("script"))}
        {canVariant &&
          button(
            "request-variant",
            t("request_variant"),
            Sparkles,
            () => void ask("variant")
          )}
        {canEdit &&
          button("edit-proposal", t("edit.open"), PenLine, () => setOpen("proposal"))}
        {canEditScript &&
          button("edit-script", t("edit.open_script"), PenLine, () => setOpen("script"))}
        {button("proposal-versions", t("versions.open"), History, () =>
          setOpen("versions")
        )}
        {button("copy-prompt", t("prompt.copy"), ClipboardCopy, () => void copyPrompt())}
      </div>
      {decisions.length > 0 && (
        <div className="flex flex-wrap items-center gap-2 pt-1">
          {discarding && (
            <input
              value={reason}
              onChange={(e) => setReason(e.target.value)}
              maxLength={500}
              placeholder={t("reason_placeholder")}
              aria-label={t("reason_placeholder")}
              className="h-9 flex-1 min-w-[12rem] rounded-xl border border-ojo-line bg-transparent px-3 text-sm text-ojo-cream"
              data-testid="decline-reason"
            />
          )}
          {decisions.map((d) => {
            const Icon = ICON[d];
            return (
              <button
                key={d}
                type="button"
                disabled={busy}
                onClick={() => decide(d)}
                className={BUTTON}
              >
                {busy ? (
                  <Loader2 className="w-3.5 h-3.5 animate-spin" />
                ) : (
                  <Icon className="w-3.5 h-3.5" />
                )}
                {t(`actions.${d}`)}
              </button>
            );
          })}
        </div>
      )}
      {canEdit && (
        <ProposalEditor
          key={`${proposal.id}-${proposal.version}`}
          proposal={proposal}
          dishes={dishes}
          open={open === "proposal"}
          onClose={() => setOpen(null)}
        />
      )}
      {canEditScript && script && (
        <ScriptEditor
          key={`${proposal.id}-${script.version}`}
          proposalId={proposal.id}
          script={script}
          open={open === "script"}
          onClose={() => setOpen(null)}
        />
      )}
      <ProposalVersions
        proposalId={proposal.id}
        title={proposal.title}
        dishes={dishes}
        open={open === "versions"}
        onClose={() => setOpen(null)}
      />
    </>
  );
}
