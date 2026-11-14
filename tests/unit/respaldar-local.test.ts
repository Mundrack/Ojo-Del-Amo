import { describe, expect, it } from "vitest";
import {
  BACKUP_DIR,
  BACKUP_TABLES,
  backupFolderName,
  countDifferences,
  countQuery,
  freeBackupFolderName,
  includeFileSql,
  LOCAL_SUPERUSER,
  parseCounts,
  pgDumpArgs,
  RESTORE_FILES,
  restoreSql,
  sameMigrations,
  STORAGE_HOST_QUERY,
  storageHostSql,
  storageOrigin,
  tablesQuery,
} from "../../scripts/respaldar-local-pure.mjs";

/**
 * B3.1 del plan de cierre: el respaldo de la base LOCAL del dueño antes de un
 * `supabase db reset`. Se prueba lo que no necesita Docker: qué se guarda,
 * los comandos, el SQL de la restauración y la comparación de filas.
 */
describe("respaldar-local", () => {
  it("guarda los datos del dueño y nunca las migraciones de Auth ni de Storage", () => {
    expect(BACKUP_TABLES).toContain("public.*");
    expect(BACKUP_TABLES).toContain("auth.users");
    expect(BACKUP_TABLES).toContain("auth.mfa_factors");
    expect(BACKUP_TABLES).toContain("vault.secrets");
    expect(BACKUP_TABLES).not.toContain("auth.schema_migrations");
    expect(BACKUP_TABLES).not.toContain("storage.migrations");
    // Fuera del repositorio: tiene datos y claves de la base local.
    expect(BACKUP_DIR.startsWith("../")).toBe(true);
  });

  it("pg_dump va solo con datos, como el superusuario local y con la secuencia de pg_cron", () => {
    const args = pgDumpArgs("/tmp/x.dump");
    expect(args.slice(0, 4)).toEqual(["-U", LOCAL_SUPERUSER, "-d", "postgres"]);
    expect(args).toContain("--data-only");
    expect(args).toContain("--format=custom");
    expect(args).toContain("--table=auth.mfa_factors");
    expect(args).toContain("--table=cron.jobid_seq");
    expect(args).toContain("--exclude-table=public.rate_limits");
    expect(args.slice(-2)).toEqual(["-f", "/tmp/x.dump"]);
  });

  it("la carpeta lleva la fecha y la hora de Quito", () => {
    expect(backupFolderName(new Date("2026-10-23T15:07:00Z"))).toBe("2026-10-23-1007");
    expect(backupFolderName(new Date("2026-10-23T03:30:00Z"))).toBe("2026-10-22-2230");
  });

  it("un respaldo del mismo minuto no pisa la carpeta de otro (F-251)", () => {
    const taken = new Set(["2026-10-29-0139", "2026-10-29-0139-2"]);
    const isTaken = (n: string) => taken.has(n);
    expect(freeBackupFolderName("2026-10-29-0140", isTaken)).toBe("2026-10-29-0140");
    expect(freeBackupFolderName("2026-10-29-0139", isTaken)).toBe("2026-10-29-0139-3");
    // El orden por nombre sigue siendo el de la hora: «el último» es el más nuevo.
    expect(["2026-10-29-0140", "2026-10-29-0139-2", "2026-10-29-0139"].sort()).toEqual([
      "2026-10-29-0139",
      "2026-10-29-0139-2",
      "2026-10-29-0140",
    ]);
  });

  it("cuenta las filas de cada tabla y las compara", () => {
    expect(countQuery(["public.orders", "auth.users"])).toBe(
      `select 'public.orders' || '|' || count(*) from "public"."orders"\nunion all\nselect 'auth.users' || '|' || count(*) from "auth"."users";`
    );
    expect(countQuery([])).toBe("select 1 where false;");
    expect(parseCounts("public.orders|12\nauth.users|3\nbasura\n")).toEqual({
      "public.orders": 12,
      "auth.users": 3,
    });
    expect(
      countDifferences(
        { "public.a": 1, "public.b": 2 },
        { "public.a": 1, "public.b": 3, "public.c": 1 }
      )
    ).toEqual([
      ["public.b", 2, 3],
      ["public.c", 0, 1],
    ]);
    expect(tablesQuery()).toContain("'auth.mfa_factors'");
    expect(tablesQuery()).toContain("'public.rate_limits'");
  });

  it("la restauración va en una transacción, sin disparadores, y vacía las tablas antes de cargar", () => {
    const sql = restoreSql(
      ["public.orders", "auth.users"],
      "COPY public.orders (id) FROM stdin;\n1\n\\.\n"
    );
    const lines = sql.split("\n");
    expect(lines[0]).toBe("begin;");
    expect(lines[1]).toBe("set local session_replication_role = replica;");
    expect(lines[2]).toBe('truncate "public"."orders", "auth"."users" cascade;');
    expect(sql).toContain("COPY public.orders (id) FROM stdin;");
    expect(sql.trim().endsWith("commit;")).toBe(true);
  });

  it("solo restaura sobre la misma lista de migraciones", () => {
    expect(sameMigrations(["2", "1"], ["1", "2"])).toBe(true);
    expect(sameMigrations(["1", "2"], ["1", "2", "3"])).toBe(false);
  });

  // F-233: el 27-oct la restauración no devolvió la base del dueño después del
  // `ci:local`: el SQL por la entrada estándar se cortaba y, tras el `db reset`,
  // sus comprobantes del Storage local no cumplían los CHECK del host.
  describe("F-233: los datos por archivo y el host de Storage del respaldo", () => {
    it("psql lee los datos de un archivo del contenedor, nunca de la entrada estándar", () => {
      expect(includeFileSql(RESTORE_FILES.data)).toBe("\\i /tmp/restaurar-datos.sql");
      for (const path of Object.values(RESTORE_FILES)) {
        expect(path.startsWith("/tmp/")).toBe(true);
        expect(() => includeFileSql(path)).not.toThrow();
      }
      expect(() => includeFileSql("/etc/passwd")).toThrow();
      expect(() => includeFileSql("/tmp/x.sql; drop table orders")).toThrow();
      expect(() => includeFileSql("/tmp/../etc/passwd")).toThrow();
    });

    it("el host es un origen http(s) sin ruta", () => {
      expect(storageOrigin("http://127.0.0.1:54321")).toBe("http://127.0.0.1:54321");
      // El de producción (D122: pbfzrteqrbbbzzordvgp desde el 4-nov-2026).
      expect(storageOrigin("https://pbfzrteqrbbbzzordvgp.supabase.co")).toBe(
        "https://pbfzrteqrbbbzzordvgp.supabase.co"
      );
      for (const bad of [
        "http://127.0.0.1:54321/",
        "http://127.0.0.1:54321/storage/v1",
        "ftp://127.0.0.1",
        "http://x'; drop table orders; --",
        "http://a$$b",
        "",
        null,
      ]) {
        expect(storageOrigin(bad)).toBeNull();
      }
    });

    it("repone app_storage_host() como `app-local.mjs host-local` y se niega con un host raro", () => {
      expect(STORAGE_HOST_QUERY).toBe("select public.app_storage_host();");
      expect(storageHostSql("http://127.0.0.1:54321")).toBe(
        "create or replace function public.app_storage_host() returns text language sql immutable as $$ select 'http://127.0.0.1:54321' $$;"
      );
      expect(() => storageHostSql("http://x'; drop table orders; --")).toThrow();
    });

    it("el host va dentro de la transacción y antes de cargar las filas", () => {
      const sql = restoreSql(["public.orders"], includeFileSql(RESTORE_FILES.data), {
        storageHost: "http://127.0.0.1:54321",
      });
      const lines = sql.split("\n");
      expect(lines[0]).toBe("begin;");
      expect(lines[1]).toBe("set local session_replication_role = replica;");
      expect(lines[2]).toBe(storageHostSql("http://127.0.0.1:54321"));
      expect(lines[3]).toBe('truncate "public"."orders" cascade;');
      expect(lines[4]).toBe("\\i /tmp/restaurar-datos.sql");
      expect(lines[5]).toBe("commit;");
    });

    it("la prueba (--probar) carga, cuenta y deshace: no confirma nada", () => {
      const sql = restoreSql(
        ["public.orders", "auth.users"],
        "\\i /tmp/restaurar-datos.sql",
        {
          storageHost: "http://127.0.0.1:54321",
          trial: true,
        }
      );
      expect(sql).toContain(countQuery(["public.orders", "auth.users"]));
      expect(sql.trim().endsWith("rollback;")).toBe(true);
      expect(sql).not.toContain("commit;");
      expect(sql.indexOf("\\i /tmp/restaurar-datos.sql")).toBeLessThan(
        sql.indexOf(countQuery(["public.orders", "auth.users"]))
      );
    });
  });
});
