"use client";

import Link from "next/link";
import dynamic from "next/dynamic";
import { usePathname, useRouter } from "next/navigation";
import { useEffect, useId, useState } from "react";
import { useTranslations } from "next-intl";
import {
  LayoutDashboard,
  Wallet,
  Boxes,
  Receipt,
  TrendingUp,
  LogOut,
  Menu,
  X,
  UtensilsCrossed,
  ShieldCheck,
  Settings,
  Megaphone,
  ScrollText,
  Users,
  IdCard,
  BookOpenCheck,
  Factory,
} from "lucide-react";
import { signOutThisDevice } from "@/lib/services/session";
import { useOpenWhileShown } from "@/lib/use-open-while-shown";
import { forgetScrollPosition } from "@/lib/use-scroll-lock";
import { PANEL_LOGIN } from "@/lib/login-pure";
import { toast } from "sonner";
import { cn } from "@/lib/utils";
import { BRAND } from "@/lib/brand";
import Logo from "@/components/brand/Logo";
import { usePanelAccess } from "@/components/admin/PanelAccessProvider";
import LanguageMenu from "@/components/LanguageMenu";
import { PANEL_LOCALES } from "@/i18n/config";
import ThemeToggle from "@/components/ThemeToggle";
import SignOutIcon from "@/components/SignOutIcon";
// El oyente de toques de `useModalFocus` (Safari no enfoca el botón que se
// toca) tiene que estar puesto antes del primer toque, y el cuadro se descarga
// después de ese toque: este módulo pequeño se carga de entrada.
import "@/lib/use-modal-focus";
import { preloadWhenIdle } from "@/lib/preload-when-idle";

const loadDialog = () => import("@/components/ui/Dialog");
const Dialog = dynamic(loadDialog);

// Los textos del menú lateral están en messages (admin.sidebar): el panel se
// traduce por partes (DR4 de docs/21), empezando por lo que se ve siempre.
// Desde G03 cada persona ve solo las secciones que le abren sus permisos
// (lib/panel-sections-pure.ts); es comodidad, la base decide.
const ITEMS = [
  { href: "/admin", key: "dashboard", icon: LayoutDashboard, exact: true },
  { href: "/admin/ordenes", key: "orders", icon: Receipt },
  { href: "/admin/menu", key: "menu", icon: UtensilsCrossed },
  { href: "/admin/inventario", key: "inventory", icon: Boxes },
  { href: "/admin/gastos", key: "expenses", icon: Wallet },
  { href: "/admin/finanzas", key: "finance", icon: TrendingUp },
  { href: "/admin/marketing", key: "marketing", icon: Megaphone },
  { href: "/admin/datos", key: "personal_data", icon: ShieldCheck },
  { href: "/admin/gerencia", key: "management", icon: ScrollText },
  { href: "/admin/rrhh", key: "hr", icon: Users },
  { href: "/admin/contabilidad", key: "accounting", icon: BookOpenCheck },
  { href: "/admin/activos", key: "assets", icon: Factory },
  { href: "/admin/configuracion", key: "settings", icon: Settings },
] as const;

export default function Sidebar({ email }: { email: string | null }) {
  const t = useTranslations("admin.sidebar");
  const path = usePathname();
  const router = useRouter();
  const titleId = useId();
  // La ruta donde se abrió el cajón (null = cerrado). Cualquier cambio de
  // página lo cierra, también uno que no sale de un enlace del cajón (2.1).
  const [openedAt, setOpenedAt] = useState<string | null>(null);
  // El cajón se descarga la primera vez que se abre: en escritorio nunca, y en
  // el celular no frena la carga inicial del panel (presupuesto de H33).
  const [drawerUsed, setDrawerUsed] = useState(false);
  // Se descarga después de la carga inicial: el primer toque lo abre al instante.
  useEffect(() => preloadWhenIdle(loadDialog), []);
  if (openedAt !== null && openedAt !== path) setOpenedAt(null);
  const close = () => setOpenedAt(null);
  // Un enlace del cajón lo cierra al tocarlo, antes de que cambie la ruta: el
  // fondo no vuelve a la altura de la página vieja y la nueva abre arriba.
  const leaveDrawer = () => {
    forgetScrollPosition();
    close();
  };
  const { opens } = usePanelAccess();
  const items = ITEMS.filter((it) => opens(it.href)).map((it) => ({
    ...it,
    label: t(it.key),
  }));

  // Desde `lg` el cajón no existe: al agrandar la ventana con el cajón
  // abierto, se cierra y el fondo se libera (Dialog bloquea mientras se ve).
  const shown = useOpenWhileShown(openedAt === path, "lg", close);

  async function logout() {
    await signOutThisDevice();
    toast.success(t("logged_out"));
    router.push(PANEL_LOGIN);
    router.refresh();
  }

  const isActive = (href: string, exact?: boolean) =>
    exact ? path === href : path.startsWith(href);

  return (
    <>
      {/* Barra de arriba del celular y de la tableta vertical (2.1: bajo `lg`,
          el menú es un cajón; antes la tableta perdía 256 px de ancho). Deja
          libre la muesca del iPhone. */}
      <div className="lg:hidden fixed top-0 inset-x-0 z-40 h-[calc(var(--ojo-panel-bar-h)+var(--ojo-safe-top))] pt-[var(--ojo-safe-top)] pl-[calc(1rem+var(--ojo-safe-left))] pr-[calc(1rem+var(--ojo-safe-right))] bg-ojo-black/80 backdrop-blur-xl border-b border-ojo-line flex items-center justify-between">
        {/* En 320 px el nombre no cabe junto a los cuatro botones: hasta 360 px
            queda el emblema, y el enlace conserva el nombre de la marca. */}
        <Link href="/admin" aria-label={BRAND.name} className="min-w-0">
          <Logo variant="mark" size="sm" className="min-[22.5rem]:hidden" />
          <Logo variant="full" size="sm" className="hidden min-[22.5rem]:inline-flex" />
        </Link>
        <div className="flex items-center gap-2">
          <LanguageMenu locales={PANEL_LOCALES} />
          <ThemeToggle />
          <SignOutIcon label={t("logout")} onClick={logout} />
          <button
            onClick={() => {
              setDrawerUsed(true);
              setOpenedAt(path);
            }}
            aria-label={t("open_menu")}
            className="p-2 -mr-2 text-ojo-cream"
          >
            <Menu className="w-5 h-5" />
          </button>
        </div>
      </div>

      {/* Menú lateral de escritorio y tableta horizontal */}
      <aside className="hidden lg:flex fixed left-0 top-0 bottom-0 w-64 bg-ojo-charcoal border-r border-ojo-line flex-col">
        <Content items={items} isActive={isActive} email={email} onLogout={logout} />
      </aside>

      {/* Cajón del celular y la tableta vertical: una ventana (Dialog) con foco
          atrapado, Esc, retorno del foco a «Abrir menú» y el fondo quieto. Se
          monta la primera vez que se abre (y se queda, para animar al cerrar). */}
      {drawerUsed && (
        <Dialog
          open={shown}
          onClose={close}
          labelledBy={titleId}
          variant="drawer"
          panelClassName="w-72 max-w-[85vw] bg-ojo-charcoal border-r border-ojo-line flex flex-col pt-[var(--ojo-safe-top)] pb-[var(--ojo-safe-bottom)] pl-[var(--ojo-safe-left)]"
        >
          <button
            onClick={close}
            aria-label={t("close")}
            className="absolute top-[calc(1rem+var(--ojo-safe-top))] right-4 w-9 h-9 rounded-full border border-ojo-line grid place-items-center text-ojo-cream/70"
          >
            <X className="w-4 h-4" />
          </button>
          <Content
            items={items}
            isActive={isActive}
            email={email}
            onLogout={logout}
            onNavigate={leaveDrawer}
            titleId={titleId}
          />
        </Dialog>
      )}
    </>
  );
}

function Content({
  items,
  isActive,
  email,
  onLogout,
  onNavigate,
  titleId,
}: {
  items: {
    href: string;
    label: string;
    icon: React.ComponentType<{ className?: string }>;
    exact?: boolean;
  }[];
  isActive: (href: string, exact?: boolean) => boolean;
  email: string | null;
  onLogout: () => void;
  /** En el cajón: todo enlace lo cierra al tocarlo (el de escritorio no lo necesita). */
  onNavigate?: () => void;
  /** En el cajón: el título de la ventana (el de escritorio no lleva id, sin repetirlo). */
  titleId?: string;
}) {
  const t = useTranslations("admin.sidebar");
  return (
    <>
      <div className="p-6 border-b border-ojo-line">
        <Link href="/" aria-label={t("public_site")} onClick={onNavigate}>
          <Logo variant="full" size="md" />
        </Link>
        <p
          id={titleId}
          className="mt-4 text-[10px] tracking-[0.4em] uppercase text-ojo-muted"
        >
          {t("section")}
        </p>
      </div>

      {/* El menú se desplaza solo: con muchas secciones, la cabecera y el
          pie con «Cerrar sesión» quedan siempre a la vista. */}
      <nav className="flex-1 min-h-0 overflow-y-auto overscroll-contain p-3 space-y-1">
        {items.map((it) => (
          <Link
            key={it.href}
            href={it.href}
            onClick={onNavigate}
            aria-current={isActive(it.href, it.exact) ? "page" : undefined}
            className={cn(
              "flex items-center gap-3 px-4 py-3 rounded-xl text-sm transition-all",
              isActive(it.href, it.exact)
                ? "bg-ojo-gold/10 text-ojo-gold border border-ojo-gold/30"
                : "text-ojo-cream/70 hover:text-ojo-cream hover:bg-ojo-graphite"
            )}
          >
            <it.icon className="w-4 h-4" />
            {it.label}
          </Link>
        ))}
      </nav>

      <div className="p-4 border-t border-ojo-line space-y-3">
        <div className="hidden lg:flex items-center gap-2 px-2">
          <LanguageMenu align="left" direction="up" locales={PANEL_LOCALES} />
          <ThemeToggle />
        </div>
        <div className="px-2 text-[10px] tracking-widest uppercase text-ojo-muted">
          {t("signed_in_as")}
        </div>
        <div className="px-2 text-sm text-ojo-cream/90 truncate">{email ?? "-"}</div>
        {/* G09: cada persona del panel ve su propia ficha (la base solo da lo suyo). */}
        <Link
          href="/admin/mi-ficha"
          onClick={onNavigate}
          className="flex items-center gap-2 px-2 text-xs text-ojo-cream/70 hover:text-ojo-gold"
        >
          <IdCard className="w-4 h-4" /> {t("my_record")}
        </Link>
        <button
          onClick={onLogout}
          className="w-full flex items-center gap-2 justify-center rounded-xl border border-ojo-line hover:border-ojo-ember hover:text-ojo-ember text-ojo-cream/70 py-2.5 text-sm transition-all"
        >
          <LogOut className="w-4 h-4" /> {t("logout")}
        </button>
      </div>
    </>
  );
}
