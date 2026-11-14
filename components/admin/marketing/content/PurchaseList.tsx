"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import type { ContentPurchase } from "@/lib/content-pure";
import { markPurchase } from "@/lib/services/content";
import { formatQuantity } from "@/lib/utils";

/**
 * Compras sugeridas de la semana (H23a): la cantidad la calculó SQL (H21) y
 * el porqué una plantilla (H22). El equipo las marca como compradas o
 * descartadas; nada se compra solo.
 */
export default function PurchaseList({ purchases }: { purchases: ContentPurchase[] }) {
  const t = useTranslations("admin.content");
  // B7.6: la cantidad con el formato del idioma del panel.
  const locale = useLocale();
  const router = useRouter();
  const [busy, setBusy] = useState<string | null>(null);

  async function mark(id: string, status: ContentPurchase["status"]) {
    setBusy(id);
    const { result, error } = await markPurchase(id, status);
    setBusy(null);
    if (error) return toast.error(friendlyError(error));
    if (!result?.ok) return toast.error(result?.message ?? t("failed"));
    toast.success(t(`purchase_marked.${status}`));
    router.refresh();
  }

  if (purchases.length === 0) {
    return <p className="text-sm text-ojo-cream/70">{t("no_purchases")}</p>;
  }
  return (
    <ul className="divide-y divide-ojo-line/60" data-testid="purchase-list">
      {purchases.map((p) => (
        <li key={p.id} className="py-3 flex flex-wrap items-start justify-between gap-3">
          <div className="min-w-0 flex-1">
            <p className="text-sm text-ojo-cream">
              {formatQuantity(p.suggested_qty, locale, p.unit)} · {p.name}
            </p>
            {p.reason && (
              <p className="mt-1 text-xs text-ojo-cream/70 whitespace-pre-line">
                {p.reason}
              </p>
            )}
          </div>
          <div className="flex items-center gap-2 text-xs">
            <span className="text-ojo-muted" data-testid="purchase-status">
              {t(`purchase_status.${p.status}`)}
            </span>
            {p.status === "sugerida" ? (
              (["comprada", "descartada"] as const).map((s) => (
                <button
                  key={s}
                  type="button"
                  disabled={busy === p.id}
                  onClick={() => mark(p.id, s)}
                  className="rounded-full border border-ojo-line hover:border-ojo-gold px-3 py-1.5 text-ojo-cream/85 disabled:opacity-50"
                >
                  {t(`purchase_actions.${s}`)}
                </button>
              ))
            ) : (
              <button
                type="button"
                disabled={busy === p.id}
                onClick={() => mark(p.id, "sugerida")}
                className="text-ojo-gold hover:underline disabled:opacity-50"
              >
                {t("purchase_actions.sugerida")}
              </button>
            )}
          </div>
        </li>
      ))}
    </ul>
  );
}
