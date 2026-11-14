-- =====================================================================
-- Fase 2b · Internacionalización de la carta (docs/20)
--
-- Los platos y las categorías son datos, no interfaz: sus textos en otros
-- idiomas viven en una columna `translations jsonb` con la forma
--   {"en": {"name": "…", "description": "…"}}
-- Las columnas originales (name, description, …) siguen siendo el español y
-- el respaldo cuando falta una traducción. Agregar un idioma no toca el
-- esquema: es una clave más dentro del objeto.
--
-- Idempotente y no destructiva: se puede re-ejecutar sin riesgo.
-- =====================================================================

-- ---------------------------------------------------------------------
-- is_translations(jsonb) · valida la forma {idioma: {campo: texto}}
--   Idioma: código corto tipo BCP-47 (es, en, pt-BR). Campo: snake_case.
--   Cada texto de máximo 600 caracteres (el mismo tope que `description`).
-- ---------------------------------------------------------------------
create or replace function public.is_translations(p jsonb)
returns boolean
language sql
immutable
set search_path = public
as $$
  select p is not null
    and jsonb_typeof(p) = 'object'
    and char_length(p::text) <= 8000
    and not exists (
      select 1
      from jsonb_each(p) as lang(code, fields)
      where lang.code !~ '^[a-z]{2,3}(-[A-Za-z]{2,4})?$'
         or jsonb_typeof(lang.fields) <> 'object'
         or exists (
           select 1
           from jsonb_each(lang.fields) as f(name, value)
           where f.name !~ '^[a-z_]{1,40}$'
              or jsonb_typeof(f.value) <> 'string'
              or char_length(f.value #>> '{}') > 600
         )
    );
$$;

revoke all on function public.is_translations(jsonb) from public;
grant execute on function public.is_translations(jsonb) to anon, authenticated;

-- ---------------------------------------------------------------------
-- menu_items.translations
-- ---------------------------------------------------------------------
alter table public.menu_items
  add column if not exists translations jsonb not null default '{}'::jsonb;

alter table public.menu_items
  drop constraint if exists menu_items_translations_shape;
alter table public.menu_items
  add constraint menu_items_translations_shape
  check (public.is_translations(translations));

comment on column public.menu_items.translations is
  'Traducciones por idioma: {"en": {"name", "description", "combo_description", "availability_note"}}. Las columnas base son el español y el respaldo cuando falta una traducción.';

-- ---------------------------------------------------------------------
-- menu_categories.translations
-- ---------------------------------------------------------------------
alter table public.menu_categories
  add column if not exists translations jsonb not null default '{}'::jsonb;

alter table public.menu_categories
  drop constraint if exists menu_categories_translations_shape;
alter table public.menu_categories
  add constraint menu_categories_translations_shape
  check (public.is_translations(translations));

comment on column public.menu_categories.translations is
  'Traducciones por idioma: {"en": {"name": "…"}}. `label` es el español.';
