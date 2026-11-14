import { Suspense } from "react";
import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { getTranslations } from "next-intl/server";
import OrderTracker from "@/components/public/OrderTracker";
import { privateMetadata } from "@/lib/seo";
import { parseUuid } from "@/lib/validation";
import { Loader2 } from "lucide-react";

// El seguimiento muestra los datos del pedido de una persona: fuera de Google.
export async function generateMetadata(): Promise<Metadata> {
  const t = await getTranslations("tracking");
  return privateMetadata(t("meta_title"), { follow: false });
}

/**
 * Página pública de seguimiento de un pedido. Funciona con o sin cuenta:
 * los datos se leen vía la RPC `track_orders_v2` (el uuid del pedido es la
 * "llave" — solo quien tiene el enlace puede verlo). Una URL que no lleva un
 * uuid no es un pedido que «falló»: es una página que no existe, y responde
 * con la 404 de la casa (regla S11, DR38; hallazgo rutas-errores-4 de docs/26).
 */
export default async function SeguimientoPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const id = parseUuid((await params).id);
  if (!id) notFound();

  return (
    <div className="pt-28 md:pt-36 pb-24">
      <div className="mx-auto max-w-4xl px-5 md:px-8">
        <Suspense
          fallback={
            <div className="py-24 text-center">
              <Loader2 className="w-8 h-8 animate-spin text-ojo-gold mx-auto" />
            </div>
          }
        >
          <OrderTracker orderId={id} />
        </Suspense>
      </div>
    </div>
  );
}
