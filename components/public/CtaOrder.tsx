"use client";

import Link from "next/link";
import { m } from "framer-motion";
import { ArrowRight } from "lucide-react";
import { useTranslations } from "next-intl";

export default function CtaOrder() {
  const t = useTranslations("home.cta");
  return (
    <section className="relative py-32 md:py-48 overflow-hidden">
      <div className="absolute inset-0 gradient-radial-gold opacity-60" />
      <m.div
        initial={{ opacity: 0, y: 40 }}
        whileInView={{ opacity: 1, y: 0 }}
        viewport={{ once: true }}
        transition={{ duration: 1 }}
        className="relative mx-auto max-w-4xl px-5 md:px-8 text-center"
      >
        <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">{t("kicker")}</p>
        <h2 className="mt-6 font-display text-4xl md:text-6xl lg:text-7xl text-ojo-cream leading-[1.05]">
          {t("title_1")} <br />
          <span className="gradient-text-gold">{t("title_2")}</span>
        </h2>
        <p className="mt-8 text-lg text-ojo-cream/70 max-w-xl mx-auto">{t("text")}</p>
        <div className="mt-10 flex flex-wrap justify-center gap-4">
          <Link
            href="/pedido"
            className="group inline-flex items-center gap-3 rounded-full bg-ojo-gold text-ojo-black px-8 py-4 font-medium hover:bg-ojo-gold-soft transition-all hover:scale-[1.03] active:scale-95"
          >
            {t("order")}
            <ArrowRight className="w-4 h-4 transition-transform group-hover:translate-x-1" />
          </Link>
          <Link
            href="/pedido?tipo=reserva"
            className="inline-flex items-center gap-3 rounded-full border border-ojo-line hover:border-ojo-gold text-ojo-cream px-8 py-4 transition-all hover:bg-ojo-gold/5"
          >
            {t("reserve")}
          </Link>
        </div>
      </m.div>
    </section>
  );
}
