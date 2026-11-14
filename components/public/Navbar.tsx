"use client";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { toast } from "sonner";
import { m, AnimatePresence } from "framer-motion";
import { Menu, X, ShoppingBag, User, LogIn, Receipt } from "lucide-react";
import { useTranslations } from "next-intl";
import { cn } from "@/lib/utils";
import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import Logo from "@/components/brand/Logo";
import ThemeToggle from "@/components/ThemeToggle";
import LanguageMenu from "@/components/LanguageMenu";
import SignOutIcon from "@/components/SignOutIcon";
import { signOutThisDevice } from "@/lib/services/session";
import { useScrollLock } from "@/lib/use-scroll-lock";
import { useOpenWhileShown } from "@/lib/use-open-while-shown";
import { useModalFocus } from "@/lib/use-modal-focus";

export default function Navbar() {
  const t = useTranslations("nav");
  const ta = useTranslations("account");
  const router = useRouter();
  const links = [
    { href: "/", label: t("home") },
    { href: "/menu", label: t("menu") },
    { href: "/pedido", label: t("order") },
    { href: "/#historia", label: t("story") },
    { href: "/#contacto", label: t("contact") },
  ];
  const [scrolled, setScrolled] = useState(false);
  const [open, setOpen] = useState(false);
  // null = aún no sabemos (primer render) — no mostramos nada de cuenta
  // para evitar el parpadeo de "Iniciar sesión" en usuarios ya logueados.
  const [loggedIn, setLoggedIn] = useState<boolean | null>(null);

  useEffect(() => {
    const onScroll = () => setScrolled(window.scrollY > 40);
    onScroll();
    window.addEventListener("scroll", onScroll, { passive: true });
    return () => window.removeEventListener("scroll", onScroll);
  }, []);

  useEffect(() => {
    // El cliente de Supabase se descarga después del primer pintado (H33):
    // la barra no lo necesita para dibujarse, solo para saber si hay sesión.
    let unsubscribe: (() => void) | null = null;
    let cancelled = false;
    loadBrowserClient().then((supabase) => {
      if (cancelled) return;
      // getSession lee de localStorage (instantáneo, sin red)
      supabase.auth
        .getSession()
        .then(({ data: { session } }) => setLoggedIn(!!session?.user));
      const {
        data: { subscription },
      } = supabase.auth.onAuthStateChange((_event, session) =>
        setLoggedIn(!!session?.user)
      );
      unsubscribe = () => subscription.unsubscribe();
    });
    return () => {
      cancelled = true;
      unsubscribe?.();
    };
  }, []);

  // El menú del celular tapa la página: el fondo no se desplaza debajo (2.1).
  // Desde `lg` el menú se esconde (`lg:hidden`): al girar la tableta con el
  // menú abierto, se cierra y libera el fondo. Entre md y lg (tableta, 768 px)
  // los enlaces de escritorio no cabían y el botón «Ordenar» se cortaba (6.1).
  useScrollLock(useOpenWhileShown(open, "lg", () => setOpen(false)));
  // B6.8 (i18n-a11y-perf-12): el menú es una ventana: el foco entra, Tab no
  // sale de él, Esc lo cierra y el foco vuelve al botón que lo abrió.
  const menuRef = useRef<HTMLDivElement>(null);
  useModalFocus(menuRef, open, () => setOpen(false));

  // «Salir» junto al tema y al idioma (fase 2): cierra solo este aparato.
  async function signOut() {
    await signOutThisDevice();
    toast.success(ta("signed_out"));
    setOpen(false);
    router.push("/");
    router.refresh();
  }

  return (
    <>
      <m.header
        initial={{ y: -100 }}
        animate={{ y: 0 }}
        transition={{ duration: 0.6, ease: [0.16, 1, 0.3, 1] }}
        className={cn(
          // 2.1: con el celular de lado o como app, la barra deja libre la muesca.
          "fixed top-0 inset-x-0 z-50 transition-all duration-500 pt-[var(--ojo-safe-top)] pl-[var(--ojo-safe-left)] pr-[var(--ojo-safe-right)]",
          scrolled
            ? "backdrop-blur-xl bg-ojo-black/70 border-b border-ojo-line/70"
            : "bg-transparent"
        )}
      >
        <div className="mx-auto max-w-7xl px-5 md:px-8">
          <div className="h-16 md:h-20 flex items-center justify-between">
            <Link href="/" aria-label={t("logo_home")} className="group">
              <Logo variant="full" size="md" className="sm:flex hidden" />
              <Logo variant="mark" size="md" className="sm:hidden" />
            </Link>

            <nav className="hidden lg:flex items-center gap-8">
              {links.map((l) => (
                <Link
                  key={l.href}
                  href={l.href}
                  className="text-sm text-ojo-cream/80 hover:text-ojo-gold transition-colors relative group"
                >
                  {l.label}
                  <span className="absolute left-0 -bottom-1 w-0 h-px bg-ojo-gold transition-all duration-300 group-hover:w-full" />
                </Link>
              ))}
            </nav>

            <div className="flex items-center gap-2 md:gap-3">
              {loggedIn === true && (
                <Link
                  href="/mis-pedidos"
                  className="hidden lg:inline-flex items-center gap-2 text-sm text-ojo-cream/80 hover:text-ojo-gold transition-colors"
                >
                  <User className="w-4 h-4" /> {t("my_account")}
                </Link>
              )}
              {loggedIn === false && (
                <>
                  <Link
                    href="/mis-pedidos"
                    className="hidden lg:inline-flex items-center gap-2 text-sm text-ojo-cream/80 hover:text-ojo-gold transition-colors"
                  >
                    <Receipt className="w-4 h-4" /> {t("my_orders")}
                  </Link>
                  <Link
                    href="/login?next=/mis-pedidos"
                    className="hidden lg:inline-flex items-center gap-2 text-sm text-ojo-cream/80 hover:text-ojo-gold transition-colors"
                  >
                    <LogIn className="w-4 h-4" /> {t("sign_in")}
                  </Link>
                </>
              )}
              <LanguageMenu className="hidden lg:block" />
              <ThemeToggle />
              {loggedIn === true && (
                <SignOutIcon
                  className="hidden lg:grid"
                  label={ta("logout")}
                  onClick={() => void signOut()}
                />
              )}
              <Link
                href="/pedido"
                aria-label={t("order")}
                className="inline-flex items-center gap-2 rounded-full bg-ojo-gold text-ojo-black px-4 py-2 text-sm font-medium hover:bg-ojo-gold-soft transition-all hover:scale-[1.03] active:scale-95"
              >
                <ShoppingBag className="w-4 h-4" aria-hidden />
                <span className="hidden sm:inline">{t("order")}</span>
              </Link>
              <button
                aria-label={t("open_menu")}
                aria-expanded={open}
                aria-controls="mobile-menu"
                onClick={() => setOpen(true)}
                className="lg:hidden p-2 -mr-2 text-ojo-cream"
              >
                <Menu className="w-6 h-6" />
              </button>
            </div>
          </div>
        </div>
      </m.header>

      <AnimatePresence>
        {open && (
          <m.div
            ref={menuRef}
            id="mobile-menu"
            role="dialog"
            aria-modal="true"
            aria-label={t("menu")}
            data-testid="mobile-menu"
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            className="fixed inset-0 z-[60] bg-ojo-black lg:hidden overflow-y-auto overscroll-contain pt-[var(--ojo-safe-top)] pb-[var(--ojo-safe-bottom)] pl-[var(--ojo-safe-left)] pr-[var(--ojo-safe-right)]"
          >
            <div className="h-16 px-5 flex items-center justify-between border-b border-ojo-line">
              <Logo variant="full" size="md" />
              <div className="flex items-center gap-2">
                <LanguageMenu />
                <ThemeToggle />
                {loggedIn === true && (
                  <SignOutIcon label={ta("logout")} onClick={() => void signOut()} />
                )}
                <button
                  aria-label={t("close_menu")}
                  onClick={() => setOpen(false)}
                  className="p-2 -mr-2 text-ojo-cream"
                >
                  <X className="w-6 h-6" />
                </button>
              </div>
            </div>
            <m.nav
              initial="hidden"
              animate="show"
              variants={{
                show: { transition: { staggerChildren: 0.06 } },
              }}
              className="px-5 pt-8 flex flex-col gap-1"
            >
              {[
                ...links,
                {
                  href: "/mis-pedidos",
                  label: loggedIn ? t("my_account") : t("my_orders"),
                },
                // Sin sesión: la opción de entrar, bien visible en dorado
                ...(loggedIn === false
                  ? [
                      {
                        href: "/login?next=/mis-pedidos",
                        label: t("sign_in"),
                        gold: true,
                      },
                    ]
                  : []),
              ].map((l) => (
                <m.div
                  key={l.href}
                  variants={{
                    hidden: { opacity: 0, y: 20 },
                    show: { opacity: 1, y: 0 },
                  }}
                >
                  <Link
                    href={l.href}
                    onClick={() => setOpen(false)}
                    className={cn(
                      "block py-4 text-3xl font-display border-b border-ojo-line/50",
                      "gold" in l && l.gold
                        ? "text-ojo-gold flex items-center gap-3"
                        : "text-ojo-cream"
                    )}
                  >
                    {"gold" in l && l.gold && <LogIn className="w-7 h-7" />}
                    {l.label}
                  </Link>
                </m.div>
              ))}
            </m.nav>
          </m.div>
        )}
      </AnimatePresence>
    </>
  );
}
