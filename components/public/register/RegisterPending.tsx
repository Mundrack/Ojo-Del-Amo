"use client";

import Link from "next/link";
import { m } from "framer-motion";
import { useTranslations } from "next-intl";
import { Mail } from "lucide-react";

/** Cuenta creada que espera la confirmación del correo (registro). */
export default function RegisterPending({ email }: { email: string }) {
  const t = useTranslations("auth.register");
  return (
    <div className="min-h-[80svh] pt-24 md:pt-36 pb-24 flex items-center">
      <m.div
        initial={{ opacity: 0, y: 20 }}
        animate={{ opacity: 1, y: 0 }}
        className="mx-auto w-full max-w-md px-4 md:px-5"
      >
        <div className="card-elevated rounded-3xl p-6 md:p-10 text-center">
          <div className="w-14 h-14 mx-auto rounded-full bg-ojo-gold/10 border border-ojo-gold/30 grid place-items-center text-ojo-gold">
            <Mail className="w-6 h-6" />
          </div>
          <p className="mt-5 text-[10px] md:text-xs tracking-[0.4em] uppercase text-ojo-gold">
            {t("pending_kicker")}
          </p>
          <h1 className="mt-2 font-display text-2xl md:text-3xl text-ojo-cream">
            {t("pending_title")}
          </h1>
          <p className="mt-3 text-sm text-ojo-cream/70">
            {t.rich("pending_text", {
              email,
              hl: (chunks) => <span className="text-ojo-gold">{chunks}</span>,
            })}
          </p>
          <Link
            href="/login"
            className="inline-flex mt-6 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-6 py-3 text-sm font-medium"
          >
            {t("go_login")}
          </Link>
        </div>
      </m.div>
    </div>
  );
}
