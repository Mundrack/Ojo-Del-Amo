-- =====================================================================
-- F-164 (B9.3, auditoría final parte 3, SRI), complemento: una firma
-- borrada no deja sus secretos en Vault.
--
-- remove_signing_certificate (que desde F-164 pide la reautenticación
-- fuerte) borraba a mano los dos secretos de Vault de la firma (el .p12 y
-- su clave). Cualquier otro borrado de la fila (la limpieza de una prueba
-- con service_role, el mantenimiento) los dejaba huérfanos. Un disparador
-- después de borrar los quita siempre; reemplazar la firma ya los quitaba
-- (store_signing_certificate).
--
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.signing_certificate_vault_cleanup()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  delete from vault.secrets where id in (old.p12_secret_id, old.password_secret_id);
  return old;
end $$;

revoke all on function public.signing_certificate_vault_cleanup() from public, anon, authenticated;

drop trigger if exists trg_signing_certificate_vault_cleanup on public.sri_signing_certificates;
create trigger trg_signing_certificate_vault_cleanup
  after delete on public.sri_signing_certificates
  for each row execute function public.signing_certificate_vault_cleanup();
