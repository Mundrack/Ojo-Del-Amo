import { getTranslations } from "next-intl/server";
import { loadCashData } from "@/lib/cash";
import { loadPanelAccess } from "@/lib/panel-access";
import { can } from "@/lib/panel-sections-pure";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import GerenciaTabGate from "@/components/admin/GerenciaTabGate";
import OpenShiftForm from "@/components/admin/cash/OpenShiftForm";
import ShiftView from "@/components/admin/cash/ShiftView";
import ApprovalsPanel from "@/components/admin/cash/ApprovalsPanel";
import SessionsPanel from "@/components/admin/cash/SessionsPanel";
import TemporaryGrantsPanel from "@/components/admin/cash/TemporaryGrantsPanel";
import CashSettingsCard from "@/components/admin/cash/CashSettingsCard";
import CashAlertsPanel from "@/components/admin/cash/CashAlertsPanel";
import CashVoidsPanel from "@/components/admin/cash/CashVoidsPanel";

export const dynamic = "force-dynamic";

/**
 * Gerencia → Caja (G05): el turno propio (abrir, movimientos y conteo
 * ciego), lo que espera autorización, la revisión de diferencias, los
 * permisos temporales de caja y los montos del dueño. Desde G05b, quien ve
 * las finanzas ve también las alertas y las anulaciones en efectivo. Cada
 * parte aparece con su permiso; la base vuelve a decidir todo.
 */
export default function CajaPage() {
  return (
    <GerenciaTabGate slug="caja">
      <Caja />
    </GerenciaTabGate>
  );
}

async function Caja() {
  const access = await loadPanelAccess();
  const operate = can(access, "cash.operate");
  // F-154: supervisar (autorizar y cerrar turnos ajenos) es otro permiso que
  // dar permisos temporales.
  const supervise = can(access, "cash.supervise");
  const grant = can(access, "cash.grant_temporary");
  const finance = can(access, "finance.view");
  const [t, data] = await Promise.all([
    getTranslations("admin.management.cash"),
    loadCashData({
      context: operate || supervise,
      sessions: finance || supervise,
      grants: grant,
      voids: finance,
    }),
  ]);
  const ctx = data.context;
  return (
    <div className="space-y-6" data-testid="cash-page">
      {data.degraded && <LoadErrorAlert />}
      {ctx && !ctx.module_on && (
        <p className="rounded-2xl border border-ojo-line/70 p-4 text-xs text-ojo-cream/70">
          {t("module_off")}
        </p>
      )}
      {ctx?.module_on && operate && (
        <section className="card-elevated rounded-3xl p-5 md:p-6 space-y-4">
          <h2 className="font-display text-xl text-ojo-cream">{t("my_shift")}</h2>
          {ctx.session ? (
            <ShiftView shift={ctx.session} approvalThreshold={ctx.approval_threshold} />
          ) : (
            <OpenShiftForm registers={ctx.registers} defaultFloat={ctx.default_float} />
          )}
        </section>
      )}
      {data.voids && <CashAlertsPanel alerts={data.voids.alerts} />}
      {ctx && <ApprovalsPanel approvals={ctx.approvals} />}
      {data.sessions && (ctx?.module_on || data.sessions.length > 0) && (
        <SessionsPanel sessions={data.sessions} />
      )}
      {data.grants && <TemporaryGrantsPanel data={data.grants} />}
      {data.voids && (
        <CashVoidsPanel report={data.voids} canEditSettings={access.admin} />
      )}
      {access.admin && ctx && <CashSettingsCard context={ctx} />}
    </div>
  );
}
