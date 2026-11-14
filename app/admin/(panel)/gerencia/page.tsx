import Link from "next/link";
import { redirect } from "next/navigation";
import { getLocale, getTranslations } from "next-intl/server";
import { loadAuditLog } from "@/lib/audit";
import { loadPanelAccess } from "@/lib/panel-access";
import {
  GERENCIA_SECTIONS,
  gerenciaHome,
  gerenciaTabOpens,
} from "@/lib/gerencia-sections";
import NoPermission from "@/components/admin/NoPermission";
import { auditQuery, isKnownAction, parseAuditFilters } from "@/lib/audit-pure";
import { lookupKey } from "@/lib/audit-target-pure";
import { formatDate } from "@/lib/utils";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import AuditFiltersForm from "@/components/admin/audit/AuditFiltersForm";
import { AuditDetail, AuditTarget } from "@/components/admin/audit/AuditDetail";

export const dynamic = "force-dynamic";

/**
 * Gerencia → Bitácora (G01): quién hizo qué y cuándo, con filtros en la
 * dirección y de 50 en 50. La base decide quién la ve (`audit_log_list`):
 * el dueño toda y, desde G03, quien tiene `audit.view` la de su área y lo
 * suyo (B9.3). Quien no, entra a su primera pestaña de Gerencia.
 */
export default async function BitacoraPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const access = await loadPanelAccess();
  if (!gerenciaTabOpens(access, GERENCIA_SECTIONS[0])) {
    const home = gerenciaHome(access);
    if (home) redirect(home);
    return <NoPermission />;
  }
  const filters = parseAuditFilters(await searchParams);
  const [t, locale, page] = await Promise.all([
    getTranslations("admin.management.audit"),
    getLocale(),
    loadAuditLog(filters),
  ]);
  const older = page.nextCursor
    ? `?${new URLSearchParams({
        ...Object.fromEntries(
          Object.entries({
            persona: filters.actor,
            grupo: filters.group,
            desde: filters.from,
            hasta: filters.to,
          }).filter((e): e is [string, string] => !!e[1])
        ),
        antes: page.nextCursor,
      })}`
    : null;
  return (
    <div className="space-y-6" data-testid="audit-log">
      {page.degraded && <LoadErrorAlert />}
      <p className="text-sm text-ojo-cream/70">{t("hint")}</p>
      {!access.admin && <p className="text-sm text-ojo-cream/70">{t("area_hint")}</p>}
      <AuditFiltersForm people={page.people} filters={filters} />
      {page.rows.length === 0 ? (
        <p className="card-elevated rounded-3xl p-8 text-center text-sm text-ojo-cream/70">
          {t(Object.keys(auditQuery(filters)).length > 0 ? "empty_filtered" : "empty")}
        </p>
      ) : (
        <div className="card-elevated rounded-3xl overflow-x-auto">
          <table className="w-full text-sm">
            <thead className="text-left text-[10px] tracking-[0.2em] uppercase text-ojo-muted">
              <tr>
                <th className="px-4 py-3">{t("when")}</th>
                <th className="px-4 py-3">{t("who")}</th>
                <th className="px-4 py-3">{t("what")}</th>
                <th className="px-4 py-3">{t("target")}</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-ojo-line/60">
              {page.rows.map((row) => (
                <tr key={row.id} className="align-top text-ojo-cream/85">
                  <td className="px-4 py-3 whitespace-nowrap tabular-nums">
                    {formatDate(row.created_at, locale)}
                  </td>
                  <td className="px-4 py-3">
                    {row.actor ? (row.actor_email ?? t("deleted_account")) : t("system")}
                  </td>
                  <td className="px-4 py-3">
                    {isKnownAction(row.action) ? t(`actions.${row.action}`) : row.action}
                    <AuditDetail action={row.action} detail={row.detail} />
                  </td>
                  <td className="px-4 py-3 text-ojo-cream/70 break-all">
                    <AuditTarget
                      row={row}
                      label={
                        row.target_type && row.target_id
                          ? page.labels[lookupKey(row.target_type, row.target_id)]
                          : undefined
                      }
                    />
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      {older && (
        <Link
          href={older}
          className="inline-flex rounded-full border border-ojo-line px-5 py-2 text-sm text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold"
        >
          {t("older")}
        </Link>
      )}
    </div>
  );
}
