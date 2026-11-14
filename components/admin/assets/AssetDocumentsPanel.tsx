"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { Eye, Trash2, Upload } from "lucide-react";
import { toast } from "sonner";
import { formatDate } from "@/lib/utils";
import { ASSET_DOC_TYPES, type AssetDocument } from "@/lib/assets-pure";
import {
  discardAssetDocument,
  openAssetDocument,
  releaseAssetDocument,
  uploadAssetDocument,
} from "@/lib/services/asset-documents";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { BUTTON, CARD, FIELD, LABEL } from "@/components/admin/accounting/ui";

const SMALL =
  "inline-flex items-center gap-1 rounded-full border px-3 py-1 text-xs disabled:opacity-50";

/**
 * Los documentos de un bien (G15b): factura, fotos, garantía, acta de baja
 * o denuncia. Subir prepara, sube a una URL firmada y deja el archivo «en
 * revisión»; el dueño lo libera; abrir pide un motivo (deja huella, 60 s);
 * descartar lo manda a borrar.
 */
export default function AssetDocumentsPanel({
  assetId,
  documents,
  canManage,
  canRelease,
}: {
  assetId: string;
  documents: AssetDocument[];
  canManage: boolean;
  canRelease: boolean;
}) {
  const t = useTranslations("admin.assets.documents");
  const locale = useLocale();
  const router = useRouter();
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const [uploading, setUploading] = useState(false);
  const [note, setNote] = useState("");

  async function upload(form: HTMLFormElement) {
    const d = new FormData(form);
    const file = d.get("file");
    if (!(file instanceof File) || file.size === 0)
      return void toast.error(t("pick_file"));
    setUploading(true);
    const r = await uploadAssetDocument({
      asset_id: assetId,
      doc_type: String(d.get("doc_type") ?? "other"),
      file,
    });
    setUploading(false);
    if (!r.ok) return void toast.error(r.message ?? t(`errors.${r.error ?? "other"}`));
    toast.success(t("uploaded"));
    form.reset();
    router.refresh();
  }

  async function open(id: string) {
    const { url, reply } = await openAssetDocument(id, note);
    if (!url) return void toast.error(reply.message ?? t("failed"));
    window.open(url, "_blank", "noopener");
  }

  async function discard(id: string) {
    const ok = await ask({
      message: t("discard_confirm"),
      danger: true,
      okLabel: t("discard"),
    });
    if (ok) await run(discardAssetDocument({ id, note }), t("discarded"));
  }

  return (
    <section className={`${CARD} space-y-3`} data-testid="asset-documents">
      <h3 className="font-display text-xl text-ojo-cream">{t("title")}</h3>
      {canManage && (
        <form
          className="flex flex-wrap items-end gap-3"
          onSubmit={(e) => {
            e.preventDefault();
            void upload(e.currentTarget);
          }}
        >
          <label className={LABEL}>
            {t("type")}
            <select name="doc_type" className={FIELD} defaultValue="invoice">
              {ASSET_DOC_TYPES.map((k) => (
                <option key={k} value={k}>
                  {t(`types.${k}`)}
                </option>
              ))}
            </select>
          </label>
          <label className={LABEL}>
            {t("file")}
            <input
              type="file"
              name="file"
              accept="application/pdf,image/jpeg,image/png"
              className="block text-xs text-ojo-cream/80"
            />
          </label>
          <button
            type="submit"
            disabled={uploading}
            className={`${BUTTON} inline-flex items-center gap-1`}
          >
            <Upload className="w-3 h-3" aria-hidden /> {t("upload")}
          </button>
        </form>
      )}
      {documents.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("empty")}</p>
      ) : (
        <>
          <label className={LABEL}>
            {t("reason")}
            <input
              value={note}
              onChange={(e) => setNote(e.target.value)}
              className={FIELD}
              maxLength={200}
              placeholder={t("reason_placeholder")}
            />
          </label>
          <ul className="space-y-2 text-sm">
            {documents.map((d) => (
              <li
                key={d.id}
                className="flex flex-wrap items-center justify-between gap-2 rounded-2xl border border-ojo-line/40 px-3 py-2"
              >
                <div>
                  <p className="text-ojo-cream">
                    {t(`types.${d.doc_type}`)} · {d.file_name}
                  </p>
                  <p className="text-xs text-ojo-cream/70">
                    {t(`statuses.${d.status}`)} · {formatDate(d.uploaded_at, locale)}
                    {d.status_note ? ` · ${d.status_note}` : ""}
                  </p>
                </div>
                <div className="flex gap-2">
                  {d.status === "clean" && (
                    <button
                      type="button"
                      onClick={() => void open(d.id)}
                      className={`${SMALL} border-ojo-gold/50 text-ojo-gold`}
                    >
                      <Eye className="w-3 h-3" aria-hidden /> {t("open")}
                    </button>
                  )}
                  {d.status === "pending_scan" && canRelease && (
                    <button
                      type="button"
                      disabled={busy}
                      onClick={() =>
                        void run(releaseAssetDocument({ id: d.id, note }), t("released"))
                      }
                      className={`${SMALL} border-ojo-gold/50 text-ojo-gold`}
                    >
                      {t("release")}
                    </button>
                  )}
                  {canManage && (d.status === "pending_scan" || d.status === "clean") && (
                    <button
                      type="button"
                      disabled={busy}
                      onClick={() => void discard(d.id)}
                      className={`${SMALL} border-ojo-ember/60 text-ojo-ember`}
                    >
                      <Trash2 className="w-3 h-3" aria-hidden /> {t("discard")}
                    </button>
                  )}
                </div>
              </li>
            ))}
          </ul>
        </>
      )}
    </section>
  );
}
