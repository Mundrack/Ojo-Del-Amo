"use client";

import { m } from "framer-motion";
import { useRef } from "react";
import { useScroll, useTransform } from "framer-motion";
import { useTranslations } from "next-intl";

export default function Philosophy() {
  const t = useTranslations("home.philosophy");
  const ref = useRef<HTMLElement>(null);
  const { scrollYProgress } = useScroll({
    target: ref,
    offset: ["start end", "end start"],
  });
  const y = useTransform(scrollYProgress, [0, 1], [80, -80]);

  return (
    <section id="historia" ref={ref} className="relative py-32 md:py-48 overflow-hidden">
      <m.div
        style={{ y }}
        className="absolute inset-x-0 top-0 h-full pointer-events-none opacity-20"
      >
        {/* Marca de agua decorativa: el texto va en ::before para que no cuente
            como texto de la página (axe y Lighthouse medían su contraste, H33). */}
        <div
          aria-hidden
          data-watermark={t("watermark")}
          className="mx-auto max-w-6xl font-display text-[28vw] leading-none text-center text-ojo-glow/10 before:content-[attr(data-watermark)]"
        />
      </m.div>

      <div className="relative mx-auto max-w-4xl px-5 md:px-8 text-center">
        <m.p
          initial={{ opacity: 0, y: 20 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true, margin: "-100px" }}
          transition={{ duration: 0.8 }}
          className="text-xs tracking-[0.4em] uppercase text-ojo-gold"
        >
          {t("kicker")}
        </m.p>
        <m.h2
          initial={{ opacity: 0, y: 30 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true, margin: "-100px" }}
          transition={{ duration: 1, delay: 0.15 }}
          className="mt-6 font-display text-4xl sm:text-5xl md:text-6xl leading-tight text-ojo-cream"
        >
          {t.rich("quote", {
            gold: (chunks) => <span className="gradient-text-gold">{chunks}</span>,
          })}
        </m.h2>
        <m.div
          initial={{ scaleX: 0 }}
          whileInView={{ scaleX: 1 }}
          viewport={{ once: true }}
          transition={{ duration: 1.2, delay: 0.4 }}
          className="divider-gold mt-10 mx-auto max-w-[240px] origin-center"
        />
        <m.p
          initial={{ opacity: 0, y: 20 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true, margin: "-100px" }}
          transition={{ duration: 1, delay: 0.5 }}
          className="mt-10 text-lg md:text-xl text-ojo-cream/70 leading-relaxed max-w-2xl mx-auto"
        >
          {t("text")}
        </m.p>
      </div>
    </section>
  );
}
