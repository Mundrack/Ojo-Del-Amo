import { loadPaymentSettings } from "@/lib/settings";
import { DEFAULT_PAYMENT_OPTIONS } from "@/lib/payment-options-pure";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import PaymentSettingsForm, {
  type PaymentFormValues,
} from "@/components/admin/config/PaymentSettingsForm";
import PaymentOptionsForm from "@/components/admin/config/PaymentOptionsForm";

export const dynamic = "force-dynamic";

/**
 * Configuración → Pagos (H07, DR11): los datos para transferencias y la
 * bandera `show_holder_id`. Antes solo se cambiaban desde el SQL Editor.
 * Desde 1.7, también las formas de pago que la web ofrece (tarjeta en el
 * local, efectivo al retirar y contra entrega), que viven en la misma fila.
 */
export default async function ConfiguracionPagosPage() {
  const { settings: data, degraded } = await loadPaymentSettings();
  const initial: PaymentFormValues = {
    bank: data?.bank ?? "",
    account_type: data?.account_type ?? "",
    account_number: data?.account_number ?? "",
    holder_name: data?.holder_name ?? "",
    holder_id: data?.holder_id ?? "",
    email: data?.email ?? "",
    show_holder_id: data?.show_holder_id ?? false,
  };
  const options = data
    ? {
        card_on_site: data.card_on_site,
        cash_on_pickup: data.cash_on_pickup,
        cash_on_delivery: data.cash_on_delivery,
      }
    : DEFAULT_PAYMENT_OPTIONS;
  return (
    <div>
      {degraded && <LoadErrorAlert />}
      <PaymentSettingsForm initial={initial} configured={!!data} />
      <PaymentOptionsForm initial={options} configured={!!data} />
    </div>
  );
}
