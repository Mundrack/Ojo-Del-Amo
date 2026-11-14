import Link from "next/link";
import { useTranslations } from "next-intl";
import { cn } from "@/lib/utils";
import { MDT_REGISTRATIONS, type MdtRegistration } from "@/lib/tax-filings-pure";

/** Los tres registros de Salarios en Línea (G14b), dentro de su vista. */
export default function RegistrationNav({
  current,
  year,
}: {
  current: MdtRegistration;
  year: number;
}) {
  const t = useTranslations("admin.hr.filings.registrations");
  return (
    <nav
      className="flex flex-wrap items-center gap-2 print:hidden"
      aria-label={t("label")}
    >
      {(Object.keys(MDT_REGISTRATIONS) as MdtRegistration[]).map((r) => (
        <Link
          key={r}
          href={`/admin/rrhh/declaraciones?vista=salarios&registro=${r}&anio=${year}`}
          aria-current={r === current ? "page" : undefined}
          className={cn(
            "rounded-full border px-3 py-1 text-xs",
            r === current
              ? "border-ojo-gold bg-ojo-gold/15 text-ojo-gold"
              : "border-ojo-line text-ojo-cream/80 hover:text-ojo-cream"
          )}
        >
          {t(r)}
        </Link>
      ))}
    </nav>
  );
}
