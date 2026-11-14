import { redirect } from "next/navigation";
import { getTranslations } from "next-intl/server";
import { loadPayslip } from "@/lib/payroll";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import PrintButton from "@/components/admin/PrintButton";
import RrhhNotice from "@/components/admin/rrhh/RrhhNotice";
import PayslipSheet from "@/components/admin/rrhh/PayslipSheet";

export const dynamic = "force-dynamic";

/**
 * Mi rol de pagos (G12): la persona ve e imprime el suyo, solo de nóminas
 * cerradas. La base decide (payslip_detail); aquí no se filtra nada. Sin
 * rol, vuelve a Mi ficha.
 */
export default async function MiRolPage({
  searchParams,
}: {
  searchParams: Promise<{ id?: string }>;
}) {
  const { id } = await searchParams;
  if (!id) redirect("/admin/mi-ficha");
  const t = await getTranslations("admin.hr.payroll");
  const read = await loadPayslip(id);
  // Lote 6 (r4): también sin el rol la página dice dónde está, como el 107
  // de Mi ficha (D110); antes quedaba solo el aviso, sin título.
  if (!read.data)
    return (
      <div className="space-y-4">
        <h1 className="font-display text-2xl text-ojo-cream">{t("payslip_title")}</h1>
        {read.error ? (
          <RrhhNotice error={read.error} message={read.message} />
        ) : (
          <LoadErrorAlert />
        )}
      </div>
    );
  return (
    <div className="space-y-6">
      <h1 className="sr-only">{t("payslip_title")}</h1>
      <PrintButton label={t("print")} />
      <PayslipSheet
        slip={read.data.slip}
        period={read.data.period}
        draft={read.data.status !== "closed"}
      />
    </div>
  );
}
