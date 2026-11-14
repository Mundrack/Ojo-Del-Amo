import { getTranslations } from "next-intl/server";
import DataRetentionPanel from "@/components/admin/DataRetentionPanel";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import { loadDataOverview } from "@/lib/personal-data";
import { PRIVACY_VERSION } from "@/lib/legal";

export const dynamic = "force-dynamic";

/**
 * Datos personales (docs/12 Fase 4): cola de comprobantes por borrar, política
 * de conservación y estado del consentimiento. Solo el admin llega aquí
 * (layout del panel). Las consultas viven en `lib/personal-data.ts` (H31b).
 */
export default async function DatosPage() {
  const [data, t, tm] = await Promise.all([
    loadDataOverview(),
    getTranslations("admin.data.page"),
    getTranslations("admin"),
  ]);

  return (
    <div>
      <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">
        {tm("kicker_module")}
      </p>
      <h1 className="mt-2 font-display text-4xl md:text-5xl text-ojo-cream">
        {t("title")}
      </h1>
      <p className="mt-2 text-ojo-cream/70">
        {t("subtitle", { version: PRIVACY_VERSION })}
      </p>

      {data.degraded && <LoadErrorAlert />}

      <div className="mt-8 grid gap-4 sm:grid-cols-3">
        <Stat
          label={t("accounts")}
          value={`${data.accounts.consented} / ${data.accounts.total}`}
        />
        <Stat
          label={t("guests")}
          value={`${data.guests.consented} / ${data.guests.total}`}
          hint={t("guests_hint")}
        />
        <Stat label={t("policy")} value={PRIVACY_VERSION} hint={t("policy_hint")} />
      </div>

      <div className="mt-8">
        <DataRetentionPanel
          queue={data.queue}
          eligibleContact={data.eligibleContact}
          contactDays={data.contactDays}
          billingYears={data.billingYears}
        />
      </div>
    </div>
  );
}

function Stat({ label, value, hint }: { label: string; value: string; hint?: string }) {
  return (
    <div className="card-elevated rounded-2xl p-5">
      <p className="text-[10px] tracking-[0.3em] uppercase text-ojo-muted">{label}</p>
      <p className="mt-2 font-display text-2xl gradient-text-gold">{value}</p>
      {hint && <p className="mt-1 text-[11px] text-ojo-cream/65">{hint}</p>}
    </div>
  );
}
