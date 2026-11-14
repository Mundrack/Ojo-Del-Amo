"use client";

import { useLocale, useTranslations } from "next-intl";
import { Download } from "lucide-react";
import { formatDateKey, formatMoney } from "@/lib/utils";
import { requestEmployeeCorrection } from "@/lib/services/rrhh";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

interface MyRecord {
  employee: Record<string, string | null> | null;
  payroll: Record<string, unknown> | null;
  requests: { id: string; detail: string; due_on: string; answer: string | null }[];
}

/**
 * Mi ficha (G09, autoservicio): la persona ve lo que RRHH tiene de ella, lo
 * descarga en JSON (portabilidad) y pide correcciones, que RRHH responde en
 * 15 días. La salud no se muestra aquí: se pide a RRHH.
 */
export default function MyRecordPanel({ record }: { record: MyRecord }) {
  const t = useTranslations("admin.hr.mine");
  const locale = useLocale();
  const { busy, run } = useRpcRunner();
  const e = record.employee;

  function download() {
    const blob = new Blob([JSON.stringify(record, null, 2)], {
      type: "application/json",
    });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = "mi-ficha.json";
    a.click();
    URL.revokeObjectURL(url);
  }

  if (!e) return <p className="text-sm text-ojo-cream/70">{t("none")}</p>;
  return (
    <div className="space-y-6" data-testid="my-record">
      <section className="card-elevated rounded-3xl p-5 md:p-6 space-y-2 text-sm text-ojo-cream/85">
        <p className="font-display text-xl text-ojo-cream">
          {e.first_names} {e.last_names}
        </p>
        <p>
          {t("id")}: {e.id_number} · {t("hired")}:{" "}
          {e.hired_on ? formatDateKey(e.hired_on, locale) : "—"}
        </p>
        {record.payroll && (
          <p>
            {t("salary")}: {formatMoney(Number(record.payroll.base_salary ?? 0), locale)}
          </p>
        )}
        <button
          type="button"
          onClick={download}
          className="inline-flex items-center gap-1 rounded-full border border-ojo-line px-3 py-1.5 text-xs text-ojo-cream/80"
        >
          <Download className="w-3.5 h-3.5" /> {t("download")}
        </button>
      </section>
      <section className="card-elevated rounded-3xl p-5 md:p-6 space-y-3">
        <h2 className="font-display text-xl text-ojo-cream">{t("requests_title")}</h2>
        <form
          className="flex gap-2"
          onSubmit={(ev) => {
            ev.preventDefault();
            const form = ev.currentTarget;
            const detail = String(new FormData(form).get("detail") ?? "");
            void run(requestEmployeeCorrection({ detail }), t("sent")).then(
              (r) => r && form.reset()
            );
          }}
        >
          <input
            name="detail"
            required
            minLength={5}
            placeholder={t("detail")}
            aria-label={t("detail")}
            className={FIELD}
          />
          <button
            type="submit"
            disabled={busy}
            className="rounded-full border border-ojo-gold/50 px-3 text-xs text-ojo-gold disabled:opacity-50"
          >
            {t("send")}
          </button>
        </form>
        <ul className="divide-y divide-ojo-line/60 text-sm">
          {record.requests.map((r) => (
            <li key={r.id} className="py-2 text-ojo-cream/80">
              {r.detail}
              <span className="block text-xs text-ojo-cream/65">
                {r.answer ?? t("pending", { date: formatDateKey(r.due_on, locale) })}
              </span>
            </li>
          ))}
        </ul>
      </section>
    </div>
  );
}
