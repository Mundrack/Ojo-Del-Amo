import { createClient } from "@/lib/supabase/server";
import ExpenseForm from "@/components/admin/ExpenseForm";
import ExpenseList from "@/components/admin/ExpenseList";
import PurchaseForm from "@/components/admin/PurchaseForm";
import PurchaseRow from "@/components/admin/PurchaseRow";
import { listExpenses, listHouseholdPurchases } from "@/lib/services/expenses";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import { getLocale, getTranslations } from "next-intl/server";
import { monthlyBurn } from "@/lib/finance";
import { splitExpenses } from "@/lib/expenses-pure";
import { formatMoney, toEcuadorDateKey } from "@/lib/utils";
import { loadPanelAccess } from "@/lib/panel-access";
import NoPermission from "@/components/admin/NoPermission";
import { Home } from "lucide-react";

export const dynamic = "force-dynamic";

/**
 * Gastos → Hogar: los gastos y compras personales del dueño. Desde DR34
 * Gastos se abre a quien administra los gastos del local, pero el hogar
 * sigue siendo solo del dueño (la base tampoco se lo muestra a nadie más).
 */
export default async function GastosHogarPage() {
  const access = await loadPanelAccess();
  if (!access.admin) return <NoPermission />;
  const supabase = await createClient();
  const [{ rows, degraded }, purchases, t, te, locale] = await Promise.all([
    listExpenses(supabase, "hogar"),
    listHouseholdPurchases(supabase),
    getTranslations("admin.purchases"),
    getTranslations("admin.expenses"),
    getLocale(),
  ]);

  // R6b-2: lo anulado no cuenta; D57: el costo mensual, solo lo que corre hoy.
  const { active } = splitExpenses(rows);
  const burn = monthlyBurn(rows, toEcuadorDateKey(new Date()));

  return (
    <div>
      {degraded && <LoadErrorAlert />}
      <div className="flex items-start justify-between gap-4 flex-wrap">
        <div>
          <h2 className="font-display text-2xl md:text-3xl text-ojo-cream">
            {te("household_title")}
          </h2>
          <p className="mt-1 text-sm text-ojo-cream/70">{te("household_subtitle")}</p>
        </div>
        <ExpenseForm scope="hogar" />
      </div>

      <div className="mt-6 grid gap-4 sm:grid-cols-3">
        <SmallStat label={te("stats.monthly_cost")} value={formatMoney(burn, locale)} />
        <SmallStat label={te("stats.count")} value={String(active.length)} />
        <SmallStat
          label={te("stats.recurring")}
          value={String(active.filter((r) => r.frequency !== "unico").length)}
        />
      </div>

      <ExpenseList
        rows={rows}
        empty={
          <div className="card-elevated rounded-3xl p-12 text-center">
            <div className="w-14 h-14 mx-auto rounded-2xl bg-ojo-gold/10 border border-ojo-gold/30 grid place-items-center text-ojo-gold">
              <Home className="w-6 h-6" />
            </div>
            <p className="mt-4 text-ojo-cream/70">{te("household_empty")}</p>
          </div>
        }
      />

      {/* Compras del hogar (H05): la parte de la casa de una compra mixta */}
      <section className="mt-12" data-testid="household-purchases">
        <div className="flex items-start justify-between gap-4 flex-wrap">
          <div>
            <h3 className="font-display text-xl md:text-2xl text-ojo-cream">
              {t("household_title")}
            </h3>
            <p className="mt-1 text-sm text-ojo-cream/70">{t("household_subtitle")}</p>
          </div>
          <PurchaseForm defaultScope="hogar" />
        </div>
        <div className="mt-5 space-y-3">
          {purchases.length === 0 && (
            <p className="text-sm text-ojo-cream/70">{t("household_empty")}</p>
          )}
          {purchases.map((p) => (
            <PurchaseRow key={p.id} row={{ ...p, total: Number(p.total ?? 0) }} />
          ))}
        </div>
      </section>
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
