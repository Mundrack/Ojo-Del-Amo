import { loadPanelAccess } from "@/lib/panel-access";
import { assetsSection, assetsTabOpens } from "@/lib/activos-sections";
import NoPermission from "@/components/admin/NoPermission";

/**
 * Abre una pestaña de Activos fijos solo a quien puede ver los bienes. Lo
 * de adentro ni se carga si no puede; la base igual negaría los datos.
 */
export default async function AssetsTabGate({
  slug,
  children,
}: {
  slug: string;
  children: React.ReactNode;
}) {
  const section = assetsSection(slug);
  const access = await loadPanelAccess();
  if (!section || !assetsTabOpens(access)) return <NoPermission />;
  return <>{children}</>;
}
