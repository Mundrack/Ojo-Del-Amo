import { getLocale, getTranslations } from "next-intl/server";
import { loadInventoryMovements } from "@/lib/inventory";
import { MOVEMENT_KINDS, type MovementKind } from "@/lib/inventory-pure";
import { parseDateKey, parseUuid } from "@/lib/validation";
import { formatMoney } from "@/lib/utils";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import MovementsTable from "@/components/admin/inventory/MovementsTable";
import MovementsCsvButton from "@/components/admin/inventory/MovementsCsvButton";

export const dynamic = "force-dynamic";

const FIELD =
  "mt-1 w-full h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";

/**
 * Inventario → Movimientos (H34): el libro de cada entrada y salida con su
 * costo, con filtros por insumo, tipo y fechas (entrada externa, regla S11:
 * lo que no sirve se ignora), el inventario valorado y la descarga CSV.
 */
export default async function MovimientosPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const params = await searchParams;
  const one = (k: string) => {
    const v = params[k];
    return typeof v === "string" ? v : null;
  };
  const kindRaw = one("tipo");
  const filters = {
    item: parseUuid(one("insumo")),
    kind: (MOVEMENT_KINDS as readonly string[]).includes(kindRaw ?? "")
      ? (kindRaw as MovementKind)
      : null,
    from: parseDateKey(one("desde")),
    to: parseDateKey(one("hasta")),
    branch: parseUuid(one("sucursal")),
  };
  const [t, locale, data] = await Promise.all([
    getTranslations("admin.inventory.movements"),
    getLocale(),
    loadInventoryMovements(filters),
  ]);
  // D117: con dos o más sucursales, el libro dice la de cada fila y se filtra por ella.
  const showBranch = data.branches.length >= 2;
  // D48: se vuelve al stock por la barra de Inventario (InventoryNav).
  return (
    <div>
      <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">{t("kicker")}</p>
      <h1 className="mt-2 font-display text-4xl md:text-5xl text-ojo-cream">
        {t("title")}
      </h1>
      <p className="mt-2 text-ojo-cream/70">{t("subtitle")}</p>
      {data.degraded && <LoadErrorAlert />}
      {data.message && <p className="mt-4 text-sm text-ojo-ember">{data.message}</p>}
      {data.valuation && (
        <p className="mt-4 text-sm text-ojo-cream/80" data-testid="valuation">
          {t("valuation", {
            amount: formatMoney(data.valuation.total, locale),
            count: data.valuation.items,
            without: data.valuation.without_cost,
          })}
        </p>
      )}
      <form
        method="get"
        className="mt-6 grid gap-3 sm:grid-cols-5 sm:items-end card-elevated rounded-3xl p-4"
      >
        <label className="text-xs text-ojo-cream/70">
          {t("item")}
          <select name="insumo" defaultValue={filters.item ?? ""} className={FIELD}>
            <option value="">{t("all")}</option>
            {data.items.map((i) => (
              <option key={i.id} value={i.id}>
                {i.name}
              </option>
            ))}
          </select>
        </label>
        {showBranch && (
          <label className="text-xs text-ojo-cream/70">
            {t("columns.branch")}
            <select name="sucursal" defaultValue={filters.branch ?? ""} className={FIELD}>
              <option value="">{t("all")}</option>
              {data.branches.map((b) => (
                <option key={b.id} value={b.id}>
                  {b.name}
                </option>
              ))}
            </select>
          </label>
        )}
        <label className="text-xs text-ojo-cream/70">
          {t("kind")}
          <select name="tipo" defaultValue={filters.kind ?? ""} className={FIELD}>
            <option value="">{t("all")}</option>
            {MOVEMENT_KINDS.map((k) => (
              <option key={k} value={k}>
                {t(`kinds.${k}`)}
              </option>
            ))}
          </select>
        </label>
        <label className="text-xs text-ojo-cream/70">
          {t("from")}
          <input
            name="desde"
            type="date"
            defaultValue={filters.from ?? ""}
            className={FIELD}
          />
        </label>
        <label className="text-xs text-ojo-cream/70">
          {t("to")}
          <input
            name="hasta"
            type="date"
            defaultValue={filters.to ?? ""}
            className={FIELD}
          />
        </label>
        <div className="flex gap-2">
          <button
            type="submit"
            className="h-10 rounded-full border border-ojo-gold/50 px-4 text-sm text-ojo-gold"
          >
            {t("filter")}
          </button>
          <MovementsCsvButton rows={data.rows} showBranch={showBranch} />
        </div>
      </form>
      {data.hasMore && <p className="mt-3 text-xs text-ojo-gold/80">{t("more")}</p>}
      <MovementsTable rows={data.rows} showBranch={showBranch} />
    </div>
  );
}
