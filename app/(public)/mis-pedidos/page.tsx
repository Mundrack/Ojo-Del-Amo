import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { getLocale, getTranslations } from "next-intl/server";
import { getSignedInUser, loadMyOrders, loadMyProfile } from "@/lib/my-account";
import { formatDate, formatMoney } from "@/lib/utils";
import { invoiceNumber } from "@/lib/sri-pure";
import { ownOrderNeedsReceipt } from "@/lib/receipt-later-pure";
import {
  kitchenStatusKey,
  orderTypeKey,
  paymentStatusKey,
  showsPaymentBadge,
} from "@/lib/order-tracking";
import LogoutButton from "@/components/public/LogoutButton";
import RealtimeOrders from "@/components/RealtimeOrders";
import GuestOrdersView from "@/components/public/GuestOrdersView";
import AccountPanel from "@/components/public/AccountPanel";
import InvoiceDownload from "@/components/public/InvoiceDownload";
import { privateMetadata } from "@/lib/seo";
import { isPanelRole } from "@/lib/login-pure";

export const dynamic = "force-dynamic";

// Datos de la cuenta de una persona: fuera de Google.
export async function generateMetadata(): Promise<Metadata> {
  const t = await getTranslations("my_orders");
  return privateMetadata(t("meta_title"));
}

export default async function MisPedidosPage() {
  const user = await getSignedInUser();

  // Sin cuenta: mostramos los pedidos hechos desde este dispositivo
  // (guardados en localStorage) en lugar de mandar al login.
  if (!user) {
    return <GuestOrdersView />;
  }

  const [profile, t, tt, locale] = await Promise.all([
    loadMyProfile(user.id),
    getTranslations("my_orders"),
    getTranslations("tracking"),
    getLocale(),
  ]);

  // El dueño y el personal (G03) trabajan en el panel, no aquí.
  if (isPanelRole(profile?.role)) {
    redirect("/admin");
  }

  // Fallo ≠ vacío (C11): si la consulta cae, se avisa; no se dice «sin pedidos».
  const { rows: list, degraded } = await loadMyOrders(user.id);
  const firstName = profile?.full_name?.split(" ")[0] || t("friend");

  return (
    <div className="pt-28 md:pt-36 pb-24">
      <RealtimeOrders customerId={user.id} />
      <div className="mx-auto max-w-4xl px-5 md:px-8">
        <div className="flex justify-between items-start mb-10">
          <div>
            <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">
              {t("account_kicker")}
            </p>
            <h1 className="mt-3 font-display text-4xl md:text-5xl text-ojo-cream">
              {t("greeting", { name: firstName })}
            </h1>
            <p className="mt-2 text-sm text-ojo-cream/70">{profile?.email}</p>
          </div>
          <LogoutButton />
        </div>

        {/* Derechos LOPDP: rectificar, descargar y eliminar (docs/12 Fase 4) */}
        {profile && (
          <div className="mb-10">
            <AccountPanel profile={profile} />
          </div>
        )}

        {degraded && (
          <p
            role="alert"
            className="mb-6 rounded-xl border border-ojo-ember/50 bg-ojo-ember/10 p-3 text-sm text-ojo-ember"
          >
            {t("load_failed")}
          </p>
        )}

        {list.length === 0 && !degraded && (
          <div className="card-elevated rounded-3xl p-10 text-center">
            <p className="text-ojo-cream/70">{t("no_orders")}</p>
            <Link
              href="/pedido"
              className="mt-6 inline-flex rounded-full bg-ojo-gold text-ojo-black px-6 py-3 font-medium hover:bg-ojo-gold-soft"
            >
              {t("first_order")}
            </Link>
          </div>
        )}

        <div className="space-y-4">
          {list.map((o) => (
            <div key={o.id} className="card-elevated rounded-3xl p-6">
              <div className="flex justify-between items-start flex-wrap gap-3">
                <div>
                  <p className="text-xs uppercase tracking-[0.3em] text-ojo-gold">
                    {tt(`type.${orderTypeKey(o.order_type)}`)}
                  </p>
                  <p className="mt-1 text-sm text-ojo-cream/70">
                    {formatDate(o.created_at, locale)}
                  </p>
                </div>
                <div className="flex flex-col items-end gap-1">
                  <div className="flex gap-1.5 flex-wrap justify-end">
                    <span
                      className={`text-[10px] tracking-widest uppercase px-2 py-0.5 rounded-full border ${
                        o.status === "cancelada"
                          ? "border-ojo-danger/40 text-ojo-danger bg-ojo-danger/10"
                          : o.status === "entregado"
                            ? "border-ojo-ok/40 text-ojo-ok bg-ojo-ok/10"
                            : o.status === "motorizado"
                              ? "border-ojo-info/40 text-ojo-info bg-ojo-info/10"
                              : o.status === "preparando"
                                ? "border-ojo-warn/40 text-ojo-warn bg-ojo-warn/10"
                                : "border-ojo-gold/40 text-ojo-gold bg-ojo-gold/10"
                      }`}
                    >
                      {tt(
                        `status.${kitchenStatusKey(o.status, o.order_type, !!o.not_picked_up_at)}`
                      )}
                    </span>
                    {showsPaymentBadge(o) && !ownOrderNeedsReceipt(o) && (
                      <span
                        className={`text-[10px] tracking-widest uppercase px-2 py-0.5 rounded-full border ${
                          o.payment_status === "pagada"
                            ? "border-ojo-ok/40 text-ojo-ok bg-ojo-ok/10"
                            : "border-ojo-warn/50 text-ojo-warn bg-ojo-warn/10"
                        }`}
                      >
                        {tt(
                          `payment.${paymentStatusKey(o.payment_status, o.payment_method)}`
                        )}
                      </span>
                    )}
                    {/* 6.4: sin captura no está «en verificación»: falta. */}
                    {ownOrderNeedsReceipt(o) && (
                      <span className="text-[10px] tracking-widest uppercase px-2 py-0.5 rounded-full border border-ojo-warn/50 text-ojo-warn bg-ojo-warn/10">
                        {t("receipt_missing")}
                      </span>
                    )}
                  </div>
                  <p className="mt-2 font-display text-xl gradient-text-gold">
                    {formatMoney(o.total, locale)}
                  </p>
                </div>
              </div>
              <ul className="mt-4 space-y-1.5">
                {(o.items ?? []).map(
                  (it: {
                    id: string;
                    name: string;
                    variant_label: string | null;
                    quantity: number;
                    subtotal: number;
                  }) => (
                    <li
                      key={it.id}
                      className="text-sm text-ojo-cream/80 flex justify-between"
                    >
                      <span>
                        {it.quantity} × {it.name}
                        {it.variant_label && (
                          <span className="text-ojo-muted"> · {it.variant_label}</span>
                        )}
                      </span>
                      <span className="text-ojo-cream/70">
                        {formatMoney(it.subtotal, locale)}
                      </span>
                    </li>
                  )
                )}
              </ul>
              {o.address && (
                <p className="mt-3 text-xs text-ojo-cream/65">
                  {t("delivery_to", { address: o.address })}
                </p>
              )}
              {o.reservation_at && (
                <p className="mt-3 text-xs text-ojo-cream/65">
                  {t("reservation_at", { date: formatDate(o.reservation_at, locale) })}
                </p>
              )}
              {o.table_number != null && (
                <p className="mt-3 text-xs text-ojo-cream/65">
                  {t("table", { n: o.table_number })}
                </p>
              )}
              <div className="flex flex-wrap gap-4">
                <Link
                  href={`/pedido/${o.id}`}
                  className="mt-4 inline-flex items-center gap-1 text-xs text-ojo-gold hover:underline"
                >
                  {t("live_tracking")}
                </Link>
                {/* 6.4: la captura que falta se sube en el seguimiento. */}
                {ownOrderNeedsReceipt(o) && (
                  <Link
                    href={`/pedido/${o.id}#captura`}
                    className="mt-4 inline-flex items-center gap-1 text-xs font-medium text-ojo-warn hover:underline"
                    data-testid="receipt-missing-link"
                  >
                    {t("receipt_upload")}
                  </Link>
                )}
                {(o.invoices ?? []).map(
                  (d) =>
                    d.status === "autorizada" &&
                    d.ride_path && (
                      <InvoiceDownload
                        key={d.ride_path}
                        path={d.ride_path}
                        creditNote={d.doc_type === "04"}
                        number={invoiceNumber(
                          d.establishment_code,
                          d.emission_point_code,
                          d.sequential
                        )}
                      />
                    )
                )}
              </div>
            </div>
          ))}
        </div>
      </div>
    </div>
  );
}
