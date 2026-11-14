"use client";

import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { formatMoney } from "@/lib/utils";
import { closeDepreciationMonth } from "@/lib/services/assets";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { PRIMARY } from "@/components/admin/accounting/ui";

interface CloseResult {
  lines?: number;
  catch_up?: number;
  book_total?: number;
  deductible_total?: number;
}

/**
 * Cerrar la depreciación del mes que sigue (G15a, assets.close). La base
 * exige el orden (sin saltos) y que el mes haya terminado; muestra cuántas
 * líneas quedaron y cuántas pusieron al día un bien registrado tarde. No se
 * deshace, así que pregunta antes (G02b).
 */
export default function CloseMonthButton({
  period,
  label,
}: {
  period: string;
  label: string;
}) {
  const t = useTranslations("admin.assets.summary");
  const locale = useLocale();
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const [result, setResult] = useState<CloseResult | null>(null);

  async function close() {
    const ok = await ask({
      message: t("close_confirm", { month: label }),
      danger: true,
      okLabel: t("close_button", { month: label }),
    });
    if (!ok) return;
    const r = (await run(
      closeDepreciationMonth(period),
      t("closed")
    )) as CloseResult | null;
    if (r) setResult(r);
  }

  return (
    <div className="space-y-2">
      <button
        type="button"
        disabled={busy}
        onClick={() => void close()}
        className={PRIMARY}
        data-testid="assets-close-month"
      >
        {t("close_button", { month: label })}
      </button>
      {result && (
        <p className="text-xs text-ojo-cream/80" data-testid="assets-close-result">
          {t("close_result", {
            lines: result.lines ?? 0,
            catchUp: result.catch_up ?? 0,
            book: formatMoney(Number(result.book_total ?? 0), locale),
            deductible: formatMoney(Number(result.deductible_total ?? 0), locale),
          })}
        </p>
      )}
    </div>
  );
}
