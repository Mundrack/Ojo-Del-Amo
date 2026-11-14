"use client";

import { useTranslations } from "next-intl";

/**
 * Casillas de permisos agrupadas por área (G03). Solo arma la lista: la base
 * decide si quien guarda puede dar esos permisos (nadie da de más).
 */
export default function PermissionChecklist({
  groups,
  selected,
  onToggle,
}: {
  groups: { area: string; keys: string[] }[];
  selected: ReadonlySet<string>;
  onToggle: (key: string) => void;
}) {
  const t = useTranslations("admin.permissions");
  return (
    <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
      {groups.map((g) => (
        <fieldset key={g.area} className="rounded-2xl border border-ojo-line/70 p-3">
          <legend className="px-1 text-[10px] tracking-[0.2em] uppercase text-ojo-muted">
            {t(`areas.${g.area}`)}
          </legend>
          <div className="space-y-1.5">
            {g.keys.map((key) => (
              <label
                key={key}
                className="flex items-start gap-2 text-sm text-ojo-cream/85"
              >
                <input
                  type="checkbox"
                  checked={selected.has(key)}
                  onChange={() => onToggle(key)}
                  className="mt-1 accent-ojo-gold"
                  data-permission={key}
                />
                <span>{t(`keys.${key}`)}</span>
              </label>
            ))}
          </div>
        </fieldset>
      ))}
    </div>
  );
}
