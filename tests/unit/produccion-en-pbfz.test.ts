import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { LOCALES } from "@/i18n/config";
import { PRIVACY_VERSION } from "@/lib/legal";
import { changelogKey } from "@/lib/legal-consent-pure";
import { code } from "./migraciones-cambios";
import { latestFunctionBody, migrationText } from "./migraciones";

/**
 * D122 (4-nov-2026): la producción pasa al proyecto de Supabase
 * pbfzrteqrbbbzzordvgp (us-east-1). Sin la migración `20261104160000`,
 * `app_storage_host()` seguía con el proyecto anterior y toda captura de
 * transferencia en el nuevo salía rechazada; sin el texto nuevo, la política
 * decía «servidores en Canadá», y sin subir la versión, quien la aceptó así
 * no volvía a leerla.
 */
const MIGRATION = "20261104160000_produccion_en_pbfz.sql";
const NEW_HOST = "https://pbfzrteqrbbbzzordvgp.supabase.co";
const OLD_REF = "ewsjwcqnklixhgfstrix";
/** La versión que dice el país nuevo de los servidores. */
const VERSION_US = "2026-11-04";

type Messages = {
  legal: {
    privacy: unknown;
    terms: unknown;
    changelog?: Record<string, string[]>;
  };
};
const messages = Object.fromEntries(
  LOCALES.map((locale) => [
    locale,
    JSON.parse(readFileSync(`messages/${locale}.json`, "utf8")) as Messages,
  ])
);

/** Todos los textos de una rama de messages/*.json, en una lista. */
function texts(value: unknown, out: string[] = []): string[] {
  if (typeof value === "string") out.push(value);
  else if (Array.isArray(value)) value.forEach((v) => texts(v, out));
  else if (value && typeof value === "object")
    Object.values(value).forEach((v) => texts(v, out));
  return out;
}

/** Archivos de un directorio, recursivo. */
function filesIn(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    return statSync(path).isDirectory() ? filesIn(path) : [path];
  });
}

describe("D122: app_storage_host() con el proyecto de producción nuevo", () => {
  it("la vigente devuelve el host de pbfz, con los atributos de la versión anterior", () => {
    const body = code(latestFunctionBody("app_storage_host"));
    expect(body).toContain(
      `create or replace function public.app_storage_host() returns text language sql immutable as $$ select '${NEW_HOST}' $$;`
    );
    expect(body).not.toMatch(/security definer/i);
  });

  it("la migración repite los permisos de antes: authenticated sí, anon no", () => {
    const sql = code(migrationText(MIGRATION));
    expect(sql).toContain(
      "revoke execute on function public.app_storage_host() from public, anon;"
    );
    expect(sql).not.toMatch(/grant\b[^;]*app_storage_host/i);
  });

  it("ninguna fuente viva escribe el proyecto anterior", () => {
    const living = [
      ...["app", "components", "lib", "i18n", "messages", "supabase/functions", "scripts"]
        .flatMap(filesIn)
        // La lista de huellas del original para las copias de la plantilla (DR31).
        .filter((f) => !f.endsWith("plantilla-origen.json")),
      "next.config.ts",
      "supabase/config.toml",
    ];
    const found = living.filter((f) => readFileSync(f, "utf8").includes(OLD_REF));
    expect(found).toEqual([]);
  });
});

describe("D122: la política dice dónde están los servidores", () => {
  it.each(LOCALES)("%s: sin Canadá y con la región us-east-1", (locale) => {
    const legal = texts([messages[locale].legal.privacy, messages[locale].legal.terms]);
    expect(legal.filter((t) => /Canad|Kanada|加拿大/i.test(t))).toEqual([]);
    expect(
      legal.filter((t) => t.includes("Supabase") && t.includes("us-east-1"))
    ).toHaveLength(1);
  });

  it("en español, Estados Unidos", () => {
    const legal = texts(messages.es.legal.privacy);
    expect(
      legal.some((t) => /Supabase[^.]*Estados Unidos, región us-east-1/.test(t))
    ).toBe(true);
  });

  it("la versión vigente es la que dice el país nuevo, y la base sube con ella", () => {
    expect(PRIVACY_VERSION >= VERSION_US).toBe(true);
    expect(code(migrationText(MIGRATION))).toContain(
      `('privacy_version', '"${VERSION_US}"'::jsonb)`
    );
  });

  it("la base solo avanza la versión: no pisa una igual o posterior", () => {
    expect(code(migrationText(MIGRATION))).toContain(
      "where public.app_settings.value #>> '{}' < excluded.value #>> '{}';"
    );
  });

  it.each(LOCALES)("%s: «Qué cambió» de la versión del país nuevo", (locale) => {
    const changes = messages[locale].legal.changelog?.[changelogKey(VERSION_US)] ?? [];
    expect(changes).toHaveLength(messages.es.legal.changelog?.v2026_11_04?.length ?? -1);
    expect(changes[0]).toContain("us-east-1");
  });
});
