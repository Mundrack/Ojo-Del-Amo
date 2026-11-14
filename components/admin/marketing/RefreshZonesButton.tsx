"use client";

import { useTranslations } from "next-intl";
import { RefreshCw } from "lucide-react";
import { refreshZoneStats } from "@/lib/services/zones";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";

/** Refresca a pedido los agregados por sector (H20); de noche lo hace pg_cron. */
export default function RefreshZonesButton() {
  const t = useTranslations("admin.marketing.sectors");
  const { busy, run } = useRpcRunner();
  return (
    <button
      type="button"
      disabled={busy}
      onClick={() => void run(refreshZoneStats(), t("refreshed"))}
      className="inline-flex items-center gap-2 rounded-full border border-ojo-gold/50 px-3 py-1 text-xs text-ojo-gold disabled:opacity-50"
      data-testid="zones-refresh"
    >
      <RefreshCw className="w-3 h-3" aria-hidden /> {t("refresh")}
    </button>
  );
}
