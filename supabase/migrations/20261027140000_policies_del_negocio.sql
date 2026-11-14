-- =====================================================================
-- Las lecturas del dueño miran el negocio de la fila (B9.3 del plan de
-- cierre, auditoría final parte 1: RLS, policies y privilegios; F-127).
--
-- is_admin() vale para todos los negocios. Estas policies de lectura, en
-- tablas con tenant_id, abrían por is_admin() (o por la fila propia) sin
-- mirar el negocio: con un segundo negocio, su dueño leería por la API los
-- secretos de integración, los certificados de firma, los consentimientos,
-- los clientes frecuentes, las reservas o los pagos en línea del otro. Es la
-- misma idea que F-37 en las RPC.
--
-- Cada una se rehace con su mismo texto (el que deparsa Postgres) dentro de
-- «tenant_id = current_tenant_id() and (…)», como las de los presupuestos o
-- los movimientos de inventario. Hoy hay un solo negocio y
-- current_tenant_id() es el más viejo: no cambia lo que se ve; queda listo
-- para cuando H37/H38 lo resuelvan por sesión (docs/34).
--
-- Idempotente y no destructiva.
-- =====================================================================

drop policy if exists automation_notices_admin_select on public.automation_notices;
create policy automation_notices_admin_select on public.automation_notices
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (( SELECT is_admin() AS is_admin)));

drop policy if exists business_hours_admin_select on public.business_hours;
create policy business_hours_admin_select on public.business_hours
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (( SELECT is_admin() AS is_admin)));

drop policy if exists business_profile_admin_select on public.business_profile;
create policy business_profile_admin_select on public.business_profile
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (( SELECT is_admin() AS is_admin)));

drop policy if exists confidentiality_agreements_read on public.confidentiality_agreements;
create policy confidentiality_agreements_read on public.confidentiality_agreements
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (((user_id = ( SELECT auth.uid() AS uid)) OR ( SELECT is_admin() AS is_admin))));

drop policy if exists credit_note_requests_admin_select on public.credit_note_requests;
create policy credit_note_requests_admin_select on public.credit_note_requests
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (( SELECT is_admin() AS is_admin)));

drop policy if exists customer_consents_admin_select on public.customer_consents;
create policy customer_consents_admin_select on public.customer_consents
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (( SELECT is_admin() AS is_admin)));

drop policy if exists delivery_drivers_admin_select on public.delivery_drivers;
create policy delivery_drivers_admin_select on public.delivery_drivers
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (( SELECT is_admin() AS is_admin)));

drop policy if exists delivery_zones_admin_select on public.delivery_zones;
create policy delivery_zones_admin_select on public.delivery_zones
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (( SELECT is_admin() AS is_admin)));

drop policy if exists electronic_invoices_admin_select on public.electronic_invoices;
create policy electronic_invoices_admin_select on public.electronic_invoices
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (( SELECT is_admin() AS is_admin)));

drop policy if exists integration_secrets_admin_select on public.integration_secrets;
create policy integration_secrets_admin_select on public.integration_secrets
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (( SELECT is_admin() AS is_admin)));

drop policy if exists loyalty_members_admin_select on public.loyalty_members;
create policy loyalty_members_admin_select on public.loyalty_members
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (( SELECT is_admin() AS is_admin)));

drop policy if exists components_select_public on public.menu_item_components;
create policy components_select_public on public.menu_item_components
  as permissive for select to anon, authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and ((is_active OR ( SELECT is_admin() AS is_admin))));

drop policy if exists mkt_saved_queries_admin_select on public.mkt_saved_queries;
create policy mkt_saved_queries_admin_select on public.mkt_saved_queries
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (( SELECT is_admin() AS is_admin)));

drop policy if exists module_switches_admin_select on public.module_switches;
create policy module_switches_admin_select on public.module_switches
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (( SELECT is_admin() AS is_admin)));

drop policy if exists online_payments_viewer_select on public.online_payments;
create policy online_payments_viewer_select on public.online_payments
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and ((( SELECT is_admin() AS is_admin) OR (EXISTS ( SELECT 1
   FROM orders o
  WHERE (o.id = online_payments.order_id))))));

drop policy if exists order_delivery_admin_select on public.order_delivery;
create policy order_delivery_admin_select on public.order_delivery
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (( SELECT is_admin() AS is_admin)));

drop policy if exists reservations_select on public.reservations;
create policy reservations_select on public.reservations
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and ((( SELECT is_admin() AS is_admin) OR ((branch_id = ANY (( SELECT permission_branches('orders.view'::text) AS permission_branches)::uuid[])) AND ((status = 'abierta'::text) OR (reserved_at >= orders_day_start(now())) OR (COALESCE(closed_at, cancelled_at, created_at) >= orders_day_start(now())))))));

drop policy if exists retention_runs_admin_select on public.retention_runs;
create policy retention_runs_admin_select on public.retention_runs
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (( SELECT is_admin() AS is_admin)));

drop policy if exists sri_emission_points_admin_select on public.sri_emission_points;
create policy sri_emission_points_admin_select on public.sri_emission_points
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (( SELECT is_admin() AS is_admin)));

drop policy if exists sri_establishments_admin_select on public.sri_establishments;
create policy sri_establishments_admin_select on public.sri_establishments
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (( SELECT is_admin() AS is_admin)));

drop policy if exists sri_issuer_settings_admin_select on public.sri_issuer_settings;
create policy sri_issuer_settings_admin_select on public.sri_issuer_settings
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (( SELECT is_admin() AS is_admin)));

drop policy if exists sri_signing_certificates_admin_select on public.sri_signing_certificates;
create policy sri_signing_certificates_admin_select on public.sri_signing_certificates
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (( SELECT is_admin() AS is_admin)));

drop policy if exists staff_roles_select on public.staff_roles;
create policy staff_roles_select on public.staff_roles
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (((user_id = ( SELECT auth.uid() AS uid)) OR ( SELECT is_admin() AS is_admin))));

drop policy if exists tax_rate_periods_admin_select on public.tax_rate_periods;
create policy tax_rate_periods_admin_select on public.tax_rate_periods
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (( SELECT is_admin() AS is_admin)));

drop policy if exists temporary_grants_select on public.temporary_grants;
create policy temporary_grants_select on public.temporary_grants
  as permissive for select to authenticated
  using ((tenant_id = ( SELECT current_tenant_id() AS current_tenant_id)) and (((user_id = ( SELECT auth.uid() AS uid)) OR ( SELECT is_admin() AS is_admin))));
