"use client";

import PanelErrorView from "@/components/admin/PanelErrorView";

/** Error inesperado en cualquier pantalla del panel: conserva el menú lateral (H06d). */
export default function PanelError(props: {
  error: Error & { digest?: string };
  reset: () => void;
}) {
  return <PanelErrorView scope="panel" {...props} />;
}
