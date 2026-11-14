import { describe, expect, it } from "vitest";
import {
  argType,
  collectFunctionEvents,
  currentFunctions,
  functionHistory,
  normalizeName,
  similarNames,
  splitStatements,
} from "../../scripts/sql-vigente-pure.mjs";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * `npm run sql:vigente` (docs/40 §2, mejora 1): la versión vigente de una
 * función según las migraciones, sin leerlas todas.
 */
describe("splitStatements", () => {
  it("no corta en los ; de cuerpos, comillas ni comentarios y da la línea de cada sentencia", () => {
    const sql = [
      "-- encabezado; con punto y coma",
      "create or replace function public.f(p int) returns int",
      "language plpgsql as $$",
      "begin",
      "  perform 1; -- dentro del cuerpo",
      "  raise notice 'hola; mundo';",
      "  return p;",
      "end;",
      "$$;",
      "",
      "/* bloque; /* anidado; */ sigue; */",
      "select 'it''s; fine', E'a\\'; b', $tag$ x; $$ y; $tag$;",
      "revoke all on function public.f(int) from public;",
    ].join("\n");
    const statements = splitStatements(sql);
    expect(statements.map((s) => s.line)).toEqual([2, 12, 13]);
    expect(statements[0].text.endsWith("end;\n$$;")).toBe(true);
    expect(statements[1].text).toBe(
      "select 'it''s; fine', E'a\\'; b', $tag$ x; $$ y; $tag$;"
    );
  });

  it("guarda lo que queda sin ; al final del archivo", () => {
    expect(splitStatements("select 1;\nselect 2").map((s) => s.text)).toEqual([
      "select 1;",
      "select 2",
    ]);
  });
});

describe("argType: el tipo que cuenta para la firma", () => {
  it.each([
    ["p_id uuid", "uuid"],
    ["uuid", "uuid"],
    ["p_items jsonb default '[]'::jsonb", "jsonb"],
    ["p_n numeric(10, 2) = 0", "numeric"],
    ["numeric(10, 2)", "numeric"],
    ["p_from timestamptz default now()", "timestamp with time zone"],
    ["timestamp with time zone", "timestamp with time zone"],
    ["p_at timestamp(3) without time zone", "timestamp"],
    ["p_d double precision", "double precision"],
    ["variadic p_ids uuid[]", "uuid[]"],
    ["inout p_x int", "integer"],
    ["p_status public.order_status", "order_status"],
    ["p_name character varying(80)", "character varying"],
    ["p_flags smallint[]", "smallint[]"],
  ])("%s → %s", (raw, type) => {
    expect(argType(raw)).toBe(type);
  });

  it("un OUT no cuenta: Postgres no lo usa para distinguir funciones", () => {
    expect(argType("out total numeric")).toBeNull();
  });
});

describe("normalizeName", () => {
  it("pone public y respeta los nombres entre comillas", () => {
    expect(normalizeName("create_order")).toBe("public.create_order");
    expect(normalizeName("Public.Create_Order")).toBe("public.create_order");
    expect(normalizeName('"Raro"')).toBe("public.Raro");
    expect(normalizeName("private.x")).toBe("private.x");
  });
});

describe("functionHistory", () => {
  const migrations = [
    {
      file: "m1.sql",
      sql: [
        "create function public.f(p int) returns int language sql as $$ select 1; $$;",
        "revoke all on function public.f(integer) from public;",
        "grant execute on function public.f(int4) to authenticated;",
        "comment on function public.f(int) is 'primera';",
      ].join("\n"),
    },
    {
      file: "m2.sql",
      sql: [
        "create or replace function public.f(p_otro int default 0) returns int language sql as $$ select 2 $$;",
        "create or replace function public.f(p text) returns int language sql as $$ select 3 $$;",
        "comment on function public.f(integer) is 'segunda';",
      ].join("\n"),
    },
    {
      file: "m3.sql",
      sql: [
        "drop function if exists public.f(integer);",
        "comment on function public.f(text) is 'la de texto';",
        "create function public.g() returns void language sql as $$ $$;",
        "drop function public.g;",
      ].join("\n"),
    },
  ];
  const events = collectFunctionEvents(migrations);

  it("separa las firmas y marca la borrada", () => {
    const [integer, text] = functionHistory(events, "f");
    expect(integer.key).toBe("public.f(integer)");
    expect(integer.versions.map((v) => v.file)).toEqual(["m1.sql", "m2.sql"]);
    expect(integer.definition).toBeNull();
    expect(integer.dropped).toMatchObject({ file: "m3.sql", line: 1 });
    expect(integer.timeline.map((e) => e.kind)).toEqual(["create", "create", "drop"]);
    expect(text.key).toBe("public.f(text)");
    expect(text.definition).toMatchObject({ file: "m2.sql", line: 2 });
    expect(text.extras.map((e) => e.text)).toEqual([
      "comment on function public.f(text) is 'la de texto';",
    ]);
  });

  it("un create or replace conserva los permisos; queda solo el último comentario", () => {
    const vivos = collectFunctionEvents(migrations.slice(0, 2));
    const [integer] = functionHistory(vivos, "f");
    expect(integer.definition).toMatchObject({ file: "m2.sql", line: 1 });
    expect(integer.extras.map((e) => `${e.file}:${e.line}`)).toEqual([
      "m1.sql:2",
      "m1.sql:3",
      "m2.sql:3",
    ]);
  });

  it("después de un drop, la función que vuelve a nacer no hereda los permisos", () => {
    const again = collectFunctionEvents([
      ...migrations,
      {
        file: "m4.sql",
        sql: "create function public.f(p int) returns int language sql as $$ select 4 $$;",
      },
    ]);
    const [integer] = functionHistory(again, "f");
    expect(integer.definition).toMatchObject({ file: "m4.sql" });
    expect(integer.extras).toEqual([]);
  });

  it("un drop sin argumentos borra todas las firmas; la lista solo trae las vigentes", () => {
    expect(functionHistory(events, "g")[0].definition).toBeNull();
    expect(currentFunctions(events).map((s) => s.key)).toEqual(["public.f(text)"]);
    expect(similarNames(events, "F")).toEqual(["public.f"]);
    expect(functionHistory(events, "no_existe")).toEqual([]);
  });
});

describe("con las migraciones del proyecto", () => {
  const events = collectFunctionEvents(
    migrationFiles.map((file) => ({ file, sql: migrationText(file) }))
  );

  it("create_order sale de la misma definición que usan las otras pruebas", () => {
    const textos = functionHistory(events, "create_order").map(
      (s) => s.definition?.text ?? ""
    );
    const body = latestFunctionBody("create_order");
    expect(textos.some((text) => text.startsWith(body.slice(0, 300)))).toBe(true);
  });

  it("encuentra cientos de funciones vigentes, todas con firma", () => {
    const vigentes = currentFunctions(events);
    expect(vigentes.length).toBeGreaterThan(300);
    for (const sig of vigentes) expect(sig.key).toMatch(/^[a-z_]+\.[a-z0-9_]+\([^)]*\)$/);
  });
});
