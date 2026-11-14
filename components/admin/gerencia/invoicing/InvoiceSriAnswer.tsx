"use client";

import { useLocale, useTranslations } from "next-intl";
import { invoiceMoment, type SriAnswer } from "@/lib/invoicing-pure";

/**
 * La respuesta del SRI de un comprobante, a la vista (pedido del dueño del
 * 28-oct): cuándo lo autorizó y con qué número, o la primera vez que lo
 * devolvió o no lo autorizó (`sriAnswer`). Esa fecha es la base del plazo de
 * 24 h y no cambia con otro rechazo, que puede ser del otro tipo: por eso el
 * texto no la junta con el estado de hoy, y los rechazos siguientes están en
 * «Intentos con el SRI». El número de autorización (49 dígitos) va en letra
 * monoespaciada, se parte donde haga falta y se selecciona entero con un clic
 * (en el teléfono, manteniendo el dedo encima) para copiarlo. Sin respuesta
 * no dice nada: cada lista decide qué mostrar.
 */
export default function InvoiceSriAnswer({ answer }: { answer: SriAnswer }) {
  const t = useTranslations("admin.invoicing.sri");
  const locale = useLocale();
  if (answer.kind === "none") return null;
  const time = invoiceMoment(answer.at, locale);
  if (answer.kind === "rejected") return <>{t("first_rejection", { time })}</>;
  return (
    <>
      {t("authorized", { time })}
      {answer.number && (
        <>
          {" · "}
          {t("number")}{" "}
          <span
            className="font-mono break-all select-all text-ojo-cream/85"
            data-testid="invoice-authorization-number"
          >
            {answer.number}
          </span>
        </>
      )}
    </>
  );
}
