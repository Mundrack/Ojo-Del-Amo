import { useTranslations } from "next-intl";
import SectionTabs from "@/components/admin/SectionTabs";
import { ANNUAL_VIEWS, type AnnualView } from "@/lib/annual-pure";

/**
 * Las vistas de «Anual y salidas» (G13): salidas, vacaciones y utilidades.
 * Sin permiso de nómina solo queda la de vacaciones. Desde la fila 2.2, un
 * selector en el celular.
 */
export default function AnnualSubNav({
  current,
  views = ANNUAL_VIEWS,
}: {
  current: AnnualView;
  views?: readonly AnnualView[];
}) {
  const t = useTranslations("admin.hr.annual.views");
  const tabs = views.map((v) => ({
    key: v,
    href: `/admin/rrhh/anual?vista=${v}`,
    label: t(v),
    active: v === current,
  }));
  return (
    <SectionTabs
      label={t("label")}
      groups={[{ key: "annual", tabs }]}
      variant="pills"
      testId="annual-views"
    />
  );
}
