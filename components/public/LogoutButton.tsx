"use client";

import { useRouter } from "next/navigation";
import { LogOut } from "lucide-react";
import { useTranslations } from "next-intl";
import { signOutThisDevice } from "@/lib/services/session";
import { toast } from "sonner";

export default function LogoutButton() {
  const t = useTranslations("account");
  const router = useRouter();
  async function logout() {
    await signOutThisDevice();
    toast.success(t("signed_out"));
    router.push("/");
    router.refresh();
  }
  return (
    <button
      onClick={logout}
      className="inline-flex items-center gap-2 rounded-full border border-ojo-line hover:border-ojo-gold px-4 py-2 text-sm text-ojo-cream/80 hover:text-ojo-gold transition-all"
    >
      <LogOut className="w-4 h-4" /> {t("logout")}
    </button>
  );
}
