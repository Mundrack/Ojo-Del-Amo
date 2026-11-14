"use client";

import { useLocale, useTranslations } from "next-intl";
import { Loader2, ShieldPlus, X } from "lucide-react";
import { cn, formatDate } from "@/lib/utils";
import { grantTemporaryPermission, revokeTemporaryPermission } from "@/lib/services/cash";
import {
  localInputValue,
  TEMPORARY_PERMISSIONS,
  type GrantsOverview,
  type TemporaryGrant,
} from "@/lib/cash-pure";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";

const FIELD =
  "w-full h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";
/** Un turno largo por defecto: el permiso vence solo. */
const DEFAULT_HOURS = 8;
const HOUR_MS = 3_600_000;

/**
 * Permisos temporales de caja (G03, R20): si el encargado falta, el dueño o
 * RRHH le dan a otra persona un permiso de caja en una sucursal, con inicio,
 * fin y motivo. Vence solo y queda en la bitácora. Terminarlo antes de tiempo
 * pregunta primero (G02b).
 */
export default function TemporaryGrantsPanel({ data }: { data: GrantsOverview }) {
  const t = useTranslations("admin.management.cash");
  const tp = useTranslations("admin.permissions");
  const locale = useLocale();
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const now = new Date();

  async function revoke(g: TemporaryGrant) {
    const name = g.full_name || g.email || "";
    const ok = await ask({
      message: t("confirm_revoke_grant", { name }),
      danger: true,
      okLabel: t("revoke_grant", { name }),
    });
    if (ok) await run(revokeTemporaryPermission(g.id), t("grant_revoked"));
  }

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="temporary-grants"
    >
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("grants_title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("grants_hint")}</p>
      </div>
      {data.grants.length > 0 && (
        <ul className="divide-y divide-ojo-line/60 text-sm">
          {data.grants.map((g) => (
            <li
              key={g.id}
              className={cn(
                "py-2 flex flex-wrap items-center gap-3",
                !g.active && "opacity-60"
              )}
            >
              <span className="flex-1 min-w-0 text-ojo-cream/85">
                {g.full_name || g.email} · {tp(`keys.${g.permission_key}`)} ·{" "}
                {g.branch_name}
                <span className="block text-xs text-ojo-cream/65">
                  {formatDate(g.starts_at, locale)} → {formatDate(g.ends_at, locale)} ·{" "}
                  {g.reason}
                </span>
              </span>
              {g.active && (
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => void revoke(g)}
                  className="p-1.5 text-ojo-cream/65 hover:text-ojo-ember"
                  aria-label={t("revoke_grant", { name: g.full_name || g.email || "" })}
                >
                  <X className="w-4 h-4" />
                </button>
              )}
            </li>
          ))}
        </ul>
      )}
      <form
        className="grid gap-3 sm:grid-cols-3"
        onSubmit={(ev) => {
          ev.preventDefault();
          const form = ev.currentTarget;
          const d = new FormData(form);
          const iso = (k: string) => new Date(String(d.get(k) ?? "")).toISOString();
          void run(
            grantTemporaryPermission({
              user_id: String(d.get("user_id") ?? ""),
              permission_key: String(d.get("permission_key") ?? ""),
              branch_id: String(d.get("branch_id") ?? ""),
              starts_at: iso("starts_at"),
              ends_at: iso("ends_at"),
              reason: String(d.get("reason") ?? ""),
            }),
            t("granted")
          ).then((r) => r && form.reset());
        }}
      >
        <select name="user_id" required aria-label={t("person")} className={FIELD}>
          {data.people.map((p) => (
            <option key={p.user_id} value={p.user_id}>
              {p.full_name || p.email}
            </option>
          ))}
        </select>
        <select name="permission_key" aria-label={t("permission")} className={FIELD}>
          {TEMPORARY_PERMISSIONS.map((k) => (
            <option key={k} value={k}>
              {tp(`keys.${k}`)}
            </option>
          ))}
        </select>
        <select name="branch_id" required aria-label={t("branch")} className={FIELD}>
          {data.branches.map((b) => (
            <option key={b.id} value={b.id}>
              {b.name}
            </option>
          ))}
        </select>
        <label className="text-xs text-ojo-cream/70">
          {t("starts_at")}
          <input
            name="starts_at"
            type="datetime-local"
            required
            defaultValue={localInputValue(now)}
            className={FIELD}
          />
        </label>
        <label className="text-xs text-ojo-cream/70">
          {t("ends_at")}
          <input
            name="ends_at"
            type="datetime-local"
            required
            defaultValue={localInputValue(
              new Date(now.getTime() + DEFAULT_HOURS * HOUR_MS)
            )}
            className={FIELD}
          />
        </label>
        <input
          name="reason"
          required
          minLength={3}
          maxLength={300}
          placeholder={t("grant_reason")}
          aria-label={t("grant_reason")}
          className={cn(FIELD, "self-end")}
        />
        <button
          type="submit"
          disabled={busy || data.people.length === 0}
          className="sm:col-span-3 inline-flex items-center justify-center gap-2 h-10 rounded-full border border-ojo-gold/50 text-sm text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-50"
        >
          {busy ? (
            <Loader2 className="w-4 h-4 animate-spin" />
          ) : (
            <ShieldPlus className="w-4 h-4" />
          )}
          {t("grant")}
        </button>
      </form>
    </section>
  );
}
