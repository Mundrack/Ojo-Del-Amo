import { getTranslations } from "next-intl/server";
import { loadAppSettings, loadBusinessConfig, loadHolidayHours } from "@/lib/settings";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import BusinessProfileForm, {
  type BusinessFormValues,
} from "@/components/admin/config/BusinessProfileForm";
import SettingSwitch from "@/components/admin/config/SettingSwitch";
import HolidayHoursSection from "@/components/admin/config/HolidayHoursSection";
import { fallbackBusiness } from "@/lib/business-pure";

export const dynamic = "force-dynamic";

const WEEKDAYS = [0, 1, 2, 3, 4, 5, 6];
/** El país de un negocio nuevo (el restaurante está en Ecuador). */
const DEFAULT_COUNTRY = { name: "Ecuador", code: "EC" } as const;

/**
 * Configuración → Negocio (H07): la fila de `business_profile` y su horario.
 * Solo el admin la lee (policy); se guarda por `update_business_profile`.
 * Desde D123 el horario manda en los pedidos de la web: sin ninguna fila la
 * base no frena nada, así que la página avisa que falta; y «Cerrar en los
 * feriados» (`closed_on_holidays`) se guarda aparte, al tocarlo. Desde D125
 * ese interruptor es lo que pasa en un feriado sin decisión: debajo, cada
 * feriado de los próximos 12 meses se decide uno por uno.
 */
export default async function ConfiguracionNegocioPage() {
  const [{ profile: p, hours, degraded }, settings, holidays, t] = await Promise.all([
    loadBusinessConfig(),
    loadAppSettings("configuracion.negocio", ["closed_on_holidays"]),
    loadHolidayHours(),
    getTranslations("admin.config.business"),
  ]);

  const fb = fallbackBusiness();
  const initial: BusinessFormValues = {
    trade_name: p?.trade_name ?? fb.tradeName,
    legal_name: p?.legal_name ?? "",
    ruc: p?.ruc ?? "",
    address_line1: p?.address_line1 ?? "",
    neighborhood: p?.neighborhood ?? "",
    city: p?.city ?? "",
    region: p?.region ?? "",
    country: p?.country ?? DEFAULT_COUNTRY.name,
    country_code: p?.country_code ?? DEFAULT_COUNTRY.code,
    phones: [0, 1, 2].map((i) => p?.phones?.[i] ?? ""),
    whatsapp: p?.whatsapp ?? "",
    privacy_email: p?.privacy_email ?? "",
    founded_year: p?.founded_year != null ? String(p.founded_year) : "",
    facebook_url: p?.facebook_url ?? "",
    instagram_url: p?.instagram_url ?? "",
    lat: p?.lat != null ? String(p.lat) : "",
    lng: p?.lng != null ? String(p.lng) : "",
    hours_confirmed: p?.hours_confirmed ?? false,
    // DR43: un día sin fila en la base sale vacío (el formulario pide las horas).
    hours: WEEKDAYS.map((weekday) => {
      const h = hours.find((r) => r.weekday === weekday);
      return {
        weekday,
        closed: h?.closed ?? false,
        opens: h?.opens_at?.slice(0, 5) ?? "",
        closes: h?.closes_at?.slice(0, 5) ?? "",
      };
    }),
  };

  return (
    <div className="space-y-6">
      {(degraded || settings.degraded || !holidays) && <LoadErrorAlert />}
      {/* D123: sin horario la web recibe pedidos a cualquier hora (no se apaga un negocio nuevo). */}
      {!degraded && hours.length === 0 && (
        <p
          role="alert"
          data-testid="hours-missing"
          className="rounded-2xl border border-ojo-warn/50 bg-ojo-warn/10 p-4 text-sm text-ojo-warn"
        >
          {t("hours_missing")}
        </p>
      )}
      <BusinessProfileForm initial={initial} />
      <SettingSwitch
        settingKey="closed_on_holidays"
        namespace="admin.config.business.holidays"
        initial={settings.values.closed_on_holidays === true}
        testId="closed-on-holidays-switch"
      />
      {holidays && <HolidayHoursSection list={holidays} />}
    </div>
  );
}
