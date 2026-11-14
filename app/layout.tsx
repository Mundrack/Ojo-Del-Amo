import type { Metadata, Viewport } from "next";
import { headers } from "next/headers";
import { Inter, Playfair_Display } from "next/font/google";
import { NextIntlClientProvider } from "next-intl";
import { getLocale, getMessages, getTranslations } from "next-intl/server";
import { withoutPanelMessages } from "@/lib/i18n/panel-messages-pure";
import { Toaster } from "sonner";
import { getBusiness } from "@/lib/business";
import { localeTag } from "@/i18n/config";
import { OG_IMAGE, ogLocale } from "@/lib/seo";
import { SITE_URL } from "@/lib/site";
import { BRAND, BRAND_COLORS, BRAND_ICONS } from "@/lib/brand";
import MotionProvider from "@/components/MotionProvider";
import BrowserClientPreload from "@/components/BrowserClientPreload";
import HydrationMark from "@/components/HydrationMark";
import "./globals.css";

const inter = Inter({
  subsets: ["latin"],
  variable: "--font-sans",
  display: "swap",
});

const playfair = Playfair_Display({
  subsets: ["latin"],
  variable: "--font-display",
  display: "swap",
});

/**
 * Metadata base de todo el sitio (H02, docs/21). Las páginas públicas la
 * completan con su canonical y su Open Graph (`lib/seo.ts`); las privadas
 * agregan `noindex`. Los títulos de los mensajes ya traen la marca, por eso
 * el template es `%s`.
 */
export async function generateMetadata(): Promise<Metadata> {
  const [t, locale, business] = await Promise.all([
    getTranslations("seo"),
    getLocale(),
    getBusiness(),
  ]);
  const title = t("home_title");
  const description = t("home_description");
  return {
    metadataBase: new URL(SITE_URL),
    applicationName: business.tradeName,
    title: { default: title, template: "%s" },
    description,
    openGraph: {
      type: "website",
      siteName: business.tradeName,
      title,
      description,
      locale: ogLocale(locale),
      images: [{ ...OG_IMAGE, alt: t("og_image_alt") }],
    },
    twitter: { card: "summary_large_image", title, description, images: [OG_IMAGE.url] },
    // Logo oficial (docs/07): el SVG trae las dos versiones y sigue el tema del
    // sistema; el .ico (con un tamaño fijo, para que Chrome prefiera el SVG) es
    // el respaldo de Safari; el de Apple, para la pantalla de inicio del iPhone.
    icons: {
      icon: [
        { url: BRAND_ICONS.favicon.url, sizes: BRAND_ICONS.favicon.sizes },
        { url: BRAND_ICONS.faviconSvg, type: "image/svg+xml" },
      ],
      apple: [
        {
          url: BRAND_ICONS.apple.url,
          sizes: `${BRAND_ICONS.apple.size}x${BRAND_ICONS.apple.size}`,
          type: "image/png",
        },
      ],
    },
    // Verificación de propiedad en Google Search Console (método "Etiqueta
    // HTML"). Next.js la emite como <meta name="google-site-verification"> en
    // el <head> de todas las páginas. No es un secreto: va en el HTML público.
    // Solo valida la propiedad de este host: un dominio nuevo necesita otra.
    verification: {
      google: BRAND.googleSiteVerification,
    },
  };
}

export const viewport: Viewport = {
  themeColor: [
    { media: "(prefers-color-scheme: light)", color: BRAND_COLORS.barLight },
    { media: "(prefers-color-scheme: dark)", color: BRAND_COLORS.barDark },
  ],
  width: "device-width",
  initialScale: 1,
  // 2.1: la página llega a los bordes del iPhone (muesca, barra de inicio) y
  // cada barra fija deja libre la zona segura con `--ojo-safe-*` (globals.css).
  viewportFit: "cover",
};

// Script inline que aplica data-theme ANTES del hydration para
// prevenir el FOUC (flash de tema equivocado). Sin tema guardado, sigue el
// modo claro u oscuro del sistema (DR7); el botón sol/luna manda después.
const THEME_INIT = `
(function(){
  function system(){try{return window.matchMedia('(prefers-color-scheme: dark)').matches?'dark':'light';}catch(e){return 'light';}}
  var t;
  try { t = localStorage.getItem('theme'); } catch(e) {}
  if (t !== 'dark' && t !== 'light') t = system();
  document.documentElement.setAttribute('data-theme', t);
})();
`;

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  // Idioma y textos de la petición (cookie NEXT_LOCALE, ver i18n/request.ts).
  const locale = await getLocale();
  const messages = await getMessages();
  // H32: el nonce de la CSP que puso el proxy; sin él (prefetch), el script sale igual.
  const nonce = (await headers()).get("x-nonce") ?? undefined;

  return (
    // data-theme se renderiza con el default y el script de arriba lo
    // corrige a 'dark' antes del hydration si el usuario lo eligió así.
    // suppressHydrationWarning cubre justamente ese caso: React compara
    // el <html> que renderizó contra uno que el script ya mutó.
    <html
      lang={localeTag(locale)}
      data-theme="light"
      suppressHydrationWarning
      className={`${inter.variable} ${playfair.variable}`}
    >
      <head>
        <script nonce={nonce} dangerouslySetInnerHTML={{ __html: THEME_INIT }} />
      </head>
      <body className="min-h-screen grain">
        {/* H33: sin los textos del panel; el panel los recibe en app/admin/layout.tsx. */}
        <NextIntlClientProvider locale={locale} messages={withoutPanelMessages(messages)}>
          <MotionProvider>{children}</MotionProvider>
          <BrowserClientPreload />
          <HydrationMark />
          <Toaster
            position="top-center"
            theme="system"
            toastOptions={{
              style: {
                background: "var(--ojo-charcoal)",
                color: "var(--ojo-cream)",
                border: "1px solid var(--ojo-line)",
              },
            }}
          />
        </NextIntlClientProvider>
      </body>
    </html>
  );
}
