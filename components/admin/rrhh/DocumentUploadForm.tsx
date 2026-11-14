"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, Upload } from "lucide-react";
import { toast } from "sonner";
import { saveDocumentType, uploadEmployeeDocument } from "@/lib/services/rrhh-documents";
import { failureMessage } from "@/lib/services/settings";
import type { DocumentType } from "@/lib/rrhh-pure";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

/**
 * Subir un documento del empleado (G10): PDF, JPEG o PNG de hasta 10 MB.
 * Del certificado médico se piden fechas y días, nunca el diagnóstico. El
 * archivo queda «en revisión» hasta que se libera.
 */
export default function DocumentUploadForm({
  employeeId,
  types,
}: {
  employeeId: string;
  types: DocumentType[];
}) {
  const t = useTranslations("admin.hr.documents");
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [typeId, setTypeId] = useState(types[0]?.id ?? "");
  const medical = types.find((x) => x.id === typeId)?.code === "certificado_medico";

  async function submit(form: HTMLFormElement) {
    const d = new FormData(form);
    const file = d.get("file");
    if (!(file instanceof File) || file.size === 0)
      return void toast.error(t("pick_file"));
    const field = (name: string) => String(d.get(name) ?? "").trim() || null;
    setBusy(true);
    // «Crear nueva opción» (R30): un tipo propio, siempre del expediente.
    let type = typeId;
    if (field("new_type")) {
      const created = await saveDocumentType({ name: field("new_type") });
      const failure = failureMessage(created);
      if (failure) {
        setBusy(false);
        return void toast.error(failure);
      }
      type = String((created.result as { id?: string } | null)?.id ?? "");
    }
    const r = await uploadEmployeeDocument({
      employee_id: employeeId,
      type_id: type,
      file,
      valid_until: field("valid_until"),
      medical_from: field("medical_from"),
      medical_to: field("medical_to"),
      medical_days: field("medical_days") ? Number(field("medical_days")) : null,
      iess_validated: d.get("iess_validated") === "on",
    });
    setBusy(false);
    if (!r.ok) {
      return void toast.error(
        r.message ?? t(r.error === "not_deployed" ? "not_deployed" : "failed")
      );
    }
    toast.success(t("uploaded"));
    form.reset();
    router.refresh();
  }

  return (
    <form
      className="card-elevated rounded-3xl p-5 md:p-6 grid gap-3 sm:grid-cols-3"
      data-testid="document-upload"
      onSubmit={(ev) => {
        ev.preventDefault();
        void submit(ev.currentTarget);
      }}
    >
      <h2 className="sm:col-span-3 font-display text-xl text-ojo-cream">
        {t("upload_title")}
      </h2>
      <label className="text-xs text-ojo-cream/70">
        {t("type")}
        <select
          value={typeId}
          onChange={(e) => setTypeId(e.target.value)}
          className={FIELD}
        >
          {types.map((x) => (
            <option key={x.id} value={x.id}>
              {x.name}
            </option>
          ))}
        </select>
      </label>
      <label className="text-xs text-ojo-cream/70">
        {t("new_type")}
        <input name="new_type" maxLength={80} className={FIELD} />
      </label>
      <label className="text-xs text-ojo-cream/70">
        {t("file")}
        <input
          name="file"
          type="file"
          required
          accept="application/pdf,image/jpeg,image/png"
          className="text-xs text-ojo-cream/70"
        />
      </label>
      <label className="text-xs text-ojo-cream/70">
        {t("valid_until")}
        <input name="valid_until" type="date" className={FIELD} />
      </label>
      {medical && (
        <>
          <label className="text-xs text-ojo-cream/70">
            {t("medical_from")}
            <input name="medical_from" type="date" required className={FIELD} />
          </label>
          <label className="text-xs text-ojo-cream/70">
            {t("medical_to")}
            <input name="medical_to" type="date" className={FIELD} />
          </label>
          <label className="text-xs text-ojo-cream/70">
            {t("medical_days")}
            <input
              name="medical_days"
              type="number"
              min={1}
              max={365}
              required
              className={FIELD}
            />
          </label>
          <label className="flex items-center gap-2 text-xs text-ojo-cream/70">
            <input name="iess_validated" type="checkbox" /> {t("iess_validated")}
          </label>
        </>
      )}
      <p className="sm:col-span-3 text-xs text-ojo-cream/65">{t("upload_hint")}</p>
      <button
        type="submit"
        disabled={busy}
        className="sm:col-span-3 inline-flex h-10 items-center justify-center gap-2 rounded-full border border-ojo-gold/50 text-sm text-ojo-gold disabled:opacity-50"
      >
        {busy ? (
          <Loader2 className="h-4 w-4 animate-spin" />
        ) : (
          <Upload className="h-4 w-4" />
        )}
        {t("upload")}
      </button>
    </form>
  );
}
