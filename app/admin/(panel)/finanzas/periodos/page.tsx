import { redirect } from "next/navigation";

export const dynamic = "force-dynamic";

export default function PeriodosRedirect() {
  redirect("/admin/finanzas/comparativo");
}
