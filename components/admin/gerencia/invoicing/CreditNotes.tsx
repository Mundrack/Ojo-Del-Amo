"use client";

import { useLocale, useTranslations } from "next-intl";
import { dismissCreditNoteRequest } from "@/lib/services/sri";
import { CREDIT_NOTE_REASONS } from "@/lib/sri-pure";
import {
  invoiceMoment,
  sriAnswer,
  URGENCY_TONE,
  type CreditNoteRequestRow,
} from "@/lib/invoicing-pure";
import { cn, formatDateKey, formatMoney } from "@/lib/utils";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { GOLD } from "@/components/admin/branches/ui";
import CreditNoteForm from "./CreditNoteForm";
import InvoiceAttempts from "./InvoiceAttempts";
import InvoiceSriAnswer from "./InvoiceSriAnswer";

/**
 * Las notas de crédito por revisar (H27; desde 3.2, en Gerencia →
 * Facturación): cuando un pedido facturado se cancela o se reembolsa, o
 * (P6b) se le quita un plato, la base deja una solicitud. Quien puede enviar
 * al SRI revisa el motivo y la emite (por solicitud: un plato quitado
 * acredita solo lo suyo), o la descarta. Si la factura fue a consumidor
 * final, la solicitud llega bloqueada con la explicación (docs/22 §2.4) y
 * «Entendido», un botón a la vista, solo la quita de la lista. Desde el
 * 28-oct cada una dice cuándo pasó, cuándo se emitió la factura, qué
 * respondió el SRI y sus intentos. Ámbar al llegar y rojo al día.
 */
export default function CreditNotes({
  requests,
  canSend,
}: {
  requests: CreditNoteRequestRow[];
  canSend: boolean;
}) {
  const t = useTranslations("admin.config.invoicing");
  const tu = useTranslations("admin.invoicing");
  const locale = useLocale();
  const { busy, run } = useRpcRunner();
  const dismiss = (id: string) =>
    void run(dismissCreditNoteRequest(id), t("credit_dismissed"));
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="credit-note-requests"
    >
      <p className="text-xs text-ojo-cream/70">{t("credit_hint")}</p>
      <ul className="divide-y divide-ojo-line/60 text-sm">
        {requests.map((r) => (
          <li
            key={r.id}
            className="py-3 space-y-2"
            data-credit-request={r.invoice.number}
          >
            <p className="flex flex-wrap items-center gap-x-3 text-ojo-cream/85 tabular-nums">
              <span className="flex-1 min-w-0">
                <span className={cn("font-medium", URGENCY_TONE[r.urgency.level])}>
                  {t("credit_invoice", { number: r.invoice.number })}
                </span>
                <span className="sr-only"> ({tu(`urgency.${r.urgency.level}`)})</span> ·{" "}
                {r.invoice.buyer_name} · {t(`credit_cause_${r.cause}`)}
              </span>
              {/* P6b: un plato quitado acredita solo su monto. */}
              <span>{formatMoney(r.amount ?? r.invoice.total, locale)}</span>
            </p>
            {/* D100: la de una forma de pago corregida dice qué factura la reemplaza. */}
            {(r.cause === "item_removed" ||
              (r.cause === "payment_fix" && r.status !== "bloqueada")) &&
              r.note && <p className="text-xs text-ojo-cream/70">{r.note}</p>}
            <RequestDates request={r} />
            <InvoiceAttempts attempts={r.invoice.attempts} />
            {r.status === "bloqueada" ? (
              <p className="text-xs text-ojo-ember/90">{r.note}</p>
            ) : r.invoice.status !== "autorizada" ? (
              <p className="text-xs text-ojo-cream/70">{t("credit_needs_authorized")}</p>
            ) : (
              canSend && (
                <CreditNoteForm
                  requestId={r.id}
                  defaultReason={CREDIT_NOTE_REASONS[r.cause]}
                />
              )
            )}
            {canSend && r.status === "bloqueada" && (
              <div className="flex flex-wrap items-center gap-3">
                <p className="flex-1 min-w-0 text-xs text-ojo-cream/70">
                  {tu("request.blocked_hint")}
                </p>
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => dismiss(r.id)}
                  className={GOLD}
                  data-testid="credit-request-understood"
                >
                  {t("credit_understood")}
                </button>
              </div>
            )}
            {canSend && r.status !== "bloqueada" && (
              <button
                type="button"
                disabled={busy}
                onClick={() => dismiss(r.id)}
                className="text-xs text-ojo-cream/65 hover:text-ojo-ember disabled:opacity-50"
              >
                {t("credit_dismiss")}
              </button>
            )}
          </li>
        ))}
      </ul>
    </section>
  );
}

/**
 * La línea de las fechas de una solicitud (28-oct): cuándo se canceló o se
 * reembolsó el pedido, o se quitó el plato (`created_at`: la base crea la
 * solicitud en ese momento), cuándo se emitió la factura y qué respondió el
 * SRI: la autorización o, si no está autorizada, el estado de la factura y,
 * devuelta o no autorizada, la primera vez que la rechazó (`sriAnswer`).
 */
function RequestDates({ request: r }: { request: CreditNoteRequestRow }) {
  const t = useTranslations("admin.config.invoicing");
  const tu = useTranslations("admin.invoicing");
  const locale = useLocale();
  const answer = sriAnswer(r.invoice);
  const status = r.invoice.status;
  return (
    <p
      className="text-xs text-ojo-cream/65 tabular-nums"
      data-testid="credit-request-dates"
    >
      {tu(`request.when.${r.cause}`, { time: invoiceMoment(r.created_at, locale) })}
      {r.invoice.issue_date &&
        ` · ${tu("request.issued", { date: formatDateKey(r.invoice.issue_date, locale) })}`}
      {" · "}
      {answer.kind === "authorized" ? (
        <InvoiceSriAnswer answer={answer} />
      ) : (
        <>
          {tu("sri.status", {
            status: t.has(`statuses.${status}`) ? t(`statuses.${status}`) : status,
          })}
          {answer.kind === "rejected" && (
            <>
              {" · "}
              <InvoiceSriAnswer answer={answer} />
            </>
          )}
        </>
      )}
    </p>
  );
}
