"use client";

import { useState } from "react";
import dynamic from "next/dynamic";
import { useLocale, useTranslations } from "next-intl";
import { invoiceMoment, URGENCY_TONE, type UninvoicedRow } from "@/lib/invoicing-pure";
import { cn, formatMoney } from "@/lib/utils";
import { BUTTON, GOLD } from "@/components/admin/branches/ui";

/** El cuadro se descarga al tocar «Emitir» o «Descartar» (presupuesto de JavaScript de H33). */
const UninvoicedDialog = dynamic(() => import("./UninvoicedDialog"));

/**
 * Las ventas cobradas sin comprobante (3.1, en Gerencia → Facturación desde
 * 3.2): siempre en rojo, con el mensaje real de la base (por ejemplo, el tope
 * de consumidor final o la configuración incompleta). No se reintentan solas;
 * quien puede enviar al SRI emite su comprobante o la descarta con motivo.
 */
export default function UninvoicedSales({
  sales,
  canSend,
}: {
  sales: UninvoicedRow[];
  canSend: boolean;
}) {
  const t = useTranslations("admin.invoicing.uninvoiced");
  const tu = useTranslations("admin.invoicing");
  const locale = useLocale();
  const [open, setOpen] = useState<{
    sale: UninvoicedRow;
    mode: "issue" | "dismiss";
  } | null>(null);
  return (
    <>
      <ul
        className="card-elevated rounded-3xl px-5 md:px-6 divide-y divide-ojo-line/60 text-sm"
        data-testid="uninvoiced-sales"
      >
        {sales.map((s) => (
          <li
            key={s.order_id}
            className="py-3 flex flex-wrap items-center gap-3"
            data-uninvoiced={s.order_id}
          >
            <span className="flex-1 min-w-0 text-ojo-cream/85">
              <span className={cn("font-medium", URGENCY_TONE[s.urgency.level])}>
                {t("label")}
              </span>
              <span className="sr-only"> ({tu(`urgency.${s.urgency.level}`)})</span> ·{" "}
              <span className="tabular-nums">{invoiceMoment(s.order_at, locale)}</span> ·{" "}
              {s.customer_name}
              {s.branch_name && ` · ${s.branch_name}`}
              <span className="block text-xs text-ojo-danger/90 break-words">
                {s.message}
              </span>
              {s.attempts > 1 && (
                <span className="block text-xs text-ojo-cream/65">
                  {t("attempts", { count: s.attempts })}
                </span>
              )}
            </span>
            <span className="tabular-nums text-ojo-cream">
              {formatMoney(s.total, locale)}
            </span>
            {canSend && (
              <>
                <button
                  type="button"
                  className={GOLD}
                  onClick={() => setOpen({ sale: s, mode: "issue" })}
                >
                  {t("issue")}
                </button>
                <button
                  type="button"
                  className={BUTTON}
                  onClick={() => setOpen({ sale: s, mode: "dismiss" })}
                >
                  {t("dismiss")}
                </button>
              </>
            )}
          </li>
        ))}
      </ul>
      {open && (
        <UninvoicedDialog
          sale={open.sale}
          mode={open.mode}
          onClose={() => setOpen(null)}
        />
      )}
    </>
  );
}
