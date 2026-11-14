import { useTranslations } from "next-intl";
import SectionTabs from "@/components/admin/SectionTabs";
import { FILINGS_VIEWS, type FilingsView } from "@/lib/compliance-pure";

/**
 * Las vistas de «Declaraciones» (G14a): el calendario con su casilla
 * «hecho», las retenciones (103), la planilla del IESS y los ajustes. El
 * calendario muestra cuántas vencen o ya vencieron. Desde la fila 2.2, un
 * selector en el celular.
 */
export default function FilingsSubNav({
  current,
  counts,
}: {
  current: FilingsView;
  counts: { overdue: number; soon: number };
}) {
  const t = useTranslations("admin.hr.filings.views");
  const pending = counts.overdue + counts.soon;
  const tabs = FILINGS_VIEWS.map((v) => ({
    key: v,
    href: `/admin/rrhh/declaraciones?vista=${v}`,
    label: t(v),
    active: v === current,
    count: v === "calendario" && pending > 0 ? pending : undefined,
  }));
  return (
    <SectionTabs
      label={t("label")}
      groups={[{ key: "filings", tabs }]}
      variant="pills"
      testId="filings-views"
    />
  );
}
