import { Suspense } from "react";
import type { Metadata } from "next";
import { getTranslations } from "next-intl/server";
import { Loader2 } from "lucide-react";
import PayphoneReturn from "@/components/public/PayphoneReturn";
import { privateMetadata } from "@/lib/seo";

// La vuelta de un pago: fuera de Google.
export async function generateMetadata(): Promise<Metadata> {
  const t = await getTranslations("online_payment");
  return privateMetadata(t("meta_title"), { follow: false });
}

/**
 * 3b: aquí vuelve el cliente desde el formulario de PayPhone, con `id` y
 * `clientTransactionId` en la dirección. La confirmación la hace el servidor
 * (Edge Function `payphone`) en los 5 minutos que da PayPhone; después, el
 * seguimiento del pedido.
 */
export default function PagoPayphonePage() {
  return (
    <div className="pt-28 md:pt-36 pb-24">
      <div className="mx-auto max-w-xl px-5 md:px-8">
        <Suspense
          fallback={
            <div className="py-24 text-center">
              <Loader2 className="w-8 h-8 animate-spin text-ojo-gold mx-auto" />
            </div>
          }
        >
          <PayphoneReturn />
        </Suspense>
      </div>
    </div>
  );
}
