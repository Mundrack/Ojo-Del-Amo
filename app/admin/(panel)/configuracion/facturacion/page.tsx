import Link from "next/link";
import { getTranslations } from "next-intl/server";
import { loadBillingData } from "@/lib/sri";
import { getBusiness } from "@/lib/business";
import { loadModuleSwitches } from "@/lib/settings";
import { toEcuadorDateKey } from "@/lib/utils";
import { parseUuid } from "@/lib/validation";
import { INVOICING_PATH } from "@/lib/invoicing-pure";
import { SRI_TEST_ENVIRONMENT } from "@/lib/sri-config-pure";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import IssuerForm from "@/components/admin/config/billing/IssuerForm";
import CertificateCard from "@/components/admin/config/billing/CertificateCard";
import EmissionPointsCard from "@/components/admin/config/billing/EmissionPointsCard";
import TaxPeriodsCard from "@/components/admin/config/billing/TaxPeriodsCard";
import DishesTaxCard from "@/components/admin/config/billing/DishesTaxCard";
import ProductionCard from "@/components/admin/config/billing/ProductionCard";
import EntityPicker from "@/components/admin/config/billing/EntityPicker";

export const dynamic = "force-dynamic";

/**
 * Configuración → Facturación (H25, docs/22 §4): el emisor, la firma, los
 * establecimientos y puntos de emisión, las tarifas por fecha y la carta.
 * Solo el dueño (RLS); todo se valida en Postgres. Desde 3.2 las facturas
 * y las notas de crédito por revisar están en Gerencia → Facturación (aquí,
 * un enlace). Desde 2026-10-20 se elige la entidad legal (`?entidad=`; sin
 * ella, la principal): «Pasar a producción» es solo de la principal, y una
 * entidad de pruebas nunca pasa a producción.
 */
export default async function ConfiguracionFacturacionPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const params = await searchParams;
  const entityId = parseUuid(typeof params.entidad === "string" ? params.entidad : null);
  const [t, tm, data, modules, business] = await Promise.all([
    getTranslations("admin.config.invoicing"),
    getTranslations("admin.invoicing.moved"),
    loadBillingData(entityId),
    loadModuleSwitches("configuracion.facturacion.modulos"),
    getBusiness(),
  ]);
  const issuer = data.issuer;
  return (
    <div className="space-y-6" data-testid="billing-page">
      {(data.degraded || modules.degraded) && <LoadErrorAlert />}
      {!modules.switches.module_facturacion && (
        <p className="rounded-2xl border border-ojo-line/70 p-4 text-xs text-ojo-cream/70">
          {t("module_off")}
        </p>
      )}
      <EntityPicker entities={data.entities} current={issuer?.legal_entity_id ?? null} />
      {issuer ? (
        <>
          <IssuerForm issuer={issuer} businessTradeName={business.tradeName} />
          <CertificateCard
            legalEntityId={issuer.legal_entity_id}
            certificate={data.certificate}
            warningDays={issuer.settings?.cert_warning_days ?? 30}
            todayKey={toEcuadorDateKey(new Date())}
          />
        </>
      ) : (
        <p className="text-sm text-ojo-cream/70">{t("no_entity")}</p>
      )}
      <EmissionPointsCard
        branches={data.branches}
        environment={issuer?.settings?.environment ?? SRI_TEST_ENVIRONMENT}
      />
      <TaxPeriodsCard periods={data.periods} />
      <DishesTaxCard dishes={data.dishes} />
      <section
        className="card-elevated rounded-3xl p-5 md:p-6 space-y-2"
        data-testid="billing-moved"
      >
        <h2 className="font-display text-xl text-ojo-cream">{tm("title")}</h2>
        <p className="text-sm text-ojo-cream/70">{tm("text")}</p>
        <Link
          href={INVOICING_PATH}
          className="inline-block text-sm text-ojo-gold hover:underline"
        >
          {tm("link")}
        </Link>
      </section>
      {/* H27: el paso a producción, solo mientras se está en pruebas. */}
      {modules.switches.module_facturacion &&
        issuer?.is_default &&
        issuer.settings?.environment === SRI_TEST_ENVIRONMENT && <ProductionCard />}
    </div>
  );
}
