import { getTranslations } from "next-intl/server";
import { fetchAuthorityRequests } from "@/lib/customers";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import GerenciaTabGate from "@/components/admin/GerenciaTabGate";
import CustomerSearch from "@/components/admin/customers/CustomerSearch";
import AuthorityRequestsPanel from "@/components/admin/customers/AuthorityRequestsPanel";

export const dynamic = "force-dynamic";

/**
 * Gerencia → Clientes (G06): la ficha de un cliente registrado (con huella
 * al abrirla) y los requerimientos de autoridad: el oficio, su aprobación
 * con segundo factor, la exportación limitada a lo pedido y el registro de
 * cada entrega. La base decide permisos y MFA; aquí solo se muestra.
 */
export default function ClientesPage() {
  return (
    <GerenciaTabGate slug="clientes">
      <Clientes />
    </GerenciaTabGate>
  );
}

async function Clientes() {
  const [t, requests] = await Promise.all([
    getTranslations("admin.management.customers"),
    fetchAuthorityRequests(),
  ]);
  return (
    <div className="space-y-6" data-testid="customers-page">
      <p className="rounded-2xl border border-ojo-line/70 p-4 text-xs text-ojo-cream/70">
        {t("hint")}
      </p>
      {requests.degraded && <LoadErrorAlert />}
      <CustomerSearch />
      <AuthorityRequestsPanel overview={requests.data} />
    </div>
  );
}
