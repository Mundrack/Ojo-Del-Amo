"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { useTranslations } from "next-intl";
import { CheckCircle2, Loader2, XCircle } from "lucide-react";
import { payphoneReturn } from "@/lib/online-payment-pure";
import { confirmPayphone } from "@/lib/services/orders";

type View =
  | { state: "confirming" }
  | { state: "approved"; orderId: string }
  | { state: "failed"; orderId: string | null; code: string };

/** Lo que se espera antes de llevar al seguimiento, para que se lea el «aprobado». */
const REDIRECT_MS = 1500;

/**
 * 3b: la vuelta desde PayPhone. Confirma el pago una sola vez (la Edge
 * Function lo registra y, si no cuadra, lo anula) y lleva al seguimiento del
 * pedido. Si no se completó, lo dice con el texto de su código y deja volver
 * al pedido para intentarlo otra vez.
 */
export default function PayphoneReturn() {
  const t = useTranslations("online_payment");
  const te = useTranslations("errors");
  const params = useSearchParams();
  const router = useRouter();
  const back = useMemo(() => payphoneReturn(params), [params]);
  const [view, setView] = useState<View>(
    back ? { state: "confirming" } : { state: "failed", orderId: null, code: "missing" }
  );
  const started = useRef(false);

  useEffect(() => {
    if (!back || started.current) return;
    started.current = true;
    void confirmPayphone(back.id, back.clientTxId).then((r) => {
      const orderId = r.order_id ?? null;
      if (r.ok && orderId) {
        setView({ state: "approved", orderId });
        window.setTimeout(() => router.replace(`/pedido/${orderId}`), REDIRECT_MS);
      } else {
        setView({ state: "failed", orderId, code: r.error ?? "default" });
      }
    });
  }, [back, router]);

  if (view.state === "confirming") {
    return (
      <div className="py-24 text-center" role="status">
        <Loader2 className="w-8 h-8 animate-spin text-ojo-gold mx-auto" />
        <p className="mt-4 text-sm text-ojo-cream/70">{t("confirming")}</p>
      </div>
    );
  }
  if (view.state === "approved") {
    return (
      <div className="py-24 text-center" role="status">
        <CheckCircle2 className="w-10 h-10 text-ojo-ok mx-auto" />
        <p className="mt-4 font-display text-2xl text-ojo-cream">{t("approved")}</p>
      </div>
    );
  }
  const detail =
    view.code === "missing"
      ? t("missing")
      : te.has(view.code)
        ? te(view.code)
        : te("default");
  return (
    <div className="card-elevated rounded-3xl p-6 md:p-8 text-center" role="alert">
      <XCircle className="w-10 h-10 text-ojo-danger mx-auto" />
      <p className="mt-4 font-display text-2xl text-ojo-cream">{t("failed")}</p>
      <p className="mt-2 text-sm text-ojo-cream/70">{detail}</p>
      {view.orderId && (
        <Link
          href={`/pedido/${view.orderId}`}
          className="mt-6 inline-flex h-12 items-center justify-center rounded-full bg-ojo-gold hover:bg-ojo-gold-soft px-6 text-sm font-medium text-ojo-black"
        >
          {t("back")}
        </Link>
      )}
    </div>
  );
}
