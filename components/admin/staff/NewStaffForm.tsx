"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, UserPlus } from "lucide-react";
import { toast } from "sonner";
import { staffAccount } from "@/lib/services/staff-accounts";
import { scopeFromValue, type ScopeOption } from "@/lib/roles-pure";
import { staffFailure } from "./staff-failure";

const FIELD =
  "w-full h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";

/**
 * Alta de una persona del personal (G04): ficha, rol y alcance. La Edge
 * Function crea la cuenta y devuelve la contraseña temporal una sola vez.
 */
export default function NewStaffForm({
  roles,
  branches,
  orgUnits,
  onCreated,
}: {
  roles: { id: string; name: string }[];
  branches: ScopeOption[];
  orgUnits: ScopeOption[];
  onCreated: (name: string, password: string) => void;
}) {
  const t = useTranslations("admin.management.staff_accounts");
  const tr = useTranslations("admin.management.roles");
  const router = useRouter();
  const [busy, setBusy] = useState(false);

  async function create(form: HTMLFormElement) {
    const d = new FormData(form);
    const name = String(d.get("full_name") ?? "");
    setBusy(true);
    const result = await staffAccount("create", {
      full_name: name,
      cedula: String(d.get("cedula") ?? ""),
      email: String(d.get("email") ?? ""),
      phone: String(d.get("phone") ?? "") || null,
      role_id: String(d.get("role_id") ?? ""),
      ...scopeFromValue(String(d.get("scope") ?? "all")),
    });
    setBusy(false);
    if (!result.ok || !result.temporary_password) {
      return toast.error(staffFailure(result, t));
    }
    form.reset();
    onCreated(name, result.temporary_password);
    router.refresh();
  }

  return (
    <form
      className="space-y-3 border-t border-ojo-line/60 pt-4"
      data-testid="new-staff"
      onSubmit={(ev) => {
        ev.preventDefault();
        void create(ev.currentTarget);
      }}
    >
      <div>
        <h3 className="text-sm text-ojo-cream">{t("new_title")}</h3>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("new_hint")}</p>
      </div>
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
        <input
          name="full_name"
          required
          minLength={2}
          maxLength={120}
          placeholder={t("full_name")}
          aria-label={t("full_name")}
          className={FIELD}
        />
        <input
          name="cedula"
          required
          inputMode="numeric"
          pattern="[0-9]{10}"
          maxLength={10}
          placeholder={t("cedula")}
          aria-label={t("cedula")}
          className={FIELD}
        />
        <input
          name="email"
          type="email"
          required
          maxLength={254}
          placeholder={t("email")}
          aria-label={t("email")}
          className={FIELD}
        />
        <input
          name="phone"
          inputMode="tel"
          maxLength={20}
          placeholder={t("phone")}
          aria-label={t("phone")}
          className={FIELD}
        />
        <select name="role_id" required aria-label={tr("role")} className={FIELD}>
          {roles.map((r) => (
            <option key={r.id} value={r.id}>
              {r.name}
            </option>
          ))}
        </select>
        <select
          name="scope"
          defaultValue="all"
          aria-label={tr("scope")}
          className={FIELD}
        >
          <option value="all">{tr("scope_all")}</option>
          {branches.map((b) => (
            <option key={b.id} value={`branch:${b.id}`}>
              {b.name}
            </option>
          ))}
          {orgUnits.map((u) => (
            <option key={u.id} value={`unit:${u.id}`}>
              {tr("scope_unit", { name: u.name })}
            </option>
          ))}
        </select>
      </div>
      <button
        type="submit"
        disabled={busy || roles.length === 0}
        className="inline-flex items-center gap-2 h-10 px-5 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black text-sm font-medium disabled:opacity-50"
      >
        {busy ? (
          <Loader2 className="w-3.5 h-3.5 animate-spin" />
        ) : (
          <UserPlus className="w-4 h-4" />
        )}
        {t("create")}
      </button>
    </form>
  );
}
