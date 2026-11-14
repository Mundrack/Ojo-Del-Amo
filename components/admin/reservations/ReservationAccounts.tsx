"use client";

import { useState } from "react";
import dynamic from "next/dynamic";
import Link from "next/link";
import { useLocale, useTranslations } from "next-intl";
import { ArrowRightLeft, Plus } from "lucide-react";
import { BUTTON, GOLD } from "@/components/admin/branches/ui";
import {
  accountMoney,
  canCancelAccount,
  mergeTargets,
  movableQuantity,
  moveTargets,
  type ReservationAccount,
  type ReservationLine,
  type ReservationRow,
} from "@/lib/admin-reservations-pure";
import type { MenuItem } from "@/lib/types";
import { cn, formatMoney } from "@/lib/utils";
import AccountActions from "./AccountActions";
import AccountName from "./AccountName";
import AddAccountForm from "./AddAccountForm";

/** Los cuadros bajan recién al abrirlos (presupuesto de JavaScript de Órdenes). */
const AddItemsDialog = dynamic(() => import("./AddItemsDialog"));
const MoveItemDialog = dynamic(() => import("./MoveItemDialog"));

/**
 * Las cuentas de una reserva (6.1, parte B-3): sus platos (con lo que ya pagó
 * el anticipo), el total, lo pagado y lo que falta cobrar. «Abrir la cuenta»
 * lleva a su tarjeta de siempre (cobrar, cocina, factura); «Agregar platos»
 * suma a su pedido con `add_order_items`. La carta llega una sola vez. Al
 * llegar, la cuenta se divide más (22-oct): «Agregar cuenta», «Cambiar
 * nombre» y «Pasar a otra cuenta» en cada plato. Desde B6.7, cada cuenta se
 * junta con otra o se cancela sola (`AccountActions`).
 */
export default function ReservationAccounts({
  reservationId,
  status,
  accounts,
  open,
  canAddAccount,
  canCancel,
  menu,
}: {
  reservationId: string;
  status: ReservationRow["status"];
  accounts: ReservationAccount[];
  /**
   * Se le pueden agregar platos: abierta, o cerrada porque sus cuentas pagaron
   * (agregar a una cuenta sin cobrar la vuelve a abrir); cancelada, no.
   */
  open: boolean;
  /** Admite otra cuenta (no cancelada y con menos de 20). */
  canAddAccount: boolean;
  /** B6.7: quien cambia estados cancela una cuenta sola (con la contraseña). */
  canCancel: boolean;
  menu: MenuItem[];
}) {
  const t = useTranslations("admin.orders.reservations");
  const locale = useLocale();
  const [adding, setAdding] = useState<ReservationAccount | null>(null);
  const [moving, setMoving] = useState<{
    from: ReservationAccount;
    line: ReservationLine;
  } | null>(null);
  const money = (n: number) => formatMoney(n, locale);

  return (
    <>
      <ul className="grid gap-4 lg:grid-cols-2">
        {accounts.map((account) => {
          const m = accountMoney(account);
          const lines = m.order?.items ?? [];
          const canAdd = open && !m.charged && !m.cancelled;
          return (
            <li
              key={account.id}
              className="card-elevated min-w-0 rounded-3xl p-5"
              data-testid="reservation-account"
            >
              <div className="flex flex-wrap items-start justify-between gap-2">
                <AccountName id={account.id} name={account.name} editable={canAdd} />
                {(m.charged || m.cancelled) && (
                  <span
                    className={cn(
                      "rounded-full border px-2.5 py-0.5 text-[10px] uppercase tracking-widest",
                      m.charged
                        ? "border-ojo-ok/40 bg-ojo-ok/10 text-ojo-ok"
                        : "border-ojo-danger/40 bg-ojo-danger/10 text-ojo-danger"
                    )}
                  >
                    {t(
                      m.merged
                        ? "account.merged"
                        : m.charged
                          ? "account.charged"
                          : "account.cancelled"
                    )}
                  </span>
                )}
              </div>
              {lines.length === 0 ? (
                <p className="mt-3 text-sm text-ojo-cream/70">{t("account.empty")}</p>
              ) : (
                <ul className="mt-3 space-y-1.5 text-sm">
                  {lines.map((l) => (
                    <li
                      key={l.id}
                      className="flex items-start justify-between gap-3 text-ojo-cream/85"
                      data-testid="reservation-account-line"
                    >
                      <span className="min-w-0 flex-1 [overflow-wrap:anywhere]">
                        {l.quantity} × {l.name}
                        {l.variant_label ? ` · ${l.variant_label}` : ""}
                        {l.preordered && (
                          <span className="block text-xs text-ojo-gold/80">
                            {t("account.preordered")}
                          </span>
                        )}
                      </span>
                      <span className="flex-none tabular-nums text-ojo-cream/70">
                        {money(Number(l.subtotal))}
                      </span>
                      {canAdd &&
                        accounts.length > 1 &&
                        movableQuantity(account, l) > 0 && (
                          <button
                            type="button"
                            onClick={() => setMoving({ from: account, line: l })}
                            aria-label={t("account.move_for", { name: l.name })}
                            title={t("account.move_for", { name: l.name })}
                            className="-my-1 grid h-9 w-9 flex-none place-items-center rounded-xl border border-ojo-line text-ojo-cream/80 transition hover:border-ojo-gold/60 active:scale-95"
                            data-testid="reservation-move-item"
                          >
                            <ArrowRightLeft className="h-4 w-4" aria-hidden />
                          </button>
                        )}
                    </li>
                  ))}
                </ul>
              )}
              <dl className="mt-4 space-y-1 border-t border-ojo-line pt-3 text-sm">
                <div className="flex justify-between gap-3 text-ojo-cream/80">
                  <dt>{t("account.total")}</dt>
                  <dd className="tabular-nums">{money(m.total)}</dd>
                </div>
                <div className="flex justify-between gap-3 text-ojo-cream/80">
                  <dt className="min-w-0">{t("account.paid")}</dt>
                  <dd className="flex-none tabular-nums">{money(m.paid)}</dd>
                </div>
                <div className="flex justify-between gap-3 font-semibold text-ojo-cream">
                  <dt className="min-w-0">{t("account.due")}</dt>
                  <dd
                    className="flex-none tabular-nums"
                    data-testid="reservation-account-due"
                  >
                    {money(m.charged ? 0 : m.due)}
                  </dd>
                </div>
              </dl>
              <div className="mt-4 flex flex-wrap gap-2">
                {m.order && (
                  <Link href={`/admin/ordenes?pedido=${m.order.id}`} className={GOLD}>
                    {t("account.open_order")}
                  </Link>
                )}
                {canAdd && (
                  <button
                    type="button"
                    onClick={() => setAdding(account)}
                    className={BUTTON}
                    data-testid="reservation-add-items"
                  >
                    <Plus className="h-4 w-4" aria-hidden /> {t("account.add")}
                  </button>
                )}
                <AccountActions
                  account={account}
                  targets={canAdd ? mergeTargets(accounts, account) : []}
                  canCancel={canCancel && canCancelAccount({ status, accounts }, account)}
                />
              </div>
            </li>
          );
        })}
      </ul>
      {canAddAccount && (
        <div className="mt-4">
          <AddAccountForm reservationId={reservationId} />
        </div>
      )}
      {adding && (
        <AddItemsDialog account={adding} menu={menu} onClose={() => setAdding(null)} />
      )}
      {moving && (
        <MoveItemDialog
          line={moving.line}
          targets={moveTargets(accounts, moving.from)}
          max={movableQuantity(moving.from, moving.line)}
          onClose={() => setMoving(null)}
        />
      )}
    </>
  );
}
