/**
 * Reglas del respaldo nocturno (R38, docs/08, «Respaldo nocturno»). Lógica pura para que la
 * usen los scripts de la CI y de recuperación y se pruebe sin base de datos.
 */

/**
 * Los volcados, en el orden en que se restauran: los tres de `supabase db
 * dump` y `extras.sql` (pg_cron, Vault e historial de migraciones, que el
 * volcado no trae; `scripts/sql/respaldo-extras.sql`).
 */
export const BACKUP_FILES = [
  "roles.sql",
  "schema.sql",
  "data.sql",
  "extras.sql",
] as const;
export type BackupFile = (typeof BACKUP_FILES)[number];

/** Extensión de un volcado comprimido y cifrado con age. */
export const ENCRYPTED_SUFFIX = ".gz.age";

/**
 * Tablas que un respaldo completo siempre trae aunque estén vacías: si falta
 * una, el volcado se cortó o salió de otra base, y el respaldo no sirve.
 */
export const REQUIRED_TABLES = [
  "auth.users",
  "public.app_settings",
  "public.business_profile",
  "public.menu_items",
  "public.orders",
  "public.order_items",
  "public.order_events",
  "public.inventory_items",
  "public.purchases",
  "public.customer_consents",
] as const;

const COPY_START = /^COPY ("?[\w$]+"?)\.("?[\w$]+"?) \(.*\) FROM stdin;$/;
const COPY_END = "\\.";

const unquote = (name: string) => name.replace(/^"|"$/g, "");

/**
 * Filas de cada tabla en un volcado de datos de `pg_dump` en formato COPY
 * (`supabase db dump --data-only --use-copy`). Cada fila es una línea entre
 * `COPY esquema.tabla (…) FROM stdin;` y `\.`; un salto de línea dentro de
 * un valor va escapado como `\n`, así que no parte la fila.
 */
export function countCopyRows(sql: string): Record<string, number> {
  const counts: Record<string, number> = {};
  let table: string | null = null;
  for (const line of sql.split(/\r?\n/)) {
    if (table === null) {
      const start = COPY_START.exec(line);
      if (start) {
        table = `${unquote(start[1])}.${unquote(start[2])}`;
        counts[table] = 0;
      }
    } else if (line === COPY_END) {
      table = null;
    } else {
      counts[table] += 1;
    }
  }
  if (table !== null) throw new Error(`El volcado termina dentro de la tabla ${table}`);
  return counts;
}

/**
 * Quita del volcado de datos los COPY de tablas vacías. En Supabase el rol
 * `postgres` no puede escribir en algunas tablas internas de Storage
 * (`buckets_vectors`, `iceberg_*`…), y un COPY sin filas igual pide permiso
 * y aborta la restauración. Saltarlas no pierde nada: no tienen filas.
 */
export function dropEmptyCopies(sql: string): string {
  const lines = sql.split(/\r?\n/);
  const out: string[] = [];
  for (let i = 0; i < lines.length; i++) {
    if (COPY_START.test(lines[i]) && lines[i + 1] === COPY_END) {
      i += 1;
      continue;
    }
    out.push(lines[i]);
  }
  return out.join("\n");
}

/**
 * Última línea del reapuntado de Vault de `extras.sql`
 * (`scripts/sql/respaldo-extras.sql`). El generador la escribe siempre, aunque
 * no haya secretos; un `extras.sql` sin ella salió de un generador anterior.
 */
const VAULT_REPOINT_END = /^drop table pg_temp\.vault_old_ids;\r?$/m;

/**
 * Si el `extras.sql` de un respaldo reapunta los secretos de Vault. Se decide
 * por el contenido y no por la fecha: no lo traen los nocturnos hasta el del
 * 28-oct-2026 ni los de GitHub sacados de un `main` sin el reapuntado.
 */
export function hasVaultRepoint(extras: string): boolean {
  return VAULT_REPOINT_END.test(extras);
}

/** Largo de un uuid en texto, como lo escribe `gen_random_uuid()`. */
const UUID_TEXT_LENGTH = 36;
const UUID_TEXT = "^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$";
/** El secreto se llama exactamente `<prefijo><uuid>`. */
const nameIs = (prefix: string) =>
  `s.name = ${prefix} || right(s.name, ${UUID_TEXT_LENGTH}) and right(s.name, ${UUID_TEXT_LENGTH}) ~ '${UUID_TEXT}'`;

/**
 * Para un respaldo sin reapuntado (`hasVaultRepoint` falso): sus secretos
 * llegan con su nombre y un id nuevo, y las filas siguen con el viejo. Cada
 * fila rota se reapunta al único secreto con el nombre que le dio su función
 * de guardado: `sri_p12_<entidad>_<uuid>` y `sri_p12_pass_<entidad>_<uuid>`
 * (`store_signing_certificate`) e `integration_<proveedor>_<uuid>`
 * (`store_integration_secret`). No adivina: con dos candidatos (antes de
 * F-164, una firma borrada podía dejar sus secretos en Vault) o con el mismo
 * proveedor en dos tenants (el nombre no dice de cuál es), la fila sigue rota
 * y `VAULT_LINKS_CHECK` deshace todo.
 */
export const VAULT_LEGACY_REPOINT = [
  "-- Respaldo sin reapuntado de Vault: su extras.sql recreó los secretos con id nuevo y no anotó los viejos.",
  "\\echo 'Este respaldo es anterior al reapuntado de Vault: se reapuntan la firma del SRI y las claves de las integraciones por el nombre de su secreto.'",
  "with hit as (",
  "  select c.legal_entity_id, (array_agg(s.id))[1] as id",
  "    from public.sri_signing_certificates c",
  `    join vault.secrets s on ${nameIs("'sri_p12_' || c.legal_entity_id || '_'")}`,
  "   where not exists (select 1 from vault.secrets v where v.id = c.p12_secret_id)",
  "   group by c.legal_entity_id",
  "  having count(*) = 1)",
  "update public.sri_signing_certificates c set p12_secret_id = hit.id",
  "  from hit where c.legal_entity_id = hit.legal_entity_id;",
  "with hit as (",
  "  select c.legal_entity_id, (array_agg(s.id))[1] as id",
  "    from public.sri_signing_certificates c",
  `    join vault.secrets s on ${nameIs("'sri_p12_pass_' || c.legal_entity_id || '_'")}`,
  "   where not exists (select 1 from vault.secrets v where v.id = c.password_secret_id)",
  "   group by c.legal_entity_id",
  "  having count(*) = 1)",
  "update public.sri_signing_certificates c set password_secret_id = hit.id",
  "  from hit where c.legal_entity_id = hit.legal_entity_id;",
  "with hit as (",
  "  select i.tenant_id, i.provider, (array_agg(s.id))[1] as id",
  "    from public.integration_secrets i",
  `    join vault.secrets s on ${nameIs("'integration_' || i.provider || '_'")}`,
  "   where not exists (select 1 from vault.secrets v where v.id = i.secret_id)",
  "     and not exists (select 1 from public.integration_secrets o",
  "                      where o.provider = i.provider and o.tenant_id <> i.tenant_id)",
  "   group by i.tenant_id, i.provider",
  "  having count(*) = 1)",
  "update public.integration_secrets i set secret_id = hit.id",
  "  from hit where i.tenant_id = hit.tenant_id and i.provider = hit.provider;",
].join("\n");

/**
 * Cierre de la restauración: `vault.create_secret` le da a cada secreto un id
 * nuevo y `extras.sql` reapunta por nombre la firma del SRI y las claves de
 * las integraciones, que se buscan por id (o, en un respaldo anterior a eso,
 * `VAULT_LEGACY_REPOINT`). Si una fila todavía apunta a un secreto que no
 * existe, el SRI no firmaría o la integración no tendría clave, aunque las
 * filas cuadren: la excepción deshace la restauración entera. Si no hay otra
 * salida, se carga con `-v skip_vault_check=1`, se vuelven a cargar la firma
 * y las claves desde el panel y se borran los secretos que quedaron sin fila
 * (docs/08, «Recuperar la base»).
 */
export const VAULT_LINKS_CHECK = [
  "-- Comprobación final: la firma del SRI y las integraciones apuntan a secretos de Vault que existen.",
  "\\if :{?skip_vault_check}",
  "\\echo 'Comprobación de Vault omitida: vuelve a cargar desde el panel la firma del SRI y las claves de las integraciones, y borra los secretos que queden sin fila (docs/08, Recuperar la base).'",
  "\\else",
  "do $$",
  "declare",
  "  broken integer;",
  "begin",
  "  select (select count(*) from public.sri_signing_certificates c",
  "           where not exists (select 1 from vault.secrets s where s.id = c.p12_secret_id)",
  "              or not exists (select 1 from vault.secrets s where s.id = c.password_secret_id))",
  "       + (select count(*) from public.integration_secrets i",
  "           where not exists (select 1 from vault.secrets s where s.id = i.secret_id))",
  "    into broken;",
  "  if broken > 0 then",
  "    raise exception 'Vault: % filas de la firma del SRI o de las integraciones apuntan a un secreto que no existe; la restauración se deshizo (docs/08, Recuperar la base)', broken;",
  "  end if;",
  "  raise notice 'Vault: la firma del SRI y las claves de las integraciones apuntan a secretos que existen.';",
  "end $$;",
  "\\endif",
].join("\n");

/**
 * Un solo script para restaurar en una base Supabase NUEVA (docs/08, «Respaldo nocturno»), en
 * el orden de la guía de Supabase: roles, esquema, datos con los triggers y
 * las llaves foráneas en pausa (`session_replication_role = replica`), los
 * extras (pg_cron, Vault e historial de migraciones), `VAULT_LEGACY_REPOINT`
 * si esos extras no reapuntan Vault, y al final `VAULT_LINKS_CHECK`. Se corre
 * con `psql -1 -v ON_ERROR_STOP=1`, así que o entra todo o no entra nada. Del
 * volcado de roles se quita el permiso sobre un parámetro interno de Supabase
 * que el rol `postgres` no puede otorgar.
 */
export function buildRestoreScript(dumps: Record<BackupFile, string>): string {
  const roles = dumps["roles.sql"]
    .split(/\r?\n/)
    .filter((l) => !l.startsWith("GRANT SET ON PARAMETER"))
    .join("\n");
  return [
    "-- Restauración del respaldo nocturno (R38, docs/08, «Respaldo nocturno»).",
    roles,
    dumps["schema.sql"],
    "SET session_replication_role = replica;",
    dropEmptyCopies(dumps["data.sql"]),
    "SET session_replication_role = origin;",
    dumps["extras.sql"],
    ...(hasVaultRepoint(dumps["extras.sql"]) ? [] : [VAULT_LEGACY_REPOINT]),
    VAULT_LINKS_CHECK,
    "",
  ].join("\n");
}

/** Tablas obligatorias que no aparecen en el volcado. */
export function missingTables(counts: Record<string, number>): string[] {
  return REQUIRED_TABLES.filter((t) => !(t in counts));
}

/** Diferencias entre las filas esperadas y las encontradas (vacío = cuadra). */
export function compareCounts(
  expected: Record<string, number>,
  actual: Record<string, number>
): string[] {
  return Object.keys(expected)
    .sort()
    .filter((t) => expected[t] !== actual[t])
    .map((t) => `${t}: se esperaban ${expected[t]} y hay ${actual[t] ?? "nada"}`);
}

/** Una llave pública de age (X25519 o híbrida poscuántica). */
export function isAgeRecipient(value: string): boolean {
  return (
    /^age1[02-9ac-hj-np-z]{58}$/.test(value) || /^age1pq1[02-9ac-hj-np-z]+$/.test(value)
  );
}

/** La llave privada de un archivo de identidad de age (ignora los comentarios). */
export function parseAgeIdentity(fileText: string): string | null {
  const line = fileText
    .split(/\r?\n/)
    .map((l) => l.trim())
    .find((l) => l.startsWith("AGE-SECRET-KEY-"));
  return line ?? null;
}
