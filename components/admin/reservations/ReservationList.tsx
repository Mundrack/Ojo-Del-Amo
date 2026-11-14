import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import { CalendarDays } from "lucide-react";
import {
  advanceState,
  reservationMoney,
  type ReservationRow,
} from "@/lib/admin-reservations-pure";
import { reservationsHref } from "@/lib/admin-orders-pure";
import { cn, formatDayMoment, formatMoney } from "@/lib/utils";

const ADVANCE_TONE: Record<string, string> = {
  verificado: "text-ojo-ok",
  por_verificar: "text-ojo-warn",
  rechazado: "text-ojo-danger",
  sin_pago: "text-ojo-cream/70",
};

/**
 * Panel → Órdenes → Reservas (6.1, parte B-3): las reservas abiertas, de la
 * más próxima a la más lejana. La que nadie abrió lleva «Nueva» y titila
 * (como su pestaña) hasta que alguien del personal la abre.
 */
export default async function ReservationList({ rows }: { rows: ReservationRow[] }) {
  const t = await getTranslations("admin.orders.reservations");
  const locale = await getLocale();
  if (rows.length === 0) {
    return (
      <div className="card-elevated rounded-3xl p-12 text-center">
        <div className="mx-auto grid h-14 w-14 place-items-center rounded-2xl border border-ojo-gold/30 bg-ojo-gold/10 text-ojo-gold">
          <CalendarDays className="h-6 w-6" aria-hidden />
        </div>
        <p className="mt-4 text-ojo-cream/70">{t("empty")}</p>
      </div>
    );
  }
  return (
    <ul className="space-y-3" data-testid="reservations-list">
      {rows.map((r) => {
        const money = reservationMoney(r);
        const state = advanceState(r.payments);
        const unseen = !r.seen_at;
        return (
          <li key={r.id}>
            <Link
              href={reservationsHref(r.id)}
              className={cn(
                "card-elevated block min-w-0 rounded-3xl border p-5 transition hover:border-ojo-gold/60",
                unseen ? "border-ojo-gold/70" : "border-transparent"
              )}
              data-testid="reservation-row"
            >
              <div className="flex flex-wrap items-start justify-between gap-3">
                <div className="min-w-0">
                  <p className="text-[10px] uppercase tracking-[0.3em] text-ojo-gold md:text-xs">
                    {formatDayMoment(r.reserved_at, locale)}
                    {r.branch ? ` · ${r.branch.name}` : ""}
                  </p>
                  <p className="mt-1 font-display text-xl text-ojo-cream [overflow-wrap:anywhere]">
                    {r.holder_name}
                  </p>
                  <p className="mt-1 text-sm text-ojo-cream/70">
                    {t("people", { count: r.people_count })} ·{" "}
                    {t("accounts", { count: money.accounts })} ·{" "}
                    {t(`channel.${r.channel}`)}
                  </p>
                </div>
                <div className="flex flex-none flex-col items-end gap-1 text-right">
                  {unseen && (
                    <span
                      className="rounded-full bg-ojo-gold px-2.5 py-0.5 text-[10px] uppercase tracking-widest text-ojo-black motion-safe:animate-pulse"
                      data-testid="reservation-unseen"
                    >
                      {t("new_badge")}
                    </span>
                  )}
                  <span className="font-display text-lg tabular-nums text-ojo-cream">
                    {t("total", { amount: formatMoney(money.total, locale) })}
                  </span>
                  <span className={cn("text-xs", ADVANCE_TONE[state])}>
                    {t(`advance.${state}`)}
                  </span>
                </div>
              </div>
            </Link>
          </li>
        );
      })}
    </ul>
  );
}
