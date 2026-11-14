import { loadPanelAccess } from "@/lib/panel-access";
import { rrhhSection, rrhhTabOpens } from "@/lib/rrhh-sections";
import NoPermission from "@/components/admin/NoPermission";

/**
 * Abre una pestaña de RRHH solo a quien tiene su permiso. Lo de adentro ni
 * se carga si no lo tiene; la base igual negaría los datos.
 */
export default async function RrhhTabGate({
  slug,
  children,
}: {
  slug: string;
  children: React.ReactNode;
}) {
  const section = rrhhSection(slug);
  const access = await loadPanelAccess();
  if (!section || !rrhhTabOpens(access, section)) return <NoPermission />;
  return <>{children}</>;
}
