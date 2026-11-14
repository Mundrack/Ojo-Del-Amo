"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { failureMessage } from "@/lib/services/settings";
import { saveLegalEntity, saveLegalEntityStrong } from "@/lib/services/branches";
import { needsStrongAuth } from "@/lib/strong-auth-pure";
import type { LegalEntity, Regime } from "@/lib/branches-pure";
import { useConfirm } from "@/lib/use-confirm";
import { FIELD } from "@/components/admin/accounting/ui";
import LegalEntityTaxForm from "@/components/admin/branches/LegalEntityTaxForm";
import StrongAuthDialog from "@/components/admin/StrongAuthDialog";

const EMPTY = { legal_name: "", ruc: "", keeps_books: false, regime: "" as Regime | "" };

/** Un cambio de régimen que espera la reautenticación fuerte (2.5, SA-2). */
interface PendingRegime {
  name: string;
  payload: Record<string, string | boolean | null>;
}

/**
 * Entidades legales (G02): cada RUC. La predeterminada toma la razón social
 * y el RUC de Configuración → Negocio; aquí se marcan el régimen y si está
 * obligada a llevar contabilidad (rigen por ejercicio, G14a). Con Sucursales
 * encendido se agregan más. Cambiar el régimen de una que ya existe cambia
 * el IVA de la factura (2.5, SA-2): primero se confirma lo de las
 * declaraciones, si hace falta, y después la base pide la reautenticación
 * fuerte con el motivo (StrongAuthDialog), una sola vez.
 */
export default function LegalEntitiesCard({
  entities,
  multiEnabled,
}: {
  entities: LegalEntity[];
  multiEnabled: boolean;
}) {
  const t = useTranslations("admin.management.branches");
  const router = useRouter();
  const ask = useConfirm();
  const [busy, setBusy] = useState<string | null>(null);
  const [draft, setDraft] = useState(EMPTY);
  const [pending, setPending] = useState<PendingRegime | null>(null);

  function saved(id: string | null) {
    toast.success(t("saved"));
    if (!id) setDraft(EMPTY);
    router.refresh();
  }

  async function save(
    id: string | null,
    body: Record<string, string | boolean | null>,
    name = ""
  ) {
    setBusy(id ?? "new");
    let payload: PendingRegime["payload"] = { ...body, ...(id ? { id } : {}) };
    let response = await saveLegalEntity(payload);
    // Si el cambio quita declaraciones pendientes, la base pide confirmar:
    // su mensaje se muestra tal cual en el cuadro del panel.
    const asked = response.result as { error?: string; message?: string } | null;
    if (asked?.error === "needs_confirmation") {
      if (!(await ask({ message: asked.message ?? t("confirm") }))) return setBusy(null);
      payload = { ...payload, confirm: true };
      response = await saveLegalEntity(payload);
    }
    setBusy(null);
    // El régimen cambia: la base pide la contraseña, el código y el motivo.
    if (needsStrongAuth(response.result)) return setPending({ name, payload });
    const failure = failureMessage(response);
    if (failure) return toast.error(failure);
    saved(id);
  }

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="legal-entities"
    >
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("entities_title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("entities_hint")}</p>
      </div>
      <ul className="space-y-3">
        {entities.map((e) => (
          <li key={e.id} className="rounded-2xl border border-ojo-line/70 p-4 space-y-3">
            <p className="text-sm text-ojo-cream">
              {e.legal_name}{" "}
              <span className="text-ojo-cream/70">
                · {t("ruc")}: {e.ruc ?? t("pending")}
              </span>
              {e.is_default && (
                <span className="ml-2 text-[11px] text-ojo-gold">
                  {t("from_business")}
                </span>
              )}
            </p>
            <LegalEntityTaxForm
              entity={e}
              busy={busy === e.id || pending !== null}
              onSave={(body) => void save(e.id, body, e.legal_name)}
            />
          </li>
        ))}
      </ul>
      {multiEnabled && (
        <form
          className="grid gap-3 sm:grid-cols-2"
          onSubmit={(ev) => {
            ev.preventDefault();
            void save(null, {
              legal_name: draft.legal_name,
              ruc: draft.ruc || null,
              keeps_books: draft.keeps_books,
              regime: draft.regime || null,
            });
          }}
        >
          <input
            required
            maxLength={160}
            placeholder={t("legal_name")}
            value={draft.legal_name}
            onChange={(ev) => setDraft((d) => ({ ...d, legal_name: ev.target.value }))}
            className={FIELD}
            aria-label={t("legal_name")}
          />
          <input
            inputMode="numeric"
            maxLength={13}
            placeholder={t("ruc")}
            value={draft.ruc}
            onChange={(ev) => setDraft((d) => ({ ...d, ruc: ev.target.value }))}
            className={FIELD}
            aria-label={t("ruc")}
          />
          <button
            type="submit"
            disabled={busy === "new"}
            className="sm:col-span-2 inline-flex items-center justify-center gap-2 h-10 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black text-sm font-medium disabled:opacity-50"
          >
            {t("add_entity")}
          </button>
        </form>
      )}
      {pending && (
        <StrongAuthDialog
          open
          onClose={() => setPending(null)}
          title={t("strong_regime_title", { name: pending.name })}
          summary={t("strong_regime_summary", {
            regime: pending.payload.regime
              ? t(`regimes.${pending.payload.regime}`)
              : t("regime_unknown"),
          })}
          confirmLabel={t("strong_regime_confirm")}
          run={({ reason, credentials }) =>
            saveLegalEntityStrong({ ...pending.payload, reason }, credentials)
          }
          onDone={() => saved(String(pending.payload.id ?? ""))}
        />
      )}
    </section>
  );
}
