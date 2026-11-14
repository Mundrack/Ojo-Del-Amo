-- =====================================================================
-- G03 (1/2) · Rol «personal» en profiles (docs/21 G03, docs/25 §6.2)
-- profiles.role sigue diciendo si la cuenta es de un cliente o del panel:
-- 'admin' es el dueño (todo) y 'personal' es quien trabaja en el negocio,
-- con los permisos de sus roles (G03, 2/2). Va en su propia migración:
-- Postgres no deja usar un valor nuevo de un enum en la misma transacción
-- en que se agrega. Idempotente.
-- =====================================================================
alter type public.profile_role add value if not exists 'personal';
