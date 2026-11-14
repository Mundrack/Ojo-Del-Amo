# Base de datos · `supabase/`

Todo lo que define la base de datos vive aquí, versionado. **Nada se cambia a
mano en el dashboard**: cada cambio es una migración nueva.

```
supabase/
├── migrations/
│   ├── 20261007100000_extensiones_y_tipos.sql     extensión pgcrypto + tipos enum
│   ├── 20261007100100_tablas.sql                   tablas, constraints, índices
│   ├── 20261007100200_funciones.sql                RPC y funciones de trigger
│   ├── 20261007100300_seguridad_rls.sql            RLS y policies de todas las tablas
│   ├── 20261007100400_triggers_storage_realtime.sql triggers, bucket, realtime
│   ├── 20261008190000_fase1_rate_limits_y_datos_de_pago.sql límites de intentos, app_settings, payment_settings
│   ├── 20261008220000_fase2_descartar_comprobante.sql    discard_receipt (comprobantes huérfanos)
│   ├── 20261009120000_fase2b_traducciones_carta.sql      translations jsonb en platos y categorías + is_translations
│   ├── 20261009160000_fase4_lopdp_consentimiento_y_retencion.sql consentimiento, alergias, cédula/RUC, conservación
│   ├── 20261009170000_fase4_privilegios_de_funciones.sql        quita EXECUTE a anon en funciones internas
│   ├── 20261009200000_ruc_validado_solo_por_formato.sql          RUC por formato (el SRI no publica algoritmo)
│   ├── 20261009210000_compras_del_hogar.sql                      compras del hogar y borrado con stock (H05)
│   ├── 20261009220000_imagenes_de_la_carta.sql                    bucket menu-images y foto de ingredientes (H05b)
│   ├── 20261010090000_h06b_auditoria2_endurecimiento.sql         client_ip, idempotencia, espejo SQL, abandonados (H06b)
│   ├── 20261010150000_h06c_privilegios_de_helpers.sql            quita EXECUTE a anon/authenticated en los helpers puros (H06c)
│   ├── 20261010160000_h06c_minimizacion_metadatos_auth.sql       teléfono y cédula nunca quedan en los metadatos de Auth (H06c)
│   ├── 20261010190000_h07_configuracion_del_negocio.sql          tenants, business_profile, business_hours y sus RPC (H07)
│   ├── 20261010200000_h08_conservacion_programada.sql            pg_cron, run_scheduled_retention, retention_runs (H08)
│   ├── 20261010210000_h09_mfa_admin.sql                          is_admin() exige aal2 con admin_mfa_required (H09)
│   ├── 20261010230000_h11a_pedidos_del_admin.sql                 orders.created_by; pedidos del admin sin customer_id (H11a)
│   ├── 20261011000000_h11b_marketing_rpc.sql                     RPC mkt_* de marketing y claves de la sugerencia (H11b)
│   ├── 20261011020000_h12_explorador_consultas.sql               mkt_explore con lista blanca, mkt_saved_queries y mkt_save_query (H12)
│   ├── 20261011040000_h14_interruptores_y_comprobantes.sql       module_switches, get/set_module_switch, is_module_enabled y bucket de comprobantes privado (H14)
│   ├── 20261011060000_h15a_ubicacion_de_entrega.sql              PostGIS, delivery_zones, order_delivery, create_order con ubicación, job de coordenadas (H15a)
│   ├── 20261011060100_h15a_parroquias_quito.sql                  datos: las 65 parroquias del DMQ (OpenStreetMap, ODbL; GENERADA)
│   ├── 20261011080000_h16_clientes_frecuentes.sql                customer_consents, loyalty_members (HMAC con clave en Vault), vínculo y plazo (H16)
│   ├── 20261011100000_h17_envios_asistidos.sql                   delivery_drivers, despacho en order_delivery, delivery_costs y plazo de motorizados (H17)
│   ├── 20261011120000_h21_ia_datos.sql                           tablas del módulo de IA, captura asistida, engagement, outliers y cobertura (H21)
│   ├── 20261011140000_h22_ia_lote_semanal.sql                    ai_log_run, ai_save_week y ai_save_script para el lote semanal (H22)
│   ├── 20261011160000_h23a_decisiones_de_contenido.sql           ai_decide_proposal y ai_mark_purchase del panel de contenido (H23a)
│   ├── 20261011180000_h31a_rpc_modales_finanzas.sql              finance_range_breakdown y finance_day_detail para los modales de Finanzas (H31a)
│   ├── 20261012100000_dr22_tarifa_de_envio.sql                   tramos de la tarifa por distancia, delivery_fee_quote y create_order con la tarifa (DR22)
│   ├── 20261012120000_g01_bitacora.sql                           audit_log (solo agregar), log_audit, audit_log_list, triggers y job audit-log-monthly (G01)
│   ├── 20261012140000_g02_sucursales_y_cajas.sql                 entidades legales, árbol (ltree), sucursales, cajas, permisos, módulos 3b y orders.branch_id/channel (G02)
│   ├── 20261012150000_g03_rol_personal.sql                       valor 'personal' de profile_role (va solo: un enum nuevo no se usa en la misma transacción)
│   ├── 20261012150100_g03_roles_y_permisos.sql                   permisos, roles, asignaciones con alcance, permiso temporal, has_permission y policies de pedidos por sucursal (G03)
│   ├── 20261012170000_g04_cuentas_del_personal.sql               staff_members, staff_account_authorize/complete y staff_permission_ok con la ficha (G04)
│   ├── 20261012180000_g05_turnos_de_caja.sql                     cash_sessions/movements/counts, conteo ciego, revisión, orders.cash_session_id y create_order con turno (G05)
│   ├── 20261012190000_h25_sri_emisor_y_numeracion.sql            emisor, establecimientos, puntos de emisión, tarifas por fecha, facturas, prepare_invoice y firma en Vault (H25)
│   ├── 20261012200000_h26_sri_envio.sql                          bucket invoices, resultado y cola del SRI, factura automática al cobrar y despertador de tareas con pg_net (H26)
│   ├── 20261012210000_h27_sri_ride_y_produccion.sql              RIDE y correo, add_billing_to_order, la factura en Mis pedidos, purga de 7 años y paso a producción (H27)
│   ├── 20261012220000_h27_notas_de_credito.sql                   notas de crédito 1.1.0: solicitud al cancelar o reembolsar, issue_credit_note y numeración al emitir (H27, D28)
│   ├── 20261012230000_integraciones_claves.sql                   claves de la IA y del correo en Vault, con su prueba de conexión (Integraciones, D29)
│   ├── 20261013010000_g05b_alertas_de_caja.sql                   anulaciones en efectivo con foto, alertas por persona y conteo ciego más estricto (G05b)
│   ├── 20261013020000_g07_parametros_legales.sql                 parámetros legales con vigencia, consola del desarrollador y valores de arranque 2026 (G07)
│   ├── 20261013030000_g09_ficha_del_empleado.sql                 ficha del empleado en tres niveles, cargas, región laboral, confidencialidad y autoservicio (G09)
│   ├── 20261013040000_g10_documentos_del_empleado.sql            documentos del empleado en un bucket privado sin policies, con huella, revisión y retención (G10, D30)
│   ├── 20261013050000_g11_horarios_y_novedades.sql               turnos, marcaciones y novedades, con las horas clasificadas al minuto como pide la ley (G11)
│   ├── 20261013060000_g12_nomina_mensual.sql                     nómina mensual calculada en SQL, con doble control y roles de pago que no cambian al cerrar (G12)
│   ├── 20261013070000_g13_liquidaciones_vacaciones_utilidades.sql  salidas con su liquidación y cuatro ojos, reingreso, saldo de vacaciones, utilidades y salario digno (G13, D34)
│   ├── 20261013080000_g14a_calendario_y_declaraciones.sql  calendario de obligaciones por RUC, «hecho» con comprobante, el 103 y el cuadre del IESS con cuatro ojos y recordatorios (G14a, D36, D37)
│   ├── 20261013090000_g14b_rdep_107_y_salarios_en_linea.sql  anexo RDEP, formulario 107 y CSV de Salarios en Línea, con el archivo armado por la Edge Function (G14b, D38)
│   ├── 20261013100000_g08_vigilante_normativo.sql  fuentes oficiales, detecciones deduplicadas, eventos esperados y la bandeja de la consola (G08, D40)
│   ├── 20261013110000_g16a_contabilidad_nucleo.sql  el libro diario: plan de cuentas con roles del sistema, asientos inmutables al aprobarse, cuatro ojos y meses que cierran en orden (G16a, D41)
│   ├── 20261013120000_g16b_asientos_automaticos.sql  los asientos automáticos (ventas, caja, compras, gastos, motorizados, nómina, salidas y utilidades), order_tax_lines con prepare_invoice v3, la simulación, los estados, las conciliaciones, el cierre del ejercicio y el cron accounting-daily (G16b)
│   ├── 20261013130000_g15a_activos_fijos.sql  activos fijos: categorías con clase fiscal, bienes, el calendario de depreciación (asset_schedule), el cierre de cada mes y el panel (G15a, docs/37)
│   ├── 20261013140000_g15b_activos_bajas_diferido_reportes.sql  bajas, documentos en bucket privado, cierre del ejercicio con impuesto diferido, reportes, toma física y los orígenes depreciation_period y asset_event del libro diario (G15b)
│   ├── 20261013150000_h19_marketing_clientes.sql  Marketing II: el análisis por persona solo con consentimiento (mkt_customer_insights, mkt_top_customers_by_item, mkt_customer_weekday_regularity), el filtro y la dimensión «persona» del Explorador (H19)
│   ├── 20261013160000_h20_marketing_sectores.sql  Marketing III: la vista materializada zone_daily_stats con su cron, el mapa de sectores (mkt_sales_by_zone, k ≥ 3, sin puntos), la comparativa (mkt_zone_stats) y la dimensión «sector» del Explorador (H20)
│   ├── 20261013170000_g06_clientes_y_requerimientos.sql  Gerencia → Clientes: la ficha con huella (customers_search, customer_record), los requerimientos de autoridad (authority_requests, exportación limitada con huella y MFA), el registro de comunicaciones (data_disclosures) y el oficio en bucket privado (G06)
│   ├── 20261013180000_h34_movimientos_de_inventario.sql  Finanzas 1: el libro de movimientos de inventario con costo promedio (inventory_movements, inventory_apply, adjust_stock), create_order y las compras por esa puerta, y el origen inventory_day de los libros (H34)
│   ├── 20261013190000_h35_finanzas_resultados.sql  Finanzas 2: el estado de resultados de gestión (finance_pnl, con el IVA de la factura), el margen por plato, el flujo de caja, los presupuestos con el punto de equilibrio, la proyección por día de la semana y el hogar (H35, docs/38)
│   ├── 20261013200000_h28_personalizacion.sql  personalización por ingredientes: menu_item_components, order_item_modifiers, create_order con modifiers (precio y stock por componente), order_tax_lines y track_orders_v2 con la etiqueta, save_menu_item_components (H28, docs/14)
│   ├── 20261013210000_h29_visor_3d.sql  visor 3D: menu_item_models (un GLB por plato con los desplazamientos de sus capas), el bucket público menu-models con sus policies y save/delete_menu_item_model (H29, docs/14)
│   ├── 20261013220000_h23b_ia_semanal.sql  IA semanal automática: ai_week_input y ai_proposal_context (service_role), ai_actor_allowed en las RPC de H22, ai_add_proposal con variant_of y cupo, ai_notify_email, jobs_dispatch con ai-weekly y el job de los lunes (H23b, docs/16 §8)
│   ├── 20261013230000_h24_fuentes_oficiales.sql  fuentes oficiales: youtube y meta en Integraciones, source_runs, collector_targets/upsert_posts/record_run (service_role), jobs_dispatch con sources-collect y el job de los lunes a las 05:30 (H24, docs/16 §5)
│   ├── 20261014010000_g03b_acceso_en_vivo.sql  panel_access_signals (un contador por persona, Realtime), bump_panel_access, disparadores de roles y permisos y my_permissions con next_change_at (G03b)
│   ├── 20261014030000_g02b_cajas_y_arbol.sql  cajas que se borran si nunca se usaron (delete_cash_register), move_org_unit y move_branch, bitácora branch.* con nombres (G02b)
│   ├── 20261015040000_ia_tope_en_la_base.sql  el tope semanal de la IA en la base (fase 2): ai_reserve con candado por negocio y la parte del crítico (ai_runs.followup_usd), ai_log_run, ai_spent_this_week por la semana real de Quito, el tope de 0 a 1,50 USD (ai_weekly_cap), ai_usd_ceil, ai_budget_status, ai_runs.duration_ms y ai_save_week, que no pisa una semana lista (docs/16 §8)
│   ├── 20261015050000_pagos_por_tipo_y_reservas.sql  formas de pago por tipo (1.7): card_on_site, cash_on_pickup y cash_on_delivery en payment_settings, get/update_payment_options, create_order con payment_not_allowed y receipt_required para el público y la bitácora por interruptor (audit_payment_settings) (docs/03)
│   ├── 20261015060000_ia_topes_mensual.sql  los topes de la IA (fila 1.8): el mensual de 0 a 6 USD (ai_monthly_budget_usd, ai_monthly_cap, ai_spent_this_month por el mes calendario de Quito, ai_spent_since), ai_reserve que frena por el semanal o el mensual (cap), la nota del freno (ai_runs.note) y la reserva atada a la sesión que la abrió (ai_runs.reserved_by con ai_reservation_owner, IA-TOPE-01) (docs/16 §8)
│   ├── 20261015080000_ordenes_hoy_e_historial.sql  Órdenes de hoy e historial (fila 2.3): el permiso orders.history (Contabilidad), orders.state_changed_at con su disparador, orders_day_start (el día de Órdenes cambia a las 06:00) y order_visible_without_history (la regla de hoy, abierto o reserva que viene, también columna calculada), tres índices parciales, las policies de lectura de orders, order_items, order_events y order_delivery, y track_orders (v1) fuera de la API (docs/03)
│   ├── 20261015090000_caja_cobro_del_personal.sql  el disparador del turno de caja pasa a trg_orders_turno_de_caja y corre después del guardián del personal: el encargado vuelve a cobrar y revertir en efectivo desde la tarjeta (hallazgo previo de G05)
│   ├── 20261015100000_automatizaciones.sql  Configuración → Automatizaciones (2.5): automation_catalog, automation_schedule_ok, recent_strong_auth (aal2, amr de los últimos 5 minutos y la app TOTP más vieja de la persona con más de 24 horas, leída de auth.sessions y auth.mfa_factors) y reauth_required, list_automations y set_automation con cron.alter_job y bitácora; la tarifa de IVA (save/delete_tax_rate_period, con motivo), platform_param_decide, la categoría de IVA de un plato (save_menu_item_tax y el trigger menu_items_tax_guard), el régimen (save_legal_entity) y el catastro turístico (save_sri_issuer) con reautenticación fuerte; Facturación no se apaga con comprobantes en cola (set_module_switch) (docs/02)
│   ├── 20261015110000_mapa_sectores.sql  el mapa por sectores (pedido del 15-oct): mkt_sales_by_zone con la regla k sobre personas (k pedidos de k clientes distintos), sin los filtros persona ni sector, totales solo de los sectores con cifras, delivery_orders y los clientes del programa (con consentimiento, H19) frecuentes frente a ocasionales; la misma regla en mkt_zone_stats y mkt_explore (persona y sector no se cruzan); demo_set_delivery_locations y demo_clear_delivery_locations (por id) para las ubicaciones de demostración (docs/02)
│   ├── 20261015120000_traducciones_que_no_se_borran.sql  traducción al guardar el plato (fila 2.4): menu_items.translations_auto (qué hizo el traductor y qué corrigió el dueño) y translation_pending con su disparador menu_items_translation_pending; save_menu_item_components conserva las traducciones de los ingredientes y valida las casillas antes del ::boolean (docs/02, docs/20)
│   ├── 20261016010000_sri_envio_inmediato.sql  el envío al SRI (fila 3.1): toda venta cobrada se factura sola y se envía en el acto (orders_auto_invoice v2, también al reactivar un pedido cobrado y con la semilla reconocida por señales del servidor, y sri_dispatch_now con pg_net, una petición por transacción con la factura del cobro primero); la «venta cobrada sin comprobante» (uninvoiced_sales, con su resolución automática); la cola sin duplicados (sri_claim_invoices con for update skip locked, record_invoice_result monotónica con sent_at, rejected_at, origen y actor); el tope de 15 minutos entre reintentos; los permisos invoices.view e invoices.send con la separación de funciones (invoice_send_allowed, sri_send_authorize v2, sri_queue_authorize, prepare_invoice v4 y save_role); y sri-dispatch cada minuto de respaldo con cron.alter_job (docs/02)
│   ├── 20261016020000_cobro_con_comprobante_y_r35.sql  cobrar con comprobante y revertir con motivo (filas 3.3 y 3.4, R35): confirm_payment (el tope de consumidor final de la configuración, la factura en la misma transacción), revert_payment (payments.refund, motivo de order_action_reasons y recent_password_auth; nunca con factura), el guardián orders_action_guard (el cobro no se cambia por PATCH, tampoco el dueño), log_order_event v4 con reason_code, get_payment_options v2 y create_order con billing_required; con la revisión de P2, el tope con el importe de la factura (sri_invoice_amount, get_charge_rule), client_ref inmutable por la API y sin INSERT directo en orders ni order_items (docs/02)
│   ├── 20261016030000_gerencia_facturacion.sql  Gerencia → Facturación electrónica (fila 3.2): invoices_list (grupos, filtros, conteos, de 50 en 50, la urgencia de invoice_urgency y los intentos), order_invoice_badge (la etiqueta de la factura en la tarjeta del pedido, sin datos del comprador), dismiss_uninvoiced_sale y prepare_uninvoiced (descartar con motivo o emitir una venta sin comprobante), y issue_credit_note, dismiss_credit_note_request y add_billing_to_order para quien puede enviar al SRI; la nota de crédito sale en el acto (docs/02)
│   ├── 20261016040000_cancelar_y_anular.sql  cancelar con motivo y anular con autorización (fila 3.5, P4; R35): el permiso orders.adjust, las columnas cancel_kind, cancel_reason_code y cancelled_by, la tabla order_refunds, cancel_order (solo en «nueva»), void_order (desde la preparación, con merma por insumo), order_refund_record y order_requester (internas) y orders_action_guard v2 (nadie cancela por PATCH; un pedido anulado o reembolsado no se reactiva) (docs/02, docs/03)
│   ├── 20261016045000_anular_lo_que_no_se_paga.sql  anular a tiempo lo que no se paga (fila 4.2): cancel_expired_unpaid (los nuevos sin pagar vencidos, con el motivo payment_not_received), la tarea unpaid-expiry cada 15 minutos en el catálogo de Automatizaciones y run_scheduled_retention v2 con la misma regla (docs/02, docs/03)
│   ├── 20261016046000_revision_cancelar_y_vencidos.sql  la revisión adversaria de P4 y 4.2: orders_action_guard v3 (no se regresa a «nueva»; la semilla no cancela cobrados), orders_stock_guard (el stock del pedido no se toca por la API), cancel_order v2 y void_order v2 (el historial manda; merma al promedio; cobrado en 0), order_refund_record v2 (a nombre de quien autoriza), cash_voids v2 (una devolución cuenta una vez), cancel_expired_unpaid v2 (sin comprobante, desde el último cambio, tandas de 25) y run_scheduled_retention v3 (no cancela cobrados en la cocina) (docs/02, docs/03)
│   ├── 20261016047000_devolucion_en_dos_pasos.sql  P4b (R1 a R3 del dueño): refund_requests, request_refund (la caja pide con su sesión) y decide_refund (otra persona autoriza con su contraseña, salvo el dueño), cancel_order v3 y void_order v3 (un cobrado va en dos pasos; R1), trg_orders_refund_hold (el pedido en pausa), order_refund_request (la marca de la tarjeta), cash_close v2 (bloquea el turno, F-16c); borra order_refund_record y order_requester (docs/02, docs/03)
│   ├── 20261016048000_revision_devolucion_dos_pasos.sql  la revisión adversaria de P4b: order_in_my_tenant, register_cash_movement v2 (sin «refund» a mano), cash_voids v3 (a nombre de quien pidió), request_refund v2 y decide_refund v2 (el propio negocio, retirar la propia, vence si cambia el total, alerta de quien pidió, toque para Realtime), order_refund_request v2 (solo quien ve el pedido) y revert_payment v2 (no con una devolución pedida) (docs/02, docs/03)
│   ├── 20261016049000_botones_revertir_y_borrado.sql  P4c: orders_action_guard v4 (deshacer 30 minutos), R6 (sin DELETE de pedidos por la API), refund_requests tipo «revert», request_revert y decide_refund v3 (revertir en dos pasos), revert_payment v3 (solo avisa), cash_voids v4 (cobro revertido) y order_can_undo (docs/02, docs/03)
│   ├── 20261016049500_nada_se_borra_sin_registro.sql  P4d (R6): audit_row_delete, la foto de lo que se borra en la bitácora (docs/02)
│   ├── 20261016049700_cuenta_de_perdidas_y_avisos.sql  R5: service_losses y su cuenta 5.3.05 (acct_seed_chart v2), la merma de un pedido a pérdidas (acct_inventory_day_target v2); F-16b: automation_notices, cancel_expired_unpaid v3, run_scheduled_retention v4 y list_automations v2 (docs/02, docs/36)
│   ├── 20261016049800_reserva_se_factura_al_consumir.sql  R4: la reserva se factura al entregarse (orders_auto_invoice v3) y el anticipo va a «Anticipos de clientes» hasta entonces (customer_advances, acct_seed_chart v3, acct_order_target v2) (docs/02, docs/22, docs/36)
│   ├── 20261016050000_corregir_y_cortesia.sql  P5: correct_order_item y add_courtesy_item, order_adjustments, la línea «cortesia» y el movimiento «cortesia» (contabilidad, factura y Finanzas); F-45: las líneas no se cambian por la API (docs/02, docs/03)
│   ├── 20261016050500_montos_del_pedido.sql  F-47: trg_orders_amounts_guard, los montos de un pedido no se cambian por la API (docs/02, docs/03)
│   ├── 20261016060000_quitar_plato_con_devolucion.sql  P6a: request_item_removal y decide_refund v4 (tipo removal), la línea «quitada», la devolución parcial, cash_voids v5 y acct_order_target v4 (F-24) (docs/02, docs/03, docs/36)
│   ├── 20261016070000_reserva_stock_el_dia.sql  4.4: la reserva descuenta su stock cuando la cocina la empieza (stock_deferred, order_status_guard v3) y Finanzas cuenta su venta el día del evento (order_sale_at) (docs/02, docs/03)
│   ├── 20261016080000_perdidas_y_calidad.sql  P5b: finance_losses, mkt_dish_quality y la vista order_items_sold para Marketing (docs/02, docs/17)
│   ├── 20261016090000_foto_de_lo_borrado.sql  F-49: deleted_rows (la foto completa de lo borrado) y audit_row_delete v2 (en la bitácora, una que cabe) (docs/02)
│   ├── 20261016100000_archivar_platos_e_insumos.sql  R6b-1: archived_at en platos e insumos, sin DELETE por la API, los guardias de archivar y register_purchase v4 (docs/02, docs/04)
│   ├── 20261016110000_anular_gastos_y_compras.sql  R6b-2: gastos y compras se anulan con motivo (void_expense, end_expense, void_purchase), competidores y consultas se archivan; nada se borra por la API; F-51 (docs/02, docs/04, docs/05)
│   ├── 20261016120000_nota_de_credito_parcial.sql  P6b: la línea de la factura con su plato, varias notas por factura sin pasar el total, issue_credit_note v3 por solicitud y la solicitud al quitar un plato (docs/02, docs/22, docs/39)
│   ├── 20261016130000_alergenos_de_una_vez.sql  8.2 (F-54): save_menu_item_allergens reemplaza los alérgenos de un plato en una transacción, con el antes y el después en la bitácora; nadie escribe la tabla directo por la API (docs/02)
│   ├── 20261016140000_sucursal_obligatoria.sql  8.2: orders.branch_id obligatoria (el contract de G02); sin ella, la principal (docs/02)
│   ├── 20261016150000_sonidos_del_pedido.sql  6.7 y 6.8: la clave order_sounds (el tono de cada estado y la voz) y get_order_sounds para el seguimiento (docs/02, docs/03)
│   ├── 20261016160000_tarjeta_en_linea.sql  3b.1: la tarjeta en línea con PayPhone, apagada (card_online, online_payment, online_payments, create_order v17, confirm_payment v2 y las funciones del pago; docs/02, docs/39 §10)
│   ├── 20261016170000_anular_cobro_en_linea.sql  3b.3: anular el cobro en línea el mismo día por la devolución en dos pasos (online_payment_reverse_info) y la tarjeta en la factura (prepare_invoice v6; docs/02, docs/39 §10)
│   ├── 20261016180000_rrhh_conservacion.sql  8.2 (R6): lo vencido de RRHH se anonimiza sin borrar: salud a los 3 años, la ficha a los 5 y la copia de los datos en roles, salidas y utilidades a los 7 (hr_anonymize_expired, los candados y employee_anonymized_guard; docs/02)
│   ├── 20261016190000_semana_sin_datos.sql  F-03: la semana de IA sin publicaciones queda «sin_datos» y su paso «omitido», no «fallido» (ai_save_week v4, ai_log_run; corrige la del 19-oct; docs/02, docs/16)
│   ├── 20261016200000_avisos_push.sql  6.9: los avisos con el teléfono bloqueado (Web Push), apagados: push_vapid, push_subscriptions, save_push_subscription, el despertador orders_push_notify y validate_app_setting v16 (docs/02)
│   ├── 20261017010000_pedido_guiado.sql  6.1 A-2: el pedido guiado en la base: mesas y web por sucursal, «Agrégale» (is_addon y la línea hija), las alergias de cada plato, los especiales para reservas (desde 20 personas; la parrillada de pollo a 4,50), el título de las opciones, get_guided_config y create_order v18 (docs/02, docs/42)
│   ├── 20261017020000_pedido_guiado_panel.sql  6.1 A-3: save_branch v3, el número de mesas de cada local y si recibe pedidos de la web; la principal siempre (docs/02, docs/42)
│   ├── 20261017030000_reservas_por_cuentas.sql  6.1 B-1: cada cuenta de una reserva es un pedido propio, el anticipo en «Pagos de la reserva» repartido en los platos, la caja, los libros y la factura con dos formas de pago; F-58 a F-70 (docs/02, docs/03, docs/42)
│   ├── 20261017040000_reservas_dividir_cuentas.sql  6.1 B-5: dividir la cuenta al llegar: agregar cuentas, cambiarles el nombre y pasar platos o porciones de una a otra (docs/02, docs/42)
│   ├── 20261017050000_domicilio_local_cercano.sql  6.1: el domicilio lo entrega el local abierto más cercano y la tarifa se mide desde él (create_order v20; docs/02, docs/42)
│   ├── 20261023100000_cierre_contable_por_tandas.sql  F-79: el cierre de un mes pasa sus orígenes a borradores por tandas de 150 hasta el final (acct_before_close; docs/02)
│   ├── 20261024010000_comprobante_despues.sql  6.4 (B6.1): la transferencia sin captura con plazo, attach_order_receipt, sin captura no hay cocina, el vencimiento y F-40 (create_order v21, create_reservation v2; docs/02, docs/03)
│   ├── 20261024030000_alergias_en_cuenta.sql  6.5 (B6.3): las alergias en la cuenta, apagadas: profile_allergens (solo la propia fila), get/save/forget_my_allergens, export_my_data v7 y la conservación a los 24 meses (run_scheduled_retention v8; docs/02)
│   ├── 20261024035000_decisiones_del_flujo.sql  B6.6: volver a la cocina con motivo (reopen_order, F-46), «No retirado» (close_not_picked_up, R1), la foto de los borradores (audit_row_delete_private, F-52), la vista order_history sin contacto (solo lectura, F-92) y el seguimiento a 30 días (track_orders_v2 v6; docs/02, docs/03)
│   ├── 20261024040000_reservas_restos.sql  B6.7: cambiar la fecha de una reserva (reschedule_reservation), cancelar una cuenta sola (cancel_reservation_account), juntar dos cuentas (merge_reservation_accounts) y el flujo de caja con los anticipos (finance_cashflow v3; docs/02, docs/03, docs/38)
│   ├── 20261025010000_cola_de_traduccion.sql  B7.1: la cola de traducción en el servidor, apagada (translation_jobs, sus disparadores, translation_jobs_claim/apply/job_fail para la Edge Function translate, is_translations v2, translate_name, ai_reserve v3 con tope propio, jobs_dispatch v8 y translation-dispatch; docs/02, docs/20)
│   └── 20261025020000_cola_de_traduccion_revision.sql  B7, la revisión adversaria de la base (F-113 a F-119): el paso del tope en minúsculas (ai_reserve v4, ai_log_run v6), otro idioma no se pierde y la categoría llena lo que falta (translation_apply y sus _apply_ v2, menu_categories_translation_reset), el combo hasta 600 (menu_items_combo_len), lo archivado no se traduce y translation_compact v2
├── functions/
│   ├── staff-accounts/                             Edge Function de las cuentas del personal (G04, docs/06)
│   ├── sri-certificate/                            Edge Function que carga la firma .p12 del SRI a Vault (H25, docs/22)
│   ├── sri-invoices/                               XML 1.1.0, firma, recepción y autorización; xsd/ con los esquemas oficiales (H26); desde 3.1 reserva cada factura de una en una antes de tocarla y mira su estado antes de firmar, corta cada llamada al SRI a los 20 s, se para tras un corte (queue.ts) y suma «enviar todo lo pendiente» (send_pending, con remaining y stalled)
│   ├── receipt-cleanup/                            borra los comprobantes de la cola de H08 (H26)
│   ├── sri-simulado/                               SRI de mentira, solo para la pila local y la CI (H26)
│   ├── integrations/                               guarda las claves de la IA y del correo en Vault y prueba la conexión (D29)
│   ├── employee-documents/                         sube, revisa y abre los documentos del empleado (G10)
│   ├── compliance-files/                           comprobantes (G14a) y el archivo de cada declaración: RDEP comprimido y CSV de Salarios en Línea; xsd/ con el esquema oficial (G14b)
│   ├── authority-requests/                         sube, revisa y abre el PDF del oficio de una autoridad (G06)
│   ├── legal-watch/                                la puerta del vigilante normativo (token de Vault) y la copia de la evidencia para la consola (G08)
│   ├── compliance-reminders/                       recordatorios por correo de las fechas límite, sin datos personales (G14a, D37)
│   ├── ai-weekly/                                  el lote semanal de la IA (lo despierta pg_cron o el dueño), guiones y variantes con cupo; la clave desde Integraciones; usa _shared/ai/, el espejo de lib/ai (H23b, docs/16 §8)
│   ├── sources-collect/                            el recolector de fuentes oficiales: YouTube (API de datos v3) e Instagram (Business Discovery de Meta) sin scraping; simulado sin clave en local (H24, docs/16 §5)
│   ├── translate/                                  la traducción de la carta con IA (Haiku 5.5): la despierta pg_cron cada 5 minutos con el motor «ai»; toma la cola, traduce por lotes y aplica lo que pasa la revisión; simulado sin clave en local (B7.2, docs/20). Acción `texts`: los textos de la interfaz para `npm run i18n:completar`, solo con la sesión del dueño (B7.6)
│   └── _shared/                                    código común: smtp.ts (correo propio por el puerto 465), text-mail.ts, files.ts y private-files.ts (buckets privados de G10, G14a, G15b y G06)
├── data/                                           GeoJSON de las parroquias y cómo se armó (data/README.md)
├── seed.sql                                        catálogo inicial (idempotente)
└── README.md                                       este archivo
```

## Convenciones

| Regla                                                                                                                                                                                                              | Por qué                                                                                                                                          |
| ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------ |
| Nombre: `YYYYMMDDHHMMSS_que_cambia.sql` (snake_case, en español)                                                                                                                                                   | Es el formato de Supabase CLI; el orden de ejecución es el orden alfabético                                                                      |
| Idempotente: `if not exists`, `create or replace`, `drop policy if exists` + `create policy`, `on conflict`                                                                                                        | Se puede re-ejecutar para reparar sin miedo                                                                                                      |
| No destructiva: nunca `TRUNCATE` ni `DROP` de tablas con datos de negocio                                                                                                                                          | Un error humano no borra pedidos ni contabilidad                                                                                                 |
| Identificadores en inglés, comentarios y mensajes en español                                                                                                                                                       | El código TypeScript usa los nombres; el equipo lee español                                                                                      |
| Toda tabla nueva nace con RLS activo y policies explícitas                                                                                                                                                         | Sin RLS, la tabla es pública para cualquiera con la anon key                                                                                     |
| `anon` no recibe nada por omisión: ni SELECT en las tablas nuevas ni privilegios sobre las secuencias (D106); la tabla que lee la web lleva su policy para `anon` y `grant select … to anon` en la misma migración | Lo que la web no lee no se le abre; `verify:privileges` falla si `anon` lee una tabla sin una policy de lectura o tiene algo sobre una secuencia |
| Toda clave foránea nueva con su índice `<tabla>_<columnas>_idx` (salvo `tenant_id → tenants`) y toda columna numérica nueva con su CHECK `<tabla>_<columna>_range`, o su porqué en D105                            | Borrar la fila madre no recorre la tabla hija y un número fuera de rango no entra; `verificar-indices-rangos-y-permisos.sql` falla si falta      |
| Toda función `SECURITY DEFINER` fija `search_path` y hace `revoke … from public` (y `from anon, authenticated` si es interna: Supabase les da EXECUTE por defecto)                                                 | Evita secuestro de search_path y ejecución por roles no previstos                                                                                |
| Toda lógica que toca dinero, inventario o estados va en SQL, no en el navegador                                                                                                                                    | Lo que decide el cliente se puede manipular; lo que decide Postgres, no                                                                          |
| El seed solo contiene catálogo; nunca usuarios, pedidos ni credenciales                                                                                                                                            | El seed se versiona y se comparte                                                                                                                |

## Levantar un proyecto vacío

### Opción A · SQL Editor (sin instalar nada)

En **Supabase → SQL Editor → New query**, pega y ejecuta **en este orden**:

1. `migrations/20261007100000_extensiones_y_tipos.sql`
2. `migrations/20261007100100_tablas.sql`
3. `migrations/20261007100200_funciones.sql`
4. `migrations/20261007100300_seguridad_rls.sql`
5. `migrations/20261007100400_triggers_storage_realtime.sql`
6. `migrations/20261008190000_fase1_rate_limits_y_datos_de_pago.sql`
7. `migrations/20261008220000_fase2_descartar_comprobante.sql`
8. `migrations/20261009120000_fase2b_traducciones_carta.sql`
9. `migrations/20261009160000_fase4_lopdp_consentimiento_y_retencion.sql`
10. `migrations/20261009170000_fase4_privilegios_de_funciones.sql`
11. `migrations/20261009200000_ruc_validado_solo_por_formato.sql`
12. `migrations/20261009210000_compras_del_hogar.sql`
13. `migrations/20261009220000_imagenes_de_la_carta.sql`
14. `migrations/20261010090000_h06b_auditoria2_endurecimiento.sql`
15. `migrations/20261010150000_h06c_privilegios_de_helpers.sql`
16. `migrations/20261010160000_h06c_minimizacion_metadatos_auth.sql`
17. `migrations/20261010190000_h07_configuracion_del_negocio.sql`
18. `migrations/20261010200000_h08_conservacion_programada.sql`
19. `migrations/20261010210000_h09_mfa_admin.sql`
20. `migrations/20261010230000_h11a_pedidos_del_admin.sql`
21. `migrations/20261011000000_h11b_marketing_rpc.sql`
22. `migrations/20261011020000_h12_explorador_consultas.sql`
23. `migrations/20261011040000_h14_interruptores_y_comprobantes.sql`
24. `migrations/20261011060000_h15a_ubicacion_de_entrega.sql`
25. `migrations/20261011060100_h15a_parroquias_quito.sql`
26. `migrations/20261011080000_h16_clientes_frecuentes.sql` (crea en Vault el
    secreto `loyalty_hmac_key` si no existe. Ninguna función ni pantalla de la
    app lo devuelve: sale de la base solo dentro de los respaldos, cifrado con
    age (R38, F-185), salvo las carpetas de antes de publicar que quedaron en
    claro en la laptop hasta el 28-oct (F-234); quién más lo puede leer (la
    llave privada de age, la URL de la base) y cuándo se rota está en
    `docs/30` §8.2. Una base se recupera con un respaldo, que repone el mismo
    secreto (`docs/08`, «Recuperar la base»), y no con esta lista, que crearía
    uno nuevo. Si se pierde sin respaldo, o se rota porque se expuso
    (`docs/30` §8.2), las cédulas del programa ya registradas no se pueden
    buscar y hay que volver a registrarlas)
27. `migrations/20261011100000_h17_envios_asistidos.sql`
28. `migrations/20261011120000_h21_ia_datos.sql`
29. `migrations/20261011140000_h22_ia_lote_semanal.sql`
30. `migrations/20261011160000_h23a_decisiones_de_contenido.sql`
31. `seed.sql`
32. Datos para transferencias: una sola fila en `public.payment_settings`
    (banco, tipo y número de cuenta, titular, cédula opcional, correo,
    `show_holder_id`). Desde H07 se cargan en el panel, Configuración → Pagos;
    nunca en el seed ni en el código. Ver `docs/02`.

### Opción B · Supabase CLI (recomendada a futuro)

```bash
supabase login
supabase link --project-ref pbfzrteqrbbbzzordvgp
supabase db push          # aplica las migraciones pendientes y las registra
supabase db reset --linked # SOLO en un proyecto de pruebas: recrea todo + seed
```

Producción es `pbfzrteqrbbbzzordvgp` (`us-east-1`) desde el 4-nov-2026 (D122
de `docs/09`); el anterior era `ewsjwcqnklixhgfstrix`. En producción,
`db push` va **sin** `--include-seed` (`seed.sql` trae la carta vieja) y con
`--db-url` del pooler; el orden completo está en `docs/08`, «Publicar en un
proyecto nuevo». Con `db push` producción tiene, por primera vez,
`supabase_migrations.schema_migrations`.

### Opción C · script directo (lo que usa el asistente)

Conexión por pooler IPv4 (la "direct connection" solo resuelve por IPv6):

```
host     <el «Session pooler» de us-east-1: Dashboard → Connect>
puerto   5432
usuario  postgres.pbfzrteqrbbbzzordvgp
base     postgres
```

(El proyecto anterior usaba `aws-1-ca-central-1.pooler.supabase.com` y el
usuario `postgres.ewsjwcqnklixhgfstrix`.)

### Opción D · Supabase local con Docker (lo que usa la CI)

`supabase start` levanta Postgres, Auth, PostgREST, Storage y Realtime en
contenedores y aplica solas las migraciones de `migrations/` y `seed.sql`. Es
el entorno de pruebas del proyecto: el job `schema` de `.github/workflows/ci.yml`
(a pedido) y `npm run ci:local` (en la laptop, `docs/08`) lo usan para correr
`scripts/verificar-esquema.mjs` y las pruebas e2e sin tocar producción.

```bash
# el config.toml ya está versionado en el repo (H01): no correr `supabase init`
# igual que la CI: Mailpit queda encendido porque la suite lee el correo (H27)
supabase start -x studio,imgproxy,edge-runtime,logflare,vector,pg_prove
supabase status -o env        # API_URL, ANON_KEY, SERVICE_ROLE_KEY, DB_URL locales
```

El admin y el cliente de prueba se crean con la API de administración de Auth
(ver el job `schema` del workflow) y luego `update public.profiles set role =
'admin'`. `supabase stop` apaga todo.

## Crear el usuario administrador

El trigger de registro **siempre** crea el perfil con rol `cliente`. Nadie se
vuelve admin por registrarse con un correo concreto: si eso fuera posible,
cualquiera que se registrara con ese correo antes que el dueño entraría al
panel. El admin se promueve con un paso explícito:

1. **Authentication → Users → Add user**: correo del dueño, contraseña fuerte
   (gestor de contraseñas; **nunca en el repo ni en el chat**), marcar
   **Auto Confirm User**. Copiar el `UUID` del usuario creado.
2. **SQL Editor** (entra como `postgres`, que el guardián de perfiles deja
   pasar):

   ```sql
   update public.profiles set role = 'admin' where id = '<UUID del usuario>';
   ```

3. Verificar: `select email, role from public.profiles;` → `admin`.

Hazlo **antes** de publicar la URL de la web.

## Configuración que NO se puede hacer por SQL

| Dónde                              | Qué                                                                           | Por qué importa                                                                                           |
| ---------------------------------- | ----------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------- |
| Authentication → Providers → Email | **Confirm email** se queda activo (DR21) y se configura el SMTP propio (DR25) | El correo por defecto de Supabase tiene un límite bajo de envíos; sin SMTP propio los registros se frenan |
| Authentication → URL Configuration | Site URL y Redirect URLs del dominio real                                     | Sin esto fallan los enlaces de recuperar contraseña                                                       |
| Authentication → Multi-Factor      | **TOTP (App Authenticator) habilitado** (H09); en local lo fija `config.toml` | Sin esto el admin no puede registrar su app ni el panel pedir el código                                   |

## Qué protege este esquema (resumen)

- **Precios y estados** los fija el servidor en `create_order`; el público no
  puede insertar en `orders`/`order_items` directamente. Un pedido no puede
  nacer `cancelada` (quedaría con stock retenido).
- **Formas de pago del público** (1.7): `create_order` solo le acepta las que
  la web ofrece para su tipo de pedido (`payment_settings.card_on_site`,
  `cash_on_pickup`, `cash_on_delivery`) y la transferencia, con su captura al
  crear o después, con plazo (B6.1); el dueño y el personal registran
  cualquiera (`docs/03`).
- **Stock** se reserva con `SELECT … FOR UPDATE` ordenado por `id`
  (sin deadlocks); se devuelve al cancelar o borrar y se vuelve a reservar al
  reactivar (`order_status_guard`, `restore_stock_on_delete`).
- **Rol y correo del perfil** los vigila `guard_profile` en INSERT y UPDATE:
  RLS filtra filas, no columnas.
- **Pista de auditoría**: `order_events` registra cada cambio de estado y pago
  con el actor, **y sobrevive al borrado del pedido** (lo registra como
  `eliminado`).
- **Comprobantes**: el bucket `payment-receipts` es privado (H14). Solo se
  sube a una ruta que reservó la base (`reserve_receipt_upload`, con tope; la
  policy de subida la pide con `receipt_slot_ok`, F-174), y la URL que se
  guarda tiene que ser de este bucket con la forma exacta de esa ruta
  (`is_receipt_url`). Al crear con la captura (`create_order`,
  `create_reservation`; F-85) y al ligarla después (`attach_order_receipt`,
  B6.1), el archivo además tiene que existir, ser de la última hora y no
  estar en otro pedido ni pago (`receipt_claim` y `receipt_in_use`, con un
  candado por archivo). Leen el admin y, desde F-160, quien confirma cobros
  en la sucursal del pedido o de la reserva que lo usa
  (`receipt_visible_to_staff`); **listar el bucket entero o borrar** es solo
  para el admin. La limpieza diaria (`receipt-cleanup`) borra las capturas
  que ningún pedido ni pago usa después de 24 horas (F-174).
- **Derechos del titular (LOPDP)**: `export_my_data()` y `delete_my_account()`
  (anonimiza los pedidos, desvincula sus comprobantes y elimina la cuenta).
  Supabase no permite borrar objetos de Storage desde SQL, así que las rutas
  de esos comprobantes quedan en `receipt_cleanup_queue` para que el admin las
  borre por la API de Storage (tiene policy de borrado).
- **Límites**: longitud máxima en todo texto público, cantidades 1–99, máximo
  50 líneas por pedido, 20 ids por consulta de seguimiento.
- **Permisos al instante (G03b)**: `panel_access_signals` solo lleva un
  contador por persona; los permisos de verdad los sigue decidiendo la base en
  cada lectura (`permission_branches`, RLS). Realtime entrega la fila solo a
  su dueño.
- **Envío al SRI (3.1)**: toda venta cobrada se factura al confirmarse el
  pago y la base despierta al firmador con `pg_net` (la petición sale
  después del commit); el job `sri-dispatch` de pg_cron queda **cada minuto**
  de respaldo y los reintentos esperan como máximo 15 minutos. El firmador
  reserva cada factura de una en una, justo antes de tocarla (`for update
skip locked`, 2 minutos que cada paso renueva) y mira su estado antes de
  firmar: mientras la reserva esté vigente nadie más la manda, y una
  autorizada nunca vuelve a salir. Cada llamada al SRI corta a los 20 s, así
  un paso cabe en la reserva; si la corrida muere, la factura vuelve a la
  cola al vencer. Reactivar un pedido cobrado también lo factura, y la
  semilla de demostración solo se exime si el cobro lo registra el dueño
  como la semilla (no basta la marca `client_ref`). Quien cobra en caja no
  envía (`invoice_send_allowed`). Lo que no se pudo facturar queda en
  `uninvoiced_sales`. Pruebas: `scripts/sql/verificar-sri.sql` §6–§8.
- **Cajas y árbol (G02b)**: una caja se borra solo si nunca se usó (sin
  turnos, sin punto de emisión del SRI, sin asientos); nunca la web ni la
  única caja activa de una sucursal abierta, que tampoco se desactiva. Un
  nivel del árbol que es alcance de roles no se borra. La bitácora `branch.*`
  guarda nombres. Pruebas: `scripts/sql/verificar-cajas-y-arbol.sql` en la CI.

## Verificar que todo funciona

```bash
node scripts/verificar-esquema.mjs
```

Prueba, contra el proyecto de `.env.local`, lo que sostiene las invariantes:
lectura pública, RLS por rol, precios del servidor, validaciones de
`create_order`, listado del bucket, **20 pedidos simultáneos contra 10
unidades**, cancelar / reactivar / borrar con su stock, auditoría y los
derechos del cliente. Crea sus propios datos de prueba y los borra al final.
Necesita `ADMIN_EMAIL` y `ADMIN_PASSWORD` en `.env.local`; para las pruebas de
cliente, `TEST_CLIENT_EMAIL` / `TEST_CLIENT_PASSWORD` de un usuario confirmado
(ese usuario se elimina al final).

## Datos de demostración (R37, retirado el 28-oct)

El primer sembrador de demostración (`npm run demo:sembrar` /
`demo:borrar`, 2026-10-11) y su script de ubicaciones
(`npm run demo:ubicaciones`) se retiraron el 28-oct con F-18 (`docs/41`).
Su marca, una `client_ref` con el prefijo `de300000-d3a0-4000-8000-`, la
mandaba el navegador, y la base le daba excepciones (con la sesión del
dueño, saltarse por PATCH las reglas de los estados y del cobro sin dejar
factura, y al crear, el tope de consumidor final) que la migración
`20261028017000` quitó junto con `is_demo_order`,
`demo_set_delivery_locations` y `demo_clear_delivery_locations`. La
semilla de producción la borró el vaciado total del 27-oct (`docs/08`). Los
datos de prueba los siembra ahora B5 (abajo), solo en local. El generador
puro de entonces (`lib/demo/plan.ts` y sus módulos, con
`tests/unit/demo-plan.test.ts`) se borró el 4-nov con D107; la copia queda
en git (`docs/dueno/informes/revision-2026-10-29/limpieza.md`). En
`lib/demo/` quedan las recetas (`recipes.ts`, que usa B5), los pines
(`locations.ts`, que comprueba `verify:schema`, con
`demo-ubicaciones.test.ts`) y su generador (`rng.ts`).

## Datos de prueba por módulo (B5, solo local)

`npm run demo:operacion` es otro sembrador, solo para la base **local**:
meses de operación con fechas reales en todos los módulos (turnos de caja,
facturas, libros cerrados, finanzas y activos), escritos en SQL
(`scripts/sql/sembrar-operacion.sql`) porque ninguna RPC de pedido o de caja
acepta fecha. Sus marcas (`de300000-d3a0-4000-9000-…`) no son las de esta
semilla, y `--borrar` deja la base como estaba. Cómo se usa: `docs/08`, «Datos
de prueba por módulo».

## Comprobantes privados (cerrado en H14)

Hasta H14 el bucket `payment-receipts` era público porque el panel leía los
comprobantes por URL pública (riesgo aceptado temporalmente, D17 de
`docs/09`). Desde la migración `20261011040000` es **privado**: la URL
pública responde 4xx, el admin abre cada comprobante con una URL firmada de
vida corta (`ReceiptLink.tsx` → `signedReceiptUrl`) y la subida del público
sigue restringida al patrón exacto de ruta. `verify:schema` §8b lo
comprueba.

## Entornos

Hoy existe un solo proyecto (producción). Regla a adoptar: **nunca probar
contra producción**. Opciones, de menor a mayor costo: Supabase local con la
CLI (`supabase start`, requiere Docker), un segundo proyecto gratuito de
pruebas, o Supabase Branching.
