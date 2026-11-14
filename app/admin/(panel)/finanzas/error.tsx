"use client";

import PanelErrorView from "@/components/admin/PanelErrorView";

/** Error en Finanzas: misma pantalla del panel, con su ámbito en el registro (H06d). */
export default function FinanzasError(props: {
  error: Error & { digest?: string };
  reset: () => void;
}) {
  return <PanelErrorView scope="finanzas" {...props} />;
}
