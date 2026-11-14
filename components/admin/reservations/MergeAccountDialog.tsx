"use client";

import { useId, useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { Loader2 } from "lucide-react";
import Dialog from "@/components/ui/Dialog";
import { BUTTON, GOLD } from "@/components/admin/branches/ui";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import type { ReservationAccount } from "@/lib/admin-reservations-pure";
import { mergeReservationAccounts } from "@/lib/services/reservation-panel";
import { failureMessage } from "@/lib/services/settings";

/**
 * «Juntar con…» (B6.7): todos los platos de la cuenta pasan a la elegida, con
 * lo que pagó el anticipo y lo que ya descontó la cocina; la cuenta queda
 * cancelada (`merge_reservation_accounts`). La base lo vuelve a revisar todo
 * y su `message` se muestra tal cual.
 */
export default function MergeAccountDialog({
  account,
  targets,
  onClose,
}: {
  account: ReservationAccount;
  targets: ReservationAccount[];
  onClose: () => void;
}) {
  const t = useTranslations("admin.orders.reservations");
  const ta = useTranslations("admin.orders");
  const titleId = useId();
  const router = useRouter();
  const [target, setTarget] = useState(targets.length === 1 ? targets[0].id : "");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function submit(ev: React.FormEvent) {
    ev.preventDefault();
    if (!target) return setError(t("merge.missing"));
    setError(null);
    setBusy(true);
    const res = await mergeReservationAccounts(account.id, target);
    setBusy(false);
    const failure = failureMessage(res);
    if (failure) return setError(failure);
    toast.success(t("merge.done"));
    onClose();
    router.refresh();
  }

  return (
    <Dialog
      open
      onClose={onClose}
      labelledBy={titleId}
      variant="dialog"
      panelClassName="w-full max-w-md max-h-[90vh] overflow-y-auto bg-ojo-charcoal border border-ojo-line rounded-3xl p-5 md:p-6"
    >
      <h2 id={titleId} className="font-display text-xl text-ojo-cream">
        {t("merge.title", { name: account.name })}
      </h2>
      <p className="mt-1 text-sm text-ojo-cream/70">
        {t("merge.summary", { name: account.name })}
      </p>
      <form
        className="mt-4 space-y-3"
        data-testid="reservation-merge-form"
        noValidate
        onSubmit={(ev) => void submit(ev)}
      >
        <label className={LABEL}>
          {t("merge.target")}
          <select
            value={target}
            onChange={(e) => setTarget(e.target.value)}
            required
            className={FIELD}
          >
            <option value="">{t("merge.target_placeholder")}</option>
            {targets.map((a) => (
              <option key={a.id} value={a.id}>
                {a.name}
              </option>
            ))}
          </select>
        </label>
        {error && (
          <p
            role="alert"
            className="text-sm text-ojo-danger"
            data-testid="reservation-merge-error"
          >
            {error}
          </p>
        )}
        <div className="flex flex-wrap justify-end gap-2 border-t border-ojo-line/60 pt-4">
          <button type="button" onClick={onClose} className={BUTTON}>
            {ta("adjust.back")}
          </button>
          <button
            type="submit"
            disabled={busy}
            className={GOLD}
            data-testid="reservation-merge-submit"
          >
            {busy && <Loader2 className="h-4 w-4 animate-spin" aria-hidden />}
            {t("merge.submit")}
          </button>
        </div>
      </form>
    </Dialog>
  );
}
