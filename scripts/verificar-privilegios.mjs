#!/usr/bin/env node
/**
 * Compara los privilegios EXECUTE reales de las funciones de `public` con la
 * lista blanca `scripts/funciones-publicas.json` (regla S12 de docs/00;
 * hallazgos seguridad-bd-9 y pruebas-4 de docs/26).
 *
 * Corre en la CI contra el Supabase local (DB_URL de `supabase status -o env`)
 * y solo LEE el catálogo (pg_proc): no toca datos. Falla si
 *   · una función de `public` no está en la lista (hay que decidir quién la ejecuta);
 *   · una función de la lista no existe en la base;
 *   · anon o authenticated pueden ejecutar algo que la lista no les da, o
 *     perdieron un EXECUTE que la lista sí les da.
 * Quedan fuera las funciones de trigger y las de event trigger (Postgres no
 * permite llamarlas por la API) y las que instala una extensión.
 * Falla también si anon o authenticated pueden escribir en una vista de
 * `public` (F-92, B6.6): en Supabase una vista nueva nace con INSERT, UPDATE
 * y DELETE para los dos, y una vista simple es actualizable con los permisos
 * de su dueño, sin las policies de sus tablas. Las vistas solo se leen. Y si
 * tienen TRUNCATE, REFERENCES, TRIGGER o MAINTAIN en algo de `public` (F-121).
 *
 * Desde D55 (migración 20261029170000; F-350, F-276 y la puerta de RLS de
 * E9) falla también si
 *   · una tabla de `public` no tiene RLS (S2): en producción la enciende el
 *     event trigger `ensure_rls` de Supabase, pero la base local no lo tiene,
 *     así que una tabla que naciera sin `enable row level security` quedaría
 *     abierta aquí y distinta de producción;
 *   · `anon` puede escribir (INSERT, UPDATE o DELETE, de la tabla o de una
 *     columna) una tabla de `public` que no esté en `ANON_WRITE_ALLOWED`
 *     (vacía: la web escribe solo por funciones SECURITY DEFINER);
 *   · los privilegios por omisión de postgres (los de las tablas que crean
 *     las migraciones) le dan a `anon` INSERT, UPDATE o DELETE. Los de
 *     supabase_admin no cuentan: postgres no los puede cambiar y solo rigen
 *     lo que crea la plataforma.
 *
 * Desde D106 (migración 20261030170000; F-374 y las secuencias de E9) falla
 * también si
 *   · una secuencia de `public` le da a `anon` USAGE, SELECT o UPDATE (una
 *     columna identity no lo necesita y `anon` no inserta nada desde D55);
 *   · `anon` puede leer (de la tabla o de una columna) una tabla de `public`
 *     que ninguna policy permisiva de lectura (SELECT o ALL) le abre a él ni
 *     a PUBLIC: la RLS le daría cero filas y el privilegio sobra. Sin lista
 *     de excepciones: la excepción es la propia policy;
 *   · los privilegios por omisión de postgres en `public` le dan a `anon`
 *     SELECT en las tablas nuevas o algo en las secuencias nuevas.
 *
 *   DB_URL=postgresql://… node scripts/verificar-privilegios.mjs
 *   DB_CONTAINER=supabase_db_<project_id> node scripts/verificar-privilegios.mjs
 *
 * DB_URL se pasa a propósito por el entorno y no se lee de .env.local: así
 * nadie lo corre contra producción sin querer (regla B13). Con DB_CONTAINER
 * usa el psql del contenedor de la base local (una máquina sin psql, como la
 * laptop con Windows; así lo corre `npm run ci:local`).
 */
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";

const DB_URL = process.env.DB_URL;
const DB_CONTAINER = process.env.DB_CONTAINER;
if (!DB_URL && !DB_CONTAINER) {
  console.error(
    "Falta DB_URL (la del Supabase local: `supabase status -o env`) o DB_CONTAINER (su contenedor)."
  );
  process.exit(2);
}

const QUERY = `
select p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')',
       has_function_privilege('anon', p.oid, 'EXECUTE'),
       has_function_privilege('authenticated', p.oid, 'EXECUTE')
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.prokind = 'f'
  -- Fuera event_trigger: en producción existe public.rls_auto_enable(), la función
  -- que la plataforma Supabase instala para su event trigger ensure_rls (activa
  -- RLS en cada tabla nueva de public). No es nuestra, no viene en ninguna
  -- migración y no se puede llamar por la API (Postgres no ejecuta una función
  -- de event trigger fuera de su evento), así que no es una diferencia de la
  -- lista blanca. Las de trigger, igual.
  and p.prorettype not in ('trigger'::regtype, 'event_trigger'::regtype)
  and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
order by 1;`;

// Las vistas de public y si anon o authenticated pueden escribir en ellas.
const VIEWS_QUERY = `
select c.relname,
       has_table_privilege('anon', c.oid, 'INSERT, UPDATE, DELETE, TRUNCATE'),
       has_table_privilege('authenticated', c.oid, 'INSERT, UPDATE, DELETE, TRUNCATE')
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relkind in ('v', 'm')
  and not exists (select 1 from pg_depend d where d.objid = c.oid and d.deptype = 'e')
order by 1;`;

// F-121 (B9.3): nada de public le da a anon ni a authenticated TRUNCATE (se
// salta RLS), REFERENCES, TRIGGER ni MAINTAIN, que Supabase otorgaba al crear
// cada tabla. La base local es Postgres 17 (MAINTAIN existe desde ahí).
const EXTRA_PRIVS = "TRUNCATE, REFERENCES, TRIGGER, MAINTAIN";
const RELATIONS_QUERY = `
select c.relname,
       has_table_privilege('anon', c.oid, '${EXTRA_PRIVS}'),
       has_table_privilege('authenticated', c.oid, '${EXTRA_PRIVS}')
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relkind in ('r', 'p', 'v', 'm', 'f')
  and not exists (select 1 from pg_depend d where d.objid = c.oid and d.deptype = 'e')
order by 1;`;

// D55 (F-350): las tablas de public, si anon puede escribirlas (de la tabla o
// de alguna columna) y si tienen RLS (una tabla foránea no la lleva). Una
// tabla que de verdad lo necesite va en ANON_WRITE_ALLOWED con su porqué.
// D106 (F-374): y si anon puede leerla (de la tabla o de una columna) sin
// una policy permisiva de lectura (SELECT o ALL) para él o para PUBLIC.
const ANON_WRITE_ALLOWED = {};
const TABLES_QUERY = `
select c.relname,
       has_table_privilege('anon', c.oid, 'INSERT, UPDATE, DELETE')
         or has_any_column_privilege('anon', c.oid, 'INSERT, UPDATE'),
       c.relrowsecurity or c.relkind = 'f',
       has_table_privilege('anon', c.oid, 'SELECT')
         or has_any_column_privilege('anon', c.oid, 'SELECT'),
       exists (select 1 from pg_policy p
                where p.polrelid = c.oid and p.polpermissive and p.polcmd in ('r', '*')
                  and (p.polroles = '{0}'::oid[] or 'anon'::regrole = any (p.polroles)))
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relkind in ('r', 'p', 'f')
  and not exists (select 1 from pg_depend d where d.objid = c.oid and d.deptype = 'e')
order by 1;`;

// D106: las secuencias de public y si anon tiene algo sobre ellas.
const SEQUENCES_QUERY = `
select c.relname,
       has_sequence_privilege('anon', c.oid, 'USAGE')
         or has_sequence_privilege('anon', c.oid, 'SELECT')
         or has_sequence_privilege('anon', c.oid, 'UPDATE')
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relkind = 'S'
  and not exists (select 1 from pg_depend d where d.objid = c.oid and d.deptype = 'e')
order by 1;`;

// D55 y D106: lo que los privilegios por omisión de postgres (en public o en
// todos los esquemas) les dan a anon en las tablas nuevas (escritura o
// lectura) y en las secuencias nuevas (cualquier cosa).
const DEFAULT_ACL_QUERY = `
select case when d.defaclnamespace = 0 then '(todos los esquemas)'
            else d.defaclnamespace::regnamespace::text end,
       d.defaclobjtype,
       string_agg(a.privilege_type, ', ' order by a.privilege_type)
from pg_default_acl d
cross join lateral aclexplode(d.defaclacl) a
where d.defaclrole = 'postgres'::regrole
  and d.defaclobjtype in ('r', 'S')
  and (d.defaclnamespace = 0 or d.defaclnamespace = 'public'::regnamespace)
  and a.grantee = 'anon'::regrole
  and (d.defaclobjtype = 'S' or a.privilege_type in ('INSERT', 'UPDATE', 'DELETE', 'SELECT'))
group by 1, 2
order by 1, 2;`;

const whitelist = JSON.parse(readFileSync("scripts/funciones-publicas.json", "utf8"));
const expected = whitelist.funciones;

const PSQL_ARGS = ["-X", "-At", "-F", "|", "-v", "ON_ERROR_STOP=1"];

/** El catálogo: con el psql del contenedor local si viene DB_CONTAINER; si no, con el de la máquina. */
function readCatalog(query) {
  if (DB_CONTAINER) {
    const container = [
      "exec",
      "-i",
      DB_CONTAINER,
      "psql",
      "-U",
      "postgres",
      "-d",
      "postgres",
    ];
    return execFileSync("docker", [...container, ...PSQL_ARGS], {
      input: query,
      encoding: "utf8",
      stdio: ["pipe", "pipe", "inherit"],
    });
  }
  return execFileSync("psql", [...PSQL_ARGS, "-c", query, DB_URL], {
    encoding: "utf8",
    stdio: ["ignore", "pipe", "inherit"],
  });
}

let out;
let viewsOut;
let relationsOut;
let tablesOut;
let sequencesOut;
let defaultsOut;
try {
  out = readCatalog(QUERY);
  viewsOut = readCatalog(VIEWS_QUERY);
  relationsOut = readCatalog(RELATIONS_QUERY);
  tablesOut = readCatalog(TABLES_QUERY);
  sequencesOut = readCatalog(SEQUENCES_QUERY);
  defaultsOut = readCatalog(DEFAULT_ACL_QUERY);
} catch (e) {
  console.error("No se pudo consultar el catálogo con psql:", e.message);
  process.exit(2);
}

const rows = out
  .split("\n")
  .map((l) => l.trim())
  .filter(Boolean)
  .map((l) => {
    const parts = l.split("|");
    const authenticated = parts.pop() === "t";
    const anon = parts.pop() === "t";
    return { fn: parts.join("|"), anon, authenticated };
  });

const problems = [];
for (const r of rows) {
  const e = expected[r.fn];
  if (!e) {
    problems.push(
      `${r.fn}: no está en scripts/funciones-publicas.json (decide quién la ejecuta y agrégala)`
    );
    continue;
  }
  for (const role of ["anon", "authenticated"]) {
    const should = e.roles.includes(role);
    if (r[role] !== should) {
      problems.push(
        `${r.fn}: ${role} ${r[role] ? "SÍ" : "NO"} puede ejecutarla y la lista dice que ${should ? "sí" : "no"}`
      );
    }
  }
}
for (const fn of Object.keys(expected)) {
  if (!rows.some((r) => r.fn === fn)) {
    problems.push(`${fn}: está en la lista pero no existe en la base`);
  }
}
const views = viewsOut
  .split("\n")
  .map((l) => l.trim())
  .filter(Boolean)
  .map((l) => l.split("|"));
for (const [view, anon, authenticated] of views) {
  for (const [role, can] of [
    ["anon", anon],
    ["authenticated", authenticated],
  ]) {
    if (can === "t") {
      problems.push(
        `vista ${view}: ${role} puede escribir en ella (las vistas solo se leen: revoke all … from ${role} y grant select a quien la lea)`
      );
    }
  }
}

const relations = relationsOut
  .split("\n")
  .map((l) => l.trim())
  .filter(Boolean)
  .map((l) => l.split("|"));
for (const [relation, anon, authenticated] of relations) {
  for (const [role, can] of [
    ["anon", anon],
    ["authenticated", authenticated],
  ]) {
    if (can === "t") {
      problems.push(
        `${relation}: ${role} tiene ${EXTRA_PRIVS} o alguno de ellos (revoke … from ${role}; F-121)`
      );
    }
  }
}

const tables = tablesOut
  .split("\n")
  .map((l) => l.trim())
  .filter(Boolean)
  .map((l) => l.split("|"));
for (const [table, anonWrites, withRls, anonReads, anonPolicy] of tables) {
  if (withRls !== "t") {
    problems.push(
      `tabla ${table}: sin RLS (alter table … enable row level security y sus policies; S2, D55)`
    );
  }
  if (anonWrites === "t" && !Object.hasOwn(ANON_WRITE_ALLOWED, table)) {
    problems.push(
      `tabla ${table}: anon puede escribirla (revoke insert, update, delete … from anon, o a ANON_WRITE_ALLOWED con su porqué; D55)`
    );
  }
  if (anonReads === "t" && anonPolicy !== "t") {
    problems.push(
      `tabla ${table}: anon puede leerla y ninguna policy le abre filas (revoke select … from anon, o su policy de lectura si la web la lee; D106)`
    );
  }
}
const sequences = sequencesOut
  .split("\n")
  .map((l) => l.trim())
  .filter(Boolean)
  .map((l) => l.split("|"));
for (const [sequence, anonHas] of sequences) {
  if (anonHas === "t") {
    problems.push(
      `secuencia ${sequence}: anon tiene privilegios sobre ella (revoke all on sequence … from anon; D106)`
    );
  }
}
for (const table of Object.keys(ANON_WRITE_ALLOWED)) {
  if (!tables.some(([t, anonWrites]) => t === table && anonWrites === "t")) {
    problems.push(
      `tabla ${table}: está en ANON_WRITE_ALLOWED y anon ya no la escribe (sácala de la lista)`
    );
  }
}
const defaults = defaultsOut
  .split("\n")
  .map((l) => l.trim())
  .filter(Boolean)
  .map((l) => l.split("|"));
for (const [scope, kind, privs] of defaults) {
  problems.push(
    kind === "S"
      ? `privilegios por omisión de postgres en ${scope}: le dan ${privs} a anon en cada secuencia nueva (alter default privileges … revoke all on sequences from anon; D106)`
      : `privilegios por omisión de postgres en ${scope}: le dan ${privs} a anon en cada tabla nueva (alter default privileges … revoke … on tables from anon; D55, D106)`
  );
}

console.log(
  `${rows.length} funciones en public (sin las de trigger, event trigger ni extensiones), ${Object.keys(expected).length} en la lista blanca; ${views.length} vistas; ${relations.length} tablas y vistas revisadas por ${EXTRA_PRIVS} para la API; ${tables.length} tablas revisadas por RLS y por escritura y lectura de anon; ${sequences.length} secuencias, y los privilegios por omisión de postgres`
);
for (const r of rows) {
  const roles = [r.anon ? "anon" : null, r.authenticated ? "authenticated" : null]
    .filter(Boolean)
    .join(", ");
  console.log(
    `  ${problems.some((p) => p.startsWith(r.fn + ":")) ? "✗" : "✓"} ${r.fn} → ${roles || "(interna)"}`
  );
}
if (problems.length) {
  console.log("\nDIFERENCIAS:");
  for (const p of problems) console.log("  ✗ " + p);
  process.exit(1);
}
console.log("\nPrivilegios iguales a la lista blanca.");
