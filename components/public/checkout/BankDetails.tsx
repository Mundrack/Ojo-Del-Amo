"use client";

import { useTranslations } from "next-intl";
import { Copy, Landmark } from "lucide-react";
import { toast } from "sonner";
import { cn } from "@/lib/utils";
import type { PaymentSettings } from "@/lib/types";

function BankRow({
  label,
  value,
  onCopy,
  highlight,
}: {
  label: string;
  value: string;
  onCopy: (v: string, l: string) => void;
  highlight?: boolean;
}) {
  return (
    <div className="flex items-center justify-between gap-2">
      <span className="text-xs text-ojo-cream/70">{label}</span>
      <div className="flex items-center gap-1.5 min-w-0">
        <span
          className={cn(
            "truncate tabular-nums",
            highlight ? "font-display text-base text-ojo-gold" : "text-sm text-ojo-cream"
          )}
        >
          {value}
        </span>
        <button
          type="button"
          onClick={() => onCopy(value, label)}
          className="p-1 rounded-md text-ojo-cream/70 hover:text-ojo-gold active:scale-95"
        >
          <Copy className="w-3.5 h-3.5" />
        </button>
      </div>
    </div>
  );
}

/**
 * Datos para transferir (tabla `payment_settings`, por RPC): nada bancario
 * en el código. `undefined` = cargando, `null` = sin configurar.
 */
export default function BankDetails({
  bank,
}: {
  bank: PaymentSettings | null | undefined;
}) {
  const t = useTranslations("checkout");
  async function copy(text: string, label: string) {
    try {
      await navigator.clipboard.writeText(text);
      toast.success(t("copied", { label }));
    } catch {
      toast.error(t("copy_failed"));
    }
  }
  return (
    <div className="rounded-2xl border border-ojo-gold/40 bg-ojo-gold/5 p-4 space-y-3">
      <div className="flex items-center gap-2">
        <div className="w-8 h-8 rounded-full bg-ojo-gold/15 border border-ojo-gold/40 grid place-items-center text-ojo-gold">
          <Landmark className="w-4 h-4" />
        </div>
        <div>
          <p className="text-[10px] tracking-[0.3em] uppercase text-ojo-gold">
            {t("transfer_kicker")}
          </p>
          <p className="font-display text-sm text-ojo-cream">
            {bank?.bank ?? t("bank_transfer")}
          </p>
        </div>
      </div>
      {bank === undefined && (
        <p className="text-xs text-ojo-cream/70">{t("bank_loading")}</p>
      )}
      {bank === null && <p className="text-xs text-ojo-cream/70">{t("bank_missing")}</p>}
      {bank && (
        <>
          <BankRow
            label={t("bank_account")}
            value={bank.account_number}
            onCopy={copy}
            highlight
          />
          <BankRow label={t("bank_type")} value={bank.account_type} onCopy={copy} />
          <BankRow label={t("bank_holder")} value={bank.holder_name} onCopy={copy} />
          {bank.holder_id && (
            <BankRow label={t("bank_holder_id")} value={bank.holder_id} onCopy={copy} />
          )}
          {bank.email && (
            <BankRow label={t("bank_email")} value={bank.email} onCopy={copy} />
          )}
        </>
      )}
    </div>
  );
}
