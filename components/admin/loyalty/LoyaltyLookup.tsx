"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, Search } from "lucide-react";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import type { ConsentPurpose, LoyaltyMember } from "@/lib/loyalty-pure";
import { findLoyaltyMember, withdrawMemberConsent } from "@/lib/services/loyalty";
import { useConfirm } from "@/lib/use-confirm";
import ConfigField from "@/components/admin/config/ConfigField";

/**
 * Buscar a un miembro por su cédula y retirarle una finalidad (H16). Funciona
 * con el módulo apagado: retirar es un derecho del titular. Al retirar el
 * programa, sus pedidos se desvinculan y deja de aparecer.
 */
export default function LoyaltyLookup() {
  const t = useTranslations("admin.loyalty");
  const router = useRouter();
  const ask = useConfirm();
  const [cedula, setCedula] = useState("");
  const [member, setMember] = useState<LoyaltyMember | null>(null);
  const [searched, setSearched] = useState(false);
  const [busy, setBusy] = useState(false);

  async function search(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    const { result, error } = await findLoyaltyMember(cedula.trim());
    setBusy(false);
    if (error) return toast.error(friendlyError(error));
    if (!result?.ok) return toast.error(result?.message ?? t("failed"));
    setMember(result.member);
    setSearched(true);
  }

  async function withdraw(purpose: ConsentPurpose) {
    if (!member) return;
    // Retira una autorización, no borra: el botón dice lo mismo que el que se tocó.
    const ok = await ask({
      message: t(`confirm_${purpose}`, { name: member.name }),
      danger: true,
      okLabel: t(
        purpose === "cliente_frecuente" ? "withdraw_program" : "withdraw_promotions"
      ),
    });
    if (!ok) return;
    setBusy(true);
    const { result, error } = await withdrawMemberConsent(member.id, purpose);
    setBusy(false);
    if (error) return toast.error(friendlyError(error));
    if (!result?.ok) return toast.error(result?.message ?? t("failed"));
    toast.success(t("withdrawn"));
    setMember(purpose === "cliente_frecuente" ? null : { ...member, promotions: false });
    router.refresh();
  }

  return (
    <section className="card-elevated rounded-3xl p-5 md:p-6 space-y-4">
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("lookup_title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("lookup_hint")}</p>
      </div>
      <form onSubmit={search} className="flex items-end gap-2">
        <div className="flex-1">
          <ConfigField
            id="loyalty-lookup-cedula"
            label={t("cedula")}
            required
            maxLength={10}
            value={cedula}
            onChange={(value) => {
              setCedula(value);
              setSearched(false);
            }}
          />
        </div>
        <button
          type="submit"
          disabled={busy || !cedula.trim()}
          className="h-11 inline-flex items-center gap-1.5 rounded-xl border border-ojo-line hover:border-ojo-gold px-4 text-sm text-ojo-cream/85 disabled:opacity-50"
        >
          {busy ? (
            <Loader2 className="w-4 h-4 animate-spin" />
          ) : (
            <Search className="w-4 h-4" />
          )}
          {t("search")}
        </button>
      </form>
      {searched && !member && (
        <p className="text-sm text-ojo-cream/70">{t("not_member")}</p>
      )}
      {member && (
        <div
          className="rounded-2xl border border-ojo-line p-4 space-y-3"
          data-testid="loyalty-member"
        >
          <p className="text-sm text-ojo-cream">
            {t("member", { name: member.name, cedula: member.cedula })}
          </p>
          <p className="text-xs text-ojo-cream/70">
            {member.promotions ? t("with_promotions") : t("without_promotions")}
          </p>
          <div className="flex flex-wrap gap-2">
            {member.promotions && (
              <button
                type="button"
                disabled={busy}
                onClick={() => withdraw("contacto_promociones")}
                className="rounded-full border border-ojo-line hover:border-ojo-gold px-4 py-2 text-xs text-ojo-cream/85 disabled:opacity-50"
              >
                {t("withdraw_promotions")}
              </button>
            )}
            <button
              type="button"
              disabled={busy}
              onClick={() => withdraw("cliente_frecuente")}
              className="rounded-full border border-ojo-danger/40 hover:bg-ojo-danger/10 px-4 py-2 text-xs text-ojo-danger disabled:opacity-50"
            >
              {t("withdraw_program")}
            </button>
          </div>
        </div>
      )}
    </section>
  );
}
