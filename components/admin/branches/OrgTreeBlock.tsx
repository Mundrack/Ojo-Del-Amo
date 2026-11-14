"use client";

import type { DragEvent } from "react";
import { useTranslations } from "next-intl";
import { GripVertical, Move, Plus } from "lucide-react";
import {
  canMoveUnit,
  type Moving,
  type OrgForestNode,
  type OrgUnit,
} from "@/lib/branches-pure";
import OrgBranchLeaf from "@/components/admin/branches/OrgBranchLeaf";
import { ICON_BUTTON } from "@/components/admin/branches/ui";
import { cn } from "@/lib/utils";

/** Lo que el tablero presta a cada bloque (G02b): mover, soltar, arrastrar, agregar y editar. */
export interface BoardActions {
  /** El botón «Mover»: marca para soltar tocando el destino; sobre lo ya marcado, cancela. */
  startMove: (item: Moving) => void;
  /** Suelta lo marcado en un nivel (null = arriba de todo o sin nivel). */
  dropOn: (target: string | null) => void;
  /** Arrastre HTML5: siempre marca (no alterna) y `dragEnd` siempre limpia. */
  dragStart: (e: DragEvent<HTMLElement>, item: Moving) => void;
  dragOver: (e: DragEvent<HTMLElement>, target: string | null) => void;
  drop: (e: DragEvent<HTMLElement>, target: string | null) => void;
  dragEnd: (e: DragEvent<HTMLElement>) => void;
  addUnit: (parentId: string | null) => void;
  editUnit: (unit: OrgUnit) => void;
}

const NAME =
  "min-h-11 min-w-0 flex-1 truncate rounded-xl px-2 text-left text-sm text-ojo-cream";

/**
 * Un nivel del árbol como bloque (G02b), recursivo: solo el nombre (abre la
 * ventana de editar), «Mover» y «+» (nivel debajo); dentro, sus niveles y sus
 * sucursales. Es destino de arrastre; los cuatro manejadores detienen la
 * burbuja porque los bloques están anidados. Mientras algo se mueve, el
 * nombre pasa a ser «Soltar en …» y se deshabilita si el destino es inválido.
 */
export default function OrgTreeBlock({
  node,
  depth,
  units,
  moving,
  over,
  actions,
}: {
  node: OrgForestNode;
  depth: number;
  units: OrgUnit[];
  moving: Moving | null;
  over: string | null;
  actions: BoardActions;
}) {
  const t = useTranslations("admin.management.branches");
  const { unit } = node;
  const item: Moving = { type: "unit", id: unit.id, name: unit.name };
  const isMoving = moving?.type === "unit" && moving.id === unit.id;
  const valid =
    moving === null || moving.type === "branch" || canMoveUnit(units, moving.id, unit.id);
  const hasChildren = node.children.length > 0 || node.branches.length > 0;

  return (
    <li
      data-testid="org-unit"
      draggable
      onDragStart={(e) => actions.dragStart(e, item)}
      onDragOver={(e) => actions.dragOver(e, unit.id)}
      onDrop={(e) => actions.drop(e, unit.id)}
      onDragEnd={actions.dragEnd}
      className={cn(
        "rounded-2xl border p-2 transition-colors",
        over === unit.id ? "border-ojo-gold bg-ojo-gold/5" : "border-ojo-line/70",
        isMoving && "opacity-50",
        moving !== null && !valid && !isMoving && "opacity-40"
      )}
    >
      <div className="flex items-center gap-1">
        <GripVertical
          className="w-4 h-4 shrink-0 cursor-grab text-ojo-muted"
          aria-hidden
        />
        {moving ? (
          <button
            type="button"
            disabled={!valid}
            aria-label={t("drop_on", { name: unit.name })}
            onClick={() => actions.dropOn(unit.id)}
            className={cn(
              NAME,
              "border border-dashed border-ojo-gold/50 enabled:hover:bg-ojo-gold/10 disabled:cursor-not-allowed",
              depth === 0 && "font-medium"
            )}
          >
            {unit.name}
          </button>
        ) : (
          <button
            type="button"
            title={t("edit_hint")}
            onClick={() => actions.editUnit(unit)}
            className={cn(NAME, "hover:text-ojo-gold", depth === 0 && "font-medium")}
          >
            {unit.name}
          </button>
        )}
        <button
          type="button"
          aria-label={t("move", { name: unit.name })}
          aria-pressed={isMoving}
          onClick={() => actions.startMove(item)}
          className={cn(ICON_BUTTON, isMoving && "text-ojo-gold")}
        >
          <Move className="w-4 h-4" aria-hidden />
        </button>
        <button
          type="button"
          aria-label={t("add_unit_here", { name: unit.name })}
          onClick={() => actions.addUnit(unit.id)}
          className={ICON_BUTTON}
        >
          <Plus className="w-4 h-4" aria-hidden />
        </button>
      </div>
      {hasChildren && (
        <ul className="ml-5 mt-2 space-y-2 border-l border-ojo-line/60 pl-3">
          {node.children.map((child) => (
            <OrgTreeBlock
              key={child.unit.id}
              node={child}
              depth={depth + 1}
              units={units}
              moving={moving}
              over={over}
              actions={actions}
            />
          ))}
          {node.branches.map((b) => (
            <OrgBranchLeaf key={b.id} branch={b} moving={moving} actions={actions} />
          ))}
        </ul>
      )}
    </li>
  );
}
