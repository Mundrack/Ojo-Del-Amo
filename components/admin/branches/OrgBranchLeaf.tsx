"use client";

import { useTranslations } from "next-intl";
import { Move, Store } from "lucide-react";
import type { Branch, Moving } from "@/lib/branches-pure";
import type { BoardActions } from "@/components/admin/branches/OrgTreeBlock";
import { ICON_BUTTON } from "@/components/admin/branches/ui";
import { cn } from "@/lib/utils";

/**
 * Una sucursal colgada del árbol (G02b): hoja que se mueve, arrastrando o con
 * «Mover», a otro nivel o a «Sin nivel»; no es destino de nada. Sus datos se
 * editan en su tarjeta, arriba. Los eventos de soltar no se detienen aquí:
 * suben al nivel que la contiene, que es el destino real.
 */
export default function OrgBranchLeaf({
  branch,
  moving,
  actions,
}: {
  branch: Branch;
  moving: Moving | null;
  actions: Pick<BoardActions, "startMove" | "dragStart" | "dragEnd">;
}) {
  const t = useTranslations("admin.management.branches");
  const item: Moving = { type: "branch", id: branch.id, name: branch.name };
  const isMoving = moving?.type === "branch" && moving.id === branch.id;

  return (
    <li
      data-testid="org-branch"
      draggable
      onDragStart={(e) => actions.dragStart(e, item)}
      onDragEnd={actions.dragEnd}
      className={cn(
        "flex items-center gap-2 rounded-xl border border-ojo-line/50 pl-3 pr-1 text-sm",
        isMoving && "opacity-50"
      )}
    >
      <Store className="w-4 h-4 shrink-0 text-ojo-gold" aria-hidden />
      <span className="min-w-0 flex-1 truncate py-2 text-ojo-cream">
        {branch.name}
        <span className="text-[11px] text-ojo-cream/70">
          {" "}
          · {t(`statuses.${branch.status}`)}
        </span>
      </span>
      <button
        type="button"
        aria-label={t("move", { name: branch.name })}
        aria-pressed={isMoving}
        onClick={() => actions.startMove(item)}
        className={cn(ICON_BUTTON, isMoving && "text-ojo-gold")}
      >
        <Move className="w-4 h-4" aria-hidden />
      </button>
    </li>
  );
}
