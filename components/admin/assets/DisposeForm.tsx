"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { DISPOSAL_KINDS, type DisposalKind } from "@/lib/assets-pure";
import { disposeAsset } from "@/lib/services/assets";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { BUTTON, CARD, DANGER, FIELD, LABEL } from "@/components/admin/accounting/ui";

/**
 * Dar de baja un bien (G15b): venta (con factura y a qué cuenta entra el
 * dinero), desecho, donación, robo o siniestro (con denuncia). La base pide
 * los meses anteriores cerrados y congela las cifras; no se deshace.
 */
export default function DisposeForm({
  assetId,
  code,
  today,
  accounts,
}: {
  assetId: string;
  code: string;
  today: string;
  accounts: { id: string; code: string; name: string }[];
}) {
  const t = useTranslations("admin.assets.dispose");
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const [open, setOpen] = useState(false);
  const [kind, setKind] = useState<DisposalKind>("sale");
  const [date, setDate] = useState(today);
  const [price, setPrice] = useState("");
  const [account, setAccount] = useState("");
  const [invoice, setInvoice] = useState("");
  const [report, setReport] = useState("");
  const [notes, setNotes] = useState("");

  async function submit() {
    const ok = await ask({
      message: t("confirm", { code }),
      danger: true,
      okLabel: t("submit"),
    });
    if (!ok) return;
    const r = await run(
      disposeAsset({
        id: assetId,
        kind,
        disposed_on: date,
        sale_price: kind === "sale" ? Number(price || 0) : 0,
        counterpart_account_id: kind === "sale" && account ? account : null,
        invoice_number: invoice || null,
        police_report: report || null,
        notes: notes || null,
      }),
      t("done")
    );
    if (r) setOpen(false);
  }

  if (!open)
    return (
      <div>
        <button
          type="button"
          onClick={() => setOpen(true)}
          className={DANGER}
          data-testid="asset-dispose-open"
        >
          {t("open")}
        </button>
      </div>
    );
  return (
    <form
      className={`${CARD} space-y-3`}
      onSubmit={(e) => {
        e.preventDefault();
        void submit();
      }}
      data-testid="asset-dispose-form"
    >
      <h3 className="font-display text-xl text-ojo-cream">{t("title", { code })}</h3>
      <p className="text-xs text-ojo-cream/70">{t("hint")}</p>
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
        <label className={LABEL}>
          {t("kind")}
          <select
            value={kind}
            onChange={(e) => setKind(e.target.value as DisposalKind)}
            className={FIELD}
          >
            {DISPOSAL_KINDS.map((k) => (
              <option key={k} value={k}>
                {t(`kinds.${k}`)}
              </option>
            ))}
          </select>
        </label>
        <label className={LABEL}>
          {t("date")}
          <input
            type="date"
            value={date}
            max={today}
            onChange={(e) => setDate(e.target.value)}
            className={FIELD}
            required
          />
        </label>
        {kind === "sale" && (
          <>
            <label className={LABEL}>
              {t("price")}
              <input
                type="number"
                inputMode="decimal"
                step="0.01"
                min="0"
                value={price}
                onChange={(e) => setPrice(e.target.value)}
                className={FIELD}
                required
              />
            </label>
            <label className={LABEL}>
              {t("account")}
              <select
                value={account}
                onChange={(e) => setAccount(e.target.value)}
                className={FIELD}
              >
                <option value="">{t("account_suspense")}</option>
                {accounts.map((a) => (
                  <option key={a.id} value={a.id}>
                    {a.code} {a.name}
                  </option>
                ))}
              </select>
            </label>
            <label className={LABEL}>
              {t("invoice")}
              <input
                value={invoice}
                onChange={(e) => setInvoice(e.target.value)}
                className={FIELD}
                maxLength={30}
              />
            </label>
          </>
        )}
        {(kind === "theft" || kind === "loss") && (
          <label className={LABEL}>
            {t("report")}
            <input
              value={report}
              onChange={(e) => setReport(e.target.value)}
              className={FIELD}
              maxLength={80}
              required
            />
          </label>
        )}
        <label className={`${LABEL} sm:col-span-2 lg:col-span-3`}>
          {t("notes")}
          <textarea
            value={notes}
            onChange={(e) => setNotes(e.target.value)}
            className={`${FIELD} h-20 py-2`}
            maxLength={500}
          />
        </label>
      </div>
      <div className="flex gap-2">
        <button
          type="submit"
          disabled={busy}
          className={DANGER}
          data-testid="asset-dispose-submit"
        >
          {t("submit")}
        </button>
        <button type="button" onClick={() => setOpen(false)} className={BUTTON}>
          {t("cancel")}
        </button>
      </div>
    </form>
  );
}
