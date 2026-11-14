"use client";

import { useId, useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, Minus, Plus } from "lucide-react";
import { toast } from "sonner";
import Dialog from "@/components/ui/Dialog";
import { BUTTON, PRIMARY } from "@/components/admin/branches/ui";
import type { ReservationAccount, ReservationLine } from "@/lib/admin-reservations-pure";
import { moveReservationItem } from "@/lib/services/reservation-panel";
import { failureMessage } from "@/lib/services/settings";
import { cn } from "@/lib/utils";

/**
 * «Pasar a otra cuenta» (dividir la cuenta al llegar, 22-oct): a qué cuenta y
 * cuántas porciones. Lo que el anticipo ya pagó del plato va con él; la base
 * (`move_reservation_item`) revisa la etapa de cocina y que ninguna cuenta se
 * quede sin platos, y su mensaje se muestra tal cual.
 */
export default function MoveItemDialog({
  line,
  targets,
  max,
  onClose,
}: {
  line: ReservationLine;
  /** Las cuentas que pueden recibirlo (`moveTargets`). */
  targets: ReservationAccount[];
  /** Cuántas porciones se pueden pasar (`movableQuantity`). */
  max: number;
  onClose: () => void;
}) {
  const t = useTranslations("admin.orders.reservations.move");
  const router = useRouter();
  const titleId = useId();
  const [to, setTo] = useState(targets[0]?.id ?? "");
  const [quantity, setQuantity] = useState(1);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const target = targets.find((a) => a.id === to) ?? null;

  async function submit() {
    if (!target) return;
    setError(null);
    setBusy(true);
    const failure = failureMessage(
      await moveReservationItem({ itemId: line.id, accountId: target.id, quantity })
    );
    setBusy(false);
    if (failure) return setError(failure);
    toast.success(t("done", { dish: line.name, name: target.name }));
    router.refresh();
    onClose();
  }

  const round =
    "grid h-11 w-11 place-items-center rounded-xl border border-ojo-line text-ojo-cream active:scale-95 disabled:opacity-40";
  return (
    <Dialog
      open
      onClose={onClose}
      labelledBy={titleId}
      panelClassName="w-full md:max-w-lg bg-ojo-charcoal border-t md:border border-ojo-line rounded-t-3xl md:rounded-3xl flex flex-col overflow-hidden max-h-[92vh]"
    >
      <div className="flex-none border-b border-ojo-line p-5 md:p-6">
        <h2
          id={titleId}
          className="font-display text-xl text-ojo-cream [overflow-wrap:anywhere]"
        >
          {t("title", { name: line.name })}
        </h2>
        <p className="mt-1 text-sm text-ojo-cream/70">{t("summary")}</p>
      </div>
      <div
        className="min-h-0 flex-1 space-y-5 overflow-y-auto overscroll-contain p-5 md:p-6"
        data-testid="reservation-move-form"
      >
        {targets.length === 0 ? (
          <p className="text-sm text-ojo-cream/70">{t("none")}</p>
        ) : (
          <fieldset>
            <legend className="mb-2 text-sm text-ojo-cream/80">{t("to")}</legend>
            <div className="grid gap-2 sm:grid-cols-2">
              {targets.map((a) => (
                <button
                  key={a.id}
                  type="button"
                  onClick={() => setTo(a.id)}
                  aria-pressed={to === a.id}
                  className={cn(
                    "min-h-11 rounded-2xl border px-3 py-2 text-left text-sm transition active:scale-95 [overflow-wrap:anywhere]",
                    to === a.id
                      ? "border-ojo-gold bg-ojo-gold/10 text-ojo-cream"
                      : "border-ojo-line text-ojo-cream/85 hover:border-ojo-gold/60"
                  )}
                  data-testid="reservation-move-target"
                >
                  {a.name}
                </button>
              ))}
            </div>
          </fieldset>
        )}
        {max > 1 && targets.length > 0 && (
          <div>
            <p className="mb-2 text-sm text-ojo-cream/80">{t("quantity", { max })}</p>
            <div className="flex items-center gap-2">
              <button
                type="button"
                onClick={() => setQuantity((q) => Math.max(1, q - 1))}
                disabled={quantity <= 1}
                aria-label={t("fewer")}
                className={round}
              >
                <Minus className="h-4 w-4" aria-hidden />
              </button>
              <span
                className="w-8 text-center tabular-nums text-ojo-cream"
                data-testid="reservation-move-quantity"
              >
                {quantity}
              </span>
              <button
                type="button"
                onClick={() => setQuantity((q) => Math.min(max, q + 1))}
                disabled={quantity >= max}
                aria-label={t("more")}
                className={round}
              >
                <Plus className="h-4 w-4" aria-hidden />
              </button>
            </div>
          </div>
        )}
        {error && (
          <p
            role="alert"
            className="text-sm text-ojo-danger"
            data-testid="reservation-move-error"
          >
            {error}
          </p>
        )}
      </div>
      <div className="flex flex-none flex-wrap justify-end gap-2 border-t border-ojo-line p-5">
        <button type="button" onClick={onClose} className={BUTTON}>
          {t("close")}
        </button>
        <button
          type="button"
          onClick={() => void submit()}
          disabled={busy || !target}
          className={PRIMARY}
          data-testid="reservation-move-submit"
        >
          {busy && <Loader2 className="h-4 w-4 animate-spin" aria-hidden />}
          {t("submit", { count: quantity })}
        </button>
      </div>
    </Dialog>
  );
}
