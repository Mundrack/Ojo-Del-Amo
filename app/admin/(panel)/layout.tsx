import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { loadPanelAccess, loadPanelProfile } from "@/lib/panel-access";
import { isPanelRole, PANEL_LOGIN } from "@/lib/login-pure";
import Sidebar from "@/components/admin/Sidebar";
import MfaChallenge from "@/components/admin/MfaChallenge";
import PanelAccessProvider from "@/components/admin/PanelAccessProvider";
import PanelAccessWatcher from "@/components/admin/PanelAccessWatcher";
import ConfirmProvider from "@/components/admin/ConfirmProvider";
import DishTranslationProvider from "@/components/admin/DishTranslationProvider";
import FirstPasswordScreen from "@/components/admin/FirstPasswordScreen";
import AccountBlocked from "@/components/admin/AccountBlocked";
import ExtraFactorsBanner from "@/components/admin/ExtraFactorsBanner";
import { loadOwnStaffMember } from "@/lib/staff";
import { loadTranslationEngine } from "@/lib/settings";

export const dynamic = "force-dynamic";

/**
 * Layout del panel. Vive en el grupo de rutas `(panel)` para que
 * `/admin/login` (hoy solo una redirección al login único, G01) quede fuera
 * de él: antes la excepción del login se decidía leyendo la cabecera
 * `x-pathname`, que cualquier cliente puede enviar (docs/12, SEC-02). Ahora
 * la autorización no depende de ninguna cabecera.
 *
 * Desde G03 entra también el personal: el menú y los botones salen de
 * `my_permissions`, y la base vuelve a validar cada lectura y cada acción.
 * Desde G03b el menú se actualiza solo cuando cambian los permisos
 * (`PanelAccessWatcher`). Desde G02b todo el panel comparte un solo cuadro
 * de confirmación (`ConfirmProvider`). Desde la fila 2.4, el dueño comparte
 * un solo traductor de platos (`DishTranslationProvider`): traduce al
 * guardar y, en una computadora, los platos que quedaron pendientes.
 */
export default async function AdminPanelLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect(PANEL_LOGIN);

  const profile = await loadPanelProfile(user.id);
  if (!isPanelRole(profile?.role)) redirect("/");

  // G04: con la contraseña temporal sin cambiar, primero se elige una propia;
  // una cuenta suspendida o de baja no ve el panel (la base tampoco le da
  // nada, staff_permission_ok).
  if (profile?.role === "personal") {
    const own = await loadOwnStaffMember(user.id);
    if (own && own.status !== "active") return <AccountBlocked />;
    if (own?.must_change_password) return <FirstPasswordScreen />;
  }

  // MFA (H09): si la persona tiene una app registrada y la sesión entró solo
  // con contraseña (aal1), se pide el código antes de cualquier pantalla.
  // Con `admin_mfa_required` (o `staff_mfa_required`, G03) encendido, la base
  // ya niega todo en aal1.
  const { data: aal } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
  if (aal?.nextLevel === "aal2" && aal.currentLevel !== "aal2") {
    return <MfaChallenge />;
  }

  // 2.5 (revisión): el panel registra una sola app; más de una verificada se
  // avisa en todas las pantallas (la reautenticación fuerte solo acepta la
  // más vieja, y una segunda es lo que dejaría envejecer un intruso).
  const verifiedFactors = (user.factors ?? []).filter(
    (f) => f.status === "verified"
  ).length;

  // G03b: el vigilante escucha la señal de la propia persona y adelanta el
  // menú cuando sus permisos cambian; el servidor los confirma al refrescar.
  const access = await loadPanelAccess();
  // B7.8: con la traducción en el servidor, el panel no traduce platos solo.
  const engine = access.admin ? await loadTranslationEngine() : "browser_free";
  return (
    <PanelAccessProvider
      access={{ admin: access.admin, permissions: access.permissions }}
    >
      <PanelAccessWatcher userId={user.id} nextChangeAt={access.next_change_at} />
      <ConfirmProvider>
        <DishTranslationProvider enabled={access.admin} translationEngine={engine}>
          <div className="min-h-screen bg-ojo-black text-ojo-cream print:bg-white print:text-black">
            <div className="print:hidden">
              <Sidebar email={profile?.email ?? user.email ?? null} />
            </div>
            {/* 2.1: bajo `lg` el menú es un cajón y el contenido deja libre la barra de arriba. */}
            <div className="lg:pl-64 pt-[calc(var(--ojo-panel-bar-h)+var(--ojo-safe-top))] lg:pt-0 min-h-screen print:p-0">
              <div className="max-w-7xl mx-auto p-5 md:p-10 print:p-0 print:max-w-none">
                <ExtraFactorsBanner count={verifiedFactors} />
                {children}
              </div>
            </div>
          </div>
        </DishTranslationProvider>
      </ConfirmProvider>
    </PanelAccessProvider>
  );
}
