import { loadPanelAccess } from "@/lib/panel-access";
import { gerenciaSection, gerenciaTabOpens } from "@/lib/gerencia-sections";
import NoPermission from "./NoPermission";

/**
 * Abre una pestaña de Gerencia solo a quien tiene su permiso (G03). Lo que
 * va adentro ni se carga si no lo tiene; la base igual negaría los datos.
 */
export default async function GerenciaTabGate({
  slug,
  children,
}: {
  slug: string;
  children: React.ReactNode;
}) {
  const section = gerenciaSection(slug);
  const access = await loadPanelAccess();
  if (!section || !gerenciaTabOpens(access, section)) return <NoPermission />;
  return <>{children}</>;
}
