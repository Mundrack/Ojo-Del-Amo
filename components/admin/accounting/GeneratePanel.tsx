"use client";

import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { formatDateKey, formatMoney } from "@/lib/utils";
import {
  defaultGenerateRange,
  mergeSyncResults,
  type PreviewData,
  type SyncResult,
} from "@/lib/accounting-auto-pure";
import { generateEntries, previewEntries } from "@/lib/services/accounting";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import {
  BUTTON,
  CARD,
  FIELD,
  LABEL,
  PRIMARY,
  TD_NUM,
} from "@/components/admin/accounting/ui";
import TableScroll from "@/components/admin/TableScroll";

/**
 * Generar y simular (G16b): los asientos automáticos de un rango nacen en
 * borrador (otra persona los aprueba); la simulación muestra cómo quedarían
 * sin escribir nada, también antes de poner la fecha de inicio. Generar va
 * por tandas: la base procesa un puñado de orígenes por llamada (en
 * producción cada consulta se corta a los 8 s) y devuelve un cursor; el
 * panel vuelve a llamar hasta que no quede más y recarga una sola vez.
 */
export default function GeneratePanel({
  today,
  hasStart,
  onGenerated,
}: {
  today: string;
  hasStart: boolean;
  onGenerated?: () => void;
}) {
  const t = useTranslations("admin.accounting.generate");
  const ts = useTranslations("admin.accounting");
  const locale = useLocale();
  const { busy, run } = useRpcRunner();
  const range = defaultGenerateRange(today);
  const [from, setFrom] = useState(range.from);
  const [to, setTo] = useState(range.to);
  const [batch, setBatch] = useState(0);
  const [last, setLast] = useState<SyncResult | null>(null);
  const [preview, setPreview] = useState<PreviewData | null>(null);
  const money = (n: number) => formatMoney(Number(n), locale);
  const working = busy || batch > 0;

  async function generate() {
    let acc: SyncResult | null = null;
    let after: string | null = null;
    let n = 0;
    do {
      n += 1;
      setBatch(n);
      const r = (await run(generateEntries(from, to, after), undefined, {
        refresh: false,
      })) as SyncResult | null;
      if (!r) {
        setBatch(0);
        return;
      }
      acc = mergeSyncResults(acc, r);
      after = r.next ?? null;
    } while (after);
    setBatch(0);
    setPreview(null);
    setLast(acc);
    onGenerated?.();
  }

  async function simulate() {
    const r = (await run(previewEntries(from, to))) as PreviewData | null;
    if (!r) return;
    setLast(null);
    setPreview(r);
  }

  return (
    <section className={`${CARD} space-y-3`} data-testid="accounting-generate">
      <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
      <p className="text-xs text-ojo-cream/70">{t("hint")}</p>
      {!hasStart && <p className="text-xs text-ojo-gold">{t("no_start_preview")}</p>}
      <div className="flex flex-wrap items-end gap-3">
        <label className={LABEL}>
          {t("from")}
          <input
            type="date"
            value={from}
            max={to}
            onChange={(e) => setFrom(e.target.value)}
            className={FIELD}
          />
        </label>
        <label className={LABEL}>
          {t("to")}
          <input
            type="date"
            value={to}
            min={from}
            max={today}
            onChange={(e) => setTo(e.target.value)}
            className={FIELD}
          />
        </label>
        <button
          type="button"
          disabled={working}
          onClick={() => void simulate()}
          className={BUTTON}
        >
          {t("preview")}
        </button>
        <button
          type="button"
          disabled={working || !hasStart}
          onClick={() => void generate()}
          className={PRIMARY}
        >
          {t("generate")}
        </button>
      </div>
      {batch > 0 && (
        <p className="text-xs text-ojo-cream/70" aria-live="polite">
          {t("progress", { n: batch })}
        </p>
      )}
      {last && <ResultLine result={last} />}
      {preview && (
        <div className="space-y-3" data-testid="accounting-preview">
          <h3 className="text-sm text-ojo-cream">{t("preview_title")}</h3>
          <ResultLine result={preview.result} />
          {preview.partial && (
            <p className="text-xs text-ojo-gold">{t("preview_partial")}</p>
          )}
          {preview.entries.length === 0 ? (
            <p className="text-sm text-ojo-cream/70">{t("preview_empty")}</p>
          ) : (
            <ul className="space-y-3">
              {preview.entries.map((e, i) => (
                <li
                  key={`${e.entry_date}-${i}`}
                  className="rounded-2xl border border-ojo-line/50 p-3"
                >
                  <p className="text-sm text-ojo-cream">
                    {formatDateKey(e.entry_date, locale)} · {ts(`families.${e.family}`)} ·{" "}
                    {e.memo}
                  </p>
                  {e.warnings.length > 0 && (
                    <ul className="mt-1 space-y-1 text-xs text-ojo-gold">
                      {e.warnings.map((w) => (
                        <li key={w}>{w}</li>
                      ))}
                    </ul>
                  )}
                  <TableScroll
                    label={t("entry_lines", {
                      date: formatDateKey(e.entry_date, locale),
                      memo: e.memo,
                    })}
                  >
                    <table className="mt-2 w-full text-xs">
                      <tbody>
                        {e.lines.map((l, j) => (
                          <tr key={j} className="border-t border-ojo-line/30">
                            <td className="py-1 pr-2">
                              {l.code} {l.name}
                              {l.branch ? ` · ${l.branch}` : ""}
                            </td>
                            <td className={TD_NUM}>
                              {Number(l.debit) > 0 ? money(l.debit) : ""}
                            </td>
                            <td className={TD_NUM}>
                              {Number(l.credit) > 0 ? money(l.credit) : ""}
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </TableScroll>
                </li>
              ))}
            </ul>
          )}
        </div>
      )}
    </section>
  );
}

/** Lo que dejó una corrida: cuántos orígenes cambiaron, cuántos no y cuántos fallaron. */
function ResultLine({ result }: { result: SyncResult }) {
  const t = useTranslations("admin.accounting.generate");
  if (!result.ok) return <p className="text-xs text-ojo-ember">{result.message}</p>;
  return (
    <p className="text-xs text-ojo-cream/80" data-testid="generate-result">
      {t("generated", {
        synced: result.synced ?? 0,
        unchanged: result.unchanged ?? 0,
        errors: result.error_count ?? 0,
        drafts: result.drafts ?? 0,
      })}
    </p>
  );
}
