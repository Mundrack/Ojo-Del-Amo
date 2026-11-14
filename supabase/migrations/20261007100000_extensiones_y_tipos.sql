-- =====================================================================
--  00 · Extensiones y tipos enumerados
--  El Ojo del Amo · esquema inicial (proyecto Supabase ewsjwcqnklixhgfstrix)
--
--  Convenciones de todas las migraciones de este proyecto:
--    · Idempotentes: pueden ejecutarse varias veces sin romper nada.
--    · No destructivas: nunca TRUNCATE ni DROP de datos de negocio.
--    · Identificadores en inglés (coinciden con el código TypeScript),
--      comentarios y mensajes al usuario en español.
--    · Orden de ejecución = orden del timestamp del nombre de archivo.
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;

-- Los tipos enumerados reemplazan a "text + CHECK": el conjunto de valores
-- válidos vive en un solo lugar, no admite valores legacy y PostgREST los
-- expone como texto normal, así que el código TypeScript no cambia.

do $$ begin
  create type public.profile_role as enum ('cliente', 'admin');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.order_type as enum ('restaurante', 'domicilio', 'reserva', 'para_llevar');
exception when duplicate_object then null; end $$;

-- Estado de COCINA. Es independiente del estado de PAGO.
do $$ begin
  create type public.order_status as enum ('nueva', 'preparando', 'motorizado', 'retirada', 'entregado', 'cancelada');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.payment_status as enum ('pendiente', 'pagada', 'reembolsada');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.payment_method as enum ('efectivo', 'tarjeta', 'transferencia', 'pendiente');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.billing_type as enum ('consumidor_final', 'factura');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.expense_scope as enum ('restaurante', 'hogar');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.expense_frequency as enum ('unico', 'semanal', 'mensual', 'anual');
exception when duplicate_object then null; end $$;

-- Alérgenos declarables por plato (lista cerrada, basada en los 14 grupos
-- de declaración obligatoria más usados internacionalmente).
do $$ begin
  create type public.allergen as enum (
    'gluten', 'lacteos', 'huevo', 'frutos_secos', 'mani', 'soya',
    'pescado', 'mariscos', 'sesamo', 'apio', 'mostaza', 'sulfitos'
  );
exception when duplicate_object then null; end $$;
