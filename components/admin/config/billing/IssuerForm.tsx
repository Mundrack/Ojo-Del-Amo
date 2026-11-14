"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import type { Json } from "@/lib/database.types";
import { saveSriIssuer, saveSriIssuerStrong } from "@/lib/services/sri";
import { needsStrongAuth } from "@/lib/strong-auth-pure";
import type { BillingIssuer } from "@/lib/sri-pure";
import { SRI_PRODUCTION_ENVIRONMENT, issuerTradeName } from "@/lib/sri-config-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import StrongAuthDialog from "@/components/admin/StrongAuthDialog";

const FIELD =
  "w-full h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";
const LABEL = "text-xs text-ojo-cream/70";
/** El largo máximo de un correo (RFC 5321; el mismo tope que la base). */
const EMAIL_MAX = 254;

/** Lo que manda el formulario a `save_sri_issuer`. */
function issuerPayload(form: HTMLFormElement, legalEntityId: string) {
  const d = new FormData(form);
  const text = (k: string) => String(d.get(k) ?? "");
  return {
    legal_entity_id: legalEntityId,
    trade_name: text("trade_name"),
    head_office_address: text("head_office_address"),
    special_taxpayer: text("special_taxpayer"),
    withholding_agent: text("withholding_agent"),
    tourism_registry: d.get("tourism_registry") === "on",
    luaf_until: text("luaf_until") || null,
    service_charge_pct: Number(text("service_charge_pct") || 0),
    final_consumer_cap: Number(text("final_consumer_cap") || 50),
    card_payment_code: text("card_payment_code"),
    provider_ruc: text("provider_ruc"),
    // D77 (F-312): vacío borra; la base no toca lo que no llega.
    sender_email: text("sender_email"),
    copy_email: text("copy_email"),
    cert_warning_days: Number(text("cert_warning_days") || 30),
    environment: 1,
  };
}

/**
 * Datos del emisor (H25, docs/22 §4.1). El RUC, la razón social, el régimen
 * y si lleva contabilidad vienen de la entidad legal (Configuración →
 * Negocio y Gerencia → Sucursales); aquí, lo propio del SRI. El ambiente se
 * muestra como está (D77, F-311): producción se habilita en H27 con la lista
 * de control (`environment: 1` en el formulario no lo cambia: la base solo lo
 * usa al crear el emisor). Cambiar el catastro turístico o su licencia cambia
 * el IVA (2.5, SA-2), y lo que sale en cada factura, el RUC del proveedor
 * incluido (F-164, D77): la base responde reauth_required y se abre el
 * cuadro de la reautenticación fuerte con el motivo; guardar lo demás (el
 * remitente y la copia, por ejemplo) sigue como siempre.
 */
export default function IssuerForm({
  issuer,
  businessTradeName,
}: {
  issuer: BillingIssuer;
  /** D110: el nombre comercial de Configuración → Negocio. */
  businessTradeName: string;
}) {
  const t = useTranslations("admin.config.invoicing");
  const router = useRouter();
  const { busy, run } = useRpcRunner();
  const [pending, setPending] = useState<{ [key: string]: Json } | null>(null);
  const s = issuer.settings;
  const tradeName = issuerTradeName(s?.trade_name, businessTradeName);

  async function save(payload: { [key: string]: Json }) {
    const result = await run(saveSriIssuer(payload), t("saved"), {
      handled: needsStrongAuth,
    });
    if (needsStrongAuth(result)) setPending(payload);
  }

  return (
    <>
      <form
        className="card-elevated rounded-3xl p-5 md:p-6 grid gap-3 sm:grid-cols-2 lg:grid-cols-3"
        data-testid="sri-issuer"
        onSubmit={(ev) => {
          ev.preventDefault();
          void save(issuerPayload(ev.currentTarget, issuer.legal_entity_id));
        }}
      >
        <div className="sm:col-span-2 lg:col-span-3">
          <h2 className="font-display text-xl text-ojo-cream">{t("issuer_title")}</h2>
          <p className="mt-1 text-xs text-ojo-cream/70">
            {t("issuer_from_entity", {
              ruc: issuer.ruc ?? t("no_ruc"),
              name: issuer.legal_name,
              regime: t(`regimes.${issuer.regime ?? "general"}`),
              books: t(issuer.keeps_books ? "books_yes" : "books_no"),
            })}
          </p>
          <p className="mt-1 text-xs text-ojo-gold">
            {t(
              s?.environment === SRI_PRODUCTION_ENVIRONMENT
                ? "environment_production"
                : "environment_test"
            )}
          </p>
        </div>
        <label className={LABEL}>
          {t("trade_name")}
          <input
            name="trade_name"
            maxLength={300}
            defaultValue={tradeName.value}
            className={FIELD}
          />
          {tradeName.differs && (
            <span className="mt-1 block text-[11px] text-ojo-gold">
              {t("trade_name_differs", { name: tradeName.differs })}
            </span>
          )}
        </label>
        <label className={`${LABEL} sm:col-span-2`}>
          {t("head_office_address")}
          <input
            name="head_office_address"
            required
            maxLength={300}
            defaultValue={s?.head_office_address ?? ""}
            className={FIELD}
          />
        </label>
        <label className={LABEL}>
          {t("special_taxpayer")}
          <input
            name="special_taxpayer"
            inputMode="numeric"
            maxLength={13}
            defaultValue={s?.special_taxpayer ?? ""}
            className={FIELD}
          />
        </label>
        <label className={LABEL}>
          {t("withholding_agent")}
          <input
            name="withholding_agent"
            inputMode="numeric"
            maxLength={8}
            defaultValue={s?.withholding_agent ?? ""}
            className={FIELD}
          />
          <span className="mt-1 block text-[11px] text-ojo-cream/65">
            {t("resolution_hint")}
          </span>
        </label>
        <label className={LABEL}>
          {t("card_payment_code")}
          <select
            name="card_payment_code"
            defaultValue={s?.card_payment_code ?? "19"}
            className={FIELD}
          >
            <option value="19">{t("card_credit")}</option>
            <option value="16">{t("card_debit")}</option>
          </select>
        </label>
        <label className={LABEL}>
          {t("final_consumer_cap")}
          <input
            name="final_consumer_cap"
            type="number"
            min={1}
            step="0.01"
            defaultValue={s?.final_consumer_cap ?? 50}
            className={FIELD}
          />
        </label>
        <label className={LABEL}>
          {t("service_charge_pct")}
          <input
            name="service_charge_pct"
            type="number"
            min={0}
            max={10}
            step="0.01"
            defaultValue={s?.service_charge_pct ?? 0}
            className={FIELD}
          />
        </label>
        <label className={LABEL}>
          {t("cert_warning_days")}
          <input
            name="cert_warning_days"
            type="number"
            min={1}
            max={120}
            defaultValue={s?.cert_warning_days ?? 30}
            className={FIELD}
          />
        </label>
        <label className={`${LABEL} flex items-center gap-2 self-end h-10`}>
          <input
            name="tourism_registry"
            type="checkbox"
            defaultChecked={s?.tourism_registry ?? false}
            className="accent-ojo-gold"
          />
          {t("tourism_registry")}
        </label>
        <label className={LABEL}>
          {t("luaf_until")}
          <input
            name="luaf_until"
            type="date"
            defaultValue={s?.luaf_until ?? ""}
            className={FIELD}
          />
        </label>
        <label className={LABEL}>
          {t("provider_ruc")}
          <input
            name="provider_ruc"
            inputMode="numeric"
            maxLength={13}
            defaultValue={s?.provider_ruc ?? ""}
            className={FIELD}
          />
        </label>
        <label className={LABEL}>
          {t("sender_email")}
          <input
            name="sender_email"
            type="email"
            maxLength={EMAIL_MAX}
            defaultValue={s?.sender_email ?? ""}
            className={FIELD}
          />
        </label>
        <label className={LABEL}>
          {t("copy_email")}
          <input
            name="copy_email"
            type="email"
            maxLength={EMAIL_MAX}
            defaultValue={s?.copy_email ?? ""}
            className={FIELD}
          />
        </label>
        <button
          type="submit"
          disabled={busy || pending !== null}
          className="sm:col-span-2 lg:col-span-3 h-10 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black text-sm font-medium disabled:opacity-50"
        >
          {t("save")}
        </button>
      </form>
      {/* Fuera del formulario: su envío no debe llegar al onSubmit de arriba. */}
      {pending && (
        <StrongAuthDialog
          open
          onClose={() => setPending(null)}
          title={t("strong_issuer_title")}
          summary={t("strong_issuer_summary")}
          confirmLabel={t("strong_issuer_confirm")}
          run={({ reason, credentials }) =>
            saveSriIssuerStrong({ ...pending, reason }, credentials)
          }
          onDone={() => {
            toast.success(t("saved"));
            router.refresh();
          }}
        />
      )}
    </>
  );
}
