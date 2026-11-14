"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import StrongAuthDialog from "@/components/admin/StrongAuthDialog";
import type { Json } from "@/lib/database.types";
import { saveSriEmissionPoint, saveSriEmissionPointStrong } from "@/lib/services/sri";
import { needsStrongAuth } from "@/lib/strong-auth-pure";
import type { BillingBranch } from "@/lib/sri-pure";
import { visibleSequences } from "@/lib/sri-config-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";

const FIELD =
  "w-full min-w-0 h-9 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold disabled:opacity-60";
const LABEL = "min-w-0 text-[11px] text-ojo-cream/70";
const SAVE =
  "h-9 px-4 rounded-full border border-ojo-gold/50 text-xs text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-50";
/** El número del comprobante lleva 9 dígitos (save_sri_emission_point). */
const SEQ_MAX = 999_999_999;

type Register = BillingBranch["registers"][number];

/**
 * El punto de emisión de una caja (H25; D77, F-311): su código y los
 * secuenciales del ambiente del emisor; mientras está en pruebas, también
 * los primeros números de producción (factura y nota de crédito), para
 * fijarlos antes de pasar. Lo que ya emitió queda fijo (lo dice la vista
 * `sri_emission_point_status`) y no se manda: la base no toca lo que no le
 * llega, y si algo que emitió cambiara, no guarda nada. D130: fijar o cambiar
 * el código o un secuencial pide la reautenticación fuerte y el motivo (la
 * base responde reauth_required y se abre el cuadro, como en el emisor).
 */
export default function EmissionPointForm({
  register: r,
  environment,
}: {
  register: Register;
  environment: number;
}) {
  const t = useTranslations("admin.config.invoicing");
  const router = useRouter();
  const { busy, run } = useRpcRunner();
  const [pending, setPending] = useState<{ [key: string]: Json } | null>(null);
  const slots = visibleSequences(environment).map((s) => ({
    ...s,
    current: r.sequences.find((q) => q.field === s.field),
  }));
  const editable = !r.codeLocked || slots.some((s) => !s.current?.emitted);
  return (
    <>
      <form
        className="grid gap-2 sm:grid-cols-[1fr_6rem_auto] items-end pl-4"
        data-register={r.name}
        onSubmit={(ev) => {
          ev.preventDefault();
          const d = new FormData(ev.currentTarget);
          // Un campo apagado no viaja en el formulario: el código fijo va del dato.
          const payload: { [key: string]: Json } = {
            cash_register_id: r.id,
            code: r.codeLocked ? (r.code ?? "") : String(d.get("code") ?? ""),
          };
          for (const s of slots) {
            if (!s.current?.emitted) payload[s.field] = Number(d.get(s.field));
          }
          void run(saveSriEmissionPoint(payload), t("saved"), {
            handled: needsStrongAuth,
          }).then((result) => {
            if (needsStrongAuth(result)) setPending(payload);
          });
        }}
      >
        <p className="text-xs text-ojo-cream/80">
          {r.name} · {t(r.kind === "web" ? "register_web" : "register_pos")}
          {r.codeLocked && (
            <span className="block text-ojo-cream/65">{t("code_locked")}</span>
          )}
        </p>
        <input
          name="code"
          required
          pattern="[0-9]{3}"
          maxLength={3}
          placeholder="001"
          defaultValue={r.code ?? ""}
          disabled={r.codeLocked}
          aria-label={t("point_code", { name: r.name })}
          className={FIELD}
        />
        <button type="submit" disabled={busy || !editable} className={SAVE}>
          {t("save")}
        </button>
        <div className="sm:col-span-3 grid gap-2 grid-cols-2 lg:grid-cols-4">
          {slots.map((s) => (
            <label key={s.field} className={LABEL}>
              {t(`seq_short.${s.label}`)}
              <input
                name={s.field}
                type="number"
                required
                min={1}
                max={SEQ_MAX}
                step={1}
                defaultValue={s.current?.next_sequential ?? 1}
                disabled={s.current?.emitted}
                aria-label={t(`seq.${s.label}`, { name: r.name })}
                className={FIELD}
              />
              {s.current?.emitted && (
                <span className="block text-ojo-cream/65">{t("point_used")}</span>
              )}
            </label>
          ))}
        </div>
      </form>
      {/* Fuera del formulario: su envío no debe llegar al onSubmit de arriba. */}
      {pending && (
        <StrongAuthDialog
          open
          onClose={() => setPending(null)}
          title={t("strong_point_title")}
          summary={t("strong_point_summary", { name: r.name })}
          confirmLabel={t("strong_point_confirm")}
          run={({ reason, credentials }) =>
            saveSriEmissionPointStrong({ ...pending, reason }, credentials)
          }
          onDone={() => {
            toast.success(t("saved"));
            router.refresh();
          }}
        />
      )}
    </>
  );
}
