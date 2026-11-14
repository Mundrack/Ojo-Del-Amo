"use client";

import { useTranslations } from "next-intl";
import { closeAssetYear } from "@/lib/services/assets";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { PRIMARY } from "@/components/admin/accounting/ui";

/**
 * El cierre del ejercicio de activos (G15b, assets.close): la base pide
 * diciembre cerrado en la depreciación (asset_year_ready, lote 4 p3) y
 * calcula el impuesto diferido por bien. No se deshace, así que pregunta
 * antes con el cuadro del panel (G02b).
 */
export default function CloseYearButton({ year }: { year: number }) {
  const t = useTranslations("admin.assets.reports");
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();

  async function close() {
    const ok = await ask({
      message: t("close_confirm", { year }),
      danger: true,
      okLabel: t("close_button", { year }),
    });
    if (ok) await run(closeAssetYear(year), t("closed"));
  }

  return (
    <button
      type="button"
      disabled={busy}
      onClick={() => void close()}
      className={PRIMARY}
      data-testid="assets-close-year"
    >
      {t("close_button", { year })}
    </button>
  );
}
