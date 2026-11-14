/**
 * Inventario → Movimientos (D110; revisión visual del 3-nov, hallazgo 15):
 * la merma de un pedido anulado la anota `order_void_waste` como «Merma:
 * pedido anulado (<código>)», con el código del motivo (`restaurant_error`).
 * El libro es inmutable, así que la pantalla reconoce esa nota y muestra el
 * motivo con su texto del panel («Error del local»), también en las filas
 * que ya existen. `movimientos-merma.test.ts` cuida que la base siga
 * escribiendo esa forma.
 */
const VOID_WASTE = /^Merma: pedido anulado \(([a-z_]+)\)$/;

/** El código del motivo de una merma por anulación, o null si la nota es otra. */
export function voidWasteReasonCode(reason: string | null): string | null {
  return reason ? (VOID_WASTE.exec(reason)?.[1] ?? null) : null;
}
