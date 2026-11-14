"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2 } from "lucide-react";
import { toast } from "sonner";
import { failureMessage } from "@/lib/services/settings";
import { saveRole } from "@/lib/services/roles";
import type { Role } from "@/lib/roles-pure";
import PermissionChecklist from "./PermissionChecklist";

const FIELD =
  "w-full h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";

/**
 * Crear o editar un rol propio (G03, «crear nueva opción» de R30): nombre y
 * permisos. Los roles del sistema no se editan; la base lo impide igual.
 */
export default function RoleEditor({
  role,
  groups,
  onDone,
}: {
  role: Role | null;
  groups: { area: string; keys: string[] }[];
  onDone: () => void;
}) {
  const t = useTranslations("admin.management.roles");
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [name, setName] = useState(role?.name ?? "");
  const [selected, setSelected] = useState<Set<string>>(new Set(role?.permissions ?? []));

  function toggle(key: string) {
    setSelected((prev) => {
      const next = new Set(prev);
      if (next.has(key)) next.delete(key);
      else next.add(key);
      return next;
    });
  }

  async function save() {
    setBusy(true);
    const failure = failureMessage(
      await saveRole({ id: role?.id ?? null, name, permissions: [...selected] })
    );
    setBusy(false);
    if (failure) return toast.error(failure);
    toast.success(t("saved"));
    onDone();
    router.refresh();
  }

  return (
    <form
      className="space-y-4 rounded-2xl border border-ojo-gold/30 p-4"
      data-testid="role-editor"
      onSubmit={(ev) => {
        ev.preventDefault();
        void save();
      }}
    >
      <input
        value={name}
        onChange={(ev) => setName(ev.target.value)}
        required
        maxLength={60}
        placeholder={t("name")}
        aria-label={t("name")}
        className={FIELD}
      />
      <PermissionChecklist groups={groups} selected={selected} onToggle={toggle} />
      <div className="flex flex-wrap gap-2">
        <button
          type="submit"
          disabled={busy}
          className="inline-flex items-center gap-2 h-10 px-5 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black text-sm font-medium disabled:opacity-50"
        >
          {busy && <Loader2 className="w-3.5 h-3.5 animate-spin" />}
          {t("save")}
        </button>
        <button
          type="button"
          onClick={onDone}
          className="h-10 px-5 rounded-full border border-ojo-line text-sm text-ojo-cream/80 hover:border-ojo-gold"
        >
          {t("cancel")}
        </button>
      </div>
    </form>
  );
}
