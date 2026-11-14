"use client";

import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { decideDetection, openLegalEvidence } from "@/lib/services/legal-params";
import { failureMessage } from "@/lib/services/settings";
import { keysWithoutDraft, type LegalDetection } from "@/lib/legal-params-pure";
import { formatNumber, toEcuadorDateKey } from "@/lib/utils";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";

const SEVERITY_STYLE: Record<LegalDetection["severity"], string> = {
  critical: "border-ojo-ember text-ojo-ember",
  high: "border-ojo-gold text-ojo-gold",
  medium: "border-ojo-line text-ojo-cream/80",
  info: "border-ojo-line text-ojo-cream/70",
};
const NOTE_MIN = 3;
const NOTE_MAX = 500;

/** Hasta cuatro decimales en un valor legal (como antes de D109). */
const VALUE_DECIMALS = 4;

/** Un valor para leer (números con su formato, lo demás corto). */
function show(v: unknown, locale: string): string {
  if (v === null || v === undefined) return "—";
  if (typeof v === "number") return formatNumber(v, locale, VALUE_DECIMALS);
  return JSON.stringify(v).slice(0, 120);
}

/**
 * Una detección del vigilante (G08): qué se encontró, el valor actual y el
 * que sugiere la regla (no vinculante), el extracto con su página, la
 * validación, los borradores que salieron de ella y las acciones. Cada
 * decisión dice de qué estado parte (otra pestaña no la pisa). «Pasar a
 * borrador» llena el formulario de G07 menos el valor, que se teclea.
 */
export default function LegalWatchItem({
  d,
  onDraft,
  onDecided,
}: {
  d: LegalDetection;
  onDraft: (d: LegalDetection) => void;
  onDecided: () => void;
}) {
  const t = useTranslations("admin.platform.watch");
  const locale = useLocale();
  const { busy, run } = useRpcRunner();
  const [note, setNote] = useState("");
  const open = d.status === "new" || d.status === "triaged";
  const missing = keysWithoutDraft(d);

  async function decide(action: "triage" | "dismiss" | "reopen", ok: string) {
    const done = await run(
      decideDetection({ id: d.id, action, note, expected_status: d.status }),
      ok
    );
    if (done) onDecided();
  }

  /** La ventana se abre en el mismo clic (si no, el navegador la bloquea). */
  async function openCopy() {
    const win = window.open("about:blank", "_blank");
    const r = await openLegalEvidence(d.id);
    const failure = failureMessage(r);
    if (failure || !r.url) {
      win?.close();
      toast.error(failure ?? t("copy_failed"));
      return;
    }
    if (!win) {
      toast.error(t("popup_blocked"));
      return;
    }
    win.opener = null;
    win.location.href = r.url;
  }

  return (
    <li
      className="rounded-2xl border border-ojo-line/60 p-4 space-y-2"
      data-testid="watch-item"
    >
      <div className="flex flex-wrap items-center gap-2 text-xs">
        <span className={`rounded-full border px-2 py-0.5 ${SEVERITY_STYLE[d.severity]}`}>
          {t(`severity.${d.severity}`)}
        </span>
        <span className="text-ojo-cream/70">{t(`kind.${d.kind}`)}</span>
        <span className="text-ojo-cream/70">· {t(`status.${d.status}`)}</span>
        {d.norm_number && <span className="text-ojo-cream">· {d.norm_number}</span>}
        <span className="text-ojo-cream/70">
          · {t("seen", { first: toEcuadorDateKey(d.first_seen_at), n: d.seen_count })}
        </span>
        {open && d.alerted_at && !d.issue_url && (
          <span className="text-ojo-ember">· {t("alerted_without_issue")}</span>
        )}
      </div>
      <p className="text-sm text-ojo-cream">{d.title}</p>
      <dl className="grid gap-x-4 gap-y-1 text-xs sm:grid-cols-2">
        <div>
          <dt className="inline text-ojo-cream/70">{t("keys")}: </dt>
          <dd className="inline text-ojo-cream">
            {d.suspected_keys.join(", ") || "—"} ({d.scope})
          </dd>
        </div>
        <div>
          <dt className="inline text-ojo-cream/70">
            {t("current")}
            {d.suggested_key ? ` (${d.suggested_key})` : ""}:{" "}
          </dt>
          <dd className="inline text-ojo-cream">{show(d.current_value, locale)}</dd>
        </div>
        <div>
          <dt className="inline text-ojo-cream/70">{t("suggested")}: </dt>
          <dd className="inline text-ojo-cream">
            {show(d.suggested_value, locale)}
            {d.suggested_applies_from &&
              ` · ${t("applies", { date: d.suggested_applies_from })}`}
          </dd>
        </div>
        <div>
          <dt className="inline text-ojo-cream/70">{t("sources")}: </dt>
          <dd className="inline text-ojo-cream">{d.sources.join(", ") || "—"}</dd>
        </div>
      </dl>
      {d.validation && (
        <p
          className={`text-xs ${d.validation.ok ? "text-ojo-cream/70" : "text-ojo-ember"}`}
        >
          {t(d.validation.ok ? "validation_ok" : "validation_mismatch", {
            expected: show(d.validation.expected, locale),
            published: show(d.validation.published, locale),
          })}
        </p>
      )}
      {d.versions.length > 0 && (
        <ul className="text-xs text-ojo-cream/70" data-testid="watch-versions">
          {d.versions.map((v) => (
            <li key={v.id}>
              {t("version_line", { key: v.key, scope: v.scope })}:{" "}
              {t(`version_status.${v.status}`)}
            </li>
          ))}
          {open && missing.length > 0 && missing.length < d.suspected_keys.length && (
            <li className="text-ojo-gold">
              {t("keys_missing", { keys: missing.join(", ") })}
            </li>
          )}
        </ul>
      )}
      {d.evidence_excerpt && (
        <blockquote className="border-l-2 border-ojo-line pl-3 text-xs text-ojo-cream/70">
          {d.evidence_excerpt}
          {d.evidence_page && (
            <span className="block mt-1">{t("page", { n: d.evidence_page })}</span>
          )}
        </blockquote>
      )}
      <div className="flex flex-wrap items-center gap-2 text-xs">
        {d.evidence_url && (
          <a
            href={d.evidence_url}
            target="_blank"
            rel="noopener noreferrer"
            className="text-ojo-gold underline"
          >
            {t("official_link")}
          </a>
        )}
        {d.has_copy && (
          <button
            type="button"
            onClick={() => void openCopy()}
            className="text-ojo-gold underline"
          >
            {t("open_copy")}
          </button>
        )}
        {d.issue_url && (
          <a
            href={d.issue_url}
            target="_blank"
            rel="noopener noreferrer"
            className="text-ojo-gold underline"
          >
            {t("issue_link")}
          </a>
        )}
      </div>
      {open && (
        <div className="flex flex-wrap items-end gap-2">
          {d.kind === "formula_change" ? (
            <p className="text-xs text-ojo-ember">{t("formula_hint")}</p>
          ) : (
            missing.length > 0 && (
              <button
                type="button"
                onClick={() => onDraft(d)}
                className="h-8 px-3 rounded-full border border-ojo-gold/50 text-xs text-ojo-gold"
              >
                {t("to_draft")}
              </button>
            )
          )}
          {d.status === "new" && (
            <button
              type="button"
              disabled={busy}
              onClick={() => void decide("triage", t("triaged"))}
              className="h-8 px-3 rounded-full border border-ojo-line text-xs text-ojo-cream/80 disabled:opacity-50"
            >
              {t("triage")}
            </button>
          )}
          <label className="text-xs text-ojo-cream/70">
            {t("dismiss_note")}
            <input
              value={note}
              onChange={(e) => setNote(e.target.value)}
              minLength={NOTE_MIN}
              maxLength={NOTE_MAX}
              className="block h-8 px-2 bg-transparent border border-ojo-line rounded-lg text-ojo-cream"
            />
          </label>
          <button
            type="button"
            disabled={busy}
            onClick={() => void decide("dismiss", t("dismissed"))}
            className="h-8 px-3 rounded-full border border-ojo-line text-xs text-ojo-cream/80 disabled:opacity-50"
          >
            {t("dismiss")}
          </button>
        </div>
      )}
      {d.status === "dismissed" && (
        <div className="flex flex-wrap items-center gap-2 text-xs text-ojo-cream/70">
          <span>{d.decision_note}</span>
          <button
            type="button"
            disabled={busy}
            onClick={() => void decide("reopen", t("reopened"))}
            className="h-8 px-3 rounded-full border border-ojo-line disabled:opacity-50"
          >
            {t("reopen")}
          </button>
        </div>
      )}
    </li>
  );
}
