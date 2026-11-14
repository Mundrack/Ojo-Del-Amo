"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { generateFilingFile } from "@/lib/services/compliance";
import { decodeBase64, type GeneratedFileReply } from "@/lib/tax-filings-pure";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

const REASON_MIN = 5;
const REASON_MAX = 200;

/**
 * El archivo de una declaración aprobada (G14b): el anexo RDEP comprimido o
 * el CSV de Salarios en Línea. Lo arma la Edge Function con los datos
 * congelados y la base guarda su huella; generarlo pide para qué (las filas
 * llevan cédulas y montos) y queda en la bitácora. Subirlo al portal lo
 * hace la persona.
 */
export default function FilingFileBox({
  filingId,
  storedSha256,
}: {
  filingId: string;
  storedSha256: string | null;
}) {
  const t = useTranslations("admin.hr.filings.file");
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [sha, setSha] = useState(storedSha256);

  async function generate() {
    setBusy(true);
    // El botón nunca se queda en «Generando…» (critic-7).
    const r = await generateFilingFile(filingId, reason)
      .catch(() => ({ ok: false, error: "network" }) as GeneratedFileReply)
      .finally(() => setBusy(false));
    if (!r.ok || !r.base64 || !r.name) {
      const details = r.details?.length ? ` (${r.details.join(", ")})` : "";
      return void toast.error(`${r.message ?? t("failed")}${details}`);
    }
    const blob = new Blob([decodeBase64(r.base64)], { type: r.mime });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = r.name;
    a.click();
    URL.revokeObjectURL(url);
    setSha(r.sha256 ?? null);
    toast.success(t("generated"));
  }

  return (
    <div className="space-y-2 text-xs" data-testid="filing-generate">
      <p className="text-ojo-cream/80">{t("help")}</p>
      <div className="flex flex-wrap items-end gap-2">
        <input
          value={reason}
          maxLength={REASON_MAX}
          onChange={(e) => setReason(e.target.value)}
          placeholder={t("reason")}
          aria-label={t("reason")}
          className={`${FIELD} h-8 max-w-sm`}
        />
        <button
          type="button"
          disabled={busy || reason.trim().length < REASON_MIN}
          onClick={() => void generate()}
          className="h-8 px-3 rounded-full border text-xs disabled:opacity-50 border-ojo-gold/50 text-ojo-gold"
        >
          {busy ? t("generating") : t("generate")}
        </button>
      </div>
      {sha && <p className="break-all text-ojo-cream/70">{t("fingerprint", { sha })}</p>}
    </div>
  );
}
