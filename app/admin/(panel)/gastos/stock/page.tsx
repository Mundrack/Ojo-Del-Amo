import { createClient } from "@/lib/supabase/server";
import PurchaseForm from "@/components/admin/PurchaseForm";
import PurchaseRow from "@/components/admin/PurchaseRow";
import { formatMoney, startOfMonth, toEcuadorDateKey } from "@/lib/utils";
import { ShoppingCart } from "lucide-react";
import {
  STOCK_PURCHASES_LIMIT,
  listPurchaseBranches,
  listRestaurantPurchases,
} from "@/lib/services/expenses";
import { getLocale, getTranslations } from "next-intl/server";
import { loadPurchasesSummary } from "@/lib/purchases-summary";
import { activePurchasesTotal } from "@/lib/purchases-pure";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";

export const dynamic = "force-dynamic";

export default async function StockPage() {
  const supabase = await createClient();
  // `total` es columna generada (nullable en los tipos); la interfaz trabaja con número.
  // H33: «Este mes» y «Total registros» se calculan en la base, no sobre la lista.
  // D117: y las sucursales donde la sesión compra (a cuál entra la compra).
  const [{ rows: data, degraded: listDegraded }, summary, t, locale, branches] =
    await Promise.all([
      listRestaurantPurchases(supabase),
      loadPurchasesSummary(
        toEcuadorDateKey(startOfMonth()),
        toEcuadorDateKey(new Date())
      ),
      getTranslations("admin.purchases"),
      getLocale(),
      listPurchaseBranches(supabase),
    ]);
  const degraded = listDegraded || summary.degraded;
  const rows = data.map((r) => ({ ...r, total: Number(r.total ?? 0) }));
  // F-328 (a): la suma deja fuera las anuladas; la lista las sigue mostrando.
  const grandTotal = activePurchasesTotal(rows);

  return (
    <div>
      <div className="flex items-start justify-between gap-4 flex-wrap">
        <div>
          <h2 className="font-display text-2xl md:text-3xl text-ojo-cream">
            {t("stock_title")}
          </h2>
          <p className="mt-1 text-sm text-ojo-cream/70">{t("stock_subtitle")}</p>
        </div>
        <PurchaseForm branches={branches} />
      </div>
      {degraded && <LoadErrorAlert />}

      <div className="mt-6 grid gap-4 sm:grid-cols-3">
        <SmallStat
          label={t("stats.month")}
          value={formatMoney(summary.monthTotal, locale)}
        />
        <SmallStat
          label={t("stats.latest", { count: STOCK_PURCHASES_LIMIT })}
          value={formatMoney(grandTotal, locale)}
        />
        <SmallStat label={t("stats.total")} value={summary.count.toString()} />
      </div>

      <div className="mt-8 space-y-3">
        {rows.length === 0 && !degraded && (
          <div className="card-elevated rounded-3xl p-12 text-center">
            <div className="w-14 h-14 mx-auto rounded-2xl bg-ojo-gold/10 border border-ojo-gold/30 grid place-items-center text-ojo-gold">
              <ShoppingCart className="w-6 h-6" />
            </div>
            <p className="mt-4 text-ojo-cream/70">{t("stock_empty")}</p>
          </div>
        )}
        {rows.map((r) => (
          <PurchaseRow key={r.id} row={r} />
        ))}
      </div>
    </div>
  );
}

function SmallStat({ label, value }: { label: string; value: string }) {
  return (
    <div className="card-elevated rounded-2xl p-5">
      <p className="text-[10px] tracking-[0.3em] uppercase text-ojo-muted">{label}</p>
      <p className="mt-2 font-display text-2xl gradient-text-gold">{value}</p>
    </div>
  );
}
