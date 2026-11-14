import { loadPanelAccess } from "@/lib/panel-access";
import { accountingSection, accountingTabOpens } from "@/lib/contabilidad-sections";
import NoPermission from "@/components/admin/NoPermission";

/**
 * Abre una pestaña de Contabilidad solo a quien puede ver los libros. Lo de
 * adentro ni se carga si no puede; la base igual negaría los datos.
 */
export default async function AccountingTabGate({
  slug,
  children,
}: {
  slug: string;
  children: React.ReactNode;
}) {
  const section = accountingSection(slug);
  const access = await loadPanelAccess();
  if (!section || !accountingTabOpens(access)) return <NoPermission />;
  return <>{children}</>;
}
