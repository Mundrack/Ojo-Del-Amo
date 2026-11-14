import SectionGate from "@/components/admin/SectionGate";

/** Datos personales: solo para quien tiene el permiso de la sección (G03). */
export default function DatosLayout({ children }: { children: React.ReactNode }) {
  return <SectionGate href="/admin/datos">{children}</SectionGate>;
}
