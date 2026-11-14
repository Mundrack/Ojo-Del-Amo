"use client";

import { useId, useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, UserPlus } from "lucide-react";
import { toast } from "sonner";
import { BUTTON, PRIMARY } from "@/components/admin/branches/ui";
import { FIELD } from "@/components/admin/accounting/ui";
import { addReservationAccount } from "@/lib/services/reservation-panel";
import { failureMessage } from "@/lib/services/settings";

/** Largo máximo del nombre de una cuenta (el de la base). */
const NAME_MAX = 40;

/**
 * «Agregar cuenta» (dividir la cuenta al llegar, 22-oct): otra persona con su
 * cobro y su factura. Nace sin platos; después se le pasan o se le agregan.
 * La base revisa el tope (20) y que el nombre no se repita.
 */
export default function AddAccountForm({ reservationId }: { reservationId: string }) {
  const t = useTranslations("admin.orders.reservations.add_account");
  const router = useRouter();
  const inputId = useId();
  const [open, setOpen] = useState(false);
  const [name, setName] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function submit() {
    setError(null);
    setBusy(true);
    const failure = failureMessage(await addReservationAccount(reservationId, name));
    setBusy(false);
    if (failure) return setError(failure);
    toast.success(t("done", { name: name.trim() }));
    setName("");
    setOpen(false);
    router.refresh();
  }

  if (!open) {
    return (
      <button
        type="button"
        onClick={() => setOpen(true)}
        className={BUTTON}
        data-testid="reservation-add-account"
      >
        <UserPlus className="h-4 w-4" aria-hidden /> {t("open")}
      </button>
    );
  }
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        void submit();
      }}
      className="card-elevated max-w-md space-y-3 rounded-3xl p-5"
      data-testid="reservation-add-account-form"
    >
      <div>
        <label htmlFor={inputId} className="block text-sm text-ojo-cream">
          {t("label")}
        </label>
        <p className="mt-0.5 text-xs text-ojo-cream/70">{t("hint")}</p>
      </div>
      <input
        id={inputId}
        value={name}
        onChange={(e) => setName(e.target.value)}
        maxLength={NAME_MAX}
        className={FIELD}
        data-testid="reservation-add-account-name"
      />
      {error && (
        <p role="alert" className="text-sm text-ojo-danger">
          {error}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button
          type="submit"
          disabled={busy || name.trim() === ""}
          className={PRIMARY}
          data-testid="reservation-add-account-submit"
        >
          {busy && <Loader2 className="h-4 w-4 animate-spin" aria-hidden />}
          {t("submit")}
        </button>
        <button type="button" onClick={() => setOpen(false)} className={BUTTON}>
          {t("cancel")}
        </button>
      </div>
    </form>
  );
}
