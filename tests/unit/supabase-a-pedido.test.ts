import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative, sep } from "node:path";
import { describe, expect, it } from "vitest";

/**
 * H33: el cliente de Supabase del navegador (unos 60 kB gzip) no entra en el
 * JavaScript inicial de las páginas. Se pide con `loadBrowserClient()`
 * (`lib/supabase/lazy-client.ts`), que lo descarga recién cuando se usa. Solo
 * lo importan directo las pantallas cuyo trabajo es justamente la sesión o
 * que ya se cargan aparte.
 */
const ROOTS = ["app", "components", "lib"];
const DIRECT = /from\s+["']@\/lib\/supabase\/client["']/;
const ALLOWED = new Set([
  // Pantallas de acceso: lo primero que hace la persona es usar la sesión.
  "app/(public)/login/page.tsx",
  "app/(public)/actualizar-contrasena/page.tsx",
  "app/(public)/recuperar-contrasena/page.tsx",
  "lib/auth/use-register.ts",
  // Configuración → Seguridad: lee los factores MFA al abrirse.
  "components/admin/config/MfaEnrollCard.tsx",
  // Ya se descarga aparte (OrderNotificationsLazy, con next/dynamic).
  "components/public/OrderNotifications.tsx",
]);

function files(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return files(path);
    return /\.(ts|tsx)$/.test(name) ? [path] : [];
  });
}

describe("Supabase a pedido en el navegador", () => {
  it("solo las pantallas permitidas importan @/lib/supabase/client", () => {
    const offenders = ROOTS.flatMap(files)
      .map((file) => relative(".", file).split(sep).join("/"))
      .filter((file) => DIRECT.test(readFileSync(file, "utf8")) && !ALLOWED.has(file));
    expect(offenders).toEqual([]);
  });

  it("la lista de permitidas no tiene archivos que ya no lo importan", () => {
    const stale = [...ALLOWED].filter((file) => !DIRECT.test(readFileSync(file, "utf8")));
    expect(stale).toEqual([]);
  });
});
