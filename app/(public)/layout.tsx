import Navbar from "@/components/public/Navbar";
import Footer from "@/components/public/Footer";
import OrderNotifications from "@/components/public/OrderNotificationsLazy";
import WelcomeNotice from "@/components/public/WelcomeNotice";

export default function PublicLayout({ children }: { children: React.ReactNode }) {
  return (
    <>
      <Navbar />
      {/* Avisos de cambio de estado de pedidos en cualquier página pública */}
      <OrderNotifications />
      <main className="relative z-[2]">{children}</main>
      <Footer />
      {/* Aviso de términos y privacidad al entrar (y sugerencia de idioma) */}
      <WelcomeNotice />
    </>
  );
}
