import { redirect } from "next/navigation";

export const dynamic = "force-dynamic";

export default function ComprasRedirect() {
  redirect("/admin/gastos/stock");
}
