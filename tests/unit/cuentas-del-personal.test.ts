import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  MIN_PASSWORD_LENGTH,
  passwordProblem,
  temporaryPassword,
} from "@/supabase/functions/staff-accounts/password";
import { maskCedula, sortStaff, staffActions, type StaffMember } from "@/lib/staff-pure";

const FUNCTION = readFileSync(
  join(process.cwd(), "supabase/functions/staff-accounts/index.ts"),
  "utf8"
);
const MIGRATION = (() => {
  const dir = join(process.cwd(), "supabase/migrations");
  const file = readdirSync(dir).find((f) => f.endsWith("_g04_cuentas_del_personal.sql"));
  return readFileSync(join(dir, file ?? ""), "utf8");
})();

describe("Contraseñas del personal (G04)", () => {
  it("la temporal es legible, tiene mayúscula, minúscula y número, y no se repite", () => {
    const seen = new Set<string>();
    for (let i = 0; i < 200; i++) {
      const p = temporaryPassword();
      expect(p).toMatch(/^[A-Za-z2-9]{4}(-[A-Za-z2-9]{4}){3}$/);
      expect(p).toMatch(/[A-Z]/);
      expect(p).toMatch(/[a-z]/);
      expect(p).toMatch(/[0-9]/);
      expect(p).not.toMatch(/[01OIl]/);
      seen.add(p);
    }
    expect(seen.size).toBe(200);
    expect(passwordProblem(temporaryPassword())).toBeNull();
  });

  it("la que elige la persona: largo, letras y números, y distinta de la temporal", () => {
    expect(passwordProblem(undefined)).toBeTruthy();
    expect(passwordProblem("a1".repeat(2))).toContain(String(MIN_PASSWORD_LENGTH));
    expect(passwordProblem("solo-letras-largas")).toBe("Usa letras y números.");
    expect(passwordProblem("1234567890")).toBe("Usa letras y números.");
    expect(passwordProblem("x".repeat(80) + "1")).toBeTruthy();
    expect(passwordProblem("Clave-Propia-2026", "Clave-Propia-2026")).toBeTruthy();
    expect(passwordProblem("Clave-Propia-2026")).toBeNull();
  });
});

describe("La Edge Function staff-accounts (G04, DR33)", () => {
  it("la base autoriza con el JWT de quien llama antes de usar la clave secreta", () => {
    const authorize = FUNCTION.indexOf('rpc("staff_account_authorize"');
    const secret = FUNCTION.indexOf("createClient(URL, SERVICE_KEY");
    expect(authorize).toBeGreaterThan(0);
    expect(secret).toBeGreaterThan(authorize);
    // La clave sale del entorno de Supabase, nunca escrita en el código.
    expect(FUNCTION).toContain('Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")');
  });

  it("F-332: al restablecer, la temporal sale solo si la base cerró el paso", () => {
    // La rama de restablecer, hasta la siguiente (la primera contraseña también
    // se revisa arriba, al validar la que elige la persona).
    const start = FUNCTION.indexOf('if (action === "reset_password")');
    const reset = FUNCTION.slice(
      start,
      FUNCTION.indexOf('if (action === "first_password")', start)
    );
    expect(reset.length).toBeGreaterThan(0);
    expect(reset).toContain('const done = await complete("reset_password"');
    const check = reset.search(/if \(done\.error \|\| !done\.data\?\.ok\)/);
    expect(check).toBeGreaterThan(0);
    // El cierre se revisa antes de entregar la temporal, y si falla, no la entrega.
    expect(check).toBeLessThan(reset.indexOf("temporary_password: temporary"));
    const failure = reset.slice(check, reset.indexOf("temporary_password: temporary"));
    expect(failure).toContain('return fail(\n        "server_error"');
    expect(failure).not.toContain("temporary");
  });

  it("no registra nada en logs (la contraseña temporal no puede quedar escrita)", () => {
    expect(FUNCTION).not.toMatch(/console\./);
    // La contraseña elegida no viaja a la base.
    expect(FUNCTION).toContain("const { password: _omit, ...forDb } = payload;");
  });

  it("cerrar la acción es solo de service_role, y la ficha nace con RLS", () => {
    expect(MIGRATION).toMatch(
      /revoke all on function public\.staff_account_complete\(text, uuid, uuid, uuid\) from public, anon, authenticated;/
    );
    expect(MIGRATION).toMatch(
      /grant execute on function public\.staff_account_complete\(text, uuid, uuid, uuid\) to service_role;/
    );
    expect(MIGRATION).toContain(
      "alter table public.staff_members enable row level security;"
    );
    expect(MIGRATION).not.toMatch(/temporary_password|password text/);
  });
});

describe("Gerencia → Personal (G04)", () => {
  const member = (name: string, status: StaffMember["status"]): StaffMember => ({
    id: name,
    user_id: name,
    full_name: name,
    cedula: "9900000674",
    email: `${name}@x.ec`,
    phone: null,
    status,
    must_change_password: false,
    hired_on: "2026-10-12",
    terminated_on: null,
  });

  it("activas primero, después suspendidas y de baja; por nombre", () => {
    const sorted = sortStaff([
      member("Zoila", "terminated"),
      member("Ana", "suspended"),
      member("Bruno", "active"),
      member("Aída", "active"),
    ]).map((m) => m.full_name);
    expect(sorted).toEqual(["Aída", "Bruno", "Ana", "Zoila"]);
  });

  it("la cédula se ve solo con sus últimos tres dígitos", () => {
    expect(maskCedula("9900000674")).toBe("•••••••674");
    expect(maskCedula(null)).toBe("");
  });

  it("cada estado tiene sus botones", () => {
    expect(staffActions("active")).toEqual({
      reset: true,
      suspend: true,
      reactivate: false,
      terminate: true,
    });
    expect(staffActions("suspended")).toEqual({
      reset: false,
      suspend: false,
      reactivate: true,
      terminate: true,
    });
    expect(staffActions("terminated")).toEqual({
      reset: false,
      suspend: false,
      reactivate: false,
      terminate: false,
    });
  });
});
