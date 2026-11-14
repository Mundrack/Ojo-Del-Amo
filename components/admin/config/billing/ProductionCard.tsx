"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { ShieldAlert } from "lucide-react";
import { toast } from "sonner";
import type { Json } from "@/lib/database.types";
import { enableSriProduction } from "@/lib/services/sri";
import { PRODUCTION_CHECKLIST } from "@/lib/sri-pure";
import StrongAuthDialog from "@/components/admin/StrongAuthDialog";

const FIELD =
  "w-full h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";

/**
 * Paso a producción (H27, docs/22 §5.3). Con permiso del dueño y del
 * contador: la base exige la lista de control completa, una firma vigente,
 * el punto de emisión de la web y que se escriba PRODUCCION. Mientras
 * tanto, todo queda en el ambiente de pruebas. Desde F-164 (S15) se confirma
 * con la contraseña, el código de la app y el motivo.
 */
export default function ProductionCard() {
  const t = useTranslations("admin.config.invoicing");
  const router = useRouter();
  const [pending, setPending] = useState<{ [key: string]: Json } | null>(null);

  function submit(d: FormData) {
    setPending({
      checklist: Object.fromEntries(
        PRODUCTION_CHECKLIST.map((k) => [k, d.get(k) === "on"])
      ),
      accountant_name: String(d.get("accountant_name") ?? ""),
      confirm: String(d.get("confirm") ?? ""),
    });
  }

  return (
    <>
      <form
        className="card-elevated rounded-3xl p-5 md:p-6 space-y-4 border border-ojo-ember/30"
        data-testid="sri-production"
        onSubmit={(ev) => {
          ev.preventDefault();
          submit(new FormData(ev.currentTarget));
        }}
      >
        <div className="flex items-start gap-3">
          <ShieldAlert className="w-5 h-5 text-ojo-ember shrink-0" aria-hidden />
          <div>
            <h2 className="font-display text-xl text-ojo-cream">
              {t("production_title")}
            </h2>
            <p className="mt-1 text-xs text-ojo-cream/70">{t("production_hint")}</p>
          </div>
        </div>
        <ul className="space-y-2">
          {PRODUCTION_CHECKLIST.map((k) => (
            <li key={k}>
              <label className="flex items-start gap-2 text-sm text-ojo-cream/85">
                <input name={k} type="checkbox" className="mt-1 accent-ojo-gold" />
                {t(`checklist.${k}`)}
              </label>
            </li>
          ))}
        </ul>
        <div className="grid gap-3 sm:grid-cols-2">
          <input
            name="accountant_name"
            required
            minLength={3}
            maxLength={120}
            placeholder={t("accountant_name")}
            aria-label={t("accountant_name")}
            className={FIELD}
          />
          <input
            name="confirm"
            required
            placeholder={t("production_type")}
            aria-label={t("production_type")}
            className={FIELD}
            autoComplete="off"
          />
        </div>
        <button
          type="submit"
          disabled={pending !== null}
          className="h-10 px-5 rounded-full border border-ojo-ember/60 text-sm text-ojo-ember hover:bg-ojo-ember/10 disabled:opacity-50"
        >
          {t("production_submit")}
        </button>
      </form>
      {/* Fuera del formulario: su envío no debe llegar al onSubmit de arriba. */}
      {pending && (
        <StrongAuthDialog
          open
          onClose={() => setPending(null)}
          title={t("strong_production_title")}
          summary={t("production_confirm")}
          confirmLabel={t("production_submit")}
          danger
          run={({ reason, credentials }) =>
            enableSriProduction({ ...pending, reason }, credentials)
          }
          onDone={() => {
            toast.success(t("production_enabled"));
            router.refresh();
          }}
        />
      )}
    </>
  );
}
