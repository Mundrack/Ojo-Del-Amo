import SectionGate from "@/components/admin/SectionGate";

/** Órdenes: el dueño y el personal con `orders.view` (G03). */
export default function OrdenesLayout({ children }: { children: React.ReactNode }) {
  return <SectionGate href="/admin/ordenes">{children}</SectionGate>;
}
