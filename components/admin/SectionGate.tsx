import { loadPanelAccess } from "@/lib/panel-access";
import { canOpen, sectionOf } from "@/lib/panel-sections-pure";
import NoPermission from "./NoPermission";

/**
 * Abre una sección del panel solo a quien tiene su permiso (G03). Es
 * comodidad: si alguien entra por la URL sin permiso, la base tampoco le
 * daría los datos.
 */
export default async function SectionGate({
  href,
  children,
}: {
  href: string;
  children: React.ReactNode;
}) {
  const section = sectionOf(href);
  const access = await loadPanelAccess();
  if (!section || !canOpen(access, section)) return <NoPermission />;
  return <>{children}</>;
}
