"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import {
  FileCode,
  FileText,
  Loader2,
  Mail,
  ReceiptText,
  Send,
  Trash2,
} from "lucide-react";
import { toast } from "sonner";
import { cn, formatDateKey, formatMoney, formatTime } from "@/lib/utils";
import { deleteTestInvoice, sendInvoice } from "@/lib/services/sri";
import { invoiceFileUrl } from "@/lib/services/invoice-files";
import { firstSriMessage, SENDABLE_STATUSES } from "@/lib/sri-pure";
import {
  invoiceMoment,
  sriAnswer,
  URGENCY_TONE,
  type InvoiceRow,
} from "@/lib/invoicing-pure";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import CreditNoteForm from "./CreditNoteForm";
import InvoiceAttempts from "./InvoiceAttempts";
import InvoiceSriAnswer from "./InvoiceSriAnswer";
import ReissueInvoiceButton from "./ReissueInvoiceButton";

const ICON = "p-1.5 text-ojo-cream/70 hover:text-ojo-gold disabled:opacity-50";

/**
 * Las facturas y notas de crédito de un grupo de Gerencia → Facturación
 * (3.2; antes, las últimas 20 en Configuración): el estado con el color de
 * su urgencia, cuándo lo autorizó el SRI y con qué número (28-oct), la
 * primera vez que lo rechazó y el plazo para corregirlo, el último mensaje
 * del SRI y sus intentos. El texto tiene un ancho mínimo: en un teléfono, el
 * total y los botones bajan a otro renglón en vez de apretarlo. Quien puede
 * enviar (el dueño o invoices.send) ve «Enviar» o «Reintentar», «Reenviar»
 * el correo y la nota de crédito; el XML y el RIDE los abre quien ve la
 * lista. La base vuelve a decidir todo.
 */
export default function InvoicesTable({
  invoices,
  canSend,
  canDeleteTests,
  canCreditDirectly,
}: {
  invoices: InvoiceRow[];
  canSend: boolean;
  /** Borrar las del ambiente de pruebas: solo el dueño (delete_test_invoice). */
  canDeleteTests: boolean;
  /** Una nota de crédito sin solicitud: solo el dueño (F-168, D-g). */
  canCreditDirectly: boolean;
}) {
  const t = useTranslations("admin.config.invoicing");
  const tu = useTranslations("admin.invoicing");
  const locale = useLocale();
  const router = useRouter();
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const [working, setWorking] = useState<string | null>(null);
  const [crediting, setCrediting] = useState<string | null>(null);

  async function send(id: string, action: "send" | "resend") {
    setWorking(id);
    const r = await sendInvoice(id, action);
    setWorking(null);
    if (!r.ok) {
      return toast.error(
        r.message ?? t(r.error === "not_deployed" ? "send_not_deployed" : "send_failed")
      );
    }
    const status = r.result?.status ?? "";
    const note = r.result?.message ? ` · ${r.result.message}` : "";
    if (action === "resend") toast.message(`${t("resent")}${note}`);
    else if (status === "autorizada") toast.success(`${t("sent_authorized")}${note}`);
    else toast.message(`${t(`statuses.${status}`)}${note}`);
    router.refresh();
  }

  async function open(path: string) {
    const url = await invoiceFileUrl(path);
    if (url) window.open(url, "_blank", "noopener");
    else toast.error(t("xml_failed"));
  }

  async function remove(i: InvoiceRow) {
    const ok = await ask({
      message: t("confirm_delete_invoice", { number: i.number }),
      danger: true,
    });
    if (ok) await run(deleteTestInvoice(i.id), t("invoice_deleted"));
  }

  return (
    <ul
      className="card-elevated rounded-3xl px-5 md:px-6 divide-y divide-ojo-line/60 text-sm"
      data-testid="sri-invoices"
    >
      {invoices.map((i) => {
        const message = firstSriMessage(i.sri_messages);
        const answer = sriAnswer(i);
        return (
          <li
            key={i.id}
            className="py-3 flex flex-wrap items-center gap-3"
            data-invoice={i.number}
          >
            <span className="flex-1 min-w-[12rem] text-ojo-cream/85 tabular-nums">
              {i.doc_type === "04" && `${t("credit_label")} `}
              {i.number} · {formatDateKey(i.issue_date, locale)} · {i.buyer_name}
              {i.modified_number &&
                ` · ${t("credit_modifies", { number: i.modified_number })}`}
              <span className="block text-xs text-ojo-cream/65">
                <span
                  className={cn("font-medium", URGENCY_TONE[i.urgency.level])}
                  data-testid="invoice-status"
                  data-urgency={i.urgency.level}
                >
                  {t(`statuses.${i.status}`)}
                </span>
                <span className="sr-only"> ({tu(`urgency.${i.urgency.level}`)})</span>
                {" · "}
                {t(i.environment === 1 ? "env_test" : "env_prod")}
                {i.next_attempt_at &&
                  ` · ${t("next_attempt", { time: formatTime(i.next_attempt_at, locale) })}`}
                {i.emailed_at &&
                  ` · ${t("emailed", { time: formatTime(i.emailed_at, locale) })}`}
                {!i.emailed_at && i.email_note && ` · ${i.email_note}`}
              </span>
              {answer.kind === "authorized" && (
                <span
                  className="block text-xs text-ojo-cream/65"
                  data-testid="invoice-authorization"
                >
                  <InvoiceSriAnswer answer={answer} />
                </span>
              )}
              {i.urgency.deadline_at && (
                <span
                  className={cn("block text-xs", URGENCY_TONE[i.urgency.level])}
                  data-testid="invoice-deadline"
                >
                  {answer.kind === "rejected" && (
                    <>
                      <InvoiceSriAnswer answer={answer} />
                      {" · "}
                    </>
                  )}
                  {tu("deadline", { time: invoiceMoment(i.urgency.deadline_at, locale) })}
                </span>
              )}
              {message && (
                <span className="block text-xs text-ojo-ember/80 break-words">
                  {message}
                </span>
              )}
            </span>
            <span className="tabular-nums text-ojo-cream">
              {formatMoney(i.total, locale)}
            </span>
            {canSend && SENDABLE_STATUSES.includes(i.status) && (
              <button
                type="button"
                disabled={working !== null}
                onClick={() => void send(i.id, "send")}
                className="inline-flex items-center gap-1.5 rounded-full border border-ojo-gold/50 px-3 py-1.5 text-xs text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-50"
              >
                {working === i.id ? (
                  <Loader2 className="w-3.5 h-3.5 animate-spin" aria-hidden />
                ) : (
                  <Send className="w-3.5 h-3.5" aria-hidden />
                )}
                {t(i.status === "pendiente" ? "send" : "retry")}
              </button>
            )}
            {canSend &&
              i.doc_type === "01" &&
              i.environment === 2 &&
              (i.status === "devuelta" || i.status === "no_autorizada") && (
                <ReissueInvoiceButton invoiceId={i.id} number={i.number} />
              )}
            {canSend && i.status === "autorizada" && (
              <button
                type="button"
                disabled={working !== null}
                onClick={() => void send(i.id, "resend")}
                className={ICON}
                aria-label={t("resend", { number: i.number })}
              >
                <Mail className="w-4 h-4" aria-hidden />
              </button>
            )}
            {canCreditDirectly &&
              i.doc_type === "01" &&
              i.status === "autorizada" &&
              !i.has_credit_note &&
              i.buyer_id_type !== "07" && (
                <button
                  type="button"
                  onClick={() => setCrediting(crediting === i.id ? null : i.id)}
                  className={ICON}
                  aria-label={t("credit_action", { number: i.number })}
                  aria-expanded={crediting === i.id}
                >
                  <ReceiptText className="w-4 h-4" aria-hidden />
                </button>
              )}
            {i.ride_path && (
              <button
                type="button"
                onClick={() => void open(i.ride_path ?? "")}
                className={ICON}
                aria-label={t("open_ride", { number: i.number })}
              >
                <FileText className="w-4 h-4" aria-hidden />
              </button>
            )}
            {i.xml_path && (
              <button
                type="button"
                onClick={() => void open(i.xml_path ?? "")}
                className={ICON}
                aria-label={t("open_xml", { number: i.number })}
              >
                <FileCode className="w-4 h-4" aria-hidden />
              </button>
            )}
            {canDeleteTests && i.environment === 1 && (
              <button
                type="button"
                disabled={busy}
                onClick={() => void remove(i)}
                className="p-1.5 text-ojo-cream/65 hover:text-ojo-ember"
                aria-label={t("delete_invoice", { number: i.number })}
              >
                <Trash2 className="w-4 h-4" aria-hidden />
              </button>
            )}
            <InvoiceAttempts attempts={i.attempts} />
            {crediting === i.id && (
              <CreditNoteForm invoiceId={i.id} onDone={() => setCrediting(null)} />
            )}
          </li>
        );
      })}
    </ul>
  );
}
