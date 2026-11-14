import { redirect } from "next/navigation";

export const dynamic = "force-dynamic";

export default function GastosIndex() {
  redirect("/admin/gastos/stock");
}
