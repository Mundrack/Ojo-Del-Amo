import SectionGate from "@/components/admin/SectionGate";

/** Menú: solo para quien tiene el permiso de la sección (G03). */
export default function MenuLayout({ children }: { children: React.ReactNode }) {
  return <SectionGate href="/admin/menu">{children}</SectionGate>;
}
