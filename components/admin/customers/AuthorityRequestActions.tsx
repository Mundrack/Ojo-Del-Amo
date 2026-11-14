"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { Download, Eye, Upload } from "lucide-react";
import { toast } from "sonner";
import {
  decideAuthorityRequest,
  deliverAuthorityRequest,
  exportAuthorityRequest,
  openAuthorityFile,
  releaseAuthorityFile,
  uploadAuthorityFile,
} from "@/lib/services/customers";
import {
  DELIVERY_CHANNELS,
  exportFileName,
  requestAbilities,
  sha256Hex,
  type AuthorityRequest,
} from "@/lib/customers-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { BUTTON, FIELD } from "@/components/admin/customers/ui";

type Exported = { content: string; sha256: string; found: number; orders: number };

/**
 * Lo que puede hacerse con un requerimiento (G06): aprobar o rechazar con
 * nota, exportar lo pedido (el archivo se arma en la base, se comprueba su
 * huella aquí y se descarga), registrar la entrega con la huella, y el PDF
 * del oficio (subir, liberar, abrir con motivo). La base exige el permiso
 * y, para decidir, exportar y entregar, el segundo factor.
 */
export default function AuthorityRequestActions({
  request: r,
  abilities,
  canRelease,
}: {
  request: AuthorityRequest;
  abilities: ReturnType<typeof requestAbilities>;
  canRelease: boolean;
}) {
  const t = useTranslations("admin.management.customers.actions");
  const { busy, run, refresh } = useRpcRunner();
  const [note, setNote] = useState("");
  const [exported, setExported] = useState<Exported | null>(null);
  const [sha, setSha] = useState(r.last_export_sha256 ?? "");
  const [working, setWorking] = useState(false);

  async function doExport() {
    setWorking(true);
    const reply = await exportAuthorityRequest(r.id);
    setWorking(false);
    if (!reply.ok || !reply.content || !reply.sha256)
      return void toast.error(reply.message ?? t("failed"));
    if ((await sha256Hex(reply.content)) !== reply.sha256)
      return void toast.error(t("hash_mismatch"));
    const result = {
      content: reply.content,
      sha256: reply.sha256,
      found: reply.found ?? 0,
      orders: reply.orders ?? 0,
    };
    setExported(result);
    setSha(result.sha256);
    toast.success(t("exported", { found: result.found, orders: result.orders }));
    refresh();
  }

  function download() {
    if (!exported) return;
    const blob = new Blob([exported.content], { type: "application/json" });
    const a = document.createElement("a");
    a.href = URL.createObjectURL(blob);
    a.download = exportFileName(r.reference, new Date().toISOString());
    a.click();
    URL.revokeObjectURL(a.href);
  }

  async function deliver(form: HTMLFormElement) {
    const d = new FormData(form);
    await run(
      deliverAuthorityRequest({
        id: r.id,
        recipient: String(d.get("recipient") ?? ""),
        channel: String(d.get("channel") ?? ""),
        sha256: sha,
        notes: String(d.get("notes") ?? "") || null,
      }),
      t("delivered")
    );
  }

  async function upload(form: HTMLFormElement) {
    const file = new FormData(form).get("file");
    if (!(file instanceof File) || file.size === 0)
      return void toast.error(t("pick_file"));
    setWorking(true);
    const reply = await uploadAuthorityFile(r.id, file);
    setWorking(false);
    if (!reply.ok)
      return void toast.error(
        reply.message ?? t(reply.error === "not_deployed" ? "not_deployed" : "failed")
      );
    toast.success(t("uploaded"));
    form.reset();
    refresh();
  }

  async function openFile() {
    const { url, reply } = await openAuthorityFile(r.id, note);
    if (!url) return void toast.error(reply.message ?? t("failed"));
    window.open(url, "_blank", "noopener");
  }

  const disabled = busy || working;
  const anything =
    abilities.decide ||
    abilities.export ||
    abilities.deliver ||
    abilities.upload ||
    abilities.open;
  if (!anything && !(canRelease && r.file_status === "pending_scan")) return null;

  return (
    <div className="space-y-2 text-xs" data-testid="authority-actions">
      <input
        value={note}
        onChange={(e) => setNote(e.target.value)}
        placeholder={t("note")}
        aria-label={t("note")}
        maxLength={300}
        className={FIELD}
      />
      <div className="flex flex-wrap gap-2">
        {abilities.decide && (
          <>
            <button
              type="button"
              disabled={disabled}
              onClick={() =>
                void run(
                  decideAuthorityRequest({ id: r.id, approve: true, note }),
                  t("decided")
                )
              }
              className={`${BUTTON} border-ojo-gold/50 text-ojo-gold`}
            >
              {t("approve")}
            </button>
            <button
              type="button"
              disabled={disabled}
              onClick={() =>
                void run(
                  decideAuthorityRequest({ id: r.id, approve: false, note }),
                  t("decided")
                )
              }
              className={`${BUTTON} border-ojo-line text-ojo-cream/70 hover:text-ojo-ember`}
            >
              {t("reject")}
            </button>
          </>
        )}
        {abilities.export && (
          <button
            type="button"
            disabled={disabled}
            onClick={() => void doExport()}
            className={`${BUTTON} border-ojo-gold/50 text-ojo-gold`}
          >
            {t("export")}
          </button>
        )}
        {exported && (
          <button
            type="button"
            onClick={download}
            className={`${BUTTON} border-ojo-line text-ojo-cream/80`}
          >
            <Download className="h-3.5 w-3.5" /> {t("download")}
          </button>
        )}
        {abilities.open && (
          <button
            type="button"
            disabled={disabled}
            onClick={() => void openFile()}
            className={`${BUTTON} border-ojo-line text-ojo-cream/80`}
          >
            <Eye className="h-3.5 w-3.5" /> {t("open_file")}
          </button>
        )}
        {canRelease && r.file_status === "pending_scan" && (
          <button
            type="button"
            disabled={disabled}
            onClick={() =>
              void run(releaseAuthorityFile({ id: r.id, note }), t("released"))
            }
            className={`${BUTTON} border-ojo-line text-ojo-cream/80`}
          >
            {t("release")}
          </button>
        )}
      </div>
      {exported && (
        <p className="text-ojo-cream/70 break-all">
          {t("exported", { found: exported.found, orders: exported.orders })}{" "}
          <code data-testid="export-sha256">{exported.sha256}</code>
        </p>
      )}
      {abilities.deliver && (
        <form
          className="grid gap-2 sm:grid-cols-4 sm:items-end"
          data-testid="deliver-form"
          onSubmit={(ev) => {
            ev.preventDefault();
            void deliver(ev.currentTarget);
          }}
        >
          <label className="text-ojo-cream/70">
            {t("recipient")}
            <input
              name="recipient"
              required
              minLength={2}
              maxLength={120}
              className={FIELD}
            />
          </label>
          <label className="text-ojo-cream/70">
            {t("channel")}
            <select name="channel" className={FIELD} defaultValue="oficio">
              {DELIVERY_CHANNELS.map((c) => (
                <option key={c} value={c}>
                  {t(`channels.${c}`)}
                </option>
              ))}
            </select>
          </label>
          <label className="text-ojo-cream/70 sm:col-span-2">
            {t("sha256")}
            <input
              name="sha256"
              value={sha}
              onChange={(e) => setSha(e.target.value)}
              required
              className={FIELD}
              data-testid="deliver-sha256"
            />
          </label>
          <label className="text-ojo-cream/70 sm:col-span-3">
            {t("notes")}
            <input name="notes" maxLength={500} className={FIELD} />
          </label>
          <button
            type="submit"
            disabled={disabled}
            className={`${BUTTON} h-9 border-ojo-gold/50 text-ojo-gold`}
          >
            {t("deliver")}
          </button>
        </form>
      )}
      {abilities.upload && (
        <form
          className="flex flex-wrap items-center gap-2"
          data-testid="file-form"
          onSubmit={(ev) => {
            ev.preventDefault();
            void upload(ev.currentTarget);
          }}
        >
          <input
            name="file"
            type="file"
            accept="application/pdf,image/jpeg,image/png"
            className="text-ojo-cream/70"
            aria-label={t("file")}
          />
          <button
            type="submit"
            disabled={disabled}
            className={`${BUTTON} border-ojo-line text-ojo-cream/80`}
          >
            <Upload className="h-3.5 w-3.5" /> {t("upload")}
          </button>
        </form>
      )}
    </div>
  );
}
