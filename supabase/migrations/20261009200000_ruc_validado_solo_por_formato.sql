-- =====================================================================
-- RUC validado solo por formato (hallazgo del 2026-10-09, docs/22 §2.4)
--
-- La Fase 4 exigía el módulo 11 a los RUC de sociedades y entidades
-- públicas. La página oficial del SRI («Facturación electrónica») dice que
-- los RUC de sociedades y de extranjeros sin cédula «no tienen una
-- validación con un algoritmo específico, debido a que no existe normativa
-- vigente» y que «ningún establecimiento está autorizado a desconocer la
-- validez del RUC». Con la regla anterior, un cliente con un RUC de empresa
-- válido podía quedarse sin factura en la web (create_order devolvía
-- invalid_billing_id).
--
-- Regla nueva:
--   · cédula (10 dígitos): sigue con su módulo 10 (is_valid_cedula);
--   · RUC (13 dígitos): solo formato, con establecimiento distinto de 000.
-- El navegador avisa, sin bloquear, si un RUC no pasa la verificación
-- habitual, para atrapar errores de tipeo (lib/validation.ts).
--
-- create_order, guard_profile y handle_new_user llaman a esta función por
-- su nombre: no hace falta tocarlas. ruc_mod11_ok queda sin uso, pero no se
-- borra (migraciones no destructivas).
--
-- Idempotente: create or replace con la misma firma y los mismos permisos.
-- =====================================================================

create or replace function public.is_valid_billing_id(p text)
returns boolean
language plpgsql
immutable
set search_path = public
as $$
begin
  if p is null then
    return false;
  end if;
  if p ~ '^[0-9]{10}$' then
    return public.is_valid_cedula(p);
  end if;
  return p ~ '^[0-9]{13}$' and right(p, 3) <> '000';
end $$;

-- Interna: solo la llaman funciones SECURITY DEFINER (D21).
revoke all on function public.is_valid_billing_id(text) from public;
revoke execute on function public.is_valid_billing_id(text) from anon, authenticated;

comment on function public.is_valid_billing_id(text) is
  'Cédula (10 dígitos, módulo 10) o RUC (13 dígitos, establecimiento distinto de 000). El RUC no se valida por algoritmo: el SRI no lo publica para sociedades ni extranjeros (docs/22 §2.4).';

comment on function public.create_order(jsonb, jsonb) is
  'Única vía pública para crear pedidos. Valida y recalcula todo en el servidor, exige el consentimiento informado al público, guarda alergias solo con autorización, valida la cédula por algoritmo y el RUC por formato, limita intentos por IP y teléfono, reserva stock con locks ordenados y devuelve {ok:false, error, message} ante cualquier rechazo.';
