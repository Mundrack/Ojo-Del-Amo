"use client";

import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { saveComplianceTemplate } from "@/lib/services/compliance";
import { MDT_REGISTRATIONS, type MdtTemplate } from "@/lib/tax-filings-pure";
import { decodeHeader } from "@/lib/mdt-template-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";

/** Lo más que se lee del archivo de ejemplo: solo hace falta su primera línea. */
const HEAD_BYTES = 4096;

/**
 * El encabezado de cada archivo de Salarios en Línea (G14b). El portal del
 * ministerio no lo publica fuera: contabilidad baja el archivo de ejemplo y
 * lo sube aquí. Solo se guarda su primera línea (los nombres de las
 * columnas); el archivo la copia tal cual.
 */
export default function MdtTemplatesForm({
  templates,
  canSave,
}: {
  templates: MdtTemplate[];
  canSave: boolean;
}) {
  const t = useTranslations("admin.hr.filings.templates");
  const { busy, run } = useRpcRunner();

  async function upload(kind: string, file: File) {
    // Los bytes tal cual: UTF-8 o Windows-1252, y el CSV sale igual (mdt-6).
    const { line, encoding } = decodeHeader(
      new Uint8Array(await file.slice(0, HEAD_BYTES).arrayBuffer())
    );
    if (!line.includes(",")) return void toast.error(t("not_csv"));
    void run(
      saveComplianceTemplate({ kind, header_line: line, file_name: file.name, encoding }),
      t("saved")
    );
  }

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="mdt-templates"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
      <p className="text-sm text-ojo-cream/70">{t("help")}</p>
      <ul className="space-y-3 text-sm">
        {Object.values(MDT_REGISTRATIONS).map((kind) => {
          const tpl = templates.find((x) => x.kind === kind);
          return (
            <li key={kind} className="space-y-1">
              <p className="text-ojo-cream/85">{t(`kinds.${kind}`)}</p>
              <p className="break-all text-xs text-ojo-cream/70">
                {tpl ? t("current", { header: tpl.header_line }) : t("missing")}
              </p>
              {canSave && (
                <input
                  type="file"
                  accept=".csv,text/csv"
                  disabled={busy}
                  aria-label={t("upload", { kind: t(`kinds.${kind}`) })}
                  onChange={(e) => {
                    const file = e.target.files?.[0];
                    if (file) void upload(kind, file);
                  }}
                  className="text-xs text-ojo-cream/70"
                />
              )}
            </li>
          );
        })}
      </ul>
    </section>
  );
}
