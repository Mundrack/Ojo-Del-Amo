"use client";

import { useTranslations } from "next-intl";
import { ArrowLeftRight, Banknote, CreditCard, Globe, ShieldCheck } from "lucide-react";
import { cn } from "@/lib/utils";
import { allowedPayments, type FlowPayment } from "@/lib/order-flow-pure";
import { onSiteNoteKey } from "@/lib/payment-options-pure";
import type { OrderType, PaymentOptions as Options } from "@/lib/types";

type Icon = React.ComponentType<{ className?: string }>;

/** Etiqueta (`order.*`) e icono de cada forma de pago. */
const PAYMENTS: Record<
  FlowPayment,
  { labelKey: "pay_cash" | "pay_transfer" | "pay_card" | "pay_card_online"; Icon: Icon }
> = {
  efectivo: { labelKey: "pay_cash", Icon: Banknote },
  transferencia: { labelKey: "pay_transfer", Icon: ArrowLeftRight },
  tarjeta: { labelKey: "pay_card", Icon: CreditCard },
  tarjeta_en_linea: { labelKey: "pay_card_online", Icon: Globe },
};

/** Columnas de la grilla según cuántas formas se ofrecen (1, 2 o 3). */
const GRID_COLS: Record<number, string> = {
  1: "grid-cols-1",
  2: "grid-cols-2",
  3: "grid-cols-3",
  4: "grid-cols-2 sm:grid-cols-4",
};

function PayOpt({
  active,
  onClick,
  label,
  Icon,
}: {
  active: boolean;
  onClick: () => void;
  label: string;
  Icon: Icon;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-pressed={active}
      className={cn(
        "flex flex-col items-center justify-center gap-1 p-3 rounded-xl border text-xs text-center transition-all active:scale-95 min-h-[64px]",
        active
          ? "border-ojo-gold bg-ojo-gold/10 text-ojo-cream"
          : "border-ojo-line text-ojo-cream/70 hover:border-ojo-cream/40"
      )}
    >
      <Icon className={cn("w-5 h-5", active ? "text-ojo-gold" : "text-ojo-cream/70")} />
      {label}
    </button>
  );
}

/**
 * Forma de pago del carrito (1.7): solo las que la web ofrece para el tipo de
 * pedido y las opciones del dueño (`allowedPayments`), con el aviso de cómo
 * se paga la elegida. La regla de verdad vive en `create_order`.
 */
export default function PaymentOptions({
  orderType,
  payment,
  options,
  onChange,
}: {
  orderType: OrderType;
  payment: FlowPayment;
  options: Options;
  onChange: (payment: FlowPayment) => void;
}) {
  const t = useTranslations("order");
  const tc = useTranslations("checkout");
  const offered = allowedPayments(orderType, options);
  const noteKey = onSiteNoteKey(orderType, payment);
  return (
    <div>
      <p className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-2">
        {t("payment_method")}
      </p>
      <div className={cn("grid gap-2", GRID_COLS[offered.length])}>
        {offered.map((k) => (
          <PayOpt
            key={k}
            active={payment === k}
            onClick={() => onChange(k)}
            label={t(PAYMENTS[k].labelKey)}
            Icon={PAYMENTS[k].Icon}
          />
        ))}
      </div>
      {payment === "transferencia" && (
        <p className="mt-2 text-[11px] text-ojo-cream/70 flex items-start gap-1.5">
          <ShieldCheck className="w-3 h-3 text-ojo-ok mt-0.5 flex-none" />
          <span>
            {/* La reserva no se prepara al verificar el pago, sino para su hora. */}
            {t.rich(
              orderType === "reserva" ? "transfer_note_reservation" : "transfer_note",
              {
                strong: (chunks) => <strong className="text-ojo-gold">{chunks}</strong>,
              }
            )}
          </span>
        </p>
      )}
      {noteKey && (
        <p className="mt-2 text-[11px] text-ojo-cream/70" data-testid="payment-note">
          {tc(noteKey)}
        </p>
      )}
    </div>
  );
}
