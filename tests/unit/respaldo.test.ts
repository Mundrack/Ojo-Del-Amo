import { randomUUID } from "node:crypto";
import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  REQUIRED_TABLES,
  VAULT_LEGACY_REPOINT,
  VAULT_LINKS_CHECK,
  buildRestoreScript,
  compareCounts,
  countCopyRows,
  dropEmptyCopies,
  hasVaultRepoint,
  isAgeRecipient,
  missingTables,
  parseAgeIdentity,
} from "@/lib/backup-pure";

const DUMP = [
  "SET session_replication_role = replica;",
  'COPY "auth"."users" ("id", "email") FROM stdin;',
  "1\ta@b.c",
  "2\tlinea con \\n escapado",
  "\\.",
  "",
  "COPY public.orders (id, notes) FROM stdin;",
  "\\.",
  "",
  "COPY public.menu_items (id, name) FROM stdin;",
  "7\tSeco de chivo",
  "\\.",
].join("\n");

describe("Respaldo nocturno (R38)", () => {
  it("cuenta las filas de cada COPY, también las tablas vacías y con comillas", () => {
    expect(countCopyRows(DUMP)).toEqual({
      "auth.users": 2,
      "public.orders": 0,
      "public.menu_items": 1,
    });
  });

  it("un volcado cortado a la mitad no se da por bueno", () => {
    expect(() => countCopyRows("COPY public.orders (id) FROM stdin;\n1\n2")).toThrow(
      /public\.orders/
    );
  });

  it("para restaurar quita los COPY vacíos y el permiso interno, y pausa los triggers solo en los datos", () => {
    expect(countCopyRows(dropEmptyCopies(DUMP))).toEqual({
      "auth.users": 2,
      "public.menu_items": 1,
    });
    const script = buildRestoreScript({
      "roles.sql":
        'ALTER ROLE "anon" SET "statement_timeout" TO \'3s\';\nGRANT SET ON PARAMETER "x" TO "y";',
      "schema.sql": "CREATE TABLE t ();",
      "data.sql": DUMP,
      "extras.sql": "select cron.schedule('a', '* * * * *', 'select 1');",
    });
    expect(script).not.toContain("GRANT SET ON PARAMETER");
    expect(script).not.toContain("public.orders");
    const order = [
      "ALTER ROLE",
      "CREATE TABLE",
      "= replica",
      "COPY",
      "= origin",
      "cron.schedule",
    ];
    const positions = order.map((s) => script.indexOf(s));
    expect(positions.every((p) => p >= 0)).toBe(true);
    expect([...positions].sort((a, b) => a - b)).toEqual(positions);
  });

  it("termina comprobando que la firma del SRI y las integraciones apuntan a secretos de Vault que existen", () => {
    const script = buildRestoreScript({
      "roles.sql": "",
      "schema.sql": "CREATE TABLE t ();",
      "data.sql": DUMP,
      "extras.sql": "select vault.create_secret('x', 'n', '');",
    });
    expect(script.trimEnd().endsWith(VAULT_LINKS_CHECK)).toBe(true);
    expect(script.indexOf("vault.create_secret")).toBeLessThan(
      script.indexOf(VAULT_LINKS_CHECK)
    );
    for (const column of ["c.p12_secret_id", "c.password_secret_id", "i.secret_id"]) {
      expect(VAULT_LINKS_CHECK).toContain(`where s.id = ${column}`);
    }
    expect(VAULT_LINKS_CHECK).toMatch(/if broken > 0 then\s+raise exception/);
    // Solo se salta a pedido, cuando ni el reapuntado por nombre la arregla (docs/08).
    expect(VAULT_LINKS_CHECK).toMatch(/^\\if :\{\?skip_vault_check\}$/m);
  });

  it("extras.sql anota los ids viejos de Vault y reapunta por nombre cada columna que guarda uno", () => {
    const code = readFileSync(
      join(process.cwd(), "scripts/sql/respaldo-extras.sql"),
      "utf8"
    )
      .split(/\r?\n/)
      .filter((l) => !l.trimStart().startsWith("--"))
      .join("\n");
    const steps = [
      "create temp table vault_old_ids",
      "insert into pg_temp.vault_old_ids",
      "select vault.create_secret(",
      "set p12_secret_id = s.id",
      "set password_secret_id = s.id",
      "set secret_id = s.id",
      "drop table pg_temp.vault_old_ids",
    ];
    const positions = steps.map((s) => code.indexOf(s));
    expect(positions.every((p) => p >= 0)).toBe(true);
    expect([...positions].sort((a, b) => a - b)).toEqual(positions);
    // Cargado sin -1, una tabla «on commit drop» desaparecería antes de los update.
    expect(code).not.toMatch(/on commit drop/i);
    // Toda columna `…secret_id uuid` de las migraciones guarda un id de Vault y
    // tiene que reapuntarse (las variables `v_` y los parámetros `p_` no cuentan).
    const dir = join(process.cwd(), "supabase/migrations");
    const columns = new Set(
      readdirSync(dir).flatMap((f) =>
        [
          ...readFileSync(join(dir, f), "utf8").matchAll(
            /(?:^[ \t]*|add column (?:if not exists )?)(?!v_|p_)(\w*secret_id)\s+uuid\b/gim
          ),
        ].map((m) => m[1].toLowerCase())
      )
    );
    expect([...columns]).toEqual(
      expect.arrayContaining(["p12_secret_id", "password_secret_id", "secret_id"])
    );
    for (const column of columns) expect(code).toContain(`set ${column} = s.id`);
  });

  it("reconoce por el contenido, no por la fecha, un respaldo sin reapuntado y lo reapunta por nombre antes de comprobar", () => {
    // Las líneas fijas que el generador escribe tal cual (`select '…';` con -At).
    const nuevo = [
      ...readFileSync(
        join(process.cwd(), "scripts/sql/respaldo-extras.sql"),
        "utf8"
      ).matchAll(/^select '(.*)';\r?$/gm),
    ]
      .map((m) => m[1].replaceAll("''", "'"))
      .join("\n");
    const viejo = "select vault.create_secret('x', 'n', '');";
    expect(hasVaultRepoint(nuevo)).toBe(true);
    expect(hasVaultRepoint(nuevo.replaceAll("\n", "\r\n"))).toBe(true);
    expect(hasVaultRepoint(viejo)).toBe(false);
    const restore = (extras: string) =>
      buildRestoreScript({
        "roles.sql": "",
        "schema.sql": "CREATE TABLE t ();",
        "data.sql": DUMP,
        "extras.sql": extras,
      });
    const script = restore(viejo);
    const positions = [viejo, VAULT_LEGACY_REPOINT, VAULT_LINKS_CHECK].map((s) =>
      script.indexOf(s)
    );
    expect(positions.every((p) => p >= 0)).toBe(true);
    expect([...positions].sort((a, b) => a - b)).toEqual(positions);
    // El aviso sale en la consola antes de los update y de la comprobación.
    expect(VAULT_LEGACY_REPOINT).toMatch(
      /^\\echo '[^'\n]*anterior al reapuntado[^'\n]*'$/m
    );
    expect(restore(nuevo)).not.toContain(VAULT_LEGACY_REPOINT);
    expect(restore(nuevo)).not.toContain("anterior al reapuntado");
  });

  it("el reapuntado de un respaldo viejo usa los nombres de las funciones de guardado y no adivina", () => {
    // Cada secreto que una función de guardado enlaza por id se llama
    // '<prefijo>' || p_<dueño> || '_' || gen_random_uuid().
    const dir = join(process.cwd(), "supabase/migrations");
    const owners: Record<string, string> = {
      legal_entity: "c.legal_entity_id",
      provider: "i.provider",
    };
    const names = new Set(
      readdirSync(dir).flatMap((f) =>
        [
          ...readFileSync(join(dir, f), "utf8").matchAll(
            /vault\.create_secret\(\s*\w+,\s*'(\w+)' \|\| p_(\w+) \|\| '_' \|\| gen_random_uuid\(\)/g
          ),
        ].map((m) => `${m[1]}|${m[2]}`)
      )
    );
    expect([...names].sort()).toEqual([
      "integration_|provider",
      "sri_p12_pass_|legal_entity",
      "sri_p12_|legal_entity",
    ]);
    for (const name of names) {
      const [prefix, owner] = name.split("|");
      expect(VAULT_LEGACY_REPOINT).toContain(
        `s.name = '${prefix}' || ${owners[owner]} || '_' || right(s.name, 36)`
      );
    }
    // Solo toca filas rotas, solo con un candidato y sin cruzar tenants.
    for (const column of ["c.p12_secret_id", "c.password_secret_id", "i.secret_id"]) {
      expect(VAULT_LEGACY_REPOINT).toContain(
        `where not exists (select 1 from vault.secrets v where v.id = ${column})`
      );
    }
    expect(VAULT_LEGACY_REPOINT.match(/having count\(\*\) = 1\)/g)).toHaveLength(3);
    expect(VAULT_LEGACY_REPOINT).toContain(
      "o.provider = i.provider and o.tenant_id <> i.tenant_id"
    );
    // Lo que sigue al prefijo tiene que ser un uuid completo, como el de gen_random_uuid().
    const uuid = new RegExp(/~ '(\^[^']+\$)'/.exec(VAULT_LEGACY_REPOINT)?.[1] ?? "$^");
    expect(uuid.test(randomUUID())).toBe(true);
    expect(uuid.test(randomUUID().replace(/^./, "g"))).toBe(false);
    expect(uuid.test("no-es-un-uuid")).toBe(false);
  });

  it("exige las tablas obligatorias aunque vengan vacías", () => {
    const all = Object.fromEntries(REQUIRED_TABLES.map((t) => [t, 0]));
    expect(missingTables(all)).toEqual([]);
    const { "public.orders": _, ...sinPedidos } = all;
    expect(missingTables(sinPedidos)).toEqual(["public.orders"]);
  });

  it("compara filas esperadas y encontradas", () => {
    expect(compareCounts({ "public.orders": 3 }, { "public.orders": 3 })).toEqual([]);
    expect(
      compareCounts({ "public.orders": 3, "auth.users": 1 }, { "public.orders": 2 })
    ).toEqual([
      "auth.users: se esperaban 1 y hay nada",
      "public.orders: se esperaban 3 y hay 2",
    ]);
  });

  it("acepta solo llaves públicas de age y lee la privada entre comentarios", () => {
    expect(isAgeRecipient(`age1${"q".repeat(58)}`)).toBe(true);
    expect(isAgeRecipient(`age1${"q".repeat(57)}b`)).toBe(false);
    expect(isAgeRecipient("AGE-SECRET-KEY-1ABC")).toBe(false);
    expect(isAgeRecipient("")).toBe(false);
    expect(parseAgeIdentity("# comentario\r\n  AGE-SECRET-KEY-1XYZ  \n")).toBe(
      "AGE-SECRET-KEY-1XYZ"
    );
    expect(parseAgeIdentity("# sin llave\n")).toBeNull();
  });
});
