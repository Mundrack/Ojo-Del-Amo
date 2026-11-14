import { createClient } from "@/lib/supabase/server";
import { listExpenses } from "@/lib/services/expenses";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import ExpenseForm from "@/components/admin/ExpenseForm";
import ExpenseList from "@/components/admin/ExpenseList";
import ExpenseMonthAgenda from "@/components/admin/ExpenseMonthAgenda";
import { monthlyBurn } from "@/lib/finance";
import { splitExpenses } from "@/lib/expenses-pure";
import { formatMoney, toEcuadorDateKey } from "@/lib/utils";
import { Wallet } from "lucide-react";
import { getLocale, getTranslations } from "next-intl/server";

export const dynamic = "force-dynamic";

export default async function GastosRestaurantePage() {
  const supabase = await createClient();
  const [{ rows, degraded }, t, locale] = await Promise.all([
    listExpenses(supabase, "restaurante"),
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
            {t("restaurant_title")}
          </h2>
          <p className="mt-1 text-sm text-ojo-cream/70">{t("restaurant_subtitle")}</p>
        </div>
        <ExpenseForm scope="restaurante" />
      </div>

      <div className="mt-6 grid gap-4 sm:grid-cols-3">
        <SmallStat label={t("stats.monthly_cost")} value={formatMoney(burn, locale)} />
        <SmallStat label={t("stats.count")} value={String(active.length)} />
        <SmallStat
          label={t("stats.recurring")}
          value={String(active.filter((r) => r.frequency !== "unico").length)}
        />
      </div>

      {/* F-214: lo que toca pagar de hoy a fin de mes, por fecha. */}
      <ExpenseMonthAgenda rows={rows} />

      <ExpenseList
        rows={rows}
        empty={
          <div className="card-elevated rounded-3xl p-12 text-center">
            <div className="w-14 h-14 mx-auto rounded-2xl bg-ojo-gold/10 border border-ojo-gold/30 grid place-items-center text-ojo-gold">
              <Wallet className="w-6 h-6" />
            </div>
            <p className="mt-4 text-ojo-cream/70">{t("restaurant_empty")}</p>
          </div>
        }
      />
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
