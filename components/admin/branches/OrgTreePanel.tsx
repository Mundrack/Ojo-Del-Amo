"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { Plus, Store } from "lucide-react";
import type { OrgForest, OrgTreeNode, OrgUnit, OrgUnitKind } from "@/lib/branches-pure";
import OrgTreeBoard from "@/components/admin/branches/OrgTreeBoard";
import OrgUnitDialog from "@/components/admin/branches/OrgUnitDialog";
import BranchCreateDialog from "@/components/admin/branches/BranchCreateDialog";
import { BUTTON, GOLD } from "@/components/admin/branches/ui";

/** Qué ventana de nivel está abierta: una nueva (debajo de `parentId`) o una existente. */
interface UnitDialogState {
  unit?: OrgUnit;
  parentId: string | null;
}

/**
 * Árbol de la cadena (G02, reescrito en G02b): solo con Sucursales encendido.
 * Compone la cabecera, los botones de agregar, el tablero de bloques y las
 * dos ventanas emergentes (nivel y sucursal nueva), que se montan con `key`
 * para arrancar limpias cada vez que se abren.
 */
export default function OrgTreePanel({
  forest,
  units,
  tree,
  kinds,
}: {
  forest: OrgForest;
  units: OrgUnit[];
  tree: OrgTreeNode[];
  kinds: OrgUnitKind[];
}) {
  const t = useTranslations("admin.management.branches");
  const [unitDialog, setUnitDialog] = useState<UnitDialogState | null>(null);
  const [branchDialog, setBranchDialog] = useState<{ unitId: string | null } | null>(
    null
  );
  const unitKey = unitDialog
    ? (unitDialog.unit?.id ?? `new-${unitDialog.parentId ?? "top"}`)
    : "closed";

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="org-tree"
    >
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("tree_title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("tree_hint")}</p>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("board_hint")}</p>
      </div>
      <div className="flex flex-wrap gap-2">
        <button
          type="button"
          onClick={() => setUnitDialog({ parentId: null })}
          className={GOLD}
        >
          <Plus className="w-3.5 h-3.5" aria-hidden />
          {t("add_unit")}
        </button>
        <button
          type="button"
          onClick={() => setBranchDialog({ unitId: null })}
          className={BUTTON}
        >
          <Store className="w-3.5 h-3.5" aria-hidden />
          {t("add_branch")}
        </button>
      </div>
      <OrgTreeBoard
        forest={forest}
        units={units}
        onAddUnit={(parentId) => setUnitDialog({ parentId })}
        onEditUnit={(unit) => setUnitDialog({ unit, parentId: unit.parent_id })}
      />
      <OrgUnitDialog
        key={unitKey}
        open={unitDialog !== null}
        onClose={() => setUnitDialog(null)}
        onAddBranch={(id) => {
          setUnitDialog(null);
          setBranchDialog({ unitId: id });
        }}
        kinds={kinds}
        tree={tree}
        units={units}
        unit={unitDialog?.unit}
        parentId={unitDialog?.parentId ?? null}
      />
      <BranchCreateDialog
        key={branchDialog ? (branchDialog.unitId ?? "none") : "closed"}
        open={branchDialog !== null}
        onClose={() => setBranchDialog(null)}
        tree={tree}
        unitId={branchDialog?.unitId ?? null}
      />
    </section>
  );
}
