import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import GerenciaTabGate from "@/components/admin/GerenciaTabGate";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import OrderHistoryFiltersForm from "@/components/admin/order-history/OrderHistoryFiltersForm";
import OrderHistoryTable from "@/components/admin/order-history/OrderHistoryTable";
import { loadHistoryBranches, loadOrderHistory } from "@/lib/order-history";
import {
  hasHistoryFilters,
  historyHref,
  parseOrderHistoryFilters,
} from "@/lib/order-history-pure";
import { loadPanelAccess } from "@/lib/panel-access";

export const dynamic = "force-dynamic";

type SearchParams = Record<string, string | string[] | undefined>;

/**
 * Gerencia → Órdenes (2.3): el historial completo, con filtros por fechas,
 * estado, tipo y nombre del cliente en la dirección, de 50 en 50 por
 * `created_at` (y el id, si empatan) como Órdenes (H33). La pestaña la abre
 * `orders.history` (el dueño y Contabilidad); la base decide qué filas ve
 * cada quien. Cada fila abre su pedido en Órdenes con sus acciones solo al
 * dueño: desde B6.6 (Q-B6.7) la fila entera de un pedido viejo solo la lee
 * él (revisión de 2.3). Desde D116, con dos o más sucursales a la vista, cada
 * fila dice la suya y se puede filtrar por sucursal.
 */
export default async function OrdenesHistorialPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const params = await searchParams;
  return (
    <GerenciaTabGate slug="ordenes">
      <Historial params={params} />
    </GerenciaTabGate>
  );
}

async function Historial({ params }: { params: SearchParams }) {
  const filters = parseOrderHistoryFilters(params);
  const [t, locale, page, access, branches] = await Promise.all([
    getTranslations("admin.management.orders"),
    getLocale(),
    loadOrderHistory(filters),
    loadPanelAccess(),
    loadHistoryBranches(),
  ]);
  const manyBranches = branches.length > 1;
  const older = page.nextCursor
    ? historyHref({ ...filters, before: page.nextCursor })
    : null;
  // En una página siguiente vacía (se borró algo entre medias), un texto neutro.
  const empty = filters.before
    ? "empty_older"
    : hasHistoryFilters(filters)
      ? "empty_filtered"
      : "empty";
  return (
    <div className="space-y-6" data-testid="order-history">
      <p className="rounded-2xl border border-ojo-line/70 p-4 text-xs text-ojo-cream/70">
        {t("hint")}
      </p>
      {/* La clave vuelve a montar el formulario si cambian los filtros (p. ej. «Quitar los filtros»). */}
      <OrderHistoryFiltersForm
        key={historyHref({ ...filters, before: null })}
        filters={filters}
        branches={manyBranches ? branches : []}
      />
      {page.degraded && <LoadErrorAlert />}
      {page.rows.length === 0 && !page.degraded ? (
        <div className="card-elevated rounded-3xl p-8 text-center text-sm text-ojo-cream/70">
          <p>{t(empty)}</p>
          {filters.before && (
            <Link
              href={historyHref({ ...filters, before: null })}
              className="mt-3 inline-block text-ojo-gold hover:underline"
            >
              {t("first_page")}
            </Link>
          )}
        </div>
      ) : (
        page.rows.length > 0 && (
          <OrderHistoryTable
            rows={page.rows}
            locale={locale}
            canOpen={access.admin}
            showBranch={manyBranches}
          />
        )
      )}
      {older && (
        <Link
          href={older}
          className="inline-flex rounded-full border border-ojo-line px-5 py-2 text-sm text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold"
          data-testid="order-history-older"
        >
          {t("older")}
        </Link>
      )}
    </div>
  );
}
