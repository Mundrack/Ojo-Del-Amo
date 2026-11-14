import Link from "next/link";
import { getTranslations } from "next-intl/server";
import GerenciaTabGate from "@/components/admin/GerenciaTabGate";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import InvoiceFilters from "@/components/admin/gerencia/invoicing/InvoiceFilters";
import InvoicesTable from "@/components/admin/gerencia/invoicing/InvoicesTable";
import UninvoicedSales from "@/components/admin/gerencia/invoicing/UninvoicedSales";
import CreditNotes from "@/components/admin/gerencia/invoicing/CreditNotes";
import ConfirmSendButton from "@/components/admin/gerencia/invoicing/ConfirmSendButton";
import { loadInvoicesPage } from "@/lib/invoicing";
import { invoicesHref, parseInvoicesFilters } from "@/lib/invoicing-pure";
import { loadPanelAccess } from "@/lib/panel-access";
import { can } from "@/lib/panel-sections-pure";

export const dynamic = "force-dynamic";

type SearchParams = Record<string, string | string[] | undefined>;

/**
 * Gerencia → Facturación electrónica (fila 3.2, docs/39 P3): lo que salió al
 * SRI, lo que falta y lo que hay que corregir, por grupo y con el color de su
 * urgencia; las ventas cobradas sin comprobante y las notas de crédito por
 * revisar. La abre el dueño, «Ver facturas» (invoices.view) o «Enviar al
 * SRI» (invoices.send); las acciones solo a quien puede enviar, y la base
 * vuelve a decidir todo (invoices_list, invoice_send_allowed).
 */
export default async function FacturacionPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const params = await searchParams;
  return (
    <GerenciaTabGate slug="facturacion">
      <Facturacion params={params} />
    </GerenciaTabGate>
  );
}

async function Facturacion({ params }: { params: SearchParams }) {
  const filters = parseInvoicesFilters(params);
  const [t, page, access] = await Promise.all([
    getTranslations("admin.invoicing"),
    loadInvoicesPage(filters),
    loadPanelAccess(),
  ]);
  const canSend = access.admin || can(access, "invoices.send");
  const rows =
    filters.group === "sin_comprobante"
      ? page.uninvoiced.length
      : filters.group === "notas"
        ? page.requests.length
        : page.invoices.length;
  return (
    <div className="space-y-6" data-testid="invoicing-page">
      <section className="card-elevated rounded-3xl p-5 md:p-6 space-y-4">
        <div className="flex flex-wrap items-start justify-between gap-4">
          <div className="max-w-xl space-y-1">
            <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
            <p className="text-xs text-ojo-cream/65">{t("intro")}</p>
          </div>
          {canSend && <ConfirmSendButton />}
        </div>
        <InvoiceFilters
          key={invoicesHref({ ...filters, cursor: null })}
          filters={filters}
          counts={page.counts}
        />
      </section>
      {page.degraded && <LoadErrorAlert />}
      {rows === 0 && !page.degraded && (
        <p className="card-elevated rounded-3xl p-8 text-center text-sm text-ojo-cream/70">
          {t(`empty.${filters.group}`)}
        </p>
      )}
      {page.invoices.length > 0 && (
        <InvoicesTable
          invoices={page.invoices}
          canSend={canSend}
          canDeleteTests={access.admin}
          canCreditDirectly={access.admin}
        />
      )}
      {page.uninvoiced.length > 0 && (
        <UninvoicedSales sales={page.uninvoiced} canSend={canSend} />
      )}
      {page.requests.length > 0 && (
        <CreditNotes requests={page.requests} canSend={canSend} />
      )}
      {page.nextCursor && (
        <Link
          href={invoicesHref({ ...filters, cursor: page.nextCursor })}
          className="inline-flex rounded-full border border-ojo-line px-5 py-2 text-sm text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold"
          data-testid="invoices-more"
        >
          {t("more")}
        </Link>
      )}
    </div>
  );
}
