-- =====================================================================
-- 8.2 · Todo pedido tiene sucursal (el «contract» de G02)
-- =====================================================================
-- G02 agregó orders.branch_id, la rellenó con la Matriz y dejó el NOT NULL
-- para después (expand/contract, regla 3 de docs/21). create_order siempre
-- la pone, pero la base todavía aceptaba un pedido sin sucursal; por eso la
-- contabilidad y las finanzas la completan con la principal
-- (coalesce(branch_id, default_branch_id())).
-- - Un pedido que llega sin sucursal toma la principal (default).
-- - Los que hubieran quedado sin ella, también (en producción no debería
--   haber ninguno: verify:schema lo revisa desde G02).
-- - Desde aquí, branch_id es obligatoria.
-- Idempotente: se puede correr dos veces.
-- =====================================================================

alter table public.orders alter column branch_id set default public.default_branch_id();
update public.orders set branch_id = public.default_branch_id() where branch_id is null;
alter table public.orders alter column branch_id set not null;
comment on column public.orders.branch_id is
  'Sucursal del pedido (G02). Obligatoria desde 8.2; si no llega, la principal (default_branch_id()).';
