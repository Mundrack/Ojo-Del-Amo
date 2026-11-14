import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import {
  advanceState,
  canAddAccount,
  canReschedule,
  reservationMoney,
  sortedAccounts,
  type ReservationRow,
} from "@/lib/admin-reservations-pure";
import { reservationsHref } from "@/lib/admin-orders-pure";
import {
  advanceLeft,
  advancePaidWith,
  canMarkNoShow,
  canSettleAdvance,
  pendingRefund,
  suggestedRefundMethod,
} from "@/lib/reservation-refund-pure";
import type { MenuItem } from "@/lib/types";
import { formatDayMoment, formatMoney } from "@/lib/utils";
import {
  AdvanceRefund,
  CancelReservationButton,
  MarkReservationSeen,
  NoShowButton,
  RescheduleButton,
  ReservationAccounts,
  ReservationPayments,
} from "./lazy";

/**
 * Una reserva por cuentas en el panel (6.1, parte B-3, docs/42): quién,
 * cuándo y para cuántos; sus cuentas (cada una su pedido, lo pagado por el
 * anticipo y lo que falta); «Pagos de la reserva»; y cancelarla. Al abrirla
 * se marca vista. Cobrar cada cuenta va por su tarjeta de siempre. Desde
 * B6.7, «Cambiar fecha» mientras la cocina no empieza; desde B11.5,
 * «Devolver el anticipo» (en dos pasos) y, pasada la hora, «No llegó».
 */
export default async function ReservationDetail({
  reservation: r,
  menu,
  canCancel,
  canPay,
  canEdit,
  canRefund,
}: {
  reservation: ReservationRow;
  menu: MenuItem[];
  canCancel: boolean;
  canPay: boolean;
  /** B6.7: quien registra pedidos cambia la fecha. */
  canEdit: boolean;
  /** B11.5: quien autoriza devoluciones decide la del anticipo y marca «No llegó». */
  canRefund: boolean;
}) {
  const t = await getTranslations("admin.orders.reservations");
  const locale = await getLocale();
  const money = reservationMoney(r);
  const state = advanceState(r.payments);
  const open = r.status === "abierta";

  return (
    <div className="space-y-6" data-testid="reservation-detail">
      <MarkReservationSeen id={r.id} seen={!!r.seen_at} />
      <Link
        href={reservationsHref()}
        className="inline-block text-sm text-ojo-gold hover:underline"
      >
        {t("back")}
      </Link>

      <header className="card-elevated rounded-3xl p-5 md:p-6">
        <p className="text-[10px] uppercase tracking-[0.3em] text-ojo-gold md:text-xs">
          {formatDayMoment(r.reserved_at, locale)}
          {r.branch ? ` · ${r.branch.name}` : ""}
        </p>
        <h2 className="mt-1 font-display text-3xl text-ojo-cream [overflow-wrap:anywhere]">
          {t("detail_title", { name: r.holder_name })}
        </h2>
        <p className="mt-2 text-sm text-ojo-cream/75">
          {t("people", { count: r.people_count })} ·{" "}
          {t("accounts", { count: money.accounts })} · {t(`channel.${r.channel}`)} ·{" "}
          {t(`plan.${r.advance_plan}`)}
        </p>
        {r.holder_phone && (
          <p className="mt-1 text-sm text-ojo-cream/75">
            {t("phone", { phone: r.holder_phone })}
          </p>
        )}
        {r.notes && (
          <p className="mt-1 text-sm text-ojo-cream/75 [overflow-wrap:anywhere]">
            {t("notes", { notes: r.notes })}
          </p>
        )}
        {canEdit && canReschedule(r) && (
          <div className="mt-3">
            <RescheduleButton reservationId={r.id} reservedAt={r.reserved_at} />
          </div>
        )}
        <div className="mt-3 flex flex-wrap items-baseline gap-x-4 gap-y-1">
          <span className="font-display text-xl tabular-nums text-ojo-cream">
            {t("total", { amount: formatMoney(money.total, locale) })}
          </span>
          <span className="text-sm text-ojo-cream/70">
            {t(`advance.${state}`)} ·{" "}
            {t("charged", { charged: money.charged, count: money.accounts })}
          </span>
        </div>
      </header>

      <section>
        <h2 className="mb-3 font-display text-2xl text-ojo-cream">
          {t("accounts_title")}
        </h2>
        <ReservationAccounts
          reservationId={r.id}
          status={r.status}
          accounts={sortedAccounts(r)}
          open={r.status !== "cancelada"}
          canAddAccount={canAddAccount(r)}
          canCancel={canCancel}
          menu={menu}
        />
      </section>

      <ReservationPayments
        reservationId={r.id}
        payments={r.payments}
        open={open && canPay}
        summary={{ verified: money.verified, pending: money.pending }}
      />

      {(r.advance_retained ?? 0) > 0 && (
        <p className="text-sm text-ojo-cream/75" data-testid="reservation-retained">
          {t("no_show.retained", {
            amount: formatMoney(Number(r.advance_retained), locale),
          })}
        </p>
      )}
      {/* F-189: también una reserva cerrada a la que le quedó anticipo sin usar. */}
      {canSettleAdvance(r, money.verified) && (
        <div className="flex flex-wrap items-start justify-end gap-2">
          {(canPay || canRefund) && (
            <AdvanceRefund
              reservationId={r.id}
              holder={r.holder_name}
              amount={advanceLeft(r, money.verified)}
              pending={pendingRefund(r)}
              canRequest={canPay || canRefund}
              canDecide={canRefund}
              paidWith={advancePaidWith(r)}
              defaultMethod={suggestedRefundMethod(r)}
            />
          )}
          {canRefund && canMarkNoShow(r, money.verified) && !pendingRefund(r) && (
            <NoShowButton
              reservationId={r.id}
              holder={r.holder_name}
              amount={advanceLeft(r, money.verified)}
              leftover={r.status === "cerrada"}
            />
          )}
          {open && canCancel && (
            <CancelReservationButton reservationId={r.id} holder={r.holder_name} />
          )}
        </div>
      )}
    </div>
  );
}
