import { loadAppSettings } from "@/lib/settings";
import { LOYALTY_SETTING_KEYS, loyaltySettingsFrom } from "@/lib/loyalty-pure";
import { loadMarketingProfile } from "@/lib/marketing-profile";
import { profileToForm } from "@/lib/marketing-profile-pure";
import { isProfileFilled } from "@/lib/ai/payload";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import LoyaltySettingsForm from "@/components/admin/config/LoyaltySettingsForm";
import MarketingProfileForm from "@/components/admin/config/MarketingProfileForm";

export const dynamic = "force-dynamic";

/**
 * Configuración → Marketing: el perfil de marca con el que escribe la IA
 * (F-344, D87; `update_marketing_profile`, con la reautenticación fuerte) y
 * los clientes frecuentes (H16: versión del consentimiento, ventana y umbral
 * k), en `app_settings`. La IA con las compras (sus topes, el plazo de
 * reposición, el margen y el correo de avisos) se mudó a Configuración → IA
 * en B8.5.
 */
export default async function ConfiguracionMarketingPage() {
  const [settings, profile] = await Promise.all([
    loadAppSettings("configuracion.marketing", LOYALTY_SETTING_KEYS),
    loadMarketingProfile(),
  ]);
  return (
    <div className="space-y-6">
      {(settings.degraded || profile.degraded) && <LoadErrorAlert />}
      <MarketingProfileForm
        initial={profileToForm(profile.row)}
        dishes={profile.dishes}
        empty={!profile.degraded && !isProfileFilled(profile.row)}
      />
      <LoyaltySettingsForm initial={loyaltySettingsFrom(settings.rows)} />
    </div>
  );
}
