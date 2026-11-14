"use client";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { formatDate } from "@/lib/utils";
import { ASSET_CODE_EXAMPLE } from "@/lib/assets-pure";
import type { AssetCountData } from "@/lib/assets-reports-pure";
import { closeAssetCount, scanAsset, startAssetCount } from "@/lib/services/assets";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import AssetCountStart from "@/components/admin/assets/AssetCountStart";
import {
  BUTTON,
  CARD,
  DANGER,
  FIELD,
  LABEL,
  PRIMARY,
  TH,
} from "@/components/admin/accounting/ui";
import TableScroll from "@/components/admin/TableScroll";

/**
 * La toma física (G15b): una a la vez. Se marca cada bien visto escribiendo
 * su código (o abriendo el QR de su etiqueta) o desde la lista de lo que
 * falta; al cerrar, lo que no se vio queda como faltante en su historia.
 */
export default function AssetCountPanel({
  data,
  branches,
  today,
  autoCode,
}: {
  data: AssetCountData;
  branches: { id: string; name: string }[];
  today: string;
  autoCode: string | null;
}) {
  const t = useTranslations("admin.assets.count");
  const locale = useLocale();
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const [code, setCode] = useState("");
  const [condition, setCondition] = useState("ok");
  const [note, setNote] = useState("");
  const scanned = useRef<string | null>(null);
  const count = data.count;

  useEffect(() => {
    if (!autoCode || !count || scanned.current === autoCode) return;
    scanned.current = autoCode;
    void run(scanAsset({ code: autoCode }), t("scanned", { code: autoCode }));
    // Solo cuando llega un código por el QR; `run` recarga la pantalla.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [autoCode, count?.id]);

  async function scan(payload: Record<string, string>) {
    const r = (await run(scanAsset({ ...payload, condition, note: note || null }))) as {
      already?: boolean;
      code?: string;
    } | null;
    if (!r) return;
    toast.success(
      r.already
        ? t("already", { code: r.code ?? "" })
        : t("scanned", { code: r.code ?? "" })
    );
    setCode("");
  }

  async function close() {
    const ok = await ask({
      message: t("close_confirm", { pending: count?.pending.length ?? 0 }),
      danger: true,
      okLabel: t("close"),
    });
    if (!ok) return;
    const r = (await run(closeAssetCount())) as {
      found?: number;
      missing?: number;
    } | null;
    if (r) toast.success(t("closed", { found: r.found ?? 0, missing: r.missing ?? 0 }));
  }

  if (!count)
    return (
      <div className="space-y-6" data-testid="assets-count">
        <AssetCountStart
          data={data}
          branches={branches}
          today={today}
          busy={busy}
          onStart={(p) => void run(startAssetCount(p), t("started"))}
        />
      </div>
    );

  return (
    <div className="space-y-6" data-testid="assets-count">
      <section className={`${CARD} space-y-3`}>
        <h2 className="font-display text-xl text-ojo-cream">
          {t("open_title", {
            year: count.fiscal_year,
            branch: count.branch ?? t("all_branches"),
          })}
        </h2>
        <p className="text-xs text-ojo-cream/70">
          {t("open_since", {
            date: formatDate(count.started_at, locale),
            seen: count.seen.length,
            pending: count.pending.length,
          })}
        </p>
        {data.can_manage && (
          <form
            className="flex flex-wrap items-end gap-3"
            onSubmit={(e) => {
              e.preventDefault();
              if (code.trim()) void scan({ code: code.trim() });
            }}
          >
            <label className={LABEL}>
              {t("code")}
              <input
                value={code}
                onChange={(e) => setCode(e.target.value)}
                className={FIELD}
                placeholder={ASSET_CODE_EXAMPLE}
                maxLength={10}
                autoFocus
              />
            </label>
            <label className={LABEL}>
              {t("condition")}
              <select
                value={condition}
                onChange={(e) => setCondition(e.target.value)}
                className={FIELD}
              >
                <option value="ok">{t("condition_ok")}</option>
                <option value="damaged">{t("condition_damaged")}</option>
              </select>
            </label>
            <label className={LABEL}>
              {t("note")}
              <input
                value={note}
                onChange={(e) => setNote(e.target.value)}
                className={FIELD}
                maxLength={200}
              />
            </label>
            <button
              type="submit"
              disabled={busy}
              className={PRIMARY}
              data-testid="assets-count-scan"
            >
              {t("mark_seen")}
            </button>
          </form>
        )}
        <div className="flex flex-wrap gap-2">
          <Link
            href="/admin/activos/toma-fisica?etiquetas=all"
            className={`${BUTTON} inline-flex items-center`}
          >
            {t("labels")}
          </Link>
          {data.can_manage && (
            <button
              type="button"
              disabled={busy}
              onClick={() => void close()}
              className={DANGER}
              data-testid="assets-count-close"
            >
              {t("close")}
            </button>
          )}
        </div>
      </section>
      <section className={`${CARD} space-y-2`} data-testid="assets-count-pending">
        <h3 className="font-display text-lg text-ojo-cream">
          {t("pending_title", { n: count.pending.length })}
        </h3>
        {count.pending.length === 0 ? (
          <p className="text-sm text-ojo-cream/70">{t("nothing_pending")}</p>
        ) : (
          <TableScroll label={t("pending_title", { n: count.pending.length })}>
            <table className="w-full text-sm">
              <thead className="text-xs text-ojo-cream/70">
                <tr>
                  <th className={TH}>{t("col_asset")}</th>
                  <th className={TH}>{t("col_branch")}</th>
                  <th className={TH}>{t("col_location")}</th>
                  <th className={TH}></th>
                </tr>
              </thead>
              <tbody>
                {count.pending.map((a) => (
                  <tr key={a.asset_id} className="border-t border-ojo-line/30">
                    <td className="py-1 pr-2">
                      {a.code} · {a.name}
                    </td>
                    <td className="py-1 pr-2">{a.branch}</td>
                    <td className="py-1 pr-2">{a.location ?? "—"}</td>
                    <td className="py-1 text-right">
                      {data.can_manage && (
                        <button
                          type="button"
                          disabled={busy}
                          onClick={() => void scan({ asset_id: a.asset_id })}
                          className="text-xs text-ojo-gold hover:underline"
                        >
                          {t("mark_seen")}
                        </button>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </TableScroll>
        )}
      </section>
      <section className={`${CARD} space-y-2`} data-testid="assets-count-seen">
        <h3 className="font-display text-lg text-ojo-cream">
          {t("seen_title", { n: count.seen.length })}
        </h3>
        {count.seen.length > 0 && (
          <ul className="text-sm text-ojo-cream/80">
            {count.seen.map((a) => (
              <li key={a.asset_id}>
                {a.code} · {a.name} · {a.branch} ·{" "}
                {a.seen_at ? formatDate(a.seen_at, locale) : ""}
                {a.condition === "damaged" && (
                  <span className="ml-2 text-ojo-ember">{t("condition_damaged")}</span>
                )}
                {a.note ? ` · ${a.note}` : ""}
              </li>
            ))}
          </ul>
        )}
      </section>
    </div>
  );
}
