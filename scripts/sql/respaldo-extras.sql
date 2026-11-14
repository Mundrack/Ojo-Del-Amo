-- Genera extras.sql del respaldo nocturno (R38, docs/08, «Respaldo nocturno»): lo que
-- `supabase db dump` no trae y hace falta para que una base restaurada
-- funcione igual. Solo lee. Se corre con:
--   psql "$URL" -X -At -v ON_ERROR_STOP=1 -f scripts/sql/respaldo-extras.sql > extras.sql
-- La salida tiene en claro TODOS los secretos de Vault (F-185): las llaves
-- HMAC (clientes frecuentes, topes de intentos), la firma del SRI y su
-- contraseña, las claves de las integraciones y los tokens del despertador.
-- El flujo la cifra con age junto con el resto y borra el archivo en claro;
-- si la llave privada de age se expone, hay que rotar esos secretos.

select '-- Extras del respaldo: tareas programadas, secretos de Vault e historial de migraciones.';

-- 1) Tareas de pg_cron (conservación, coordenadas, clientes, motorizados).
--    cron.schedule con un nombre que ya existe lo reemplaza.
select format('select cron.schedule(%L, %L, %L);', jobname, schedule, command)
from cron.job
order by jobid;

-- 2) Todos los secretos de Vault: sin las mismas llaves, las cédulas del
--    programa de clientes frecuentes no se reconocen, el SRI no firma y las
--    integraciones y el despertador dejan de funcionar.
--    vault.create_secret le da a cada secreto un id nuevo, pero la firma del
--    SRI (sri_signing_certificates.p12_secret_id y password_secret_id) y las
--    claves de las integraciones (integration_secrets.secret_id) se buscan
--    por id y data.sql las trae con el viejo. Por eso, antes de recrearlos,
--    se anota el id viejo de cada secreto con nombre y, después, esas tres
--    columnas (las únicas de la base que guardan un id de Vault) se reapuntan
--    por nombre. La tabla temporal se borra a mano al final: cargado sin -1,
--    cada sentencia hace su propio commit y una que se borrara sola al
--    confirmar ya no existiría en los update.
select 'create temp table vault_old_ids (id uuid primary key, name text not null);';
select format('insert into pg_temp.vault_old_ids (id, name) values (%L, %L);', id, name)
from vault.decrypted_secrets
where name is not null
order by name;
select format('select vault.create_secret(%L, %L, %L);', decrypted_secret, name, description)
from vault.decrypted_secrets
order by name;
select 'update public.sri_signing_certificates c set p12_secret_id = s.id from pg_temp.vault_old_ids o join vault.secrets s on s.name = o.name where c.p12_secret_id = o.id;';
select 'update public.sri_signing_certificates c set password_secret_id = s.id from pg_temp.vault_old_ids o join vault.secrets s on s.name = o.name where c.password_secret_id = o.id;';
select 'update public.integration_secrets i set secret_id = s.id from pg_temp.vault_old_ids o join vault.secrets s on s.name = o.name where i.secret_id = o.id;';
select 'drop table pg_temp.vault_old_ids;';

-- 3) Historial de migraciones, para que `supabase db push` sepa cuáles ya están.
--    Solo existe si la base recibió migraciones con la CLI: en producción se
--    aplican con un script (docs/08) y la tabla no está, así que se salta.
select to_regclass('supabase_migrations.schema_migrations') is not null as hay_historial \gset
\if :hay_historial
select 'create schema if not exists supabase_migrations;';
select 'create table if not exists supabase_migrations.schema_migrations (version text primary key, statements text[], name text);';
select format(
  'insert into supabase_migrations.schema_migrations (version, name) values (%L, %L) on conflict (version) do nothing;',
  version, name)
from supabase_migrations.schema_migrations
order by version;
\endif
