import { createServerClient, type CookieOptions } from "@supabase/ssr";
import { NextResponse, type NextRequest } from "next/server";
import type { Database } from "@/lib/database.types";
import { supabaseEnv } from "@/lib/env";
import { isPanelRole } from "@/lib/login-pure";

type CookieToSet = { name: string; value: string; options?: CookieOptions };

/**
 * Refresca la sesión de Supabase en cada petición y protege las rutas del panel.
 * `extraHeaders` viajan a la página con la petición (H32: el nonce de la CSP);
 * se vuelven a poner cada vez que Supabase reescribe las cookies.
 */
export async function updateSession(
  request: NextRequest,
  extraHeaders: Record<string, string> = {}
) {
  // Nota: ya no se inyecta ninguna cabecera con la ruta. La autorización del
  // panel vive en app/admin/(panel)/layout.tsx y aquí (defensa en profundidad);
  // ninguna de las dos depende de cabeceras que el cliente pueda falsificar.
  const forward = () => {
    const headers = new Headers(request.headers);
    for (const [key, value] of Object.entries(extraHeaders)) headers.set(key, value);
    return NextResponse.next({ request: { headers } });
  };
  let response = forward();

  const { url, anonKey } = supabaseEnv();
  const supabase = createServerClient<Database>(url, anonKey, {
    cookies: {
      getAll() {
        return request.cookies.getAll();
      },
      setAll(cookiesToSet: CookieToSet[]) {
        cookiesToSet.forEach(({ name, value }) => request.cookies.set(name, value));
        response = forward();
        cookiesToSet.forEach(({ name, value, options }) =>
          response.cookies.set(name, value, options)
        );
      },
    },
  });

  const {
    data: { user },
  } = await supabase.auth.getUser();

  const path = request.nextUrl.pathname;

  // Rutas admin protegidas
  if (path.startsWith("/admin") && !path.startsWith("/admin/login")) {
    if (!user) {
      // Login único (G01): vuelve a la misma pantalla del panel al entrar.
      const url = request.nextUrl.clone();
      url.pathname = "/login";
      url.search = `?next=${encodeURIComponent(path)}`;
      return NextResponse.redirect(url);
    }
    // Dueño o personal (G03); qué ve cada uno lo deciden sus permisos.
    const { data: profile } = await supabase
      .from("profiles")
      .select("role")
      .eq("id", user.id)
      .single();
    if (!isPanelRole(profile?.role)) {
      const url = request.nextUrl.clone();
      url.pathname = "/";
      return NextResponse.redirect(url);
    }
  }

  // Ya autenticado, no dejar volver al login admin
  if (path === "/admin/login" && user) {
    const { data: profile } = await supabase
      .from("profiles")
      .select("role")
      .eq("id", user.id)
      .single();
    if (isPanelRole(profile?.role)) {
      const url = request.nextUrl.clone();
      url.pathname = "/admin";
      return NextResponse.redirect(url);
    }
  }

  return response;
}
