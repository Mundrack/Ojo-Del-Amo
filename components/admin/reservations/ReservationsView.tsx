import Link from "next/link";
import { getTranslations } from "next-intl/server";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import { reservationsHref } from "@/lib/admin-orders-pure";
import { loadReservation, loadReservations } from "@/lib/admin-reservations";
import { can, type PanelAccess } from "@/lib/panel-sections-pure";
import type { MenuItem } from "@/lib/types";
import { startOfDay } from "@/lib/utils";
import ReservationDetail from "./ReservationDetail";
import ReservationList from "./ReservationList";

/**
 * La pestaña Reservas de Órdenes (6.1, parte B-3): la lista de las reservas
 * abiertas o, con `?reserva=<uuid>`, una reserva con sus cuentas y sus pagos.
 * Lo que cada quien ve lo decide la base (RLS de `reservations`); lo que
 * puede hacer, sus permisos (la base lo vuelve a exigir en cada función).
 */
export default async function ReservationsView({
  reservationId,
  menu,
  access,
}: {
  reservationId: string | null;
  menu: MenuItem[];
  access: PanelAccess;
}) {
  const t = await getTranslations("admin.orders.reservations");
  if (reservationId) {
    const { reservation, degraded } = await loadReservation(reservationId);
    if (degraded) return <LoadErrorAlert />;
    if (!reservation) {
      return (
        <div className="card-elevated rounded-3xl p-8 text-center">
          <p className="text-ojo-cream/70">{t("not_found")}</p>
          <Link
            href={reservationsHref()}
            className="mt-3 inline-block text-sm text-ojo-gold hover:underline"
          >
            {t("back")}
          </Link>
        </div>
      );
    }
    return (
      <ReservationDetail
        reservation={reservation}
        menu={menu}
        canCancel={can(access, "orders.update_status")}
        canPay={can(access, "payments.confirm")}
        canRefund={can(access, "payments.refund")}
        canEdit={can(access, "orders.create")}
      />
    );
  }
  const { upcoming, earlier, leftover, degraded } = await loadReservations(
    startOfDay().toISOString()
  );
  return (
    <div className="space-y-4">
      <p className="text-xs text-ojo-cream/70">{t("hint")}</p>
      {degraded && <LoadErrorAlert />}
      <ReservationList rows={upcoming} />
      {earlier.length > 0 && (
        <section className="space-y-3 pt-4" data-testid="reservations-earlier">
          <h2 className="font-display text-xl text-ojo-cream">{t("earlier_title")}</h2>
          <ReservationList rows={earlier} />
        </section>
      )}
      {leftover.length > 0 && (
        <section className="space-y-3 pt-4" data-testid="reservations-leftover">
          <h2 className="font-display text-xl text-ojo-cream">{t("leftover_title")}</h2>
          <p className="text-xs text-ojo-cream/70">{t("leftover_hint")}</p>
          <ReservationList rows={leftover} />
        </section>
      )}
    </div>
  );
}
