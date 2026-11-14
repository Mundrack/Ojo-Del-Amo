import SectionGate from "@/components/admin/SectionGate";
import InventoryNav from "@/components/admin/inventory/InventoryNav";

/**
 * Inventario: solo para quien tiene el permiso de la sección (G03). Desde
 * D48, con su barra: el stock, los movimientos y la producción posible.
 */
export default function InventarioLayout({ children }: { children: React.ReactNode }) {
  return (
    <SectionGate href="/admin/inventario">
      <InventoryNav />
      {children}
    </SectionGate>
  );
}
