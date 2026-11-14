"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { Plus } from "lucide-react";
import type { AuthorityRequest, RequestsOverview } from "@/lib/customers-pure";
import AuthorityRequestForm from "@/components/admin/customers/AuthorityRequestForm";
import AuthorityRequestRow from "@/components/admin/customers/AuthorityRequestRow";
import { BUTTON } from "@/components/admin/customers/ui";

/**
 * Los requerimientos de autoridad (G06): la lista con su estado y sus
 * entregas, el formulario para registrar o corregir un oficio y, por fila,
 * las acciones (decidir, exportar, entregar, el PDF del oficio). Quien solo
 * tiene `customers.view` ve; `customers.export` hace, y la decisión, la
 * exportación y la entrega exigen el segundo factor.
 */
export default function AuthorityRequestsPanel({
  overview,
}: {
  overview: RequestsOverview | null;
}) {
  const t = useTranslations("admin.management.customers.requests");
  const [editing, setEditing] = useState<AuthorityRequest | "new" | null>(null);
  const canExport = overview?.can_export === true;
  const rows = overview?.data ?? [];

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="authority-requests"
    >
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
          <p className="mt-1 text-xs text-ojo-cream/70 max-w-2xl">{t("hint")}</p>
        </div>
        {canExport && editing === null && (
          <button
            type="button"
            onClick={() => setEditing("new")}
            className={`${BUTTON} border-ojo-gold/50 text-ojo-gold`}
          >
            <Plus className="h-3.5 w-3.5" /> {t("new")}
          </button>
        )}
      </div>
      {overview && !canExport && (
        <p className="text-xs text-ojo-cream/70">{t("no_export")}</p>
      )}
      {overview && canExport && !overview.mfa && (
        <p className="text-xs text-ojo-gold/80" data-testid="mfa-hint">
          {t("mfa_hint")}
        </p>
      )}
      {editing !== null && (
        <AuthorityRequestForm
          request={editing === "new" ? null : editing}
          onDone={() => setEditing(null)}
        />
      )}
      {rows.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("empty")}</p>
      ) : (
        <ul className="divide-y divide-ojo-line/60">
          {rows.map((r) => (
            <AuthorityRequestRow
              key={r.id}
              request={r}
              canExport={canExport}
              canRelease={overview?.can_release === true}
              onEdit={() => setEditing(r)}
            />
          ))}
        </ul>
      )}
    </section>
  );
}
