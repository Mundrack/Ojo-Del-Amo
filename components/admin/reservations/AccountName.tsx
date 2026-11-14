"use client";

import { useId, useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, Pencil } from "lucide-react";
import { toast } from "sonner";
import { BUTTON, PRIMARY } from "@/components/admin/branches/ui";
import { FIELD } from "@/components/admin/accounting/ui";
import { renameReservationAccount } from "@/lib/services/reservation-panel";
import { failureMessage } from "@/lib/services/settings";

/** Largo máximo del nombre de una cuenta (el de la base). */
const NAME_MAX = 40;

/**
 * El nombre de una cuenta, con «Cambiar nombre» mientras no se cobre (dividir
 * la cuenta al llegar, 22-oct): `rename_reservation_account` decide y no deja
 * repetir el nombre de otra cuenta.
 */
export default function AccountName({
  id,
  name,
  editable,
}: {
  id: string;
  name: string;
  editable: boolean;
}) {
  const t = useTranslations("admin.orders.reservations.account");
  const router = useRouter();
  const inputId = useId();
  const [editing, setEditing] = useState(false);
  const [value, setValue] = useState(name);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function save() {
    setError(null);
    setBusy(true);
    const failure = failureMessage(await renameReservationAccount(id, value));
    setBusy(false);
    if (failure) return setError(failure);
    toast.success(t("renamed"));
    setEditing(false);
    router.refresh();
  }

  if (!editing) {
    return (
      <div className="flex min-w-0 items-start gap-2">
        <h3 className="min-w-0 font-display text-xl text-ojo-cream [overflow-wrap:anywhere]">
          {name}
        </h3>
        {editable && (
          <button
            type="button"
            onClick={() => {
              setValue(name);
              setError(null);
              setEditing(true);
            }}
            aria-label={t("rename_for", { name })}
            title={t("rename_for", { name })}
            className="grid h-9 w-9 flex-none place-items-center rounded-xl border border-ojo-line text-ojo-cream/80 transition hover:border-ojo-gold/60 active:scale-95"
            data-testid="reservation-account-rename"
          >
            <Pencil className="h-4 w-4" aria-hidden />
          </button>
        )}
      </div>
    );
  }
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        void save();
      }}
      className="w-full min-w-0 space-y-2"
    >
      <label htmlFor={inputId} className="block text-xs text-ojo-cream/70">
        {t("rename_label")}
      </label>
      <input
        id={inputId}
        value={value}
        onChange={(e) => setValue(e.target.value)}
        maxLength={NAME_MAX}
        className={FIELD}
        data-testid="reservation-account-name-input"
      />
      {error && (
        <p role="alert" className="text-sm text-ojo-danger">
          {error}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button
          type="submit"
          disabled={busy || value.trim() === ""}
          className={PRIMARY}
          data-testid="reservation-account-rename-save"
        >
          {busy && <Loader2 className="h-4 w-4 animate-spin" aria-hidden />}
          {t("rename_save")}
        </button>
        <button type="button" onClick={() => setEditing(false)} className={BUTTON}>
          {t("rename_cancel")}
        </button>
      </div>
    </form>
  );
}
