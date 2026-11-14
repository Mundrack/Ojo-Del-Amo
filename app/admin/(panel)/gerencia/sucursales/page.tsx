import { getTranslations } from "next-intl/server";
import { loadBranchesData } from "@/lib/branches";
import { loadModuleSwitches } from "@/lib/settings";
import { orgForest, orgTree, sortBranches } from "@/lib/branches-pure";
import { toEcuadorDateKey } from "@/lib/utils";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import LegalEntitiesCard from "@/components/admin/branches/LegalEntitiesCard";
import BranchCard from "@/components/admin/branches/BranchCard";
import PermitsPanel from "@/components/admin/branches/PermitsPanel";
import OrgTreePanel from "@/components/admin/branches/OrgTreePanel";
import GerenciaTabGate from "@/components/admin/GerenciaTabGate";

export const dynamic = "force-dynamic";

/**
 * Gerencia → Sucursales (G02): entidades legales (cada RUC), sucursales con
 * sus cajas y permisos de funcionamiento. Con `module_sucursales` apagado el
 * negocio tiene una sola sucursal y el árbol no se muestra; encendido, el
 * árbol es un tablero de bloques que se mueven (G02b). Es solo del dueño
 * (G03): sus funciones validan `is_admin()`.
 */
export default function SucursalesPage() {
  return (
    <GerenciaTabGate slug="sucursales">
      <Sucursales />
    </GerenciaTabGate>
  );
}

async function Sucursales() {
  const [t, data, modules] = await Promise.all([
    getTranslations("admin.management.branches"),
    loadBranchesData(),
    loadModuleSwitches("gerencia.sucursales.modulos"),
  ]);
  const multi = modules.switches.module_sucursales;
  const tree = orgTree(data.units);
  const branches = sortBranches(data.branches);
  const forest = orgForest(data.units, branches);
  return (
    <div className="space-y-6">
      {(data.degraded || modules.degraded) && <LoadErrorAlert />}
      {!multi && (
        <p
          className="rounded-2xl border border-ojo-line/70 p-4 text-xs text-ojo-cream/70"
          data-testid="branches-single"
        >
          {t("single_hint")}
        </p>
      )}
      <LegalEntitiesCard entities={data.entities} multiEnabled={multi} />
      <section className="card-elevated rounded-3xl p-5 md:p-6 space-y-4">
        <div>
          <h2 className="font-display text-xl text-ojo-cream">{t("branches_title")}</h2>
          <p className="mt-1 text-xs text-ojo-cream/70">{t("branches_hint")}</p>
        </div>
        <ul className="space-y-4">
          {branches.map((b) => (
            <BranchCard
              key={b.id}
              branch={b}
              registers={data.registers.filter((r) => r.branch_id === b.id)}
              entities={data.entities}
              tree={tree}
              multiEnabled={multi}
            />
          ))}
        </ul>
      </section>
      {multi && (
        <OrgTreePanel forest={forest} units={data.units} tree={tree} kinds={data.kinds} />
      )}
      <PermitsPanel
        permits={data.permits}
        branches={branches}
        todayKey={toEcuadorDateKey(new Date())}
      />
    </div>
  );
}
