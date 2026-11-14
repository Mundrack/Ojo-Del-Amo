"use client";

import { useEffect, useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { Bike } from "lucide-react";
import { logError } from "@/lib/log";
import { useModuleEnabled } from "@/lib/order-flow/use-module-enabled";
import { fetchDeliveryCosts, type DeliveryCosts } from "@/lib/services/delivery";
import { formatMoney, startOfMonth, toEcuadorDateKey } from "@/lib/utils";

/**
 * Envíos del mes (H17 y DR22): lo cobrado a los clientes por envío, lo
 * pagado a los motorizados y el margen, por motorizado. Lo cobrado ya está en
 * las ventas (es parte del total del pedido); el costo de los motorizados se
 * muestra aparte y **no** cambia la utilidad (docs/05).
 */
export default function DeliveryCostsCard() {
  const t = useTranslations("admin.delivery_costs");
  const locale = useLocale();
  const enabled = useModuleEnabled("module_envios");
  const [costs, setCosts] = useState<DeliveryCosts | null>(null);

  useEffect(() => {
    let active = true;
    const from = toEcuadorDateKey(startOfMonth());
    const to = toEcuadorDateKey(new Date());
    fetchDeliveryCosts(from, to).then(({ result, error }) => {
      if (!active) return;
      if (error || !result?.ok) {
        if (error) logError("finanzas.envios", error);
        return;
      }
      setCosts(result);
    });
    return () => {
      active = false;
    };
  }, []);

  if (!costs || (!enabled && costs.deliveries === 0)) return null;

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6"
      data-testid="delivery-costs"
    >
      <p className="inline-flex items-center gap-2 text-[10px] tracking-[0.3em] uppercase text-ojo-gold">
        <Bike className="w-3.5 h-3.5" /> {t("title")}
      </p>
      <div className="mt-3 grid gap-3 grid-cols-2 sm:grid-cols-5">
        <Stat label={t("deliveries")} value={String(costs.deliveries)} />
        <Stat
          label={t("charged")}
          value={formatMoney(Number(costs.charged ?? 0), locale)}
        />
        <Stat label={t("cost")} value={formatMoney(Number(costs.cost), locale)} />
        <Stat
          label={t("margin")}
          value={formatMoney(Number(costs.charged ?? 0) - Number(costs.cost), locale)}
        />
        <Stat label={t("unpaid")} value={formatMoney(Number(costs.unpaid), locale)} />
      </div>
      {costs.drivers.length > 0 && (
        <ul className="mt-4 divide-y divide-ojo-line/60 text-sm">
          {costs.drivers.map((d) => (
            <li
              key={d.alias}
              className="flex justify-between gap-3 py-2 text-ojo-cream/80"
            >
              <span>
                {d.alias} · {t("trips", { count: d.deliveries })}
              </span>
              <span>
                {formatMoney(Number(d.cost), locale)}
                {Number(d.unpaid) > 0 && (
                  <span className="text-ojo-warn">
                    {" "}
                    · {t("owed", { amount: formatMoney(Number(d.unpaid), locale) })}
                  </span>
                )}
              </span>
            </li>
          ))}
        </ul>
      )}
      <p className="mt-3 text-[11px] text-ojo-cream/65">{t("note")}</p>
    </section>
  );
}

function Stat({ label, value }: { label: string; value: string }) {
  return (
    <div className="rounded-2xl border border-ojo-line/70 p-3">
      <p className="text-[10px] tracking-widest uppercase text-ojo-muted">{label}</p>
      <p className="mt-1 font-display text-xl text-ojo-cream">{value}</p>
    </div>
  );
}
