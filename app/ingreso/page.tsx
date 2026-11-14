import { redirect } from "next/navigation";
import { loadSignedInRole } from "@/lib/panel-access";
import { destinationAfterLogin } from "@/lib/login-pure";

export const dynamic = "force-dynamic";

/**
 * A dónde va cada uno después de entrar (G01, R18). Lo decide el servidor con
 * el rol guardado en la base, nunca el navegador: el personal va al panel y
 * el cliente vuelve a donde estaba (`next`, solo rutas internas). Sin sesión,
 * de vuelta al login. No muestra nada: solo redirige.
 */
export default async function Ingreso({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const raw = (await searchParams).next;
  const next = typeof raw === "string" ? raw : null;
  const session = await loadSignedInRole();
  redirect(
    session
      ? destinationAfterLogin(session.role, next)
      : `/login?next=${encodeURIComponent(destinationAfterLogin(null, next))}`
  );
}
