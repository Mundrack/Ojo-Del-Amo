"use client";

import { useEffect, useRef, useState, useTransition } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { Globe } from "lucide-react";
import { LOCALE_COOKIE, LOCALE_NAMES, suggestLocale, type Locale } from "@/i18n/config";
import { setLocale } from "@/app/actions/locale";
import { PRIVACY_VERSION } from "@/lib/legal";
import { useEditingField } from "@/lib/use-editing-field";
import { cn } from "@/lib/utils";

/** Versión de los textos legales que esta persona ya vio en este navegador. */
const NOTICE_KEY = "ojo_notice_version";
/** Variable de globals.css donde el aviso publica su alto para que la página lo reserve. */
const NOTICE_SPACE_VAR = "--ojo-notice-space";

function seenVersion(): string | null {
  try {
    return localStorage.getItem(NOTICE_KEY);
  } catch {
    return null;
  }
}

function hasChosenLocale(): boolean {
  return document.cookie.split(";").some((c) => c.trim().startsWith(`${LOCALE_COOKIE}=`));
}

/**
 * Aviso al entrar (pedido del dueño, 2026-10-09): desde la primera visita la
 * persona sabe que usar la web implica aceptar los términos y cómo se tratan
 * sus datos. Vuelve a salir cuando cambia `PRIVACY_VERSION`. No reemplaza las
 * casillas del registro y del pedido, que guardan en la base la versión
 * aceptada con la hora del servidor (Fase 4).
 *
 * Si el navegador prefiere otro idioma disponible y la persona todavía no
 * eligió uno, ofrece cambiarlo con un clic (H03). Se pinta solo en el
 * navegador, después de cargar, fijo abajo (sin mover el contenido) y con
 * `data-nosnippet`: Google no lo usa en los resultados y la cookie de idioma
 * no se escribe hasta que la persona hace clic.
 *
 * Desde la fila 2.1 va abajo también en el celular (arriba tapaba las
 * tarjetas del tipo de pedido de /pedido) y publica su alto en
 * `--ojo-notice-space`, que la página reserva al final y sobre el que se
 * detiene el pie del pedido guiado (6.1); así nada queda debajo de él sin
 * poder verse. Reservar abajo no mueve lo que ya se ve. Mientras la
 * persona escribe en un campo (`useEditingField`) se aparta, igual que la
 * barra: en el iPhone quedaba flotando sobre el campo o el teclado. Conserva
 * su alto (solo se esconde), así la reserva de la página no salta.
 */
export default function WelcomeNotice() {
  const t = useTranslations("notice");
  const locale = useLocale();
  const router = useRouter();
  const [visible, setVisible] = useState(false);
  const [suggested, setSuggested] = useState<Locale | null>(null);
  const [pending, startTransition] = useTransition();
  const shell = useRef<HTMLDivElement>(null);
  const editing = useEditingField();

  useEffect(() => {
    if (seenVersion() === PRIVACY_VERSION) return;
    setVisible(true);
    if (hasChosenLocale()) return;
    const preferred = navigator.languages?.length
      ? navigator.languages
      : [navigator.language];
    const next = suggestLocale(preferred);
    setSuggested(next && next !== locale ? next : null);
  }, [locale]);

  // El alto del aviso cambia con el idioma y el ancho: se mide y se vuelve a medir.
  useEffect(() => {
    const el = shell.current;
    if (!visible || !el) return;
    const root = document.documentElement;
    const publish = () =>
      root.style.setProperty(NOTICE_SPACE_VAR, `${el.offsetHeight}px`);
    publish();
    const observer = new ResizeObserver(publish);
    observer.observe(el);
    return () => {
      observer.disconnect();
      root.style.removeProperty(NOTICE_SPACE_VAR);
    };
  }, [visible]);

  function accept() {
    try {
      localStorage.setItem(NOTICE_KEY, PRIVACY_VERSION);
    } catch {
      /* sin almacenamiento: el aviso vuelve a salir en la próxima visita */
    }
    setVisible(false);
  }

  function switchTo(next: Locale) {
    startTransition(async () => {
      await setLocale(next);
      setSuggested(null);
      router.refresh();
    });
  }

  if (!visible) return null;

  const link = (href: string) =>
    function NoticeLink(chunks: React.ReactNode) {
      return (
        <Link href={href} className="text-ojo-gold underline underline-offset-2">
          {chunks}
        </Link>
      );
    };

  return (
    <div
      ref={shell}
      role="region"
      aria-label={t("label")}
      data-nosnippet=""
      data-testid="welcome-notice"
      data-welcome-notice=""
      data-hidden={editing ? "true" : undefined}
      // Encima de la barra «Abrir pedido» cuando existe (hallazgo
      // i18n-a11y-perf-17) y fuera de la barra de inicio del iPhone (2.1).
      className={cn(
        "fixed inset-x-0 bottom-0 z-[55] pb-[var(--ojo-notice-safe-bottom)] pl-[var(--ojo-safe-left)] pr-[var(--ojo-safe-right)] pointer-events-none transition-[opacity,transform,visibility] duration-200",
        editing && "invisible opacity-0 translate-y-full"
      )}
    >
      <div className="p-3 sm:p-4">
        <div className="pointer-events-auto mx-auto max-w-3xl rounded-2xl border border-ojo-line bg-ojo-charcoal/95 backdrop-blur-xl shadow-xl p-4 sm:p-5 flex flex-col sm:flex-row sm:items-center gap-3 sm:gap-5">
          <p className="flex-1 text-sm text-ojo-cream/80">
            {t.rich("text", { terms: link("/terminos"), privacy: link("/privacidad") })}
          </p>
          <div className="flex shrink-0 items-center gap-2">
            {suggested && (
              <button
                type="button"
                lang={suggested}
                onClick={() => switchTo(suggested)}
                disabled={pending}
                className="inline-flex items-center gap-2 rounded-full border border-ojo-line px-4 py-2 text-sm text-ojo-cream hover:border-ojo-gold hover:text-ojo-gold disabled:opacity-60"
              >
                <Globe className="h-4 w-4" aria-hidden />
                {LOCALE_NAMES[suggested]}
              </button>
            )}
            <button
              type="button"
              onClick={accept}
              className="rounded-full bg-ojo-gold px-5 py-2 text-sm font-medium text-ojo-black hover:bg-ojo-gold-soft"
            >
              {t("accept")}
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
