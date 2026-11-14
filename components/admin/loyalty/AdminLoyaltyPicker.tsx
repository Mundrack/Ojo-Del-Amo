"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { Loader2, Search, X } from "lucide-react";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import type { LoyaltyMember } from "@/lib/loyalty-pure";
import { findLoyaltyMember } from "@/lib/services/loyalty";

/**
 * Cliente frecuente en la orden del local (H16): se busca por la cédula del
 * programa y, si tiene el consentimiento vigente, la orden se vincula. La
 * base vuelve a comprobarlo en `create_order`; sin consentimiento no se
 * vincula nada.
 */
export default function AdminLoyaltyPicker({
  member,
  onChange,
}: {
  member: LoyaltyMember | null;
  onChange: (member: LoyaltyMember | null) => void;
}) {
  const t = useTranslations("admin.loyalty");
  const [cedula, setCedula] = useState("");
  const [busy, setBusy] = useState(false);

  async function search() {
    setBusy(true);
    const { result, error } = await findLoyaltyMember(cedula.trim());
    setBusy(false);
    if (error) return toast.error(friendlyError(error));
    if (!result?.ok) return toast.error(result?.message ?? t("failed"));
    if (!result.member) return toast.info(t("not_member"));
    onChange(result.member);
    setCedula("");
  }

  if (member) {
    return (
      <div
        className="mt-3 flex items-center justify-between gap-3 rounded-xl border border-ojo-gold/40 px-3 py-2 text-sm"
        data-testid="loyalty-linked"
      >
        <span className="text-ojo-cream">
          {t("linked", { name: member.name, cedula: member.cedula })}
        </span>
        <button
          type="button"
          onClick={() => onChange(null)}
          className="text-ojo-cream/70 hover:text-ojo-cream"
          aria-label={t("unlink")}
        >
          <X className="w-4 h-4" />
        </button>
      </div>
    );
  }

  return (
    <div className="mt-3">
      <span className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-1.5 block">
        {t("picker_label")}
      </span>
      <div className="flex gap-2">
        <input
          inputMode="numeric"
          maxLength={10}
          value={cedula}
          onChange={(e) => setCedula(e.target.value)}
          placeholder={t("cedula_placeholder")}
          className="input flex-1"
          data-testid="loyalty-cedula"
        />
        <button
          type="button"
          onClick={search}
          disabled={busy || !cedula.trim()}
          className="inline-flex items-center gap-1.5 rounded-xl border border-ojo-line hover:border-ojo-gold px-3 text-sm text-ojo-cream/85 disabled:opacity-50"
        >
          {busy ? (
            <Loader2 className="w-4 h-4 animate-spin" />
          ) : (
            <Search className="w-4 h-4" />
          )}
          {t("search")}
        </button>
      </div>
    </div>
  );
}
