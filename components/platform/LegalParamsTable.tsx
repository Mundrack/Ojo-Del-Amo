"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { cn, formatDateKey } from "@/lib/utils";
import { decideLegalParam } from "@/lib/services/legal-params";
import {
  afterDecision,
  decisionPayload,
  type LegalParameter,
  type PendingDecision,
} from "@/lib/legal-params-pure";
import StrongAuthDialog from "@/components/admin/StrongAuthDialog";
import { useLegalValue } from "@/components/platform/use-legal-value";

const BUTTON =
  "rounded-full border px-3 py-1 text-xs disabled:opacity-50 border-ojo-line text-ojo-cream/80";

/**
 * El catálogo de parámetros legales con su valor vigente hoy, los borradores
 * por decidir y la historia (G07). Aprobar un borrador cierra la versión
 * anterior y avisa a cada negocio; un cambio de más del 20 % pide confirmar.
 * Desde 2.5 aprobar o rechazar pide la contraseña y el código de la app
 * (`StrongAuthDialog`): lo exige la base. Rechazar pide el motivo en el mismo
 * cuadro (arranca con la nota de la fila); aprobar usa la nota o, sin ella,
 * la base legal del borrador. Si la base pide confirmar un cambio grande, el
 * mismo cuadro pasa a «confirmar» y el siguiente envío va confirmado.
 */
export default function LegalParamsTable({
  parameters,
}: {
  parameters: LegalParameter[];
}) {
  const t = useTranslations("admin.platform");
  const locale = useLocale();
  const legalValue = useLegalValue();
  const router = useRouter();
  const [open, setOpen] = useState<string | null>(null);
  const [confirm, setConfirm] = useState<string | null>(null);
  const [note, setNote] = useState("");
  const [pending, setPending] = useState<PendingDecision | null>(null);
  const busy = pending !== null;

  function decide(id: string, approve: boolean, confirmBig = false) {
    setPending({ id, approve, confirmBig });
  }

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="legal-params"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("params_title")}</h2>
      <ul className="divide-y divide-ojo-line/60 text-sm">
        {parameters.map((p) => {
          const current = p.versions.filter((v) => v.current);
          const drafts = p.versions.filter((v) => v.status === "draft");
          return (
            <li key={p.key} className="py-3 space-y-2" data-param={p.key}>
              <button
                type="button"
                onClick={() => setOpen(open === p.key ? null : p.key)}
                className="flex w-full flex-wrap items-baseline gap-3 text-left"
                aria-expanded={open === p.key}
              >
                <span className="flex-1 min-w-0 text-ojo-cream/90">
                  {p.label}
                  <span className="block text-xs text-ojo-cream/65 font-mono">
                    {p.key}
                  </span>
                </span>
                <span className="text-xs tabular-nums text-ojo-cream/80">
                  {current.length === 0
                    ? t("no_current")
                    : current
                        .map(
                          (v) =>
                            `${v.scope === "EC" ? "" : `${v.scope}: `}${legalValue(
                              p.value_kind,
                              v.value,
                              p.unit
                            )}${v.provisional ? ` (${t("provisional")})` : ""}`
                        )
                        .join(" · ")}
                </span>
                {drafts.length > 0 && (
                  <span className="rounded-full bg-ojo-gold/15 px-2 py-0.5 text-xs text-ojo-gold">
                    {t("drafts", { n: drafts.length })}
                  </span>
                )}
              </button>
              {open === p.key && (
                <ul className="space-y-2 pl-3 text-xs text-ojo-cream/70">
                  {p.versions.map((v) => (
                    <li key={v.id} className="space-y-1" data-version={v.status}>
                      <p className={cn(v.status === "draft" && "text-ojo-gold")}>
                        {t(`status.${v.status}`)} · {v.scope} ·{" "}
                        {legalValue(p.value_kind, v.value, p.unit)} ·{" "}
                        {formatDateKey(v.applies_from, locale)} →{" "}
                        {v.applies_to
                          ? formatDateKey(v.applies_to, locale)
                          : t("open_ended")}
                        {v.provisional && ` · ${t("provisional")}`}
                      </p>
                      <p className="text-ojo-cream/65">
                        {v.legal_basis}
                        {v.source_url && (
                          <>
                            {" · "}
                            <a
                              href={v.source_url}
                              target="_blank"
                              rel="noopener noreferrer"
                              className="text-ojo-gold hover:underline"
                            >
                              {t("source")}
                            </a>
                          </>
                        )}
                      </p>
                      {v.status === "draft" && (
                        <div className="flex flex-wrap items-center gap-2">
                          <input
                            value={note}
                            onChange={(e) => setNote(e.target.value)}
                            placeholder={t("decision_note")}
                            aria-label={t("decision_note")}
                            className="h-8 min-w-0 flex-1 rounded-xl border border-ojo-line bg-transparent px-3 text-xs text-ojo-cream"
                          />
                          <button
                            type="button"
                            disabled={busy}
                            onClick={() => decide(v.id, true, confirm === v.id)}
                            className={cn(BUTTON, "border-ojo-gold/50 text-ojo-gold")}
                          >
                            {t(confirm === v.id ? "approve_confirm" : "approve")}
                          </button>
                          <button
                            type="button"
                            disabled={busy}
                            onClick={() => decide(v.id, false)}
                            className={BUTTON}
                          >
                            {t("reject")}
                          </button>
                        </div>
                      )}
                    </li>
                  ))}
                </ul>
              )}
            </li>
          );
        })}
      </ul>
      {pending && (
        <StrongAuthDialog
          open
          onClose={() => setPending(null)}
          title={t(pending.approve ? "strong_approve_title" : "strong_reject_title")}
          summary={
            pending.approve && note.trim()
              ? t("strong_note", { note: note.trim() })
              : undefined
          }
          confirmLabel={t(
            !pending.approve
              ? "reject"
              : pending.confirmBig
                ? "approve_confirm"
                : "approve"
          )}
          askReason={!pending.approve}
          initialReason={note.trim()}
          danger={!pending.approve}
          run={async ({ reason, credentials }) => {
            const outcome = await decideLegalParam(
              decisionPayload(pending, note, reason),
              credentials
            );
            // Un cambio de más del 20 % vuelve con su mensaje: el cuadro sigue
            // abierto y el próximo envío va confirmado (y la fila lo dice).
            const result = "response" in outcome ? outcome.response.result : null;
            const next = afterDecision(pending, result);
            if (next !== pending) {
              setPending(next);
              setConfirm(pending.id);
            }
            return outcome;
          }}
          onDone={() => {
            toast.success(t(pending.approve ? "approved" : "rejected"));
            setConfirm(null);
            router.refresh();
          }}
        />
      )}
    </section>
  );
}
