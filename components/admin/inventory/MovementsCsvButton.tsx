"use client";

import { useTranslations } from "next-intl";
import CsvButton from "@/components/admin/CsvButton";
import {
  MOVEMENT_KINDS,
  movementsCsv,
  type InventoryMovement,
  type MovementKind,
} from "@/lib/inventory-pure";

const COLUMNS = [
  "when",
  "item",
  "kind",
  "quantity",
  "unit",
  "unit_cost",
  "total",
  "balance",
  "avg",
  "reason",
  "who",
] as const;

/**
 * H34: descarga los movimientos mostrados como CSV (para el contador y la
 * tesis). Arma el CSV con los textos del idioma al tocar; el botón es el
 * único del panel (`CsvButton`, D107). D117: con dos o más sucursales, la
 * columna de la sucursal (con una, el CSV es el de siempre).
 */
export default function MovementsCsvButton({
  rows,
  showBranch = false,
}: {
  rows: InventoryMovement[];
  showBranch?: boolean;
}) {
  const t = useTranslations("admin.inventory.movements");
  function csv() {
    const labels = Object.fromEntries(
      MOVEMENT_KINDS.map((k) => [k, t(`kinds.${k}`)])
    ) as Record<MovementKind, string>;
    const columns = showBranch
      ? [COLUMNS[0], COLUMNS[1], "branch" as const, ...COLUMNS.slice(2)]
      : COLUMNS;
    return movementsCsv(
      rows,
      labels,
      columns.map((c) => t(`columns.${c}`)),
      showBranch
    );
  }
  return (
    <CsvButton
      filename={() =>
        `movimientos-inventario-${new Date().toISOString().slice(0, 10)}.csv`
      }
      csv={csv}
      disabled={rows.length === 0}
    />
  );
}
