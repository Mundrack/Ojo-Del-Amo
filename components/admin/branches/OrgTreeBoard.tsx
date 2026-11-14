"use client";

import { useRef, useState, type DragEvent, type KeyboardEvent } from "react";
import { useTranslations } from "next-intl";
import { ArrowUpToLine, X } from "lucide-react";
import { moveBranch, moveOrgUnit } from "@/lib/services/branches";
import {
  canMoveUnit,
  type Moving,
  type OrgForest,
  type OrgForestNode,
  type OrgUnit,
} from "@/lib/branches-pure";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import OrgTreeBlock, {
  type BoardActions,
} from "@/components/admin/branches/OrgTreeBlock";
import OrgBranchLeaf from "@/components/admin/branches/OrgBranchLeaf";
import { BUTTON, GOLD } from "@/components/admin/branches/ui";
import { cn } from "@/lib/utils";

/** La ficha fija («arriba de todo» o «sin nivel») cuando es el destino resaltado. */
const ROOT_TARGET = "";
/**
 * Tipo MIME propio del arrastre: Firefox exige algún dato para iniciarlo y los
 * campos de texto de la página no aceptan este tipo, así que soltar un bloque
 * sobre uno no pega el id. El destino no lo lee: usa el estado `moving`.
 */
const MOVE_MIME = "application/x-ojo-move";

/** El nivel del que cuelga hoy una sucursal, buscándola en el bosque. */
function branchParent(nodes: OrgForestNode[], branchId: string): string | null {
  for (const node of nodes) {
    if (node.branches.some((b) => b.id === branchId)) return node.unit.id;
    const found = branchParent(node.children, branchId);
    if (found !== null) return found;
  }
  return null;
}

/**
 * El tablero del árbol (G02b): bloques anidados que se mueven arrastrando con
 * el ratón (HTML5 nativo) o, en el celular y con el teclado, con «Mover» y un
 * toque en el destino. Los dos caminos terminan en `requestMove`: bloqueo
 * visual (`canMoveUnit`), pregunta, RPC de solo mover y anuncio en la región
 * `aria-live`; si la base rechaza, su `message` se muestra tal cual. El estado
 * cambia solo en manejadores: en `dragStart` se difiere con `setTimeout 0`
 * porque Chrome cancela el arrastre si el nodo cambia durante el evento. Los
 * botones de la ficha «Moviendo…» y «Soltar en «Sin nivel»» se desmontan al
 * terminar: antes, el foco pasa al tablero (`tabIndex -1`) para no caer al body.
 */
export default function OrgTreeBoard({
  forest,
  units,
  onAddUnit,
  onEditUnit,
}: {
  forest: OrgForest;
  units: OrgUnit[];
  onAddUnit: (parentId: string | null) => void;
  onEditUnit: (unit: OrgUnit) => void;
}) {
  const t = useTranslations("admin.management.branches");
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const board = useRef<HTMLElement>(null);
  const [moving, setMoving] = useState<Moving | null>(null);
  const [over, setOver] = useState<string | null>(null);
  const [live, setLive] = useState("");

  const unitName = (id: string) => units.find((u) => u.id === id)?.name ?? "";
  const isValidTarget = (target: string | null) =>
    moving !== null &&
    (moving.type === "branch" || canMoveUnit(units, moving.id, target));
  const currentParent = (item: Moving) =>
    item.type === "unit"
      ? (units.find((u) => u.id === item.id)?.parent_id ?? null)
      : branchParent(forest.roots, item.id);

  /** Antes de desmontar el botón que tiene el foco, lo pasa al tablero. */
  function focusBoard() {
    board.current?.focus();
  }

  function cancelMove() {
    focusBoard();
    setMoving(null);
    setOver(null);
    setLive("");
  }

  /** Marca lo que se mueve; siempre marca (es lo que usa el arrastre). */
  function markMove(item: Moving) {
    setMoving(item);
    setOver(null);
    setLive(
      t(item.type === "unit" ? "moving_unit" : "moving_branch", { name: item.name })
    );
  }

  /** El botón «Mover»: marca, y un segundo toque sobre lo ya marcado cancela. */
  function startMove(item: Moving) {
    if (moving?.id === item.id) return cancelMove();
    markMove(item);
  }

  async function requestMove(target: string | null) {
    const item = moving;
    if (!item) return;
    if (!isValidTarget(target)) {
      setLive(t("cannot_move_inside"));
      return;
    }
    if (currentParent(item) === target) return cancelMove();
    focusBoard();
    setMoving(null);
    setOver(null);
    const targetName = target ? unitName(target) : "";
    const question =
      item.type === "unit"
        ? target
          ? "confirm_move"
          : "confirm_move_top"
        : target
          ? "confirm_move_branch"
          : "confirm_move_branch_none";
    const ok = await ask({
      message: t(question, { name: item.name, target: targetName }),
      okLabel: t("move_ok"),
    });
    if (!ok) {
      setLive("");
      return;
    }
    const moved = await run(
      item.type === "unit" ? moveOrgUnit(item.id, target) : moveBranch(item.id, target),
      t("saved")
    );
    if (moved) {
      const done = target ? "moved" : item.type === "unit" ? "moved_top" : "moved_none";
      setLive(t(done, { name: item.name, target: targetName }));
    }
  }

  function dragStart(e: DragEvent<HTMLElement>, item: Moving) {
    e.stopPropagation();
    e.dataTransfer.setData(MOVE_MIME, item.id);
    e.dataTransfer.effectAllowed = "move";
    window.setTimeout(() => markMove(item), 0);
  }
  function dragOver(e: DragEvent<HTMLElement>, target: string | null) {
    e.stopPropagation();
    if (!isValidTarget(target)) return;
    e.preventDefault();
    e.dataTransfer.dropEffect = "move";
    const key = target ?? ROOT_TARGET;
    if (over !== key) setOver(key);
  }
  function drop(e: DragEvent<HTMLElement>, target: string | null) {
    e.stopPropagation();
    e.preventDefault();
    void requestMove(target);
  }
  function dragEnd(e: DragEvent<HTMLElement>) {
    e.stopPropagation();
    // Termine como termine (en un destino, fuera de todo o sobre un campo de la
    // página), el tablero vuelve a la normalidad; `drop` ya leyó `moving`.
    setMoving(null);
    setOver(null);
    setLive("");
  }
  function onKeyDown(e: KeyboardEvent<HTMLElement>) {
    if (e.key === "Escape" && moving) {
      e.preventDefault();
      cancelMove();
    }
  }

  const actions: BoardActions = {
    startMove,
    dropOn: (target) => void requestMove(target),
    dragStart,
    dragOver,
    drop,
    dragEnd,
    addUnit: onAddUnit,
    editUnit: onEditUnit,
  };
  const movingBranch = moving?.type === "branch";

  return (
    <section
      ref={board}
      tabIndex={-1}
      onKeyDown={onKeyDown}
      aria-busy={busy}
      className="space-y-3 rounded-2xl outline-none focus-visible:ring-1 focus-visible:ring-ojo-gold/40"
    >
      <div role="status" aria-live="polite" className="sr-only">
        {live}
      </div>
      {moving && (
        <div className="flex flex-wrap items-center gap-2 rounded-2xl border border-ojo-gold/40 bg-ojo-gold/5 p-3 text-xs text-ojo-cream/80">
          <span className="flex-1 min-w-[12rem]">
            {t(moving.type === "unit" ? "moving_unit" : "moving_branch", {
              name: moving.name,
            })}
          </span>
          {moving.type === "unit" && (
            <button
              type="button"
              data-testid="org-top-level"
              onClick={() => actions.dropOn(null)}
              onDragOver={(e) => dragOver(e, null)}
              onDrop={(e) => drop(e, null)}
              className={cn(
                GOLD,
                over === ROOT_TARGET && "bg-ojo-gold/15 ring-1 ring-ojo-gold"
              )}
            >
              <ArrowUpToLine className="w-3.5 h-3.5" aria-hidden />
              {t("drop_top")}
            </button>
          )}
          <button type="button" onClick={cancelMove} className={BUTTON}>
            <X className="w-3.5 h-3.5" aria-hidden />
            {t("cancel_move")}
          </button>
        </div>
      )}
      {forest.roots.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("tree_empty")}</p>
      ) : (
        <ul data-testid="org-roots" className="space-y-2">
          {forest.roots.map((node) => (
            <OrgTreeBlock
              key={node.unit.id}
              node={node}
              depth={0}
              units={units}
              moving={moving}
              over={over}
              actions={actions}
            />
          ))}
        </ul>
      )}
      <div
        data-testid="org-unassigned"
        onDragOver={(e) => movingBranch && dragOver(e, null)}
        onDrop={(e) => movingBranch && drop(e, null)}
        className={cn(
          "space-y-2 rounded-2xl border border-dashed p-3",
          movingBranch && over === ROOT_TARGET
            ? "border-ojo-gold bg-ojo-gold/5"
            : "border-ojo-line"
        )}
      >
        <p className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted">
          {t("no_unit")}
        </p>
        {movingBranch && (
          <button type="button" onClick={() => actions.dropOn(null)} className={GOLD}>
            {t("drop_none")}
          </button>
        )}
        {forest.unassigned.length > 0 && (
          <ul className="space-y-2">
            {forest.unassigned.map((b) => (
              <OrgBranchLeaf key={b.id} branch={b} moving={moving} actions={actions} />
            ))}
          </ul>
        )}
      </div>
    </section>
  );
}
