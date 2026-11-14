"use client";

import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { Loader2, Search } from "lucide-react";
import { toast } from "sonner";
import { openCustomerRecord, searchCustomers } from "@/lib/services/customers";
import { failureMessage } from "@/lib/services/settings";
import type { CustomerHit, CustomerRecord } from "@/lib/customers-pure";
import { formatDate } from "@/lib/utils";
import CustomerRecordView from "@/components/admin/customers/CustomerRecordView";
import { BUTTON, FIELD } from "@/components/admin/customers/ui";

/**
 * Buscar a un cliente registrado (G06): por nombre, correo, teléfono o
 * cédula exacta. Abrir una ficha pide el motivo y deja huella en la
 * bitácora (quién, cuándo, qué cliente); la base vuelve a exigir el permiso.
 */
export default function CustomerSearch() {
  const t = useTranslations("admin.management.customers.search");
  const locale = useLocale();
  const [q, setQ] = useState("");
  const [reason, setReason] = useState("");
  const [hits, setHits] = useState<CustomerHit[] | null>(null);
  const [record, setRecord] = useState<CustomerRecord | null>(null);
  const [busy, setBusy] = useState(false);

  async function search() {
    setBusy(true);
    const { hits: found, reply } = await searchCustomers(q);
    setBusy(false);
    const failure = failureMessage(reply);
    if (failure) return void toast.error(failure);
    setHits(found);
  }

  async function open(id: string) {
    setBusy(true);
    const { record: r, reply } = await openCustomerRecord(id, reason);
    setBusy(false);
    const failure = failureMessage(reply);
    if (failure) return void toast.error(failure);
    setRecord(r);
  }

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="customer-search"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
      <form
        className="grid gap-3 sm:grid-cols-[1fr_1fr_auto] sm:items-end"
        onSubmit={(ev) => {
          ev.preventDefault();
          void search();
        }}
      >
        <label className="text-xs text-ojo-cream/70">
          {t("label")}
          <input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            minLength={2}
            maxLength={80}
            required
            className={FIELD}
          />
        </label>
        <label className="text-xs text-ojo-cream/70">
          {t("reason")}
          <input
            value={reason}
            onChange={(e) => setReason(e.target.value)}
            maxLength={200}
            className={FIELD}
          />
        </label>
        <button
          type="submit"
          disabled={busy}
          className={`${BUTTON} h-10 border-ojo-gold/50 text-ojo-gold`}
        >
          {busy ? (
            <Loader2 className="h-4 w-4 animate-spin" />
          ) : (
            <Search className="h-4 w-4" />
          )}
          {t("button")}
        </button>
      </form>
      {hits && hits.length === 0 && (
        <p className="text-sm text-ojo-cream/70">{t("empty")}</p>
      )}
      {hits && hits.length > 0 && (
        <ul className="divide-y divide-ojo-line/60 text-sm" data-testid="customer-hits">
          {hits.map((h) => (
            <li key={h.id} className="py-2 flex flex-wrap items-center gap-2">
              <span className="flex-1 min-w-[12rem] text-ojo-cream/85">
                {h.full_name ?? "—"}
                <span className="block text-xs text-ojo-cream/65">
                  {[h.email, h.phone].filter(Boolean).join(" · ")}
                  {" · "}
                  {h.orders > 0
                    ? `${t("orders", { count: h.orders })}${
                        h.last_order
                          ? `, ${t("last_order", { date: formatDate(h.last_order, locale) })}`
                          : ""
                      }`
                    : t("no_orders")}
                </span>
              </span>
              <button
                type="button"
                disabled={busy}
                onClick={() => void open(h.id)}
                className={`${BUTTON} border-ojo-line text-ojo-cream/80`}
              >
                {t("open")}
              </button>
            </li>
          ))}
        </ul>
      )}
      {record && <CustomerRecordView record={record} onClose={() => setRecord(null)} />}
    </section>
  );
}
