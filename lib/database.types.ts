
export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[]

export type Database = {
  
  "public": {
          Tables: {
            "accounting_periods": {
                  Row: {
                    "closed_at": string | null,"closed_by": string | null,"legal_entity_id": string,"period": string,"reopen_reason": string | null,"reopened_at": string | null,"reopened_by": string | null,"status": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "closed_at"?: string | null,"closed_by"?: string | null,"legal_entity_id": string,"period": string,"reopen_reason"?: string | null,"reopened_at"?: string | null,"reopened_by"?: string | null,"status"?: string,"tenant_id"?: string
                  }
                  Update: {
                    "closed_at"?: string | null,"closed_by"?: string | null,"legal_entity_id"?: string,"period"?: string,"reopen_reason"?: string | null,"reopened_at"?: string | null,"reopened_by"?: string | null,"status"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "accounting_periods_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: false
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "accounting_periods_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"accounting_settings": {
                  Row: {
                    "chart_validated_at": string | null,"inventory_method": string,"last_sync_result": Json | null,"last_synced_at": string | null,"start_date": string | null,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "chart_validated_at"?: string | null,"inventory_method"?: string,"last_sync_result"?: Json | null,"last_synced_at"?: string | null,"start_date"?: string | null,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "chart_validated_at"?: string | null,"inventory_method"?: string,"last_sync_result"?: Json | null,"last_synced_at"?: string | null,"start_date"?: string | null,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "accounting_settings_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: true
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"ai_run_io": {
                  Row: {
                    "created_at": string,"expires_at": string,"payload_json": NonNullable<Json>,"response_json": Json | null,"run_id": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"expires_at": string,"payload_json": NonNullable<Json>,"response_json"?: Json | null,"run_id": string,"tenant_id"?: string
                  }
                  Update: {
                    "created_at"?: string,"expires_at"?: string,"payload_json"?: NonNullable<Json>,"response_json"?: Json | null,"run_id"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "ai_run_io_run_id_fkey"
      columns: ["run_id"]
isOneToOne: true
      referencedRelation: "ai_runs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ai_run_io_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"ai_runs": {
                  Row: {
                    "cost_usd": number,"created_at": string,"duration_ms": number | null,"followup_usd": number,"id": string,"input_tokens": number,"model": string | null,"note": string | null,"output_tokens": number,"provider": string,"reserved_by": string | null,"status": string,"step": string,"tenant_id": string,"week_start": string
                  }
                  ComputedFields: never
                  Insert: {
                    "cost_usd"?: number,"created_at"?: string,"duration_ms"?: number | null,"followup_usd"?: number,"id"?: string,"input_tokens"?: number,"model"?: string | null,"note"?: string | null,"output_tokens"?: number,"provider"?: string,"reserved_by"?: string | null,"status"?: string,"step": string,"tenant_id"?: string,"week_start": string
                  }
                  Update: {
                    "cost_usd"?: number,"created_at"?: string,"duration_ms"?: number | null,"followup_usd"?: number,"id"?: string,"input_tokens"?: number,"model"?: string | null,"note"?: string | null,"output_tokens"?: number,"provider"?: string,"reserved_by"?: string | null,"status"?: string,"step"?: string,"tenant_id"?: string,"week_start"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "ai_runs_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"app_settings": {
                  Row: {
                    "key": string,"updated_at": string,"value": NonNullable<Json>
                  }
                  ComputedFields: never
                  Insert: {
                    "key": string,"updated_at"?: string,"value"?: NonNullable<Json>
                  }
                  Update: {
                    "key"?: string,"updated_at"?: string,"value"?: NonNullable<Json>
                  }
                  Relationships: [
                    
                  ]
                },"asset_categories": {
                  Row: {
                    "active": boolean,"created_at": string,"default_life_months": number | null,"fiscal_class": string,"id": string,"name": string,"system": boolean,"tenant_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"created_at"?: string,"default_life_months"?: number | null,"fiscal_class": string,"id"?: string,"name": string,"system"?: boolean,"tenant_id"?: string,"updated_at"?: string
                  }
                  Update: {
                    "active"?: boolean,"created_at"?: string,"default_life_months"?: number | null,"fiscal_class"?: string,"id"?: string,"name"?: string,"system"?: boolean,"tenant_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "asset_categories_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"asset_count_items": {
                  Row: {
                    "asset_id": string,"condition": string,"count_id": string,"note": string | null,"seen_at": string,"seen_by": string | null,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "asset_id": string,"condition"?: string,"count_id": string,"note"?: string | null,"seen_at"?: string,"seen_by"?: string | null,"tenant_id"?: string
                  }
                  Update: {
                    "asset_id"?: string,"condition"?: string,"count_id"?: string,"note"?: string | null,"seen_at"?: string,"seen_by"?: string | null,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "asset_count_items_asset_id_fkey"
      columns: ["asset_id"]
isOneToOne: false
      referencedRelation: "fixed_assets"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_count_items_count_id_fkey"
      columns: ["count_id"]
isOneToOne: false
      referencedRelation: "asset_counts"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_count_items_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"asset_counts": {
                  Row: {
                    "branch_id": string | null,"closed_at": string | null,"closed_by": string | null,"fiscal_year": number,"found": number | null,"id": string,"missing": number | null,"note": string | null,"started_at": string,"started_by": string | null,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "branch_id"?: string | null,"closed_at"?: string | null,"closed_by"?: string | null,"fiscal_year": number,"found"?: number | null,"id"?: string,"missing"?: number | null,"note"?: string | null,"started_at"?: string,"started_by"?: string | null,"tenant_id"?: string
                  }
                  Update: {
                    "branch_id"?: string | null,"closed_at"?: string | null,"closed_by"?: string | null,"fiscal_year"?: number,"found"?: number | null,"id"?: string,"missing"?: number | null,"note"?: string | null,"started_at"?: string,"started_by"?: string | null,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "asset_counts_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_counts_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"asset_depreciation_lines": {
                  Row: {
                    "asset_id": string,"book_accumulated": number,"book_amount": number,"branch_id": string,"deductible_accumulated": number,"deductible_amount": number,"id": string,"month_index": number,"period_id": string,"permanent_difference": number,"schedule_period": string,"temporary_difference": number,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "asset_id": string,"book_accumulated": number,"book_amount": number,"branch_id": string,"deductible_accumulated": number,"deductible_amount": number,"id"?: string,"month_index": number,"period_id": string,"permanent_difference"?: number,"schedule_period": string,"temporary_difference"?: number,"tenant_id"?: string
                  }
                  Update: {
                    "asset_id"?: string,"book_accumulated"?: number,"book_amount"?: number,"branch_id"?: string,"deductible_accumulated"?: number,"deductible_amount"?: number,"id"?: string,"month_index"?: number,"period_id"?: string,"permanent_difference"?: number,"schedule_period"?: string,"temporary_difference"?: number,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "asset_depreciation_lines_asset_id_fkey"
      columns: ["asset_id"]
isOneToOne: false
      referencedRelation: "fixed_assets"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_depreciation_lines_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_depreciation_lines_period_id_fkey"
      columns: ["period_id"]
isOneToOne: false
      referencedRelation: "depreciation_periods"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_depreciation_lines_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"asset_disposals": {
                  Row: {
                    "asset_id": string,"book_accumulated": number,"book_gain_loss": number,"book_value": number,"branch_id": string,"cost": number,"counterpart_account_id": string | null,"created_at": string,"created_by": string | null,"deductible_accumulated": number,"disposed_on": string,"fiscal_gain_loss": number,"fiscal_value": number,"invoice_number": string | null,"kind": string,"legal_entity_id": string,"notes": string | null,"police_report": string | null,"sale_price": number,"temporary_reversed": number,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "asset_id": string,"book_accumulated": number,"book_gain_loss": number,"book_value": number,"branch_id": string,"cost": number,"counterpart_account_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"deductible_accumulated": number,"disposed_on": string,"fiscal_gain_loss": number,"fiscal_value": number,"invoice_number"?: string | null,"kind": string,"legal_entity_id": string,"notes"?: string | null,"police_report"?: string | null,"sale_price"?: number,"temporary_reversed"?: number,"tenant_id"?: string
                  }
                  Update: {
                    "asset_id"?: string,"book_accumulated"?: number,"book_gain_loss"?: number,"book_value"?: number,"branch_id"?: string,"cost"?: number,"counterpart_account_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"deductible_accumulated"?: number,"disposed_on"?: string,"fiscal_gain_loss"?: number,"fiscal_value"?: number,"invoice_number"?: string | null,"kind"?: string,"legal_entity_id"?: string,"notes"?: string | null,"police_report"?: string | null,"sale_price"?: number,"temporary_reversed"?: number,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "asset_disposals_asset_id_fkey"
      columns: ["asset_id"]
isOneToOne: true
      referencedRelation: "fixed_assets"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_disposals_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_disposals_counterpart_account_id_fkey"
      columns: ["counterpart_account_id"]
isOneToOne: false
      referencedRelation: "ledger_accounts"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_disposals_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: false
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_disposals_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"asset_documents": {
                  Row: {
                    "asset_id": string,"deleted_at": string | null,"doc_type": string,"file_name": string,"file_path": string,"file_removed_at": string | null,"id": string,"mime": string,"released_at": string | null,"released_by": string | null,"sha256": string | null,"size_bytes": number | null,"status": string,"status_note": string | null,"tenant_id": string,"uploaded_at": string,"uploaded_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "asset_id": string,"deleted_at"?: string | null,"doc_type": string,"file_name": string,"file_path": string,"file_removed_at"?: string | null,"id"?: string,"mime": string,"released_at"?: string | null,"released_by"?: string | null,"sha256"?: string | null,"size_bytes"?: number | null,"status"?: string,"status_note"?: string | null,"tenant_id"?: string,"uploaded_at"?: string,"uploaded_by"?: string | null
                  }
                  Update: {
                    "asset_id"?: string,"deleted_at"?: string | null,"doc_type"?: string,"file_name"?: string,"file_path"?: string,"file_removed_at"?: string | null,"id"?: string,"mime"?: string,"released_at"?: string | null,"released_by"?: string | null,"sha256"?: string | null,"size_bytes"?: number | null,"status"?: string,"status_note"?: string | null,"tenant_id"?: string,"uploaded_at"?: string,"uploaded_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "asset_documents_asset_id_fkey"
      columns: ["asset_id"]
isOneToOne: false
      referencedRelation: "fixed_assets"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_documents_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"asset_events": {
                  Row: {
                    "actor": string | null,"asset_id": string,"at": string,"details": NonNullable<Json>,"event": string,"id": number,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "actor"?: string | null,"asset_id": string,"at"?: string,"details"?: NonNullable<Json>,"event": string,"id"?: never,"tenant_id"?: string
                  }
                  Update: {
                    "actor"?: string | null,"asset_id"?: string,"at"?: string,"details"?: NonNullable<Json>,"event"?: string,"id"?: never,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "asset_events_asset_id_fkey"
      columns: ["asset_id"]
isOneToOne: false
      referencedRelation: "fixed_assets"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_events_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"asset_settings": {
                  Row: {
                    "capitalization_threshold": number | null,"deferred_tax_rate": number,"start_period": string | null,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "capitalization_threshold"?: number | null,"deferred_tax_rate"?: number,"start_period"?: string | null,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "capitalization_threshold"?: number | null,"deferred_tax_rate"?: number,"start_period"?: string | null,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "asset_settings_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: true
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"asset_year_closes": {
                  Row: {
                    "assets": number,"closed_at": string,"closed_by": string | null,"fiscal_year": number,"id": string,"legal_entity_id": string,"rate": number,"tax_generated": number,"tax_reversed": number,"temporary_generated": number,"temporary_reversed": number,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "assets"?: number,"closed_at"?: string,"closed_by"?: string | null,"fiscal_year": number,"id"?: string,"legal_entity_id": string,"rate": number,"tax_generated"?: number,"tax_reversed"?: number,"temporary_generated"?: number,"temporary_reversed"?: number,"tenant_id"?: string
                  }
                  Update: {
                    "assets"?: number,"closed_at"?: string,"closed_by"?: string | null,"fiscal_year"?: number,"id"?: string,"legal_entity_id"?: string,"rate"?: number,"tax_generated"?: number,"tax_reversed"?: number,"temporary_generated"?: number,"temporary_reversed"?: number,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "asset_year_closes_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: false
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_year_closes_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"audit_log": {
                  Row: {
                    "action": string,"actor": string | null,"created_at": string,"detail": NonNullable<Json>,"id": number,"target_id": string | null,"target_type": string | null,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "action": string,"actor"?: string | null,"created_at"?: string,"detail"?: NonNullable<Json>,"id"?: never,"target_id"?: string | null,"target_type"?: string | null,"tenant_id"?: string
                  }
                  Update: {
                    "action"?: string,"actor"?: string | null,"created_at"?: string,"detail"?: NonNullable<Json>,"id"?: never,"target_id"?: string | null,"target_type"?: string | null,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "audit_log_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"authority_requests": {
                  Row: {
                    "approved_at": string | null,"approved_by": string | null,"authority": string,"created_at": string,"created_by": string | null,"decision_note": string | null,"due_on": string | null,"file_mime": string | null,"file_name": string | null,"file_note": string | null,"file_path": string | null,"file_removed_at": string | null,"file_sha256": string | null,"file_size": number | null,"file_status": string,"id": string,"last_export_found": number | null,"last_export_orders": number | null,"last_export_sha256": string | null,"last_exported_at": string | null,"legal_basis": string,"notes": string | null,"period_from": string | null,"period_to": string | null,"reference": string,"requested_on": string,"scope": string,"status": string,"subjects": NonNullable<Json>,"tenant_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "approved_at"?: string | null,"approved_by"?: string | null,"authority": string,"created_at"?: string,"created_by"?: string | null,"decision_note"?: string | null,"due_on"?: string | null,"file_mime"?: string | null,"file_name"?: string | null,"file_note"?: string | null,"file_path"?: string | null,"file_removed_at"?: string | null,"file_sha256"?: string | null,"file_size"?: number | null,"file_status"?: string,"id"?: string,"last_export_found"?: number | null,"last_export_orders"?: number | null,"last_export_sha256"?: string | null,"last_exported_at"?: string | null,"legal_basis": string,"notes"?: string | null,"period_from"?: string | null,"period_to"?: string | null,"reference": string,"requested_on": string,"scope": string,"status"?: string,"subjects"?: NonNullable<Json>,"tenant_id"?: string,"updated_at"?: string
                  }
                  Update: {
                    "approved_at"?: string | null,"approved_by"?: string | null,"authority"?: string,"created_at"?: string,"created_by"?: string | null,"decision_note"?: string | null,"due_on"?: string | null,"file_mime"?: string | null,"file_name"?: string | null,"file_note"?: string | null,"file_path"?: string | null,"file_removed_at"?: string | null,"file_sha256"?: string | null,"file_size"?: number | null,"file_status"?: string,"id"?: string,"last_export_found"?: number | null,"last_export_orders"?: number | null,"last_export_sha256"?: string | null,"last_exported_at"?: string | null,"legal_basis"?: string,"notes"?: string | null,"period_from"?: string | null,"period_to"?: string | null,"reference"?: string,"requested_on"?: string,"scope"?: string,"status"?: string,"subjects"?: NonNullable<Json>,"tenant_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "authority_requests_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"automation_notices": {
                  Row: {
                    "created_at": string,"id": number,"jobname": string,"message": string,"ref_id": string | null,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: never,"jobname": string,"message": string,"ref_id"?: string | null,"tenant_id"?: string
                  }
                  Update: {
                    "created_at"?: string,"id"?: never,"jobname"?: string,"message"?: string,"ref_id"?: string | null,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "automation_notices_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"branch_assignment_changes": {
                  Row: {
                    "branch_id": string,"changed_on": string,"id": string,"labor_region": string,"legal_entity_id": string,"recorded_by": string | null,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "branch_id": string,"changed_on": string,"id"?: string,"labor_region": string,"legal_entity_id": string,"recorded_by"?: string | null,"tenant_id"?: string
                  }
                  Update: {
                    "branch_id"?: string,"changed_on"?: string,"id"?: string,"labor_region"?: string,"legal_entity_id"?: string,"recorded_by"?: string | null,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "branch_assignment_changes_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "branch_assignment_changes_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: false
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "branch_assignment_changes_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"branch_permits": {
                  Row: {
                    "branch_id": string,"created_at": string,"expires_on": string | null,"id": string,"kind": string,"label": string | null,"notes": string | null,"number": string | null,"tenant_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "branch_id": string,"created_at"?: string,"expires_on"?: string | null,"id"?: string,"kind": string,"label"?: string | null,"notes"?: string | null,"number"?: string | null,"tenant_id"?: string,"updated_at"?: string
                  }
                  Update: {
                    "branch_id"?: string,"created_at"?: string,"expires_on"?: string | null,"id"?: string,"kind"?: string,"label"?: string | null,"notes"?: string | null,"number"?: string | null,"tenant_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "branch_permits_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "branch_permits_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"branches": {
                  Row: {
                    "address": string | null,"city": string | null,"created_at": string,"holiday_canton": string | null,"id": string,"is_default": boolean,"labor_region": string,"lat": number | null,"legal_entity_id": string,"lng": number | null,"name": string,"org_unit_id": string | null,"status": string,"table_count": number,"tenant_id": string,"timezone": string,"updated_at": string,"web_orders": boolean
                  }
                  ComputedFields: never
                  Insert: {
                    "address"?: string | null,"city"?: string | null,"created_at"?: string,"holiday_canton"?: string | null,"id"?: string,"is_default"?: boolean,"labor_region"?: string,"lat"?: number | null,"legal_entity_id": string,"lng"?: number | null,"name": string,"org_unit_id"?: string | null,"status"?: string,"table_count"?: number,"tenant_id"?: string,"timezone"?: string,"updated_at"?: string,"web_orders"?: boolean
                  }
                  Update: {
                    "address"?: string | null,"city"?: string | null,"created_at"?: string,"holiday_canton"?: string | null,"id"?: string,"is_default"?: boolean,"labor_region"?: string,"lat"?: number | null,"legal_entity_id"?: string,"lng"?: number | null,"name"?: string,"org_unit_id"?: string | null,"status"?: string,"table_count"?: number,"tenant_id"?: string,"timezone"?: string,"updated_at"?: string,"web_orders"?: boolean
                  }
                  Relationships: [
                    {
      foreignKeyName: "branches_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: false
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "branches_org_unit_id_fkey"
      columns: ["org_unit_id"]
isOneToOne: false
      referencedRelation: "org_units"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "branches_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"business_hours": {
                  Row: {
                    "closed": boolean,"closes_at": string | null,"id": string,"opens_at": string | null,"tenant_id": string,"weekday": number
                  }
                  ComputedFields: never
                  Insert: {
                    "closed"?: boolean,"closes_at"?: string | null,"id"?: string,"opens_at"?: string | null,"tenant_id"?: string,"weekday": number
                  }
                  Update: {
                    "closed"?: boolean,"closes_at"?: string | null,"id"?: string,"opens_at"?: string | null,"tenant_id"?: string,"weekday"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "business_hours_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"business_hours_exceptions": {
                  Row: {
                    "closed": boolean,"closes_at": string | null,"day": string,"id": string,"note": string | null,"opens_at": string | null,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "closed"?: boolean,"closes_at"?: string | null,"day": string,"id"?: string,"note"?: string | null,"opens_at"?: string | null,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "closed"?: boolean,"closes_at"?: string | null,"day"?: string,"id"?: string,"note"?: string | null,"opens_at"?: string | null,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "business_hours_exceptions_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"business_profile": {
                  Row: {
                    "address_line1": string,"city": string,"country": string,"country_code": string,"facebook_url": string | null,"founded_year": number | null,"hours_confirmed": boolean,"instagram_url": string | null,"lat": number | null,"legal_name": string | null,"lng": number | null,"neighborhood": string | null,"phones": (string)[],"privacy_email": string | null,"region": string | null,"ruc": string | null,"tenant_id": string,"trade_name": string,"updated_at": string,"whatsapp": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "address_line1": string,"city": string,"country": string,"country_code": string,"facebook_url"?: string | null,"founded_year"?: number | null,"hours_confirmed"?: boolean,"instagram_url"?: string | null,"lat"?: number | null,"legal_name"?: string | null,"lng"?: number | null,"neighborhood"?: string | null,"phones": (string)[],"privacy_email"?: string | null,"region"?: string | null,"ruc"?: string | null,"tenant_id"?: string,"trade_name": string,"updated_at"?: string,"whatsapp"?: string | null
                  }
                  Update: {
                    "address_line1"?: string,"city"?: string,"country"?: string,"country_code"?: string,"facebook_url"?: string | null,"founded_year"?: number | null,"hours_confirmed"?: boolean,"instagram_url"?: string | null,"lat"?: number | null,"legal_name"?: string | null,"lng"?: number | null,"neighborhood"?: string | null,"phones"?: (string)[],"privacy_email"?: string | null,"region"?: string | null,"ruc"?: string | null,"tenant_id"?: string,"trade_name"?: string,"updated_at"?: string,"whatsapp"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "business_profile_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: true
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"cash_alerts": {
                  Row: {
                    "amount": number,"created_at": string,"events": number,"first_at": string | null,"id": string,"kind": string,"last_at": string | null,"person_id": string,"review_note": string | null,"reviewed_at": string | null,"reviewed_by": string | null,"tenant_id": string,"threshold": number,"window_days": number
                  }
                  ComputedFields: never
                  Insert: {
                    "amount"?: number,"created_at"?: string,"events": number,"first_at"?: string | null,"id"?: string,"kind": string,"last_at"?: string | null,"person_id": string,"review_note"?: string | null,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"tenant_id"?: string,"threshold": number,"window_days": number
                  }
                  Update: {
                    "amount"?: number,"created_at"?: string,"events"?: number,"first_at"?: string | null,"id"?: string,"kind"?: string,"last_at"?: string | null,"person_id"?: string,"review_note"?: string | null,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"tenant_id"?: string,"threshold"?: number,"window_days"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "cash_alerts_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"cash_counts": {
                  Row: {
                    "attempt": number,"counted": number,"counted_by": string,"created_at": string,"id": string,"session_id": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "attempt": number,"counted": number,"counted_by": string,"created_at"?: string,"id"?: string,"session_id": string,"tenant_id"?: string
                  }
                  Update: {
                    "attempt"?: number,"counted"?: number,"counted_by"?: string,"created_at"?: string,"id"?: string,"session_id"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "cash_counts_session_id_fkey"
      columns: ["session_id"]
isOneToOne: false
      referencedRelation: "cash_sessions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "cash_counts_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"cash_movements": {
                  Row: {
                    "amount": number,"approved_at": string | null,"approved_by": string | null,"created_at": string,"created_by": string,"id": string,"kind": string,"needs_approval": boolean,"reason": string,"rejected_at": string | null,"session_id": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount": number,"approved_at"?: string | null,"approved_by"?: string | null,"created_at"?: string,"created_by": string,"id"?: string,"kind": string,"needs_approval"?: boolean,"reason": string,"rejected_at"?: string | null,"session_id": string,"tenant_id"?: string
                  }
                  Update: {
                    "amount"?: number,"approved_at"?: string | null,"approved_by"?: string | null,"created_at"?: string,"created_by"?: string,"id"?: string,"kind"?: string,"needs_approval"?: boolean,"reason"?: string,"rejected_at"?: string | null,"session_id"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "cash_movements_session_id_fkey"
      columns: ["session_id"]
isOneToOne: false
      referencedRelation: "cash_sessions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "cash_movements_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"cash_registers": {
                  Row: {
                    "active": boolean,"branch_id": string,"created_at": string,"id": string,"kind": string,"name": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"branch_id": string,"created_at"?: string,"id"?: string,"kind"?: string,"name": string,"tenant_id"?: string
                  }
                  Update: {
                    "active"?: boolean,"branch_id"?: string,"created_at"?: string,"id"?: string,"kind"?: string,"name"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "cash_registers_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "cash_registers_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"cash_sessions": {
                  Row: {
                    "branch_id": string,"cash_register_id": string,"closed_at": string | null,"closed_by": string | null,"counted_cash": number | null,"difference": number | null,"expected_cash": number | null,"float_gap": number | null,"forced": boolean,"id": string,"needs_review": boolean,"opened_at": string,"opened_by": string,"opening_float": number,"review_note": string | null,"reviewed_at": string | null,"reviewed_by": string | null,"status": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "branch_id": string,"cash_register_id": string,"closed_at"?: string | null,"closed_by"?: string | null,"counted_cash"?: number | null,"difference"?: number | null,"expected_cash"?: number | null,"float_gap"?: number | null,"forced"?: boolean,"id"?: string,"needs_review"?: boolean,"opened_at"?: string,"opened_by": string,"opening_float": number,"review_note"?: string | null,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"status"?: string,"tenant_id"?: string
                  }
                  Update: {
                    "branch_id"?: string,"cash_register_id"?: string,"closed_at"?: string | null,"closed_by"?: string | null,"counted_cash"?: number | null,"difference"?: number | null,"expected_cash"?: number | null,"float_gap"?: number | null,"forced"?: boolean,"id"?: string,"needs_review"?: boolean,"opened_at"?: string,"opened_by"?: string,"opening_float"?: number,"review_note"?: string | null,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"status"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "cash_sessions_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "cash_sessions_cash_register_id_fkey"
      columns: ["cash_register_id"]
isOneToOne: false
      referencedRelation: "cash_registers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "cash_sessions_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"competitor_posts": {
                  Row: {
                    "caption_public": string | null,"comments": number,"competitor_id": string,"created_at": string,"created_by": string | null,"hook_type": string | null,"id": string,"likes": number,"post_type": string,"published_at": string,"saves": number | null,"shares": number | null,"tenant_id": string,"tone": string | null,"topic": string | null,"url": string,"views": number | null
                  }
                  ComputedFields: never
                  Insert: {
                    "caption_public"?: string | null,"comments"?: number,"competitor_id": string,"created_at"?: string,"created_by"?: string | null,"hook_type"?: string | null,"id"?: string,"likes"?: number,"post_type": string,"published_at": string,"saves"?: number | null,"shares"?: number | null,"tenant_id"?: string,"tone"?: string | null,"topic"?: string | null,"url": string,"views"?: number | null
                  }
                  Update: {
                    "caption_public"?: string | null,"comments"?: number,"competitor_id"?: string,"created_at"?: string,"created_by"?: string | null,"hook_type"?: string | null,"id"?: string,"likes"?: number,"post_type"?: string,"published_at"?: string,"saves"?: number | null,"shares"?: number | null,"tenant_id"?: string,"tone"?: string | null,"topic"?: string | null,"url"?: string,"views"?: number | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "competitor_posts_competitor_id_fkey"
      columns: ["competitor_id"]
isOneToOne: false
      referencedRelation: "competitors"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "competitor_posts_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"competitor_profiles": {
                  Row: {
                    "competitor_id": string,"cuisine": string | null,"delivery_apps": NonNullable<Json>,"notes": string | null,"observed_on": string,"positioning": string | null,"price_range": string | null,"rating": number | null,"rating_count": number | null,"rating_source": string | null,"sector": string | null,"signature_dishes": NonNullable<Json>,"tenant_id": string,"typical_price_usd": number | null,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "competitor_id": string,"cuisine"?: string | null,"delivery_apps"?: NonNullable<Json>,"notes"?: string | null,"observed_on"?: string,"positioning"?: string | null,"price_range"?: string | null,"rating"?: number | null,"rating_count"?: number | null,"rating_source"?: string | null,"sector"?: string | null,"signature_dishes"?: NonNullable<Json>,"tenant_id"?: string,"typical_price_usd"?: number | null,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "competitor_id"?: string,"cuisine"?: string | null,"delivery_apps"?: NonNullable<Json>,"notes"?: string | null,"observed_on"?: string,"positioning"?: string | null,"price_range"?: string | null,"rating"?: number | null,"rating_count"?: number | null,"rating_source"?: string | null,"sector"?: string | null,"signature_dishes"?: NonNullable<Json>,"tenant_id"?: string,"typical_price_usd"?: number | null,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "competitor_profiles_competitor_id_fkey"
      columns: ["competitor_id"]
isOneToOne: true
      referencedRelation: "competitors"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "competitor_profiles_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"competitors": {
                  Row: {
                    "active": boolean,"archived_at": string | null,"created_at": string,"handle": string,"id": string,"is_own": boolean,"name": string,"platform": string,"source": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"archived_at"?: string | null,"created_at"?: string,"handle": string,"id"?: string,"is_own"?: boolean,"name": string,"platform": string,"source"?: string,"tenant_id"?: string
                  }
                  Update: {
                    "active"?: boolean,"archived_at"?: string | null,"created_at"?: string,"handle"?: string,"id"?: string,"is_own"?: boolean,"name"?: string,"platform"?: string,"source"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "competitors_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"compliance_filing_payloads": {
                  Row: {
                    "content": string | null,"content_sha256": string | null,"dataset": NonNullable<Json>,"filing_id": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "content"?: string | null,"content_sha256"?: string | null,"dataset"?: NonNullable<Json>,"filing_id": string,"tenant_id"?: string
                  }
                  Update: {
                    "content"?: string | null,"content_sha256"?: string | null,"dataset"?: NonNullable<Json>,"filing_id"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "compliance_filing_payloads_filing_id_fkey"
      columns: ["filing_id"]
isOneToOne: true
      referencedRelation: "compliance_filings"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "compliance_filing_payloads_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"compliance_filings": {
                  Row: {
                    "approved_at": string | null,"approved_by": string | null,"blockers": NonNullable<Json>,"calculated_at": string | null,"calculated_by": string | null,"closed_at": string | null,"closed_by": string | null,"correction_reason": string | null,"created_at": string,"declared": NonNullable<Json>,"differences": NonNullable<Json>,"filed_at": string | null,"filed_by": string | null,"filed_note": string | null,"filed_on": string | null,"filed_reference": string | null,"id": string,"inputs_fingerprint": string | null,"kind": string,"legal_entity_id": string,"obligation_id": string | null,"period_end": string,"period_start": string,"receipt_id": string | null,"region": string | null,"reviewed_at": string | null,"reviewed_by": string | null,"status": string,"supersedes_id": string | null,"tenant_id": string,"totals": NonNullable<Json>,"version": number,"warnings": NonNullable<Json>
                  }
                  ComputedFields: never
                  Insert: {
                    "approved_at"?: string | null,"approved_by"?: string | null,"blockers"?: NonNullable<Json>,"calculated_at"?: string | null,"calculated_by"?: string | null,"closed_at"?: string | null,"closed_by"?: string | null,"correction_reason"?: string | null,"created_at"?: string,"declared"?: NonNullable<Json>,"differences"?: NonNullable<Json>,"filed_at"?: string | null,"filed_by"?: string | null,"filed_note"?: string | null,"filed_on"?: string | null,"filed_reference"?: string | null,"id"?: string,"inputs_fingerprint"?: string | null,"kind": string,"legal_entity_id": string,"obligation_id"?: string | null,"period_end": string,"period_start": string,"receipt_id"?: string | null,"region"?: string | null,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"status"?: string,"supersedes_id"?: string | null,"tenant_id"?: string,"totals"?: NonNullable<Json>,"version"?: number,"warnings"?: NonNullable<Json>
                  }
                  Update: {
                    "approved_at"?: string | null,"approved_by"?: string | null,"blockers"?: NonNullable<Json>,"calculated_at"?: string | null,"calculated_by"?: string | null,"closed_at"?: string | null,"closed_by"?: string | null,"correction_reason"?: string | null,"created_at"?: string,"declared"?: NonNullable<Json>,"differences"?: NonNullable<Json>,"filed_at"?: string | null,"filed_by"?: string | null,"filed_note"?: string | null,"filed_on"?: string | null,"filed_reference"?: string | null,"id"?: string,"inputs_fingerprint"?: string | null,"kind"?: string,"legal_entity_id"?: string,"obligation_id"?: string | null,"period_end"?: string,"period_start"?: string,"receipt_id"?: string | null,"region"?: string | null,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"status"?: string,"supersedes_id"?: string | null,"tenant_id"?: string,"totals"?: NonNullable<Json>,"version"?: number,"warnings"?: NonNullable<Json>
                  }
                  Relationships: [
                    {
      foreignKeyName: "compliance_filings_kind_fkey"
      columns: ["kind"]
isOneToOne: false
      referencedRelation: "compliance_kinds"
      referencedColumns: ["code"]
    },{
      foreignKeyName: "compliance_filings_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: false
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "compliance_filings_obligation_id_fkey"
      columns: ["obligation_id"]
isOneToOne: false
      referencedRelation: "compliance_obligations"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "compliance_filings_receipt_fkey"
      columns: ["receipt_id"]
isOneToOne: false
      referencedRelation: "compliance_receipts"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "compliance_filings_supersedes_id_fkey"
      columns: ["supersedes_id"]
isOneToOne: false
      referencedRelation: "compliance_filings"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "compliance_filings_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"compliance_kinds": {
                  Row: {
                    "authority": string,"code": string,"has_file": boolean,"has_filing": boolean,"legal_basis": string,"receipt": string,"recurrence": string,"sort_order": number
                  }
                  ComputedFields: never
                  Insert: {
                    "authority": string,"code": string,"has_file"?: boolean,"has_filing"?: boolean,"legal_basis": string,"receipt": string,"recurrence": string,"sort_order"?: number
                  }
                  Update: {
                    "authority"?: string,"code"?: string,"has_file"?: boolean,"has_filing"?: boolean,"legal_basis"?: string,"receipt"?: string,"recurrence"?: string,"sort_order"?: number
                  }
                  Relationships: [
                    
                  ]
                },"compliance_obligations": {
                  Row: {
                    "auto_retired": boolean,"created_at": string,"done_on": string | null,"due_on": string,"employee_id": string | null,"event": NonNullable<Json>,"id": string,"kind": string,"legal_entity_id": string,"nominal_due_on": string,"note": string | null,"opens_on": string | null,"period_end": string,"period_start": string,"receipt_id": string | null,"reference": string | null,"region": string | null,"rule": NonNullable<Json>,"status": string,"status_at": string | null,"status_by": string | null,"tenant_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "auto_retired"?: boolean,"created_at"?: string,"done_on"?: string | null,"due_on": string,"employee_id"?: string | null,"event"?: NonNullable<Json>,"id"?: string,"kind": string,"legal_entity_id": string,"nominal_due_on": string,"note"?: string | null,"opens_on"?: string | null,"period_end": string,"period_start": string,"receipt_id"?: string | null,"reference"?: string | null,"region"?: string | null,"rule"?: NonNullable<Json>,"status"?: string,"status_at"?: string | null,"status_by"?: string | null,"tenant_id"?: string,"updated_at"?: string
                  }
                  Update: {
                    "auto_retired"?: boolean,"created_at"?: string,"done_on"?: string | null,"due_on"?: string,"employee_id"?: string | null,"event"?: NonNullable<Json>,"id"?: string,"kind"?: string,"legal_entity_id"?: string,"nominal_due_on"?: string,"note"?: string | null,"opens_on"?: string | null,"period_end"?: string,"period_start"?: string,"receipt_id"?: string | null,"reference"?: string | null,"region"?: string | null,"rule"?: NonNullable<Json>,"status"?: string,"status_at"?: string | null,"status_by"?: string | null,"tenant_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "compliance_obligations_employee_id_fkey"
      columns: ["employee_id"]
isOneToOne: false
      referencedRelation: "employees"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "compliance_obligations_kind_fkey"
      columns: ["kind"]
isOneToOne: false
      referencedRelation: "compliance_kinds"
      referencedColumns: ["code"]
    },{
      foreignKeyName: "compliance_obligations_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: false
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "compliance_obligations_receipt_fkey"
      columns: ["receipt_id"]
isOneToOne: false
      referencedRelation: "compliance_receipts"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "compliance_obligations_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"compliance_receipts": {
                  Row: {
                    "deleted_at": string | null,"file_name": string,"file_path": string,"file_removed_at": string | null,"filing_id": string | null,"id": string,"mime": string,"obligation_id": string | null,"released_at": string | null,"released_by": string | null,"sha256": string | null,"size_bytes": number | null,"status": string,"status_note": string | null,"tenant_id": string,"uploaded_at": string,"uploaded_by": string | null,"used_at": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "deleted_at"?: string | null,"file_name": string,"file_path": string,"file_removed_at"?: string | null,"filing_id"?: string | null,"id"?: string,"mime": string,"obligation_id"?: string | null,"released_at"?: string | null,"released_by"?: string | null,"sha256"?: string | null,"size_bytes"?: number | null,"status"?: string,"status_note"?: string | null,"tenant_id"?: string,"uploaded_at"?: string,"uploaded_by"?: string | null,"used_at"?: string | null
                  }
                  Update: {
                    "deleted_at"?: string | null,"file_name"?: string,"file_path"?: string,"file_removed_at"?: string | null,"filing_id"?: string | null,"id"?: string,"mime"?: string,"obligation_id"?: string | null,"released_at"?: string | null,"released_by"?: string | null,"sha256"?: string | null,"size_bytes"?: number | null,"status"?: string,"status_note"?: string | null,"tenant_id"?: string,"uploaded_at"?: string,"uploaded_by"?: string | null,"used_at"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "compliance_receipts_filing_id_fkey"
      columns: ["filing_id"]
isOneToOne: false
      referencedRelation: "compliance_filings"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "compliance_receipts_obligation_id_fkey"
      columns: ["obligation_id"]
isOneToOne: false
      referencedRelation: "compliance_obligations"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "compliance_receipts_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"compliance_reminders_sent": {
                  Row: {
                    "obligation_id": string,"sent_at": string,"threshold": number
                  }
                  ComputedFields: never
                  Insert: {
                    "obligation_id": string,"sent_at"?: string,"threshold": number
                  }
                  Update: {
                    "obligation_id"?: string,"sent_at"?: string,"threshold"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "compliance_reminders_sent_obligation_id_fkey"
      columns: ["obligation_id"]
isOneToOne: false
      referencedRelation: "compliance_obligations"
      referencedColumns: ["id"]
    }
                  ]
                },"compliance_settings": {
                  Row: {
                    "email_reminders": boolean,"last_reminder_at": string | null,"last_reminder_note": string | null,"last_reminder_ok": boolean | null,"start_on": string | null,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "email_reminders"?: boolean,"last_reminder_at"?: string | null,"last_reminder_note"?: string | null,"last_reminder_ok"?: boolean | null,"start_on"?: string | null,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "email_reminders"?: boolean,"last_reminder_at"?: string | null,"last_reminder_note"?: string | null,"last_reminder_ok"?: boolean | null,"start_on"?: string | null,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "compliance_settings_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: true
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"compliance_templates": {
                  Row: {
                    "encoding": string,"file_name": string | null,"header_line": string,"kind": string,"tenant_id": string,"uploaded_at": string,"uploaded_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "encoding"?: string,"file_name"?: string | null,"header_line": string,"kind": string,"tenant_id"?: string,"uploaded_at"?: string,"uploaded_by"?: string | null
                  }
                  Update: {
                    "encoding"?: string,"file_name"?: string | null,"header_line"?: string,"kind"?: string,"tenant_id"?: string,"uploaded_at"?: string,"uploaded_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "compliance_templates_kind_fkey"
      columns: ["kind"]
isOneToOne: false
      referencedRelation: "compliance_kinds"
      referencedColumns: ["code"]
    },{
      foreignKeyName: "compliance_templates_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"component_allergens": {
                  Row: {
                    "allergen": Database["public"]['Enums']["allergen"],"component_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "allergen": Database["public"]['Enums']["allergen"],"component_id": string
                  }
                  Update: {
                    "allergen"?: Database["public"]['Enums']["allergen"],"component_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "component_allergens_component_id_fkey"
      columns: ["component_id"]
isOneToOne: false
      referencedRelation: "menu_item_components"
      referencedColumns: ["id"]
    }
                  ]
                },"confidentiality_agreements": {
                  Row: {
                    "accepted_at": string,"id": string,"tenant_id": string,"user_id": string,"version": string
                  }
                  ComputedFields: never
                  Insert: {
                    "accepted_at"?: string,"id"?: string,"tenant_id"?: string,"user_id": string,"version": string
                  }
                  Update: {
                    "accepted_at"?: string,"id"?: string,"tenant_id"?: string,"user_id"?: string,"version"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "confidentiality_agreements_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"credit_note_requests": {
                  Row: {
                    "amount": number | null,"cause": string,"created_at": string,"credit_note_id": string | null,"decided_at": string | null,"decided_by": string | null,"id": string,"invoice_id": string,"lines": Json | null,"note": string | null,"order_id": string | null,"refund_request_id": string | null,"status": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount"?: number | null,"cause": string,"created_at"?: string,"credit_note_id"?: string | null,"decided_at"?: string | null,"decided_by"?: string | null,"id"?: string,"invoice_id": string,"lines"?: Json | null,"note"?: string | null,"order_id"?: string | null,"refund_request_id"?: string | null,"status"?: string,"tenant_id"?: string
                  }
                  Update: {
                    "amount"?: number | null,"cause"?: string,"created_at"?: string,"credit_note_id"?: string | null,"decided_at"?: string | null,"decided_by"?: string | null,"id"?: string,"invoice_id"?: string,"lines"?: Json | null,"note"?: string | null,"order_id"?: string | null,"refund_request_id"?: string | null,"status"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "credit_note_requests_credit_note_id_fkey"
      columns: ["credit_note_id"]
isOneToOne: false
      referencedRelation: "electronic_invoices"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "credit_note_requests_invoice_id_fkey"
      columns: ["invoice_id"]
isOneToOne: false
      referencedRelation: "electronic_invoices"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "credit_note_requests_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "order_history"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "credit_note_requests_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "credit_note_requests_refund_request_id_fkey"
      columns: ["refund_request_id"]
isOneToOne: false
      referencedRelation: "refund_requests"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "credit_note_requests_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"customer_consents": {
                  Row: {
                    "channel": string,"granted_at": string,"id": number,"member_id": string | null,"profile_id": string | null,"purpose": string,"recorded_by": string | null,"tenant_id": string,"text_version": string,"withdrawn_at": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "channel": string,"granted_at"?: string,"id"?: never,"member_id"?: string | null,"profile_id"?: string | null,"purpose": string,"recorded_by"?: string | null,"tenant_id"?: string,"text_version": string,"withdrawn_at"?: string | null
                  }
                  Update: {
                    "channel"?: string,"granted_at"?: string,"id"?: never,"member_id"?: string | null,"profile_id"?: string | null,"purpose"?: string,"recorded_by"?: string | null,"tenant_id"?: string,"text_version"?: string,"withdrawn_at"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "customer_consents_member_id_fkey"
      columns: ["member_id"]
isOneToOne: false
      referencedRelation: "loyalty_members"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "customer_consents_profile_id_fkey"
      columns: ["profile_id"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "customer_consents_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"data_disclosures": {
                  Row: {
                    "channel": string,"delivered_at": string,"delivered_by": string | null,"export_sha256": string,"id": string,"notes": string | null,"orders_count": number,"period_from": string | null,"period_to": string | null,"recipient": string,"request_id": string,"subjects_count": number,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "channel": string,"delivered_at"?: string,"delivered_by"?: string | null,"export_sha256": string,"id"?: string,"notes"?: string | null,"orders_count"?: number,"period_from"?: string | null,"period_to"?: string | null,"recipient": string,"request_id": string,"subjects_count"?: number,"tenant_id"?: string
                  }
                  Update: {
                    "channel"?: string,"delivered_at"?: string,"delivered_by"?: string | null,"export_sha256"?: string,"id"?: string,"notes"?: string | null,"orders_count"?: number,"period_from"?: string | null,"period_to"?: string | null,"recipient"?: string,"request_id"?: string,"subjects_count"?: number,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "data_disclosures_request_id_fkey"
      columns: ["request_id"]
isOneToOne: false
      referencedRelation: "authority_requests"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "data_disclosures_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"deferred_tax_ledger": {
                  Row: {
                    "asset_id": string,"fiscal_year": number,"generated": number,"id": string,"legal_entity_id": string,"rate": number,"reversed": number,"source": string,"tax_generated": number,"tax_reversed": number,"tenant_id": string,"year_close_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "asset_id": string,"fiscal_year": number,"generated"?: number,"id"?: string,"legal_entity_id": string,"rate": number,"reversed"?: number,"source": string,"tax_generated"?: number,"tax_reversed"?: number,"tenant_id"?: string,"year_close_id": string
                  }
                  Update: {
                    "asset_id"?: string,"fiscal_year"?: number,"generated"?: number,"id"?: string,"legal_entity_id"?: string,"rate"?: number,"reversed"?: number,"source"?: string,"tax_generated"?: number,"tax_reversed"?: number,"tenant_id"?: string,"year_close_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "deferred_tax_ledger_asset_id_fkey"
      columns: ["asset_id"]
isOneToOne: false
      referencedRelation: "fixed_assets"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "deferred_tax_ledger_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: false
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "deferred_tax_ledger_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "deferred_tax_ledger_year_close_id_fkey"
      columns: ["year_close_id"]
isOneToOne: false
      referencedRelation: "asset_year_closes"
      referencedColumns: ["id"]
    }
                  ]
                },"deleted_rows": {
                  Row: {
                    "deleted_at": string,"deleted_by": string | null,"id": number,"row_data": NonNullable<Json>,"row_id": string | null,"table_name": string,"tenant_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "deleted_at"?: string,"deleted_by"?: string | null,"id"?: never,"row_data": NonNullable<Json>,"row_id"?: string | null,"table_name": string,"tenant_id"?: string | null
                  }
                  Update: {
                    "deleted_at"?: string,"deleted_by"?: string | null,"id"?: never,"row_data"?: NonNullable<Json>,"row_id"?: string | null,"table_name"?: string,"tenant_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "deleted_rows_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"delivery_drivers": {
                  Row: {
                    "active": boolean,"alias": string,"created_at": string,"created_by": string | null,"deactivated_at": string | null,"id": string,"permission_at": string,"phone": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"alias": string,"created_at"?: string,"created_by"?: string | null,"deactivated_at"?: string | null,"id"?: string,"permission_at"?: string,"phone": string,"tenant_id"?: string
                  }
                  Update: {
                    "active"?: boolean,"alias"?: string,"created_at"?: string,"created_by"?: string | null,"deactivated_at"?: string | null,"id"?: string,"permission_at"?: string,"phone"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "delivery_drivers_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"delivery_zones": {
                  Row: {
                    "active": boolean,"code": string,"created_at": string,"geom": unknown,"id": string,"kind": string,"name": string,"source": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"code": string,"created_at"?: string,"geom": unknown,"id"?: string,"kind": string,"name": string,"source"?: string,"tenant_id"?: string
                  }
                  Update: {
                    "active"?: boolean,"code"?: string,"created_at"?: string,"geom"?: unknown,"id"?: string,"kind"?: string,"name"?: string,"source"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "delivery_zones_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"depreciation_periods": {
                  Row: {
                    "closed_at": string,"closed_by": string | null,"id": string,"legal_entity_id": string,"period": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "closed_at"?: string,"closed_by"?: string | null,"id"?: string,"legal_entity_id": string,"period": string,"tenant_id"?: string
                  }
                  Update: {
                    "closed_at"?: string,"closed_by"?: string | null,"id"?: string,"legal_entity_id"?: string,"period"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "depreciation_periods_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: false
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "depreciation_periods_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"electronic_invoice_attempts": {
                  Row: {
                    "actor": string | null,"at": string,"id": string,"invoice_id": string,"messages": NonNullable<Json>,"origin": string | null,"outcome": string,"service": string
                  }
                  ComputedFields: never
                  Insert: {
                    "actor"?: string | null,"at"?: string,"id"?: string,"invoice_id": string,"messages"?: NonNullable<Json>,"origin"?: string | null,"outcome": string,"service": string
                  }
                  Update: {
                    "actor"?: string | null,"at"?: string,"id"?: string,"invoice_id"?: string,"messages"?: NonNullable<Json>,"origin"?: string | null,"outcome"?: string,"service"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "electronic_invoice_attempts_invoice_id_fkey"
      columns: ["invoice_id"]
isOneToOne: false
      referencedRelation: "electronic_invoices"
      referencedColumns: ["id"]
    }
                  ]
                },"electronic_invoice_lines": {
                  Row: {
                    "description": string,"discount": number,"invoice_id": string,"line_no": number,"main_code": string,"modifies_line_no": number | null,"order_item_id": string | null,"quantity": number,"rate": number,"rate_code": string,"subtotal": number,"tax_base": number,"tax_code": string,"tax_value": number,"unit_price": number
                  }
                  ComputedFields: never
                  Insert: {
                    "description": string,"discount"?: number,"invoice_id": string,"line_no": number,"main_code": string,"modifies_line_no"?: number | null,"order_item_id"?: string | null,"quantity": number,"rate": number,"rate_code": string,"subtotal": number,"tax_base": number,"tax_code"?: string,"tax_value": number,"unit_price": number
                  }
                  Update: {
                    "description"?: string,"discount"?: number,"invoice_id"?: string,"line_no"?: number,"main_code"?: string,"modifies_line_no"?: number | null,"order_item_id"?: string | null,"quantity"?: number,"rate"?: number,"rate_code"?: string,"subtotal"?: number,"tax_base"?: number,"tax_code"?: string,"tax_value"?: number,"unit_price"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "electronic_invoice_lines_invoice_id_fkey"
      columns: ["invoice_id"]
isOneToOne: false
      referencedRelation: "electronic_invoices"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "electronic_invoice_lines_order_item_id_fkey"
      columns: ["order_item_id"]
isOneToOne: false
      referencedRelation: "order_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "electronic_invoice_lines_order_item_id_fkey"
      columns: ["order_item_id"]
isOneToOne: false
      referencedRelation: "order_items_sold"
      referencedColumns: ["id"]
    }
                  ]
                },"electronic_invoices": {
                  Row: {
                    "access_key": string,"attempts": number,"authorization_number": string | null,"authorized_at": string | null,"buyer_address": string | null,"buyer_email": string | null,"buyer_id": string,"buyer_id_type": string,"buyer_name": string,"claimed_until": string | null,"created_at": string,"created_by": string | null,"customer_id": string | null,"doc_type": string,"email_note": string | null,"emailed_at": string | null,"emission_point_code": string,"emission_point_id": string,"environment": number,"establishment_code": string,"id": string,"issue_date": string,"issuer": NonNullable<Json>,"keep_until": string | null,"legal_entity_id": string,"modified_issue_date": string | null,"modified_number": string | null,"modifies_invoice_id": string | null,"next_attempt_at": string | null,"order_id": string | null,"payment_code": string,"payments": Json | null,"reason": string | null,"rejected_at": string | null,"replaced_order_id": string | null,"ride_path": string | null,"sent_at": string | null,"sequential": number,"sri_messages": NonNullable<Json>,"status": string,"subtotal": number,"tax_total": number,"tenant_id": string,"tip": number,"total": number,"total_discount": number,"totals_by_rate": NonNullable<Json>,"xml_path": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "access_key": string,"attempts"?: number,"authorization_number"?: string | null,"authorized_at"?: string | null,"buyer_address"?: string | null,"buyer_email"?: string | null,"buyer_id": string,"buyer_id_type": string,"buyer_name": string,"claimed_until"?: string | null,"created_at"?: string,"created_by"?: string | null,"customer_id"?: string | null,"doc_type"?: string,"email_note"?: string | null,"emailed_at"?: string | null,"emission_point_code": string,"emission_point_id": string,"environment": number,"establishment_code": string,"id"?: string,"issue_date": string,"issuer": NonNullable<Json>,"keep_until"?: string | null,"legal_entity_id": string,"modified_issue_date"?: string | null,"modified_number"?: string | null,"modifies_invoice_id"?: string | null,"next_attempt_at"?: string | null,"order_id"?: string | null,"payment_code": string,"payments"?: Json | null,"reason"?: string | null,"rejected_at"?: string | null,"replaced_order_id"?: string | null,"ride_path"?: string | null,"sent_at"?: string | null,"sequential": number,"sri_messages"?: NonNullable<Json>,"status"?: string,"subtotal": number,"tax_total": number,"tenant_id"?: string,"tip"?: number,"total": number,"total_discount"?: number,"totals_by_rate": NonNullable<Json>,"xml_path"?: string | null
                  }
                  Update: {
                    "access_key"?: string,"attempts"?: number,"authorization_number"?: string | null,"authorized_at"?: string | null,"buyer_address"?: string | null,"buyer_email"?: string | null,"buyer_id"?: string,"buyer_id_type"?: string,"buyer_name"?: string,"claimed_until"?: string | null,"created_at"?: string,"created_by"?: string | null,"customer_id"?: string | null,"doc_type"?: string,"email_note"?: string | null,"emailed_at"?: string | null,"emission_point_code"?: string,"emission_point_id"?: string,"environment"?: number,"establishment_code"?: string,"id"?: string,"issue_date"?: string,"issuer"?: NonNullable<Json>,"keep_until"?: string | null,"legal_entity_id"?: string,"modified_issue_date"?: string | null,"modified_number"?: string | null,"modifies_invoice_id"?: string | null,"next_attempt_at"?: string | null,"order_id"?: string | null,"payment_code"?: string,"payments"?: Json | null,"reason"?: string | null,"rejected_at"?: string | null,"replaced_order_id"?: string | null,"ride_path"?: string | null,"sent_at"?: string | null,"sequential"?: number,"sri_messages"?: NonNullable<Json>,"status"?: string,"subtotal"?: number,"tax_total"?: number,"tenant_id"?: string,"tip"?: number,"total"?: number,"total_discount"?: number,"totals_by_rate"?: NonNullable<Json>,"xml_path"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "electronic_invoices_emission_point_id_fkey"
      columns: ["emission_point_id"]
isOneToOne: false
      referencedRelation: "sri_emission_point_status"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "electronic_invoices_emission_point_id_fkey"
      columns: ["emission_point_id"]
isOneToOne: false
      referencedRelation: "sri_emission_points"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "electronic_invoices_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: false
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "electronic_invoices_modifies_invoice_id_fkey"
      columns: ["modifies_invoice_id"]
isOneToOne: false
      referencedRelation: "electronic_invoices"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "electronic_invoices_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "order_history"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "electronic_invoices_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "electronic_invoices_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"employee_branch_history": {
                  Row: {
                    "branch_id": string,"employee_id": string,"id": string,"labor_region": string,"legal_entity_id": string,"recorded_at": string,"recorded_by": string | null,"tenant_id": string,"valid_until": string
                  }
                  ComputedFields: never
                  Insert: {
                    "branch_id": string,"employee_id": string,"id"?: string,"labor_region": string,"legal_entity_id": string,"recorded_at"?: string,"recorded_by"?: string | null,"tenant_id"?: string,"valid_until": string
                  }
                  Update: {
                    "branch_id"?: string,"employee_id"?: string,"id"?: string,"labor_region"?: string,"legal_entity_id"?: string,"recorded_at"?: string,"recorded_by"?: string | null,"tenant_id"?: string,"valid_until"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "employee_branch_history_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "employee_branch_history_employee_id_fkey"
      columns: ["employee_id"]
isOneToOne: false
      referencedRelation: "employees"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "employee_branch_history_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: false
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "employee_branch_history_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"employee_dependents": {
                  Row: {
                    "birth_date": string | null,"created_at": string,"disability": boolean,"employee_id": string,"id": string,"relationship": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "birth_date"?: string | null,"created_at"?: string,"disability"?: boolean,"employee_id": string,"id"?: string,"relationship": string,"tenant_id"?: string
                  }
                  Update: {
                    "birth_date"?: string | null,"created_at"?: string,"disability"?: boolean,"employee_id"?: string,"id"?: string,"relationship"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "employee_dependents_employee_id_fkey"
      columns: ["employee_id"]
isOneToOne: false
      referencedRelation: "employees"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "employee_dependents_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"employee_document_types": {
                  Row: {
                    "code": string,"id": string,"legal_basis": string,"name": string,"retention": string,"sensitivity": string,"system": boolean,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "code": string,"id"?: string,"legal_basis": string,"name": string,"retention"?: string,"sensitivity"?: string,"system"?: boolean,"tenant_id"?: string
                  }
                  Update: {
                    "code"?: string,"id"?: string,"legal_basis"?: string,"name"?: string,"retention"?: string,"sensitivity"?: string,"system"?: boolean,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "employee_document_types_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"employee_documents": {
                  Row: {
                    "deleted_at": string | null,"employee_id": string,"file_name": string,"file_path": string,"file_removed_at": string | null,"id": string,"iess_validated": boolean | null,"legal_hold": boolean,"legal_hold_reason": string | null,"medical_days": number | null,"medical_from": string | null,"medical_to": string | null,"mime": string,"released_at": string | null,"released_by": string | null,"sha256": string | null,"size_bytes": number | null,"status": string,"status_note": string | null,"tenant_id": string,"type_id": string,"uploaded_at": string,"uploaded_by": string | null,"valid_until": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "deleted_at"?: string | null,"employee_id": string,"file_name": string,"file_path": string,"file_removed_at"?: string | null,"id"?: string,"iess_validated"?: boolean | null,"legal_hold"?: boolean,"legal_hold_reason"?: string | null,"medical_days"?: number | null,"medical_from"?: string | null,"medical_to"?: string | null,"mime": string,"released_at"?: string | null,"released_by"?: string | null,"sha256"?: string | null,"size_bytes"?: number | null,"status"?: string,"status_note"?: string | null,"tenant_id"?: string,"type_id": string,"uploaded_at"?: string,"uploaded_by"?: string | null,"valid_until"?: string | null
                  }
                  Update: {
                    "deleted_at"?: string | null,"employee_id"?: string,"file_name"?: string,"file_path"?: string,"file_removed_at"?: string | null,"id"?: string,"iess_validated"?: boolean | null,"legal_hold"?: boolean,"legal_hold_reason"?: string | null,"medical_days"?: number | null,"medical_from"?: string | null,"medical_to"?: string | null,"mime"?: string,"released_at"?: string | null,"released_by"?: string | null,"sha256"?: string | null,"size_bytes"?: number | null,"status"?: string,"status_note"?: string | null,"tenant_id"?: string,"type_id"?: string,"uploaded_at"?: string,"uploaded_by"?: string | null,"valid_until"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "employee_documents_employee_id_fkey"
      columns: ["employee_id"]
isOneToOne: false
      referencedRelation: "employees"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "employee_documents_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "employee_documents_type_id_fkey"
      columns: ["type_id"]
isOneToOne: false
      referencedRelation: "employee_document_types"
      referencedColumns: ["id"]
    }
                  ]
                },"employee_leaves": {
                  Row: {
                    "created_at": string,"created_by": string | null,"document_id": string | null,"employee_id": string,"employer_pct": number | null,"ends_on": string,"id": string,"kind": string,"note": string | null,"paid_by": string,"starts_on": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"document_id"?: string | null,"employee_id": string,"employer_pct"?: number | null,"ends_on": string,"id"?: string,"kind": string,"note"?: string | null,"paid_by"?: string,"starts_on": string,"tenant_id"?: string
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"document_id"?: string | null,"employee_id"?: string,"employer_pct"?: number | null,"ends_on"?: string,"id"?: string,"kind"?: string,"note"?: string | null,"paid_by"?: string,"starts_on"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "employee_leaves_document_id_fkey"
      columns: ["document_id"]
isOneToOne: false
      referencedRelation: "employee_documents"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "employee_leaves_employee_id_fkey"
      columns: ["employee_id"]
isOneToOne: false
      referencedRelation: "employees"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "employee_leaves_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"employee_payroll": {
                  Row: {
                    "bank_account_last4": string | null,"bank_name": string | null,"base_salary": number,"contract_type": string,"d13_mode": string,"d14_mode": string,"decimos_request_on": string | null,"efficient_schedule": boolean,"employee_id": string,"hours_per_week": number,"iess_affiliated_on": string | null,"ir_other_iess": number,"ir_other_income": number,"ir_other_withheld": number,"ir_personal_expenses": number,"ir_withholding_agent": boolean,"ir_year": number | null,"mdt_registered_on": string | null,"reserve_fund_mode": string,"rest_days": (number)[],"salary_since": string | null,"service_charge": boolean,"tenant_id": string,"trusted_position": boolean,"updated_at": string,"vacations_settled_until": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "bank_account_last4"?: string | null,"bank_name"?: string | null,"base_salary": number,"contract_type"?: string,"d13_mode"?: string,"d14_mode"?: string,"decimos_request_on"?: string | null,"efficient_schedule"?: boolean,"employee_id": string,"hours_per_week"?: number,"iess_affiliated_on"?: string | null,"ir_other_iess"?: number,"ir_other_income"?: number,"ir_other_withheld"?: number,"ir_personal_expenses"?: number,"ir_withholding_agent"?: boolean,"ir_year"?: number | null,"mdt_registered_on"?: string | null,"reserve_fund_mode"?: string,"rest_days"?: (number)[],"salary_since"?: string | null,"service_charge"?: boolean,"tenant_id"?: string,"trusted_position"?: boolean,"updated_at"?: string,"vacations_settled_until"?: string | null
                  }
                  Update: {
                    "bank_account_last4"?: string | null,"bank_name"?: string | null,"base_salary"?: number,"contract_type"?: string,"d13_mode"?: string,"d14_mode"?: string,"decimos_request_on"?: string | null,"efficient_schedule"?: boolean,"employee_id"?: string,"hours_per_week"?: number,"iess_affiliated_on"?: string | null,"ir_other_iess"?: number,"ir_other_income"?: number,"ir_other_withheld"?: number,"ir_personal_expenses"?: number,"ir_withholding_agent"?: boolean,"ir_year"?: number | null,"mdt_registered_on"?: string | null,"reserve_fund_mode"?: string,"rest_days"?: (number)[],"salary_since"?: string | null,"service_charge"?: boolean,"tenant_id"?: string,"trusted_position"?: boolean,"updated_at"?: string,"vacations_settled_until"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "employee_payroll_employee_id_fkey"
      columns: ["employee_id"]
isOneToOne: true
      referencedRelation: "employees"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "employee_payroll_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"employee_requests": {
                  Row: {
                    "answer": string | null,"answered_at": string | null,"answered_by": string | null,"created_at": string,"detail": string,"due_on": string,"employee_id": string,"id": string,"kind": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "answer"?: string | null,"answered_at"?: string | null,"answered_by"?: string | null,"created_at"?: string,"detail": string,"due_on": string,"employee_id": string,"id"?: string,"kind": string,"tenant_id"?: string
                  }
                  Update: {
                    "answer"?: string | null,"answered_at"?: string | null,"answered_by"?: string | null,"created_at"?: string,"detail"?: string,"due_on"?: string,"employee_id"?: string,"id"?: string,"kind"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "employee_requests_employee_id_fkey"
      columns: ["employee_id"]
isOneToOne: false
      referencedRelation: "employees"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "employee_requests_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"employee_sensitive": {
                  Row: {
                    "bank_account": string | null,"catastrophic_illness": boolean,"disability": boolean,"disability_pct": number | null,"disability_substitute": boolean,"employee_id": string,"police_record_verified": boolean,"police_record_verified_by": string | null,"police_record_verified_on": string | null,"substituted_id": string | null,"substituted_id_type": string | null,"tenant_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "bank_account"?: string | null,"catastrophic_illness"?: boolean,"disability"?: boolean,"disability_pct"?: number | null,"disability_substitute"?: boolean,"employee_id": string,"police_record_verified"?: boolean,"police_record_verified_by"?: string | null,"police_record_verified_on"?: string | null,"substituted_id"?: string | null,"substituted_id_type"?: string | null,"tenant_id"?: string,"updated_at"?: string
                  }
                  Update: {
                    "bank_account"?: string | null,"catastrophic_illness"?: boolean,"disability"?: boolean,"disability_pct"?: number | null,"disability_substitute"?: boolean,"employee_id"?: string,"police_record_verified"?: boolean,"police_record_verified_by"?: string | null,"police_record_verified_on"?: string | null,"substituted_id"?: string | null,"substituted_id_type"?: string | null,"tenant_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "employee_sensitive_employee_id_fkey"
      columns: ["employee_id"]
isOneToOne: true
      referencedRelation: "employees"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "employee_sensitive_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"employee_tax_years": {
                  Row: {
                    "employee_id": string,"gp_clothing": number,"gp_education": number,"gp_food": number,"gp_health": number,"gp_housing": number,"gp_tourism": number,"opening_d13": number,"opening_d14": number,"opening_gross": number,"opening_iess": number,"opening_other_taxable": number,"opening_reserve": number,"opening_withheld": number,"other_iess": number,"other_income": number,"other_withheld": number,"projection_total": number | null,"tenant_id": string,"updated_at": string,"updated_by": string | null,"year": number
                  }
                  ComputedFields: never
                  Insert: {
                    "employee_id": string,"gp_clothing"?: number,"gp_education"?: number,"gp_food"?: number,"gp_health"?: number,"gp_housing"?: number,"gp_tourism"?: number,"opening_d13"?: number,"opening_d14"?: number,"opening_gross"?: number,"opening_iess"?: number,"opening_other_taxable"?: number,"opening_reserve"?: number,"opening_withheld"?: number,"other_iess"?: number,"other_income"?: number,"other_withheld"?: number,"projection_total"?: number | null,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null,"year": number
                  }
                  Update: {
                    "employee_id"?: string,"gp_clothing"?: number,"gp_education"?: number,"gp_food"?: number,"gp_health"?: number,"gp_housing"?: number,"gp_tourism"?: number,"opening_d13"?: number,"opening_d14"?: number,"opening_gross"?: number,"opening_iess"?: number,"opening_other_taxable"?: number,"opening_reserve"?: number,"opening_withheld"?: number,"other_iess"?: number,"other_income"?: number,"other_withheld"?: number,"projection_total"?: number | null,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null,"year"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "employee_tax_years_employee_id_fkey"
      columns: ["employee_id"]
isOneToOne: false
      referencedRelation: "employees"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "employee_tax_years_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"employee_termination_lines": {
                  Row: {
                    "amount": number,"base": number | null,"concept": string,"created_by": string | null,"formula": string,"id": string,"meta": NonNullable<Json>,"note": string | null,"position": number,"quantity": number | null,"side": string,"source": string,"tenant_id": string,"termination_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount": number,"base"?: number | null,"concept": string,"created_by"?: string | null,"formula": string,"id"?: string,"meta"?: NonNullable<Json>,"note"?: string | null,"position": number,"quantity"?: number | null,"side": string,"source"?: string,"tenant_id"?: string,"termination_id": string
                  }
                  Update: {
                    "amount"?: number,"base"?: number | null,"concept"?: string,"created_by"?: string | null,"formula"?: string,"id"?: string,"meta"?: NonNullable<Json>,"note"?: string | null,"position"?: number,"quantity"?: number | null,"side"?: string,"source"?: string,"tenant_id"?: string,"termination_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "employee_termination_lines_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "employee_termination_lines_termination_id_fkey"
      columns: ["termination_id"]
isOneToOne: false
      referencedRelation: "employee_terminations"
      referencedColumns: ["id"]
    }
                  ]
                },"employee_terminations": {
                  Row: {
                    "approved_at": string | null,"approved_by": string | null,"best_remuneration": number | null,"calculated_at": string | null,"calculated_by": string | null,"cancel_reason": string | null,"cancelled_at": string | null,"cancelled_by": string | null,"cause": string,"cause_note": string | null,"created_at": string,"created_by": string | null,"deduction_total": number,"employee_id": string,"id": string,"income_total": number,"inputs_fingerprint": string | null,"net": number,"notes": NonNullable<Json>,"notice_on": string | null,"options": NonNullable<Json>,"paid_at": string | null,"paid_by": string | null,"paid_on": string | null,"params": NonNullable<Json>,"payment_reference": string | null,"previous_state": NonNullable<Json>,"reference_remuneration": number | null,"reference_source": string | null,"reviewed_at": string | null,"reviewed_by": string | null,"service": NonNullable<Json>,"snapshot": NonNullable<Json>,"status": string,"tenant_id": string,"terminated_on": string,"warnings": NonNullable<Json>
                  }
                  ComputedFields: never
                  Insert: {
                    "approved_at"?: string | null,"approved_by"?: string | null,"best_remuneration"?: number | null,"calculated_at"?: string | null,"calculated_by"?: string | null,"cancel_reason"?: string | null,"cancelled_at"?: string | null,"cancelled_by"?: string | null,"cause": string,"cause_note"?: string | null,"created_at"?: string,"created_by"?: string | null,"deduction_total"?: number,"employee_id": string,"id"?: string,"income_total"?: number,"inputs_fingerprint"?: string | null,"net"?: number,"notes"?: NonNullable<Json>,"notice_on"?: string | null,"options"?: NonNullable<Json>,"paid_at"?: string | null,"paid_by"?: string | null,"paid_on"?: string | null,"params"?: NonNullable<Json>,"payment_reference"?: string | null,"previous_state"?: NonNullable<Json>,"reference_remuneration"?: number | null,"reference_source"?: string | null,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"service"?: NonNullable<Json>,"snapshot"?: NonNullable<Json>,"status"?: string,"tenant_id"?: string,"terminated_on": string,"warnings"?: NonNullable<Json>
                  }
                  Update: {
                    "approved_at"?: string | null,"approved_by"?: string | null,"best_remuneration"?: number | null,"calculated_at"?: string | null,"calculated_by"?: string | null,"cancel_reason"?: string | null,"cancelled_at"?: string | null,"cancelled_by"?: string | null,"cause"?: string,"cause_note"?: string | null,"created_at"?: string,"created_by"?: string | null,"deduction_total"?: number,"employee_id"?: string,"id"?: string,"income_total"?: number,"inputs_fingerprint"?: string | null,"net"?: number,"notes"?: NonNullable<Json>,"notice_on"?: string | null,"options"?: NonNullable<Json>,"paid_at"?: string | null,"paid_by"?: string | null,"paid_on"?: string | null,"params"?: NonNullable<Json>,"payment_reference"?: string | null,"previous_state"?: NonNullable<Json>,"reference_remuneration"?: number | null,"reference_source"?: string | null,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"service"?: NonNullable<Json>,"snapshot"?: NonNullable<Json>,"status"?: string,"tenant_id"?: string,"terminated_on"?: string,"warnings"?: NonNullable<Json>
                  }
                  Relationships: [
                    {
      foreignKeyName: "employee_terminations_employee_id_fkey"
      columns: ["employee_id"]
isOneToOne: false
      referencedRelation: "employees"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "employee_terminations_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"employees": {
                  Row: {
                    "address": string | null,"anonymized_at": string | null,"birth_date": string,"branch_id": string,"created_at": string,"created_by": string | null,"email": string | null,"first_names": string,"gender": string | null,"hired_on": string,"id": string,"id_number": string,"id_type": string,"last_names": string,"marital_status": string | null,"origin": string | null,"phone": string | null,"position_id": string | null,"retention_until": string | null,"status": string,"tenant_id": string,"terminated_on": string | null,"updated_at": string,"user_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "address"?: string | null,"anonymized_at"?: string | null,"birth_date": string,"branch_id": string,"created_at"?: string,"created_by"?: string | null,"email"?: string | null,"first_names": string,"gender"?: string | null,"hired_on": string,"id"?: string,"id_number": string,"id_type"?: string,"last_names": string,"marital_status"?: string | null,"origin"?: string | null,"phone"?: string | null,"position_id"?: string | null,"retention_until"?: string | null,"status"?: string,"tenant_id"?: string,"terminated_on"?: string | null,"updated_at"?: string,"user_id"?: string | null
                  }
                  Update: {
                    "address"?: string | null,"anonymized_at"?: string | null,"birth_date"?: string,"branch_id"?: string,"created_at"?: string,"created_by"?: string | null,"email"?: string | null,"first_names"?: string,"gender"?: string | null,"hired_on"?: string,"id"?: string,"id_number"?: string,"id_type"?: string,"last_names"?: string,"marital_status"?: string | null,"origin"?: string | null,"phone"?: string | null,"position_id"?: string | null,"retention_until"?: string | null,"status"?: string,"tenant_id"?: string,"terminated_on"?: string | null,"updated_at"?: string,"user_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "employees_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "employees_position_id_fkey"
      columns: ["position_id"]
isOneToOne: false
      referencedRelation: "job_positions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "employees_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"expenses": {
                  Row: {
                    "amount": number,"bill_day": number | null,"category": string,"created_at": string,"end_date": string | null,"frequency": Database["public"]['Enums']["expense_frequency"],"id": string,"name": string,"notes": string | null,"scope": Database["public"]['Enums']["expense_scope"],"start_date": string,"updated_at": string,"void_reason": string | null,"voided_at": string | null,"voided_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "amount"?: number,"bill_day"?: number | null,"category"?: string,"created_at"?: string,"end_date"?: string | null,"frequency"?: Database["public"]['Enums']["expense_frequency"],"id"?: string,"name": string,"notes"?: string | null,"scope": Database["public"]['Enums']["expense_scope"],"start_date"?: string,"updated_at"?: string,"void_reason"?: string | null,"voided_at"?: string | null,"voided_by"?: string | null
                  }
                  Update: {
                    "amount"?: number,"bill_day"?: number | null,"category"?: string,"created_at"?: string,"end_date"?: string | null,"frequency"?: Database["public"]['Enums']["expense_frequency"],"id"?: string,"name"?: string,"notes"?: string | null,"scope"?: Database["public"]['Enums']["expense_scope"],"start_date"?: string,"updated_at"?: string,"void_reason"?: string | null,"voided_at"?: string | null,"voided_by"?: string | null
                  }
                  Relationships: [
                    
                  ]
                },"finance_budgets": {
                  Row: {
                    "amount": number,"id": string,"kind": string,"month": string,"notes": string | null,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "amount": number,"id"?: string,"kind": string,"month": string,"notes"?: string | null,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "amount"?: number,"id"?: string,"kind"?: string,"month"?: string,"notes"?: string | null,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "finance_budgets_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"fixed_assets": {
                  Row: {
                    "available_for_use_on": string,"branch_id": string,"category_id": string,"code": string | null,"cost": number,"created_at": string,"created_by": string | null,"description": string | null,"disposed_on": string | null,"id": string,"invoice_access_key": string | null,"invoice_number": string | null,"legal_entity_id": string,"location": string | null,"name": string,"notes": string | null,"number": number,"parent_asset_id": string | null,"purchased_on": string | null,"residual_value": number,"responsible_employee_id": string | null,"revaluation_amount": number,"serial_number": string | null,"status": string,"supplier_name": string | null,"tenant_id": string,"updated_at": string,"useful_life_months": number | null,"vehicle_appraisal": number | null
                  }
                  ComputedFields: never
                  Insert: {
                    "available_for_use_on": string,"branch_id": string,"category_id": string,"code"?: never,"cost": number,"created_at"?: string,"created_by"?: string | null,"description"?: string | null,"disposed_on"?: string | null,"id"?: string,"invoice_access_key"?: string | null,"invoice_number"?: string | null,"legal_entity_id": string,"location"?: string | null,"name": string,"notes"?: string | null,"number": number,"parent_asset_id"?: string | null,"purchased_on"?: string | null,"residual_value"?: number,"responsible_employee_id"?: string | null,"revaluation_amount"?: number,"serial_number"?: string | null,"status"?: string,"supplier_name"?: string | null,"tenant_id"?: string,"updated_at"?: string,"useful_life_months"?: number | null,"vehicle_appraisal"?: number | null
                  }
                  Update: {
                    "available_for_use_on"?: string,"branch_id"?: string,"category_id"?: string,"code"?: never,"cost"?: number,"created_at"?: string,"created_by"?: string | null,"description"?: string | null,"disposed_on"?: string | null,"id"?: string,"invoice_access_key"?: string | null,"invoice_number"?: string | null,"legal_entity_id"?: string,"location"?: string | null,"name"?: string,"notes"?: string | null,"number"?: number,"parent_asset_id"?: string | null,"purchased_on"?: string | null,"residual_value"?: number,"responsible_employee_id"?: string | null,"revaluation_amount"?: number,"serial_number"?: string | null,"status"?: string,"supplier_name"?: string | null,"tenant_id"?: string,"updated_at"?: string,"useful_life_months"?: number | null,"vehicle_appraisal"?: number | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "fixed_assets_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "fixed_assets_category_id_fkey"
      columns: ["category_id"]
isOneToOne: false
      referencedRelation: "asset_categories"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "fixed_assets_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: false
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "fixed_assets_parent_asset_id_fkey"
      columns: ["parent_asset_id"]
isOneToOne: false
      referencedRelation: "fixed_assets"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "fixed_assets_responsible_employee_id_fkey"
      columns: ["responsible_employee_id"]
isOneToOne: false
      referencedRelation: "employees"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "fixed_assets_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"integration_secrets": {
                  Row: {
                    "check_note": string | null,"check_ok": boolean | null,"checked_at": string | null,"config": NonNullable<Json>,"last4": string,"provider": string,"secret_id": string,"set_at": string,"set_by": string | null,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "check_note"?: string | null,"check_ok"?: boolean | null,"checked_at"?: string | null,"config"?: NonNullable<Json>,"last4": string,"provider": string,"secret_id": string,"set_at"?: string,"set_by"?: string | null,"tenant_id"?: string
                  }
                  Update: {
                    "check_note"?: string | null,"check_ok"?: boolean | null,"checked_at"?: string | null,"config"?: NonNullable<Json>,"last4"?: string,"provider"?: string,"secret_id"?: string,"set_at"?: string,"set_by"?: string | null,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "integration_secrets_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"inventory_items": {
                  Row: {
                    "archived_at": string | null,"avg_cost": number,"category": string | null,"created_at": string,"id": string,"image_url": string | null,"min_quantity": number | null,"name": string,"purchase_factor": number | null,"purchase_unit": string | null,"quantity": number,"unit": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "archived_at"?: string | null,"avg_cost"?: number,"category"?: string | null,"created_at"?: string,"id"?: string,"image_url"?: string | null,"min_quantity"?: number | null,"name": string,"purchase_factor"?: number | null,"purchase_unit"?: string | null,"quantity"?: number,"unit"?: string,"updated_at"?: string
                  }
                  Update: {
                    "archived_at"?: string | null,"avg_cost"?: number,"category"?: string | null,"created_at"?: string,"id"?: string,"image_url"?: string | null,"min_quantity"?: number | null,"name"?: string,"purchase_factor"?: number | null,"purchase_unit"?: string | null,"quantity"?: number,"unit"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    
                  ]
                },"inventory_movements": {
                  Row: {
                    "actor": string | null,"at": string,"avg_cost_after": number,"balance_after": number,"branch_id": string,"created_at": string,"id": number,"inventory_item_id": string,"kind": string,"order_id": string | null,"purchase_id": string | null,"quantity": number,"reason": string | null,"tenant_id": string,"total_cost": number,"transfer_id": string | null,"unit_cost": number
                  }
                  ComputedFields: never
                  Insert: {
                    "actor"?: string | null,"at"?: string,"avg_cost_after": number,"balance_after": number,"branch_id"?: string,"created_at"?: string,"id"?: never,"inventory_item_id": string,"kind": string,"order_id"?: string | null,"purchase_id"?: string | null,"quantity": number,"reason"?: string | null,"tenant_id"?: string,"total_cost"?: number,"transfer_id"?: string | null,"unit_cost"?: number
                  }
                  Update: {
                    "actor"?: string | null,"at"?: string,"avg_cost_after"?: number,"balance_after"?: number,"branch_id"?: string,"created_at"?: string,"id"?: never,"inventory_item_id"?: string,"kind"?: string,"order_id"?: string | null,"purchase_id"?: string | null,"quantity"?: number,"reason"?: string | null,"tenant_id"?: string,"total_cost"?: number,"transfer_id"?: string | null,"unit_cost"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "inventory_movements_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_movements_inventory_item_id_fkey"
      columns: ["inventory_item_id"]
isOneToOne: false
      referencedRelation: "inventory_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_movements_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"inventory_stock": {
                  Row: {
                    "avg_cost": number,"branch_id": string,"inventory_item_id": string,"min_quantity": number | null,"quantity": number,"tenant_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "avg_cost"?: number,"branch_id": string,"inventory_item_id": string,"min_quantity"?: number | null,"quantity"?: number,"tenant_id"?: string,"updated_at"?: string
                  }
                  Update: {
                    "avg_cost"?: number,"branch_id"?: string,"inventory_item_id"?: string,"min_quantity"?: number | null,"quantity"?: number,"tenant_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "inventory_stock_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_stock_inventory_item_id_fkey"
      columns: ["inventory_item_id"]
isOneToOne: false
      referencedRelation: "inventory_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_stock_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"job_positions": {
                  Row: {
                    "created_at": string,"id": string,"name": string,"sectoral_code": string | null,"tenant_id": string,"trusted": boolean
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: string,"name": string,"sectoral_code"?: string | null,"tenant_id"?: string,"trusted"?: boolean
                  }
                  Update: {
                    "created_at"?: string,"id"?: string,"name"?: string,"sectoral_code"?: string | null,"tenant_id"?: string,"trusted"?: boolean
                  }
                  Relationships: [
                    {
      foreignKeyName: "job_positions_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"journal_counters": {
                  Row: {
                    "fiscal_year": number,"last_number": number,"legal_entity_id": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "fiscal_year": number,"last_number"?: number,"legal_entity_id": string,"tenant_id"?: string
                  }
                  Update: {
                    "fiscal_year"?: number,"last_number"?: number,"legal_entity_id"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "journal_counters_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: false
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "journal_counters_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"journal_entries": {
                  Row: {
                    "approved_at": string | null,"approved_by": string | null,"auto_key": string | null,"branch_id": string | null,"created_at": string,"created_by": string | null,"edited_at": string | null,"edited_by": string | null,"entry_date": string,"family": string,"fiscal_year": number | null,"id": string,"legal_entity_id": string,"memo": string,"number": number | null,"origin": string,"reversal_of": string | null,"reversed_by": string | null,"seq": number,"status": string,"tenant_id": string,"warnings": NonNullable<Json>
                  }
                  ComputedFields: never
                  Insert: {
                    "approved_at"?: string | null,"approved_by"?: string | null,"auto_key"?: string | null,"branch_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"edited_at"?: string | null,"edited_by"?: string | null,"entry_date": string,"family": string,"fiscal_year"?: never,"id"?: string,"legal_entity_id": string,"memo": string,"number"?: number | null,"origin": string,"reversal_of"?: string | null,"reversed_by"?: string | null,"seq"?: never,"status"?: string,"tenant_id"?: string,"warnings"?: NonNullable<Json>
                  }
                  Update: {
                    "approved_at"?: string | null,"approved_by"?: string | null,"auto_key"?: string | null,"branch_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"edited_at"?: string | null,"edited_by"?: string | null,"entry_date"?: string,"family"?: string,"fiscal_year"?: never,"id"?: string,"legal_entity_id"?: string,"memo"?: string,"number"?: number | null,"origin"?: string,"reversal_of"?: string | null,"reversed_by"?: string | null,"seq"?: never,"status"?: string,"tenant_id"?: string,"warnings"?: NonNullable<Json>
                  }
                  Relationships: [
                    {
      foreignKeyName: "journal_entries_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "journal_entries_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: false
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "journal_entries_reversal_of_fkey"
      columns: ["reversal_of"]
isOneToOne: false
      referencedRelation: "journal_entries"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "journal_entries_reversed_by_fkey"
      columns: ["reversed_by"]
isOneToOne: false
      referencedRelation: "journal_entries"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "journal_entries_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"journal_lines": {
                  Row: {
                    "account_id": string,"branch_id": string | null,"cash_register_id": string | null,"cost_center": string | null,"credit": number,"debit": number,"entry_id": string,"id": string,"line_no": number,"memo": string | null,"role": string | null,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "account_id": string,"branch_id"?: string | null,"cash_register_id"?: string | null,"cost_center"?: string | null,"credit"?: number,"debit"?: number,"entry_id": string,"id"?: string,"line_no": number,"memo"?: string | null,"role"?: string | null,"tenant_id"?: string
                  }
                  Update: {
                    "account_id"?: string,"branch_id"?: string | null,"cash_register_id"?: string | null,"cost_center"?: string | null,"credit"?: number,"debit"?: number,"entry_id"?: string,"id"?: string,"line_no"?: number,"memo"?: string | null,"role"?: string | null,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "journal_lines_account_id_fkey"
      columns: ["account_id"]
isOneToOne: false
      referencedRelation: "ledger_accounts"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "journal_lines_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "journal_lines_cash_register_id_fkey"
      columns: ["cash_register_id"]
isOneToOne: false
      referencedRelation: "cash_registers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "journal_lines_entry_id_fkey"
      columns: ["entry_id"]
isOneToOne: false
      referencedRelation: "journal_entries"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "journal_lines_role_fkey"
      columns: ["role"]
isOneToOne: false
      referencedRelation: "ledger_roles"
      referencedColumns: ["key"]
    },{
      foreignKeyName: "journal_lines_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"journal_source_accounts": {
                  Row: {
                    "account_id": string,"set_at": string,"set_by": string | null,"source_id": string,"source_type": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "account_id": string,"set_at"?: string,"set_by"?: string | null,"source_id": string,"source_type": string,"tenant_id"?: string
                  }
                  Update: {
                    "account_id"?: string,"set_at"?: string,"set_by"?: string | null,"source_id"?: string,"source_type"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "journal_source_accounts_account_id_fkey"
      columns: ["account_id"]
isOneToOne: false
      referencedRelation: "ledger_accounts"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "journal_source_accounts_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"journal_source_postings": {
                  Row: {
                    "created_at": string,"effective_date": string,"entry_id": string,"id": string,"legal_entity_id": string,"lines": NonNullable<Json>,"revision": number,"source_id": string,"source_type": string,"state": NonNullable<Json>,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"effective_date": string,"entry_id": string,"id"?: string,"legal_entity_id": string,"lines"?: NonNullable<Json>,"revision": number,"source_id": string,"source_type": string,"state"?: NonNullable<Json>,"tenant_id"?: string
                  }
                  Update: {
                    "created_at"?: string,"effective_date"?: string,"entry_id"?: string,"id"?: string,"legal_entity_id"?: string,"lines"?: NonNullable<Json>,"revision"?: number,"source_id"?: string,"source_type"?: string,"state"?: NonNullable<Json>,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "journal_source_postings_entry_id_fkey"
      columns: ["entry_id"]
isOneToOne: false
      referencedRelation: "journal_entries"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "journal_source_postings_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: false
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "journal_source_postings_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"ledger_accounts": {
                  Row: {
                    "active": boolean,"code": string,"created_at": string,"created_by": string | null,"id": string,"is_postable": boolean,"is_suspense": boolean,"name": string,"parent_id": string | null,"section": string,"seeded": boolean,"tenant_id": string,"type": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"code": string,"created_at"?: string,"created_by"?: string | null,"id"?: string,"is_postable"?: boolean,"is_suspense"?: boolean,"name": string,"parent_id"?: string | null,"section": string,"seeded"?: boolean,"tenant_id"?: string,"type": string,"updated_at"?: string
                  }
                  Update: {
                    "active"?: boolean,"code"?: string,"created_at"?: string,"created_by"?: string | null,"id"?: string,"is_postable"?: boolean,"is_suspense"?: boolean,"name"?: string,"parent_id"?: string | null,"section"?: string,"seeded"?: boolean,"tenant_id"?: string,"type"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "ledger_accounts_parent_id_fkey"
      columns: ["parent_id"]
isOneToOne: false
      referencedRelation: "ledger_accounts"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ledger_accounts_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"ledger_role_accounts": {
                  Row: {
                    "account_id": string,"role": string,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "account_id": string,"role": string,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "account_id"?: string,"role"?: string,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "ledger_role_accounts_account_id_fkey"
      columns: ["account_id"]
isOneToOne: false
      referencedRelation: "ledger_accounts"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ledger_role_accounts_role_fkey"
      columns: ["role"]
isOneToOne: false
      referencedRelation: "ledger_roles"
      referencedColumns: ["key"]
    },{
      foreignKeyName: "ledger_role_accounts_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"ledger_roles": {
                  Row: {
                    "expected_type": string,"family": string,"is_suspense": boolean,"key": string,"retired_at": string | null,"sort_order": number
                  }
                  ComputedFields: never
                  Insert: {
                    "expected_type": string,"family": string,"is_suspense"?: boolean,"key": string,"retired_at"?: string | null,"sort_order": number
                  }
                  Update: {
                    "expected_type"?: string,"family"?: string,"is_suspense"?: boolean,"key"?: string,"retired_at"?: string | null,"sort_order"?: number
                  }
                  Relationships: [
                    
                  ]
                },"legal_change_detections": {
                  Row: {
                    "alerted_at": string | null,"current_value": Json | null,"decided_at": string | null,"decided_by": string | null,"decision_note": string | null,"dedupe_key": string,"evidence_excerpt": string | null,"evidence_page": number | null,"evidence_path": string | null,"evidence_sha256": string | null,"evidence_url": string | null,"first_seen_at": string,"id": string,"impact": Json | null,"issue_url": string | null,"kind": string,"last_seen_at": string,"norm_number": string | null,"provisional": boolean,"published_on": string | null,"rule_id": string | null,"scope": string,"seen_count": number,"severity": string,"snapshot_id": string | null,"source_id": string | null,"sources": (string)[],"status": string,"suggested_applies_from": string | null,"suggested_key": string | null,"suggested_value": Json | null,"suspected_keys": (string)[],"target_year": number | null,"title": string,"topic": string,"validation": Json | null,"version_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "alerted_at"?: string | null,"current_value"?: Json | null,"decided_at"?: string | null,"decided_by"?: string | null,"decision_note"?: string | null,"dedupe_key": string,"evidence_excerpt"?: string | null,"evidence_page"?: number | null,"evidence_path"?: string | null,"evidence_sha256"?: string | null,"evidence_url"?: string | null,"first_seen_at"?: string,"id"?: string,"impact"?: Json | null,"issue_url"?: string | null,"kind": string,"last_seen_at"?: string,"norm_number"?: string | null,"provisional"?: boolean,"published_on"?: string | null,"rule_id"?: string | null,"scope"?: string,"seen_count"?: number,"severity": string,"snapshot_id"?: string | null,"source_id"?: string | null,"sources"?: (string)[],"status"?: string,"suggested_applies_from"?: string | null,"suggested_key"?: string | null,"suggested_value"?: Json | null,"suspected_keys"?: (string)[],"target_year"?: number | null,"title": string,"topic": string,"validation"?: Json | null,"version_id"?: string | null
                  }
                  Update: {
                    "alerted_at"?: string | null,"current_value"?: Json | null,"decided_at"?: string | null,"decided_by"?: string | null,"decision_note"?: string | null,"dedupe_key"?: string,"evidence_excerpt"?: string | null,"evidence_page"?: number | null,"evidence_path"?: string | null,"evidence_sha256"?: string | null,"evidence_url"?: string | null,"first_seen_at"?: string,"id"?: string,"impact"?: Json | null,"issue_url"?: string | null,"kind"?: string,"last_seen_at"?: string,"norm_number"?: string | null,"provisional"?: boolean,"published_on"?: string | null,"rule_id"?: string | null,"scope"?: string,"seen_count"?: number,"severity"?: string,"snapshot_id"?: string | null,"source_id"?: string | null,"sources"?: (string)[],"status"?: string,"suggested_applies_from"?: string | null,"suggested_key"?: string | null,"suggested_value"?: Json | null,"suspected_keys"?: (string)[],"target_year"?: number | null,"title"?: string,"topic"?: string,"validation"?: Json | null,"version_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "legal_change_detections_snapshot_id_fkey"
      columns: ["snapshot_id"]
isOneToOne: false
      referencedRelation: "legal_source_snapshots"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "legal_change_detections_source_id_fkey"
      columns: ["source_id"]
isOneToOne: false
      referencedRelation: "legal_sources"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "legal_change_detections_version_id_fkey"
      columns: ["version_id"]
isOneToOne: false
      referencedRelation: "legal_parameter_versions"
      referencedColumns: ["id"]
    }
                  ]
                },"legal_entities": {
                  Row: {
                    "created_at": string,"domicile_canton": string | null,"domicile_region": string,"id": string,"internal_regulation_approved_on": string | null,"is_default": boolean,"keeps_books": boolean,"legal_name": string,"regime": string | null,"ruc": string | null,"tenant_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"domicile_canton"?: string | null,"domicile_region"?: string,"id"?: string,"internal_regulation_approved_on"?: string | null,"is_default"?: boolean,"keeps_books"?: boolean,"legal_name": string,"regime"?: string | null,"ruc"?: string | null,"tenant_id"?: string,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"domicile_canton"?: string | null,"domicile_region"?: string,"id"?: string,"internal_regulation_approved_on"?: string | null,"is_default"?: boolean,"keeps_books"?: boolean,"legal_name"?: string,"regime"?: string | null,"ruc"?: string | null,"tenant_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "legal_entities_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"legal_entity_tax_history": {
                  Row: {
                    "id": string,"keeps_books": boolean | null,"legal_entity_id": string,"recorded_at": string,"recorded_by": string | null,"regime": string | null,"tenant_id": string,"valid_until": string
                  }
                  ComputedFields: never
                  Insert: {
                    "id"?: string,"keeps_books"?: boolean | null,"legal_entity_id": string,"recorded_at"?: string,"recorded_by"?: string | null,"regime"?: string | null,"tenant_id"?: string,"valid_until": string
                  }
                  Update: {
                    "id"?: string,"keeps_books"?: boolean | null,"legal_entity_id"?: string,"recorded_at"?: string,"recorded_by"?: string | null,"regime"?: string | null,"tenant_id"?: string,"valid_until"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "legal_entity_tax_history_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: false
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "legal_entity_tax_history_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"legal_expected_events": {
                  Row: {
                    "alerts": NonNullable<Json>,"enabled": boolean,"id": string,"keys": (string)[],"label": string,"period_month": number | null,"satisfied_by": string,"source_id": string | null,"target_offset": number,"topic": string,"until_md": string,"until_offset": number
                  }
                  ComputedFields: never
                  Insert: {
                    "alerts": NonNullable<Json>,"enabled"?: boolean,"id": string,"keys"?: (string)[],"label": string,"period_month"?: number | null,"satisfied_by": string,"source_id"?: string | null,"target_offset": number,"topic": string,"until_md": string,"until_offset"?: number
                  }
                  Update: {
                    "alerts"?: NonNullable<Json>,"enabled"?: boolean,"id"?: string,"keys"?: (string)[],"label"?: string,"period_month"?: number | null,"satisfied_by"?: string,"source_id"?: string | null,"target_offset"?: number,"topic"?: string,"until_md"?: string,"until_offset"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "legal_expected_events_source_id_fkey"
      columns: ["source_id"]
isOneToOne: false
      referencedRelation: "legal_sources"
      referencedColumns: ["id"]
    }
                  ]
                },"legal_param_notices": {
                  Row: {
                    "accounting_confirmed_at": string | null,"accounting_confirmed_by": string | null,"created_at": string,"hr_confirmed_at": string | null,"hr_confirmed_by": string | null,"id": string,"tenant_id": string,"version_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "accounting_confirmed_at"?: string | null,"accounting_confirmed_by"?: string | null,"created_at"?: string,"hr_confirmed_at"?: string | null,"hr_confirmed_by"?: string | null,"id"?: string,"tenant_id": string,"version_id": string
                  }
                  Update: {
                    "accounting_confirmed_at"?: string | null,"accounting_confirmed_by"?: string | null,"created_at"?: string,"hr_confirmed_at"?: string | null,"hr_confirmed_by"?: string | null,"id"?: string,"tenant_id"?: string,"version_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "legal_param_notices_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "legal_param_notices_version_id_fkey"
      columns: ["version_id"]
isOneToOne: false
      referencedRelation: "legal_parameter_versions"
      referencedColumns: ["id"]
    }
                  ]
                },"legal_parameter_versions": {
                  Row: {
                    "applies_from": string,"applies_to": string | null,"approved_at": string | null,"approved_by": string | null,"created_at": string,"created_by": string | null,"decision_note": string | null,"detection_id": string | null,"evidence_excerpt": string | null,"evidence_hash": string | null,"id": string,"justification": string | null,"key": string,"legal_basis": string,"provisional": boolean,"scope": string,"source_url": string | null,"status": string,"value": NonNullable<Json>
                  }
                  ComputedFields: never
                  Insert: {
                    "applies_from": string,"applies_to"?: string | null,"approved_at"?: string | null,"approved_by"?: string | null,"created_at"?: string,"created_by"?: string | null,"decision_note"?: string | null,"detection_id"?: string | null,"evidence_excerpt"?: string | null,"evidence_hash"?: string | null,"id"?: string,"justification"?: string | null,"key": string,"legal_basis": string,"provisional"?: boolean,"scope"?: string,"source_url"?: string | null,"status"?: string,"value": NonNullable<Json>
                  }
                  Update: {
                    "applies_from"?: string,"applies_to"?: string | null,"approved_at"?: string | null,"approved_by"?: string | null,"created_at"?: string,"created_by"?: string | null,"decision_note"?: string | null,"detection_id"?: string | null,"evidence_excerpt"?: string | null,"evidence_hash"?: string | null,"id"?: string,"justification"?: string | null,"key"?: string,"legal_basis"?: string,"provisional"?: boolean,"scope"?: string,"source_url"?: string | null,"status"?: string,"value"?: NonNullable<Json>
                  }
                  Relationships: [
                    {
      foreignKeyName: "legal_parameter_versions_detection_id_fkey"
      columns: ["detection_id"]
isOneToOne: false
      referencedRelation: "legal_change_detections"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "legal_parameter_versions_key_fkey"
      columns: ["key"]
isOneToOne: false
      referencedRelation: "legal_parameters"
      referencedColumns: ["key"]
    }
                  ]
                },"legal_parameters": {
                  Row: {
                    "affects": (string)[],"created_at": string,"key": string,"label": string,"unit": string | null,"value_kind": string
                  }
                  ComputedFields: never
                  Insert: {
                    "affects"?: (string)[],"created_at"?: string,"key": string,"label": string,"unit"?: string | null,"value_kind": string
                  }
                  Update: {
                    "affects"?: (string)[],"created_at"?: string,"key"?: string,"label"?: string,"unit"?: string | null,"value_kind"?: string
                  }
                  Relationships: [
                    
                  ]
                },"legal_source_snapshots": {
                  Row: {
                    "byte_size": number | null,"content_sha256": string,"extracted": NonNullable<Json>,"fetched_at": string,"http_status": number | null,"id": string,"item_ids": (string)[],"run_id": string | null,"source_id": string,"storage_path": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "byte_size"?: number | null,"content_sha256": string,"extracted"?: NonNullable<Json>,"fetched_at"?: string,"http_status"?: number | null,"id"?: string,"item_ids"?: (string)[],"run_id"?: string | null,"source_id": string,"storage_path"?: string | null
                  }
                  Update: {
                    "byte_size"?: number | null,"content_sha256"?: string,"extracted"?: NonNullable<Json>,"fetched_at"?: string,"http_status"?: number | null,"id"?: string,"item_ids"?: (string)[],"run_id"?: string | null,"source_id"?: string,"storage_path"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "legal_source_snapshots_source_id_fkey"
      columns: ["source_id"]
isOneToOne: false
      referencedRelation: "legal_sources"
      referencedColumns: ["id"]
    }
                  ]
                },"legal_sources": {
                  Row: {
                    "cadence": string,"consecutive_failures": number,"created_at": string,"doc_hosts": (string)[],"enabled": boolean,"failing_since": string | null,"id": string,"kind": string,"label": string,"last_error": string | null,"last_hash": string | null,"last_item_count": number | null,"last_ok_at": string | null,"last_run_at": string | null,"shape_since": string | null,"url": string
                  }
                  ComputedFields: never
                  Insert: {
                    "cadence": string,"consecutive_failures"?: number,"created_at"?: string,"doc_hosts"?: (string)[],"enabled"?: boolean,"failing_since"?: string | null,"id": string,"kind": string,"label": string,"last_error"?: string | null,"last_hash"?: string | null,"last_item_count"?: number | null,"last_ok_at"?: string | null,"last_run_at"?: string | null,"shape_since"?: string | null,"url": string
                  }
                  Update: {
                    "cadence"?: string,"consecutive_failures"?: number,"created_at"?: string,"doc_hosts"?: (string)[],"enabled"?: boolean,"failing_since"?: string | null,"id"?: string,"kind"?: string,"label"?: string,"last_error"?: string | null,"last_hash"?: string | null,"last_item_count"?: number | null,"last_ok_at"?: string | null,"last_run_at"?: string | null,"shape_since"?: string | null,"url"?: string
                  }
                  Relationships: [
                    
                  ]
                },"loyalty_members": {
                  Row: {
                    "cedula_hmac": string,"cedula_last3": string,"created_at": string,"id": string,"name": string,"recorded_by": string | null,"tenant_id": string,"withdrawn_at": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "cedula_hmac": string,"cedula_last3": string,"created_at"?: string,"id"?: string,"name": string,"recorded_by"?: string | null,"tenant_id"?: string,"withdrawn_at"?: string | null
                  }
                  Update: {
                    "cedula_hmac"?: string,"cedula_last3"?: string,"created_at"?: string,"id"?: string,"name"?: string,"recorded_by"?: string | null,"tenant_id"?: string,"withdrawn_at"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "loyalty_members_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"marketing_profile": {
                  Row: {
                    "active_networks": NonNullable<Json>,"audience": string | null,"goals": NonNullable<Json>,"never_say": NonNullable<Json>,"niche": string | null,"pillars": NonNullable<Json>,"signature_dishes": NonNullable<Json>,"team": NonNullable<Json>,"tenant_id": string,"updated_at": string,"updated_by": string | null,"voice": NonNullable<Json>
                  }
                  ComputedFields: never
                  Insert: {
                    "active_networks"?: NonNullable<Json>,"audience"?: string | null,"goals"?: NonNullable<Json>,"never_say"?: NonNullable<Json>,"niche"?: string | null,"pillars"?: NonNullable<Json>,"signature_dishes"?: NonNullable<Json>,"team"?: NonNullable<Json>,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null,"voice"?: NonNullable<Json>
                  }
                  Update: {
                    "active_networks"?: NonNullable<Json>,"audience"?: string | null,"goals"?: NonNullable<Json>,"never_say"?: NonNullable<Json>,"niche"?: string | null,"pillars"?: NonNullable<Json>,"signature_dishes"?: NonNullable<Json>,"team"?: NonNullable<Json>,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null,"voice"?: NonNullable<Json>
                  }
                  Relationships: [
                    {
      foreignKeyName: "marketing_profile_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: true
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"marketing_proposals": {
                  Row: {
                    "ai_label_confirmed": boolean,"ai_rejected_reason": string | null,"best_time": string | null,"brief_id": string,"business_reason": string | null,"chosen_at": string | null,"chosen_by": string | null,"created_at": string,"cta": string | null,"decided_by": string | null,"decline_reason": string | null,"edited_at": string | null,"edited_by": string | null,"effort": string | null,"evidence": NonNullable<Json>,"format": string | null,"hook": string | null,"id": string,"menu_item_id": string | null,"origin": string,"pillar": string | null,"platforms": (string)[],"post_text": string | null,"published_at": string | null,"result_metrics": Json | null,"rubric_score": number | null,"run_id": string | null,"script_outline": string | null,"status": string,"success_metric": string | null,"superseded_at": string | null,"tenant_id": string,"title": string,"variant_of": string | null,"why": string | null,"ai_proposal_snapshot": Json | null
                  }
                  ComputedFields: "ai_proposal_snapshot"
                  Insert: {
                    "ai_label_confirmed"?: boolean,"ai_rejected_reason"?: string | null,"best_time"?: string | null,"brief_id": string,"business_reason"?: string | null,"chosen_at"?: string | null,"chosen_by"?: string | null,"created_at"?: string,"cta"?: string | null,"decided_by"?: string | null,"decline_reason"?: string | null,"edited_at"?: string | null,"edited_by"?: string | null,"effort"?: string | null,"evidence"?: NonNullable<Json>,"format"?: string | null,"hook"?: string | null,"id"?: string,"menu_item_id"?: string | null,"origin"?: string,"pillar"?: string | null,"platforms"?: (string)[],"post_text"?: string | null,"published_at"?: string | null,"result_metrics"?: Json | null,"rubric_score"?: number | null,"run_id"?: string | null,"script_outline"?: string | null,"status"?: string,"success_metric"?: string | null,"superseded_at"?: string | null,"tenant_id"?: string,"title": string,"variant_of"?: string | null,"why"?: string | null
                  }
                  Update: {
                    "ai_label_confirmed"?: boolean,"ai_rejected_reason"?: string | null,"best_time"?: string | null,"brief_id"?: string,"business_reason"?: string | null,"chosen_at"?: string | null,"chosen_by"?: string | null,"created_at"?: string,"cta"?: string | null,"decided_by"?: string | null,"decline_reason"?: string | null,"edited_at"?: string | null,"edited_by"?: string | null,"effort"?: string | null,"evidence"?: NonNullable<Json>,"format"?: string | null,"hook"?: string | null,"id"?: string,"menu_item_id"?: string | null,"origin"?: string,"pillar"?: string | null,"platforms"?: (string)[],"post_text"?: string | null,"published_at"?: string | null,"result_metrics"?: Json | null,"rubric_score"?: number | null,"run_id"?: string | null,"script_outline"?: string | null,"status"?: string,"success_metric"?: string | null,"superseded_at"?: string | null,"tenant_id"?: string,"title"?: string,"variant_of"?: string | null,"why"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "marketing_proposals_brief_id_fkey"
      columns: ["brief_id"]
isOneToOne: false
      referencedRelation: "weekly_briefs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "marketing_proposals_menu_item_id_fkey"
      columns: ["menu_item_id"]
isOneToOne: false
      referencedRelation: "menu_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "marketing_proposals_run_id_fkey"
      columns: ["run_id"]
isOneToOne: false
      referencedRelation: "ai_runs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "marketing_proposals_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "marketing_proposals_variant_of_fkey"
      columns: ["variant_of"]
isOneToOne: false
      referencedRelation: "marketing_proposals"
      referencedColumns: ["id"]
    }
                  ]
                },"menu_categories": {
                  Row: {
                    "is_addon": boolean,"key": string,"label": string,"reservation_only": boolean,"sort_order": number,"translations": NonNullable<Json>
                  }
                  ComputedFields: never
                  Insert: {
                    "is_addon"?: boolean,"key": string,"label": string,"reservation_only"?: boolean,"sort_order"?: number,"translations"?: NonNullable<Json>
                  }
                  Update: {
                    "is_addon"?: boolean,"key"?: string,"label"?: string,"reservation_only"?: boolean,"sort_order"?: number,"translations"?: NonNullable<Json>
                  }
                  Relationships: [
                    
                  ]
                },"menu_item_allergens": {
                  Row: {
                    "allergen": Database["public"]['Enums']["allergen"],"menu_item_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "allergen": Database["public"]['Enums']["allergen"],"menu_item_id": string
                  }
                  Update: {
                    "allergen"?: Database["public"]['Enums']["allergen"],"menu_item_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "menu_item_allergens_menu_item_id_fkey"
      columns: ["menu_item_id"]
isOneToOne: false
      referencedRelation: "menu_items"
      referencedColumns: ["id"]
    }
                  ]
                },"menu_item_components": {
                  Row: {
                    "addable": boolean,"created_at": string,"default_included": boolean,"extra_price": number,"id": string,"inventory_item_id": string | null,"is_active": boolean,"layer_key": string | null,"max_extra": number,"menu_item_id": string,"name": string,"quantity_needed": number,"removable": boolean,"sort_order": number,"swap_group": string | null,"tenant_id": string,"translations": NonNullable<Json>,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "addable"?: boolean,"created_at"?: string,"default_included"?: boolean,"extra_price"?: number,"id"?: string,"inventory_item_id"?: string | null,"is_active"?: boolean,"layer_key"?: string | null,"max_extra"?: number,"menu_item_id": string,"name": string,"quantity_needed"?: number,"removable"?: boolean,"sort_order"?: number,"swap_group"?: string | null,"tenant_id"?: string,"translations"?: NonNullable<Json>,"updated_at"?: string
                  }
                  Update: {
                    "addable"?: boolean,"created_at"?: string,"default_included"?: boolean,"extra_price"?: number,"id"?: string,"inventory_item_id"?: string | null,"is_active"?: boolean,"layer_key"?: string | null,"max_extra"?: number,"menu_item_id"?: string,"name"?: string,"quantity_needed"?: number,"removable"?: boolean,"sort_order"?: number,"swap_group"?: string | null,"tenant_id"?: string,"translations"?: NonNullable<Json>,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "menu_item_components_inventory_item_id_fkey"
      columns: ["inventory_item_id"]
isOneToOne: false
      referencedRelation: "inventory_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "menu_item_components_menu_item_id_fkey"
      columns: ["menu_item_id"]
isOneToOne: false
      referencedRelation: "menu_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "menu_item_components_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"menu_item_models": {
                  Row: {
                    "created_at": string,"created_by": string | null,"id": string,"layer_offsets": NonNullable<Json>,"menu_item_id": string,"path": string,"size_kb": number,"tenant_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"id"?: string,"layer_offsets"?: NonNullable<Json>,"menu_item_id": string,"path": string,"size_kb": number,"tenant_id"?: string,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"id"?: string,"layer_offsets"?: NonNullable<Json>,"menu_item_id"?: string,"path"?: string,"size_kb"?: number,"tenant_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "menu_item_models_menu_item_id_fkey"
      columns: ["menu_item_id"]
isOneToOne: true
      referencedRelation: "menu_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "menu_item_models_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"menu_items": {
                  Row: {
                    "also_regular": boolean,"archived_at": string | null,"availability_note": string | null,"available_weekdays": (number)[] | null,"category": string,"combo_description": string | null,"combo_extra_price": number | null,"created_at": string,"description": string | null,"id": string,"image_url": string | null,"is_active": boolean,"is_alcohol": boolean,"name": string,"price": number | null,"sort_order": number,"sri_code": string | null,"target_batch": number,"tax_category": string,"translate_name": boolean,"translation_pending": boolean,"translations": NonNullable<Json>,"translations_auto": NonNullable<Json>,"updated_at": string,"variant_title": string | null,"variants": Json | null,"weight_grams": number | null
                  }
                  ComputedFields: never
                  Insert: {
                    "also_regular"?: boolean,"archived_at"?: string | null,"availability_note"?: string | null,"available_weekdays"?: (number)[] | null,"category": string,"combo_description"?: string | null,"combo_extra_price"?: number | null,"created_at"?: string,"description"?: string | null,"id"?: string,"image_url"?: string | null,"is_active"?: boolean,"is_alcohol"?: boolean,"name": string,"price"?: number | null,"sort_order"?: number,"sri_code"?: string | null,"target_batch"?: number,"tax_category"?: string,"translate_name"?: boolean,"translation_pending"?: boolean,"translations"?: NonNullable<Json>,"translations_auto"?: NonNullable<Json>,"updated_at"?: string,"variant_title"?: string | null,"variants"?: Json | null,"weight_grams"?: number | null
                  }
                  Update: {
                    "also_regular"?: boolean,"archived_at"?: string | null,"availability_note"?: string | null,"available_weekdays"?: (number)[] | null,"category"?: string,"combo_description"?: string | null,"combo_extra_price"?: number | null,"created_at"?: string,"description"?: string | null,"id"?: string,"image_url"?: string | null,"is_active"?: boolean,"is_alcohol"?: boolean,"name"?: string,"price"?: number | null,"sort_order"?: number,"sri_code"?: string | null,"target_batch"?: number,"tax_category"?: string,"translate_name"?: boolean,"translation_pending"?: boolean,"translations"?: NonNullable<Json>,"translations_auto"?: NonNullable<Json>,"updated_at"?: string,"variant_title"?: string | null,"variants"?: Json | null,"weight_grams"?: number | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "menu_items_category_fkey"
      columns: ["category"]
isOneToOne: false
      referencedRelation: "menu_categories"
      referencedColumns: ["key"]
    }
                  ]
                },"mkt_saved_queries": {
                  Row: {
                    "archived_at": string | null,"created_at": string,"created_by": string | null,"date_from": string | null,"date_to": string | null,"dimensions": (string)[],"filters": NonNullable<Json>,"id": string,"metrics": (string)[],"name": string,"tenant_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "archived_at"?: string | null,"created_at"?: string,"created_by"?: string | null,"date_from"?: string | null,"date_to"?: string | null,"dimensions": (string)[],"filters"?: NonNullable<Json>,"id"?: string,"metrics": (string)[],"name": string,"tenant_id"?: string,"updated_at"?: string
                  }
                  Update: {
                    "archived_at"?: string | null,"created_at"?: string,"created_by"?: string | null,"date_from"?: string | null,"date_to"?: string | null,"dimensions"?: (string)[],"filters"?: NonNullable<Json>,"id"?: string,"metrics"?: (string)[],"name"?: string,"tenant_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "mkt_saved_queries_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"module_switches": {
                  Row: {
                    "enabled": boolean,"key": string,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "enabled"?: boolean,"key": string,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "enabled"?: boolean,"key"?: string,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "module_switches_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"online_payments": {
                  Row: {
                    "amount_cents": number,"authorization_code": string | null,"card_brand": string | null,"card_type": string | null,"client_tx_id": string,"confirmed_at": string | null,"created_at": string,"id": string,"last_digits": string | null,"message": string | null,"order_id": string,"provider": string,"provider_tx_id": number | null,"reverse_attempts": number,"reverse_due_at": string | null,"reverse_error": string | null,"status": string,"tenant_id": string,"voided_at": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "amount_cents": number,"authorization_code"?: string | null,"card_brand"?: string | null,"card_type"?: string | null,"client_tx_id": string,"confirmed_at"?: string | null,"created_at"?: string,"id"?: string,"last_digits"?: string | null,"message"?: string | null,"order_id": string,"provider"?: string,"provider_tx_id"?: number | null,"reverse_attempts"?: number,"reverse_due_at"?: string | null,"reverse_error"?: string | null,"status"?: string,"tenant_id"?: string,"voided_at"?: string | null
                  }
                  Update: {
                    "amount_cents"?: number,"authorization_code"?: string | null,"card_brand"?: string | null,"card_type"?: string | null,"client_tx_id"?: string,"confirmed_at"?: string | null,"created_at"?: string,"id"?: string,"last_digits"?: string | null,"message"?: string | null,"order_id"?: string,"provider"?: string,"provider_tx_id"?: number | null,"reverse_attempts"?: number,"reverse_due_at"?: string | null,"reverse_error"?: string | null,"status"?: string,"tenant_id"?: string,"voided_at"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "online_payments_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "order_history"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "online_payments_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "online_payments_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"order_action_reasons": {
                  Row: {
                    "action": string,"code": string,"needs_note": boolean,"sort_order": number
                  }
                  ComputedFields: never
                  Insert: {
                    "action": string,"code": string,"needs_note"?: boolean,"sort_order"?: number
                  }
                  Update: {
                    "action"?: string,"code"?: string,"needs_note"?: boolean,"sort_order"?: number
                  }
                  Relationships: [
                    
                  ]
                },"order_adjustments": {
                  Row: {
                    "amount": number,"authorized_by": string,"closed_at": string | null,"cost": number,"created_at": string,"id": string,"item_snapshot": NonNullable<Json>,"kind": string,"note": string | null,"order_id": string,"order_item_id": string | null,"quantity": number,"reason_code": string,"refund_request_id": string | null,"service_share": number,"status": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount"?: number,"authorized_by": string,"closed_at"?: string | null,"cost"?: number,"created_at"?: string,"id"?: string,"item_snapshot": NonNullable<Json>,"kind": string,"note"?: string | null,"order_id": string,"order_item_id"?: string | null,"quantity": number,"reason_code": string,"refund_request_id"?: string | null,"service_share"?: number,"status"?: string,"tenant_id"?: string
                  }
                  Update: {
                    "amount"?: number,"authorized_by"?: string,"closed_at"?: string | null,"cost"?: number,"created_at"?: string,"id"?: string,"item_snapshot"?: NonNullable<Json>,"kind"?: string,"note"?: string | null,"order_id"?: string,"order_item_id"?: string | null,"quantity"?: number,"reason_code"?: string,"refund_request_id"?: string | null,"service_share"?: number,"status"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "order_adjustments_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "order_history"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_adjustments_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_adjustments_order_item_id_fkey"
      columns: ["order_item_id"]
isOneToOne: false
      referencedRelation: "order_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_adjustments_order_item_id_fkey"
      columns: ["order_item_id"]
isOneToOne: false
      referencedRelation: "order_items_sold"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_adjustments_refund_request_id_fkey"
      columns: ["refund_request_id"]
isOneToOne: false
      referencedRelation: "refund_requests"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_adjustments_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"order_delivery": {
                  Row: {
                    "accuracy_m": number | null,"cell_id": string | null,"coords_cleared_at": string | null,"created_at": string,"delivered_at": string | null,"dispatched_at": string | null,"distance_km": number | null,"driver_cost": number | null,"driver_id": string | null,"driver_paid_at": string | null,"lat": number | null,"lng": number | null,"order_id": string,"source": string | null,"tenant_id": string,"zone_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "accuracy_m"?: number | null,"cell_id"?: string | null,"coords_cleared_at"?: string | null,"created_at"?: string,"delivered_at"?: string | null,"dispatched_at"?: string | null,"distance_km"?: number | null,"driver_cost"?: number | null,"driver_id"?: string | null,"driver_paid_at"?: string | null,"lat"?: number | null,"lng"?: number | null,"order_id": string,"source"?: string | null,"tenant_id"?: string,"zone_id"?: string | null
                  }
                  Update: {
                    "accuracy_m"?: number | null,"cell_id"?: string | null,"coords_cleared_at"?: string | null,"created_at"?: string,"delivered_at"?: string | null,"dispatched_at"?: string | null,"distance_km"?: number | null,"driver_cost"?: number | null,"driver_id"?: string | null,"driver_paid_at"?: string | null,"lat"?: number | null,"lng"?: number | null,"order_id"?: string,"source"?: string | null,"tenant_id"?: string,"zone_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "order_delivery_driver_id_fkey"
      columns: ["driver_id"]
isOneToOne: false
      referencedRelation: "delivery_drivers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_delivery_order_id_fkey"
      columns: ["order_id"]
isOneToOne: true
      referencedRelation: "order_history"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_delivery_order_id_fkey"
      columns: ["order_id"]
isOneToOne: true
      referencedRelation: "orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_delivery_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_delivery_zone_id_fkey"
      columns: ["zone_id"]
isOneToOne: false
      referencedRelation: "delivery_zones"
      referencedColumns: ["id"]
    }
                  ]
                },"order_events": {
                  Row: {
                    "actor": string | null,"at": string,"cash_session_id": string | null,"event": string,"from_payment": Database["public"]['Enums']["payment_status"] | null,"from_status": Database["public"]['Enums']["order_status"] | null,"id": number,"note": string | null,"order_id": string,"payment_method": string | null,"reason_code": string | null,"to_payment": Database["public"]['Enums']["payment_status"] | null,"to_status": Database["public"]['Enums']["order_status"] | null,"total": number | null
                  }
                  ComputedFields: never
                  Insert: {
                    "actor"?: string | null,"at"?: string,"cash_session_id"?: string | null,"event": string,"from_payment"?: Database["public"]['Enums']["payment_status"] | null,"from_status"?: Database["public"]['Enums']["order_status"] | null,"id"?: never,"note"?: string | null,"order_id": string,"payment_method"?: string | null,"reason_code"?: string | null,"to_payment"?: Database["public"]['Enums']["payment_status"] | null,"to_status"?: Database["public"]['Enums']["order_status"] | null,"total"?: number | null
                  }
                  Update: {
                    "actor"?: string | null,"at"?: string,"cash_session_id"?: string | null,"event"?: string,"from_payment"?: Database["public"]['Enums']["payment_status"] | null,"from_status"?: Database["public"]['Enums']["order_status"] | null,"id"?: never,"note"?: string | null,"order_id"?: string,"payment_method"?: string | null,"reason_code"?: string | null,"to_payment"?: Database["public"]['Enums']["payment_status"] | null,"to_status"?: Database["public"]['Enums']["order_status"] | null,"total"?: number | null
                  }
                  Relationships: [
                    
                  ]
                },"order_item_modifiers": {
                  Row: {
                    "action": string,"component_id": string | null,"created_at": string,"id": number,"inventory_item_id": string | null,"name": string,"order_item_id": string,"price_delta": number,"quantity_delta": number
                  }
                  ComputedFields: never
                  Insert: {
                    "action": string,"component_id"?: string | null,"created_at"?: string,"id"?: never,"inventory_item_id"?: string | null,"name": string,"order_item_id": string,"price_delta"?: number,"quantity_delta"?: number
                  }
                  Update: {
                    "action"?: string,"component_id"?: string | null,"created_at"?: string,"id"?: never,"inventory_item_id"?: string | null,"name"?: string,"order_item_id"?: string,"price_delta"?: number,"quantity_delta"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "order_item_modifiers_component_id_fkey"
      columns: ["component_id"]
isOneToOne: false
      referencedRelation: "menu_item_components"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_item_modifiers_order_item_id_fkey"
      columns: ["order_item_id"]
isOneToOne: false
      referencedRelation: "order_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_item_modifiers_order_item_id_fkey"
      columns: ["order_item_id"]
isOneToOne: false
      referencedRelation: "order_items_sold"
      referencedColumns: ["id"]
    }
                  ]
                },"order_items": {
                  Row: {
                    "allergens": (Database["public"]['Enums']["allergen"])[],"combo": boolean,"created_at": string,"id": string,"line_kind": string,"menu_item_id": string | null,"modifiers_label": string | null,"name": string,"notes": string | null,"order_id": string,"parent_item_id": string | null,"preordered": boolean,"prepaid": number,"quantity": number,"subtotal": number,"unit_price": number,"variant_key": string | null,"variant_label": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "allergens"?: (Database["public"]['Enums']["allergen"])[],"combo"?: boolean,"created_at"?: string,"id"?: string,"line_kind"?: string,"menu_item_id"?: string | null,"modifiers_label"?: string | null,"name": string,"notes"?: string | null,"order_id": string,"parent_item_id"?: string | null,"preordered"?: boolean,"prepaid"?: number,"quantity"?: number,"subtotal"?: number,"unit_price"?: number,"variant_key"?: string | null,"variant_label"?: string | null
                  }
                  Update: {
                    "allergens"?: (Database["public"]['Enums']["allergen"])[],"combo"?: boolean,"created_at"?: string,"id"?: string,"line_kind"?: string,"menu_item_id"?: string | null,"modifiers_label"?: string | null,"name"?: string,"notes"?: string | null,"order_id"?: string,"parent_item_id"?: string | null,"preordered"?: boolean,"prepaid"?: number,"quantity"?: number,"subtotal"?: number,"unit_price"?: number,"variant_key"?: string | null,"variant_label"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "order_items_menu_item_id_fkey"
      columns: ["menu_item_id"]
isOneToOne: false
      referencedRelation: "menu_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_items_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "order_history"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_items_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_items_parent_item_id_fkey"
      columns: ["parent_item_id"]
isOneToOne: false
      referencedRelation: "order_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_items_parent_item_id_fkey"
      columns: ["parent_item_id"]
isOneToOne: false
      referencedRelation: "order_items_sold"
      referencedColumns: ["id"]
    }
                  ]
                },"order_refunds": {
                  Row: {
                    "amount": number,"authorized_by": string,"cash_movement_id": string | null,"cash_session_id": string | null,"created_at": string,"id": string,"kind": string,"method": string,"note": string | null,"order_id": string,"reason_code": string,"requested_by": string | null,"tenant_id": string,"order_refund_service": number | null
                  }
                  ComputedFields: "order_refund_service"
                  Insert: {
                    "amount": number,"authorized_by": string,"cash_movement_id"?: string | null,"cash_session_id"?: string | null,"created_at"?: string,"id"?: string,"kind"?: string,"method": string,"note"?: string | null,"order_id": string,"reason_code": string,"requested_by"?: string | null,"tenant_id"?: string
                  }
                  Update: {
                    "amount"?: number,"authorized_by"?: string,"cash_movement_id"?: string | null,"cash_session_id"?: string | null,"created_at"?: string,"id"?: string,"kind"?: string,"method"?: string,"note"?: string | null,"order_id"?: string,"reason_code"?: string,"requested_by"?: string | null,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "order_refunds_cash_movement_id_fkey"
      columns: ["cash_movement_id"]
isOneToOne: false
      referencedRelation: "cash_movements"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_refunds_cash_session_id_fkey"
      columns: ["cash_session_id"]
isOneToOne: false
      referencedRelation: "cash_sessions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_refunds_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "order_history"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_refunds_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_refunds_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"orders": {
                  Row: {
                    "address": string | null,"allergy_notes": string | null,"anonymized_at": string | null,"billing_address": string | null,"billing_email": string | null,"billing_id": string | null,"billing_name": string | null,"billing_type": Database["public"]['Enums']["billing_type"],"branch_id": string,"cancel_kind": string | null,"cancel_reason_code": string | null,"cancelled_by": string | null,"cash_session_id": string | null,"channel": string | null,"client_ref": string | null,"consent_at": string | null,"consent_version": string | null,"created_at": string,"created_by": string | null,"customer_id": string | null,"customer_name": string,"customer_phone": string | null,"delivery_distance_km": number | null,"delivery_fee": number,"delivery_fee_source": string | null,"delivery_reference": string | null,"health_consent_at": string | null,"id": string,"items_revision": number,"loyalty_member_id": string | null,"not_picked_up_at": string | null,"notes": string | null,"online_payment": boolean,"order_type": Database["public"]['Enums']["order_type"],"paid_at": string | null,"paid_by": string | null,"payment_method": Database["public"]['Enums']["payment_method"],"payment_receipt_url": string | null,"payment_status": Database["public"]['Enums']["payment_status"],"payment_verified_at": string | null,"people_count": number | null,"receipt_deadline_at": string | null,"reservation_account_id": string | null,"reservation_at": string | null,"service_charge": number,"state_changed_at": string | null,"status": Database["public"]['Enums']["order_status"],"stock_consumed": Json | null,"stock_deferred": boolean,"stock_restored_at": string | null,"subtotal": number,"table_number": number | null,"total": number,"order_accepts_items": boolean | null,"order_can_undo": boolean | null,"order_cash_collected": number | null,"order_delivered_paid": boolean | null,"order_invoice_badge": Json | null,"order_items_blocker": string | null,"order_kitchen_started": boolean | null,"order_net_sale": number | null,"order_online_reverse": string | null,"order_payment_fix_case": string | null,"order_receipt_deadline": string | null,"order_receipt_missing": boolean | null,"order_refund_request": Json | null,"order_removal_blocker": string | null,"order_sale_at": string | null,"order_service_collected": number | null,"order_visible_without_history": boolean | null,"order_was_delivered": boolean | null
                  }
                  ComputedFields: "order_accepts_items" | "order_can_undo" | "order_cash_collected" | "order_delivered_paid" | "order_invoice_badge" | "order_items_blocker" | "order_kitchen_started" | "order_net_sale" | "order_online_reverse" | "order_payment_fix_case" | "order_receipt_deadline" | "order_receipt_missing" | "order_refund_request" | "order_removal_blocker" | "order_sale_at" | "order_service_collected" | "order_visible_without_history" | "order_was_delivered"
                  Insert: {
                    "address"?: string | null,"allergy_notes"?: string | null,"anonymized_at"?: string | null,"billing_address"?: string | null,"billing_email"?: string | null,"billing_id"?: string | null,"billing_name"?: string | null,"billing_type"?: Database["public"]['Enums']["billing_type"],"branch_id"?: string,"cancel_kind"?: string | null,"cancel_reason_code"?: string | null,"cancelled_by"?: string | null,"cash_session_id"?: string | null,"channel"?: string | null,"client_ref"?: string | null,"consent_at"?: string | null,"consent_version"?: string | null,"created_at"?: string,"created_by"?: string | null,"customer_id"?: string | null,"customer_name": string,"customer_phone"?: string | null,"delivery_distance_km"?: number | null,"delivery_fee"?: number,"delivery_fee_source"?: string | null,"delivery_reference"?: string | null,"health_consent_at"?: string | null,"id"?: string,"items_revision"?: number,"loyalty_member_id"?: string | null,"not_picked_up_at"?: string | null,"notes"?: string | null,"online_payment"?: boolean,"order_type"?: Database["public"]['Enums']["order_type"],"paid_at"?: string | null,"paid_by"?: string | null,"payment_method"?: Database["public"]['Enums']["payment_method"],"payment_receipt_url"?: string | null,"payment_status"?: Database["public"]['Enums']["payment_status"],"payment_verified_at"?: string | null,"people_count"?: number | null,"receipt_deadline_at"?: string | null,"reservation_account_id"?: string | null,"reservation_at"?: string | null,"service_charge"?: number,"state_changed_at"?: string | null,"status"?: Database["public"]['Enums']["order_status"],"stock_consumed"?: Json | null,"stock_deferred"?: boolean,"stock_restored_at"?: string | null,"subtotal"?: number,"table_number"?: number | null,"total"?: number
                  }
                  Update: {
                    "address"?: string | null,"allergy_notes"?: string | null,"anonymized_at"?: string | null,"billing_address"?: string | null,"billing_email"?: string | null,"billing_id"?: string | null,"billing_name"?: string | null,"billing_type"?: Database["public"]['Enums']["billing_type"],"branch_id"?: string,"cancel_kind"?: string | null,"cancel_reason_code"?: string | null,"cancelled_by"?: string | null,"cash_session_id"?: string | null,"channel"?: string | null,"client_ref"?: string | null,"consent_at"?: string | null,"consent_version"?: string | null,"created_at"?: string,"created_by"?: string | null,"customer_id"?: string | null,"customer_name"?: string,"customer_phone"?: string | null,"delivery_distance_km"?: number | null,"delivery_fee"?: number,"delivery_fee_source"?: string | null,"delivery_reference"?: string | null,"health_consent_at"?: string | null,"id"?: string,"items_revision"?: number,"loyalty_member_id"?: string | null,"not_picked_up_at"?: string | null,"notes"?: string | null,"online_payment"?: boolean,"order_type"?: Database["public"]['Enums']["order_type"],"paid_at"?: string | null,"paid_by"?: string | null,"payment_method"?: Database["public"]['Enums']["payment_method"],"payment_receipt_url"?: string | null,"payment_status"?: Database["public"]['Enums']["payment_status"],"payment_verified_at"?: string | null,"people_count"?: number | null,"receipt_deadline_at"?: string | null,"reservation_account_id"?: string | null,"reservation_at"?: string | null,"service_charge"?: number,"state_changed_at"?: string | null,"status"?: Database["public"]['Enums']["order_status"],"stock_consumed"?: Json | null,"stock_deferred"?: boolean,"stock_restored_at"?: string | null,"subtotal"?: number,"table_number"?: number | null,"total"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "orders_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "orders_cash_session_id_fkey"
      columns: ["cash_session_id"]
isOneToOne: false
      referencedRelation: "cash_sessions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "orders_loyalty_member_id_fkey"
      columns: ["loyalty_member_id"]
isOneToOne: false
      referencedRelation: "loyalty_members"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "orders_reservation_account_id_fkey"
      columns: ["reservation_account_id"]
isOneToOne: false
      referencedRelation: "reservation_accounts"
      referencedColumns: ["id"]
    }
                  ]
                },"org_unit_kinds": {
                  Row: {
                    "created_at": string,"id": string,"name": string,"sort_order": number,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: string,"name": string,"sort_order"?: number,"tenant_id"?: string
                  }
                  Update: {
                    "created_at"?: string,"id"?: string,"name"?: string,"sort_order"?: number,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "org_unit_kinds_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"org_units": {
                  Row: {
                    "created_at": string,"id": string,"kind_id": string,"name": string,"parent_id": string | null,"path": unknown,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: string,"kind_id": string,"name": string,"parent_id"?: string | null,"path": unknown,"tenant_id"?: string
                  }
                  Update: {
                    "created_at"?: string,"id"?: string,"kind_id"?: string,"name"?: string,"parent_id"?: string | null,"path"?: unknown,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "org_units_kind_id_fkey"
      columns: ["kind_id"]
isOneToOne: false
      referencedRelation: "org_unit_kinds"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "org_units_parent_id_fkey"
      columns: ["parent_id"]
isOneToOne: false
      referencedRelation: "org_units"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "org_units_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"panel_access_signals": {
                  Row: {
                    "tenant_id": string,"updated_at": string,"user_id": string,"version": number
                  }
                  ComputedFields: never
                  Insert: {
                    "tenant_id"?: string,"updated_at"?: string,"user_id": string,"version"?: number
                  }
                  Update: {
                    "tenant_id"?: string,"updated_at"?: string,"user_id"?: string,"version"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "panel_access_signals_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"payment_settings": {
                  Row: {
                    "account_number": string,"account_type": string,"bank": string,"card_on_site": boolean,"card_online": boolean,"cash_on_delivery": boolean,"cash_on_pickup": boolean,"email": string | null,"holder_id": string | null,"holder_name": string,"id": number,"show_holder_id": boolean,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "account_number": string,"account_type": string,"bank": string,"card_on_site"?: boolean,"card_online"?: boolean,"cash_on_delivery"?: boolean,"cash_on_pickup"?: boolean,"email"?: string | null,"holder_id"?: string | null,"holder_name": string,"id"?: number,"show_holder_id"?: boolean,"updated_at"?: string
                  }
                  Update: {
                    "account_number"?: string,"account_type"?: string,"bank"?: string,"card_on_site"?: boolean,"card_online"?: boolean,"cash_on_delivery"?: boolean,"cash_on_pickup"?: boolean,"email"?: string | null,"holder_id"?: string | null,"holder_name"?: string,"id"?: number,"show_holder_id"?: boolean,"updated_at"?: string
                  }
                  Relationships: [
                    
                  ]
                },"payroll_adjustments": {
                  Row: {
                    "amount": number,"created_at": string,"created_by": string | null,"employee_id": string,"id": string,"kind": string,"note": string,"run_id": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount": number,"created_at"?: string,"created_by"?: string | null,"employee_id": string,"id"?: string,"kind": string,"note": string,"run_id": string,"tenant_id"?: string
                  }
                  Update: {
                    "amount"?: number,"created_at"?: string,"created_by"?: string | null,"employee_id"?: string,"id"?: string,"kind"?: string,"note"?: string,"run_id"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "payroll_adjustments_employee_id_fkey"
      columns: ["employee_id"]
isOneToOne: false
      referencedRelation: "employees"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "payroll_adjustments_run_id_fkey"
      columns: ["run_id"]
isOneToOne: false
      referencedRelation: "payroll_runs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "payroll_adjustments_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"payroll_lines": {
                  Row: {
                    "amount": number,"concept": string,"formula": string,"id": string,"position": number,"quantity": number | null,"side": string,"slip_id": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount": number,"concept": string,"formula": string,"id"?: string,"position": number,"quantity"?: number | null,"side": string,"slip_id": string,"tenant_id"?: string
                  }
                  Update: {
                    "amount"?: number,"concept"?: string,"formula"?: string,"id"?: string,"position"?: number,"quantity"?: number | null,"side"?: string,"slip_id"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "payroll_lines_slip_id_fkey"
      columns: ["slip_id"]
isOneToOne: false
      referencedRelation: "payroll_slips"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "payroll_lines_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"payroll_runs": {
                  Row: {
                    "approved_at": string | null,"approved_by": string | null,"blockers": NonNullable<Json>,"calculated_at": string | null,"calculated_by": string | null,"closed_at": string | null,"closed_by": string | null,"created_at": string,"created_by": string | null,"id": string,"inputs_fingerprint": string | null,"params": NonNullable<Json>,"period": string,"reviewed_at": string | null,"reviewed_by": string | null,"status": string,"tenant_id": string,"warnings": NonNullable<Json>
                  }
                  ComputedFields: never
                  Insert: {
                    "approved_at"?: string | null,"approved_by"?: string | null,"blockers"?: NonNullable<Json>,"calculated_at"?: string | null,"calculated_by"?: string | null,"closed_at"?: string | null,"closed_by"?: string | null,"created_at"?: string,"created_by"?: string | null,"id"?: string,"inputs_fingerprint"?: string | null,"params"?: NonNullable<Json>,"period": string,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"status"?: string,"tenant_id"?: string,"warnings"?: NonNullable<Json>
                  }
                  Update: {
                    "approved_at"?: string | null,"approved_by"?: string | null,"blockers"?: NonNullable<Json>,"calculated_at"?: string | null,"calculated_by"?: string | null,"closed_at"?: string | null,"closed_by"?: string | null,"created_at"?: string,"created_by"?: string | null,"id"?: string,"inputs_fingerprint"?: string | null,"params"?: NonNullable<Json>,"period"?: string,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"status"?: string,"tenant_id"?: string,"warnings"?: NonNullable<Json>
                  }
                  Relationships: [
                    {
      foreignKeyName: "payroll_runs_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"payroll_slips": {
                  Row: {
                    "blockers": NonNullable<Json>,"branch_id": string,"deduction_total": number,"employee_id": string,"employer_cost": number,"gross": number,"id": string,"income_tax": number,"income_total": number,"net": number,"paid_days": number,"run_id": string,"snapshot": NonNullable<Json>,"taxable": number,"tenant_id": string,"warnings": NonNullable<Json>
                  }
                  ComputedFields: never
                  Insert: {
                    "blockers"?: NonNullable<Json>,"branch_id": string,"deduction_total": number,"employee_id": string,"employer_cost": number,"gross": number,"id"?: string,"income_tax"?: number,"income_total": number,"net": number,"paid_days": number,"run_id": string,"snapshot": NonNullable<Json>,"taxable": number,"tenant_id"?: string,"warnings"?: NonNullable<Json>
                  }
                  Update: {
                    "blockers"?: NonNullable<Json>,"branch_id"?: string,"deduction_total"?: number,"employee_id"?: string,"employer_cost"?: number,"gross"?: number,"id"?: string,"income_tax"?: number,"income_total"?: number,"net"?: number,"paid_days"?: number,"run_id"?: string,"snapshot"?: NonNullable<Json>,"taxable"?: number,"tenant_id"?: string,"warnings"?: NonNullable<Json>
                  }
                  Relationships: [
                    {
      foreignKeyName: "payroll_slips_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "payroll_slips_employee_id_fkey"
      columns: ["employee_id"]
isOneToOne: false
      referencedRelation: "employees"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "payroll_slips_run_id_fkey"
      columns: ["run_id"]
isOneToOne: false
      referencedRelation: "payroll_runs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "payroll_slips_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"permissions": {
                  Row: {
                    "area": string,"key": string,"sort_order": number
                  }
                  ComputedFields: never
                  Insert: {
                    "area": string,"key": string,"sort_order"?: number
                  }
                  Update: {
                    "area"?: string,"key"?: string,"sort_order"?: number
                  }
                  Relationships: [
                    
                  ]
                },"platform_admins": {
                  Row: {
                    "added_at": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "added_at"?: string,"user_id": string
                  }
                  Update: {
                    "added_at"?: string,"user_id"?: string
                  }
                  Relationships: [
                    
                  ]
                },"profile_allergens": {
                  Row: {
                    "allergens": (Database["public"]['Enums']["allergen"])[],"consented_at": string,"updated_at": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "allergens": (Database["public"]['Enums']["allergen"])[],"consented_at"?: string,"updated_at"?: string,"user_id": string
                  }
                  Update: {
                    "allergens"?: (Database["public"]['Enums']["allergen"])[],"consented_at"?: string,"updated_at"?: string,"user_id"?: string
                  }
                  Relationships: [
                    
                  ]
                },"profiles": {
                  Row: {
                    "cedula": string | null,"consent_at": string | null,"consent_version": string | null,"created_at": string,"email": string | null,"full_name": string | null,"id": string,"phone": string | null,"role": Database["public"]['Enums']["profile_role"],"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "cedula"?: string | null,"consent_at"?: string | null,"consent_version"?: string | null,"created_at"?: string,"email"?: string | null,"full_name"?: string | null,"id": string,"phone"?: string | null,"role"?: Database["public"]['Enums']["profile_role"],"updated_at"?: string
                  }
                  Update: {
                    "cedula"?: string | null,"consent_at"?: string | null,"consent_version"?: string | null,"created_at"?: string,"email"?: string | null,"full_name"?: string | null,"id"?: string,"phone"?: string | null,"role"?: Database["public"]['Enums']["profile_role"],"updated_at"?: string
                  }
                  Relationships: [
                    
                  ]
                },"profit_sharing_lines": {
                  Row: {
                    "days_effective": number,"days_worked": number,"days_x_dependents": number,"dependents": number,"employee_id": string,"id": string,"net_to_pay": number,"run_id": string,"sd_compensation": number,"sd_components": NonNullable<Json>,"sd_income": number,"sd_months": number,"sd_target": number,"share_days": number,"share_dependents": number,"share_total": number,"snapshot": NonNullable<Json>,"tenant_id": string,"warnings": NonNullable<Json>
                  }
                  ComputedFields: never
                  Insert: {
                    "days_effective"?: number,"days_worked"?: number,"days_x_dependents"?: number,"dependents"?: number,"employee_id": string,"id"?: string,"net_to_pay"?: number,"run_id": string,"sd_compensation"?: number,"sd_components"?: NonNullable<Json>,"sd_income"?: number,"sd_months"?: number,"sd_target"?: number,"share_days"?: number,"share_dependents"?: number,"share_total"?: number,"snapshot": NonNullable<Json>,"tenant_id"?: string,"warnings"?: NonNullable<Json>
                  }
                  Update: {
                    "days_effective"?: number,"days_worked"?: number,"days_x_dependents"?: number,"dependents"?: number,"employee_id"?: string,"id"?: string,"net_to_pay"?: number,"run_id"?: string,"sd_compensation"?: number,"sd_components"?: NonNullable<Json>,"sd_income"?: number,"sd_months"?: number,"sd_target"?: number,"share_days"?: number,"share_dependents"?: number,"share_total"?: number,"snapshot"?: NonNullable<Json>,"tenant_id"?: string,"warnings"?: NonNullable<Json>
                  }
                  Relationships: [
                    {
      foreignKeyName: "profit_sharing_lines_employee_id_fkey"
      columns: ["employee_id"]
isOneToOne: false
      referencedRelation: "employees"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "profit_sharing_lines_run_id_fkey"
      columns: ["run_id"]
isOneToOne: false
      referencedRelation: "profit_sharing_runs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "profit_sharing_lines_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"profit_sharing_runs": {
                  Row: {
                    "approved_at": string | null,"approved_by": string | null,"calculated_at": string | null,"calculated_by": string | null,"created_at": string,"created_by": string | null,"dignified_cap": number | null,"dignified_total": number,"dignified_wage": number | null,"fiscal_year": number,"id": string,"inputs_fingerprint": string | null,"keeps_books": boolean,"legal_entity_id": string,"notes": NonNullable<Json>,"paid_at": string | null,"paid_by": string | null,"paid_on": string | null,"params": NonNullable<Json>,"participation_total": number,"pool_days": number,"pool_dependents": number,"profit_base": number,"profit_source_note": string,"reviewed_at": string | null,"reviewed_by": string | null,"status": string,"tenant_id": string,"total_days": number,"total_days_dependents": number,"warnings": NonNullable<Json>
                  }
                  ComputedFields: never
                  Insert: {
                    "approved_at"?: string | null,"approved_by"?: string | null,"calculated_at"?: string | null,"calculated_by"?: string | null,"created_at"?: string,"created_by"?: string | null,"dignified_cap"?: number | null,"dignified_total"?: number,"dignified_wage"?: number | null,"fiscal_year": number,"id"?: string,"inputs_fingerprint"?: string | null,"keeps_books"?: boolean,"legal_entity_id": string,"notes"?: NonNullable<Json>,"paid_at"?: string | null,"paid_by"?: string | null,"paid_on"?: string | null,"params"?: NonNullable<Json>,"participation_total"?: number,"pool_days"?: number,"pool_dependents"?: number,"profit_base": number,"profit_source_note": string,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"status"?: string,"tenant_id"?: string,"total_days"?: number,"total_days_dependents"?: number,"warnings"?: NonNullable<Json>
                  }
                  Update: {
                    "approved_at"?: string | null,"approved_by"?: string | null,"calculated_at"?: string | null,"calculated_by"?: string | null,"created_at"?: string,"created_by"?: string | null,"dignified_cap"?: number | null,"dignified_total"?: number,"dignified_wage"?: number | null,"fiscal_year"?: number,"id"?: string,"inputs_fingerprint"?: string | null,"keeps_books"?: boolean,"legal_entity_id"?: string,"notes"?: NonNullable<Json>,"paid_at"?: string | null,"paid_by"?: string | null,"paid_on"?: string | null,"params"?: NonNullable<Json>,"participation_total"?: number,"pool_days"?: number,"pool_dependents"?: number,"profit_base"?: number,"profit_source_note"?: string,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"status"?: string,"tenant_id"?: string,"total_days"?: number,"total_days_dependents"?: number,"warnings"?: NonNullable<Json>
                  }
                  Relationships: [
                    {
      foreignKeyName: "profit_sharing_runs_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: false
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "profit_sharing_runs_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"proposal_media": {
                  Row: {
                    "bytes": number | null,"cost_usd": number,"created_at": string,"discard_reason": string | null,"discarded_at": string | null,"discarded_by": string | null,"error_note": string | null,"file_removed_at": string | null,"finished_at": string | null,"id": string,"kind": string,"looks_real": boolean,"looks_real_at": string | null,"looks_real_by": string | null,"made_with_ai": boolean,"mime": string | null,"model": string | null,"prompt": string,"proposal_id": string,"requested_by": string | null,"run_id": string | null,"scene_index": number | null,"source_photo_url": string | null,"status": string,"storage_path": string | null,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "bytes"?: number | null,"cost_usd"?: number,"created_at"?: string,"discard_reason"?: string | null,"discarded_at"?: string | null,"discarded_by"?: string | null,"error_note"?: string | null,"file_removed_at"?: string | null,"finished_at"?: string | null,"id"?: string,"kind": string,"looks_real"?: boolean,"looks_real_at"?: string | null,"looks_real_by"?: string | null,"made_with_ai"?: boolean,"mime"?: string | null,"model"?: string | null,"prompt": string,"proposal_id": string,"requested_by"?: string | null,"run_id"?: string | null,"scene_index"?: number | null,"source_photo_url"?: string | null,"status"?: string,"storage_path"?: string | null,"tenant_id"?: string
                  }
                  Update: {
                    "bytes"?: number | null,"cost_usd"?: number,"created_at"?: string,"discard_reason"?: string | null,"discarded_at"?: string | null,"discarded_by"?: string | null,"error_note"?: string | null,"file_removed_at"?: string | null,"finished_at"?: string | null,"id"?: string,"kind"?: string,"looks_real"?: boolean,"looks_real_at"?: string | null,"looks_real_by"?: string | null,"made_with_ai"?: boolean,"mime"?: string | null,"model"?: string | null,"prompt"?: string,"proposal_id"?: string,"requested_by"?: string | null,"run_id"?: string | null,"scene_index"?: number | null,"source_photo_url"?: string | null,"status"?: string,"storage_path"?: string | null,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "proposal_media_proposal_id_fkey"
      columns: ["proposal_id"]
isOneToOne: false
      referencedRelation: "marketing_proposals"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "proposal_media_run_id_fkey"
      columns: ["run_id"]
isOneToOne: false
      referencedRelation: "ai_runs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "proposal_media_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"proposal_scripts": {
                  Row: {
                    "caption": string | null,"created_at": string,"duration_s": number | null,"edited_at": string | null,"edited_by": string | null,"hashtags": NonNullable<Json>,"image_prompts": NonNullable<Json>,"proposal_id": string,"scenes": NonNullable<Json>,"tenant_id": string,"video_prompt": string | null,"ai_script_snapshot": Json | null
                  }
                  ComputedFields: "ai_script_snapshot"
                  Insert: {
                    "caption"?: string | null,"created_at"?: string,"duration_s"?: number | null,"edited_at"?: string | null,"edited_by"?: string | null,"hashtags"?: NonNullable<Json>,"image_prompts"?: NonNullable<Json>,"proposal_id": string,"scenes"?: NonNullable<Json>,"tenant_id"?: string,"video_prompt"?: string | null
                  }
                  Update: {
                    "caption"?: string | null,"created_at"?: string,"duration_s"?: number | null,"edited_at"?: string | null,"edited_by"?: string | null,"hashtags"?: NonNullable<Json>,"image_prompts"?: NonNullable<Json>,"proposal_id"?: string,"scenes"?: NonNullable<Json>,"tenant_id"?: string,"video_prompt"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "proposal_scripts_proposal_id_fkey"
      columns: ["proposal_id"]
isOneToOne: true
      referencedRelation: "marketing_proposals"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "proposal_scripts_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"proposal_versions": {
                  Row: {
                    "author": string,"content": NonNullable<Json>,"created_at": string,"created_by": string | null,"id": string,"kind": string,"proposal_id": string,"tenant_id": string,"version": number
                  }
                  ComputedFields: never
                  Insert: {
                    "author": string,"content": NonNullable<Json>,"created_at"?: string,"created_by"?: string | null,"id"?: string,"kind": string,"proposal_id": string,"tenant_id"?: string,"version": number
                  }
                  Update: {
                    "author"?: string,"content"?: NonNullable<Json>,"created_at"?: string,"created_by"?: string | null,"id"?: string,"kind"?: string,"proposal_id"?: string,"tenant_id"?: string,"version"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "proposal_versions_proposal_id_fkey"
      columns: ["proposal_id"]
isOneToOne: false
      referencedRelation: "marketing_proposals"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "proposal_versions_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"purchase_recommendations": {
                  Row: {
                    "coverage_days": number | null,"created_at": string,"id": string,"inventory_item_id": string,"reason": string | null,"status": string,"suggested_qty": number,"tenant_id": string,"week_start": string
                  }
                  ComputedFields: never
                  Insert: {
                    "coverage_days"?: number | null,"created_at"?: string,"id"?: string,"inventory_item_id": string,"reason"?: string | null,"status"?: string,"suggested_qty": number,"tenant_id"?: string,"week_start": string
                  }
                  Update: {
                    "coverage_days"?: number | null,"created_at"?: string,"id"?: string,"inventory_item_id"?: string,"reason"?: string | null,"status"?: string,"suggested_qty"?: number,"tenant_id"?: string,"week_start"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "purchase_recommendations_inventory_item_id_fkey"
      columns: ["inventory_item_id"]
isOneToOne: false
      referencedRelation: "inventory_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "purchase_recommendations_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"purchases": {
                  Row: {
                    "branch_id": string,"created_at": string,"id": string,"inventory_item_id": string | null,"item_name": string,"notes": string | null,"purchased_at": string,"quantity": number,"scope": Database["public"]['Enums']["expense_scope"],"stock_applied": boolean | null,"stock_factor": number,"total": number | null,"unit": string,"unit_price": number,"void_reason": string | null,"voided_at": string | null,"voided_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "branch_id"?: string,"created_at"?: string,"id"?: string,"inventory_item_id"?: string | null,"item_name": string,"notes"?: string | null,"purchased_at"?: string,"quantity": number,"scope"?: Database["public"]['Enums']["expense_scope"],"stock_applied"?: boolean | null,"stock_factor"?: number,"total"?: never,"unit"?: string,"unit_price"?: number,"void_reason"?: string | null,"voided_at"?: string | null,"voided_by"?: string | null
                  }
                  Update: {
                    "branch_id"?: string,"created_at"?: string,"id"?: string,"inventory_item_id"?: string | null,"item_name"?: string,"notes"?: string | null,"purchased_at"?: string,"quantity"?: number,"scope"?: Database["public"]['Enums']["expense_scope"],"stock_applied"?: boolean | null,"stock_factor"?: number,"total"?: never,"unit"?: string,"unit_price"?: number,"void_reason"?: string | null,"voided_at"?: string | null,"voided_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "purchases_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "purchases_inventory_item_id_fkey"
      columns: ["inventory_item_id"]
isOneToOne: false
      referencedRelation: "inventory_items"
      referencedColumns: ["id"]
    }
                  ]
                },"push_subscriptions": {
                  Row: {
                    "auth": string | null,"created_at": string,"end_reason": string | null,"ended_at": string | null,"endpoint": string | null,"failures": number,"id": string,"last_sent_at": string | null,"order_id": string,"p256dh": string | null,"sent_count": number,"tenant_id": string,"texts": NonNullable<Json>
                  }
                  ComputedFields: never
                  Insert: {
                    "auth"?: string | null,"created_at"?: string,"end_reason"?: string | null,"ended_at"?: string | null,"endpoint"?: string | null,"failures"?: number,"id"?: string,"last_sent_at"?: string | null,"order_id": string,"p256dh"?: string | null,"sent_count"?: number,"tenant_id"?: string,"texts"?: NonNullable<Json>
                  }
                  Update: {
                    "auth"?: string | null,"created_at"?: string,"end_reason"?: string | null,"ended_at"?: string | null,"endpoint"?: string | null,"failures"?: number,"id"?: string,"last_sent_at"?: string | null,"order_id"?: string,"p256dh"?: string | null,"sent_count"?: number,"tenant_id"?: string,"texts"?: NonNullable<Json>
                  }
                  Relationships: [
                    {
      foreignKeyName: "push_subscriptions_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "order_history"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "push_subscriptions_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "push_subscriptions_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"push_vapid": {
                  Row: {
                    "created_at": string,"id": number,"public_key": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: number,"public_key": string
                  }
                  Update: {
                    "created_at"?: string,"id"?: number,"public_key"?: string
                  }
                  Relationships: [
                    
                  ]
                },"rate_limits": {
                  Row: {
                    "bucket": string,"hits": number,"key": string,"scope": string
                  }
                  ComputedFields: never
                  Insert: {
                    "bucket": string,"hits"?: number,"key": string,"scope": string
                  }
                  Update: {
                    "bucket"?: string,"hits"?: number,"key"?: string,"scope"?: string
                  }
                  Relationships: [
                    
                  ]
                },"receipt_cleanup_queue": {
                  Row: {
                    "id": number,"path": string,"processed_at": string | null,"reason": string,"requested_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "id"?: never,"path": string,"processed_at"?: string | null,"reason"?: string,"requested_at"?: string
                  }
                  Update: {
                    "id"?: never,"path"?: string,"processed_at"?: string | null,"reason"?: string,"requested_at"?: string
                  }
                  Relationships: [
                    
                  ]
                },"receipt_upload_slots": {
                  Row: {
                    "created_at": string,"expires_at": string,"path": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"expires_at": string,"path": string
                  }
                  Update: {
                    "created_at"?: string,"expires_at"?: string,"path"?: string
                  }
                  Relationships: [
                    
                  ]
                },"recipes": {
                  Row: {
                    "created_at": string,"id": string,"inventory_item_id": string,"is_combo": boolean,"menu_item_id": string,"quantity_needed": number,"variant_key": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: string,"inventory_item_id": string,"is_combo"?: boolean,"menu_item_id": string,"quantity_needed": number,"variant_key"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"id"?: string,"inventory_item_id"?: string,"is_combo"?: boolean,"menu_item_id"?: string,"quantity_needed"?: number,"variant_key"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "recipes_inventory_item_id_fkey"
      columns: ["inventory_item_id"]
isOneToOne: false
      referencedRelation: "inventory_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "recipes_menu_item_id_fkey"
      columns: ["menu_item_id"]
isOneToOne: false
      referencedRelation: "menu_items"
      referencedColumns: ["id"]
    }
                  ]
                },"refund_requests": {
                  Row: {
                    "amount": number,"branch_id": string | null,"cash_session_id": string | null,"decided_at": string | null,"decided_by": string | null,"decision_note": string | null,"id": string,"kind": string,"method": string,"new_method": string | null,"note": string | null,"order_id": string,"order_item_id": string | null,"quantity": number | null,"reason_code": string,"refund_id": string | null,"requested_at": string,"requested_by": string,"status": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount": number,"branch_id"?: string | null,"cash_session_id"?: string | null,"decided_at"?: string | null,"decided_by"?: string | null,"decision_note"?: string | null,"id"?: string,"kind": string,"method": string,"new_method"?: string | null,"note"?: string | null,"order_id": string,"order_item_id"?: string | null,"quantity"?: number | null,"reason_code": string,"refund_id"?: string | null,"requested_at"?: string,"requested_by": string,"status"?: string,"tenant_id"?: string
                  }
                  Update: {
                    "amount"?: number,"branch_id"?: string | null,"cash_session_id"?: string | null,"decided_at"?: string | null,"decided_by"?: string | null,"decision_note"?: string | null,"id"?: string,"kind"?: string,"method"?: string,"new_method"?: string | null,"note"?: string | null,"order_id"?: string,"order_item_id"?: string | null,"quantity"?: number | null,"reason_code"?: string,"refund_id"?: string | null,"requested_at"?: string,"requested_by"?: string,"status"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "refund_requests_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "refund_requests_cash_session_id_fkey"
      columns: ["cash_session_id"]
isOneToOne: false
      referencedRelation: "cash_sessions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "refund_requests_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "order_history"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "refund_requests_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "refund_requests_order_item_id_fkey"
      columns: ["order_item_id"]
isOneToOne: false
      referencedRelation: "order_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "refund_requests_order_item_id_fkey"
      columns: ["order_item_id"]
isOneToOne: false
      referencedRelation: "order_items_sold"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "refund_requests_refund_id_fkey"
      columns: ["refund_id"]
isOneToOne: false
      referencedRelation: "order_refunds"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "refund_requests_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"reservation_accounts": {
                  Row: {
                    "created_at": string,"id": string,"name": string,"position": number,"reservation_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: string,"name": string,"position": number,"reservation_id": string
                  }
                  Update: {
                    "created_at"?: string,"id"?: string,"name"?: string,"position"?: number,"reservation_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "reservation_accounts_reservation_id_fkey"
      columns: ["reservation_id"]
isOneToOne: false
      referencedRelation: "reservations"
      referencedColumns: ["id"]
    }
                  ]
                },"reservation_payments": {
                  Row: {
                    "amount": number,"cash_session_id": string | null,"created_at": string,"created_by": string | null,"id": string,"method": Database["public"]['Enums']["payment_method"],"note": string | null,"receipt_url": string | null,"rejected_reason": string | null,"reservation_id": string,"status": string,"verified_at": string | null,"verified_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "amount": number,"cash_session_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"id"?: string,"method": Database["public"]['Enums']["payment_method"],"note"?: string | null,"receipt_url"?: string | null,"rejected_reason"?: string | null,"reservation_id": string,"status": string,"verified_at"?: string | null,"verified_by"?: string | null
                  }
                  Update: {
                    "amount"?: number,"cash_session_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"id"?: string,"method"?: Database["public"]['Enums']["payment_method"],"note"?: string | null,"receipt_url"?: string | null,"rejected_reason"?: string | null,"reservation_id"?: string,"status"?: string,"verified_at"?: string | null,"verified_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "reservation_payments_cash_session_id_fkey"
      columns: ["cash_session_id"]
isOneToOne: false
      referencedRelation: "cash_sessions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "reservation_payments_reservation_id_fkey"
      columns: ["reservation_id"]
isOneToOne: false
      referencedRelation: "reservations"
      referencedColumns: ["id"]
    }
                  ]
                },"reservation_refund_requests": {
                  Row: {
                    "amount": number,"branch_id": string,"cash_movement_id": string | null,"cash_session_id": string | null,"decided_at": string | null,"decided_by": string | null,"decision_note": string | null,"id": string,"method": string,"note": string | null,"reason_code": string,"requested_at": string,"requested_by": string | null,"reservation_id": string,"status": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount": number,"branch_id": string,"cash_movement_id"?: string | null,"cash_session_id"?: string | null,"decided_at"?: string | null,"decided_by"?: string | null,"decision_note"?: string | null,"id"?: string,"method": string,"note"?: string | null,"reason_code": string,"requested_at"?: string,"requested_by"?: string | null,"reservation_id": string,"status"?: string,"tenant_id"?: string
                  }
                  Update: {
                    "amount"?: number,"branch_id"?: string,"cash_movement_id"?: string | null,"cash_session_id"?: string | null,"decided_at"?: string | null,"decided_by"?: string | null,"decision_note"?: string | null,"id"?: string,"method"?: string,"note"?: string | null,"reason_code"?: string,"requested_at"?: string,"requested_by"?: string | null,"reservation_id"?: string,"status"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "reservation_refund_requests_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "reservation_refund_requests_cash_movement_id_fkey"
      columns: ["cash_movement_id"]
isOneToOne: false
      referencedRelation: "cash_movements"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "reservation_refund_requests_cash_session_id_fkey"
      columns: ["cash_session_id"]
isOneToOne: false
      referencedRelation: "cash_sessions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "reservation_refund_requests_reservation_id_fkey"
      columns: ["reservation_id"]
isOneToOne: false
      referencedRelation: "reservations"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "reservation_refund_requests_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"reservations": {
                  Row: {
                    "advance_plan": string,"advance_refund_closed_at": string | null,"advance_retained": number,"advance_retained_at": string | null,"anonymized_at": string | null,"branch_id": string,"cancel_reason_code": string | null,"cancelled_at": string | null,"cancelled_by": string | null,"channel": string,"client_ref": string | null,"closed_at": string | null,"created_at": string,"created_by": string | null,"customer_id": string | null,"holder_name": string,"holder_phone": string | null,"id": string,"notes": string | null,"people_count": number,"receipt_deadline_at": string | null,"reserved_at": string,"seen_at": string | null,"seen_by": string | null,"status": string,"tenant_id": string,"updated_at": string,"advance_unused": number | null
                  }
                  ComputedFields: "advance_unused"
                  Insert: {
                    "advance_plan": string,"advance_refund_closed_at"?: string | null,"advance_retained"?: number,"advance_retained_at"?: string | null,"anonymized_at"?: string | null,"branch_id": string,"cancel_reason_code"?: string | null,"cancelled_at"?: string | null,"cancelled_by"?: string | null,"channel": string,"client_ref"?: string | null,"closed_at"?: string | null,"created_at"?: string,"created_by"?: string | null,"customer_id"?: string | null,"holder_name": string,"holder_phone"?: string | null,"id"?: string,"notes"?: string | null,"people_count": number,"receipt_deadline_at"?: string | null,"reserved_at": string,"seen_at"?: string | null,"seen_by"?: string | null,"status"?: string,"tenant_id"?: string,"updated_at"?: string
                  }
                  Update: {
                    "advance_plan"?: string,"advance_refund_closed_at"?: string | null,"advance_retained"?: number,"advance_retained_at"?: string | null,"anonymized_at"?: string | null,"branch_id"?: string,"cancel_reason_code"?: string | null,"cancelled_at"?: string | null,"cancelled_by"?: string | null,"channel"?: string,"client_ref"?: string | null,"closed_at"?: string | null,"created_at"?: string,"created_by"?: string | null,"customer_id"?: string | null,"holder_name"?: string,"holder_phone"?: string | null,"id"?: string,"notes"?: string | null,"people_count"?: number,"receipt_deadline_at"?: string | null,"reserved_at"?: string,"seen_at"?: string | null,"seen_by"?: string | null,"status"?: string,"tenant_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "reservations_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "reservations_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"retention_runs": {
                  Row: {
                    "abandoned_cancelled": number | null,"allergen_profiles_deleted": number | null,"billing_anonymized": number | null,"billing_years": number | null,"contact_anonymized": number | null,"contact_days": number | null,"error": string | null,"finished_at": string | null,"hr_anonymized": Json | null,"id": number,"ok": boolean | null,"receipts_queued": number | null,"reservations_anonymized": number | null,"source": string,"started_at": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "abandoned_cancelled"?: number | null,"allergen_profiles_deleted"?: number | null,"billing_anonymized"?: number | null,"billing_years"?: number | null,"contact_anonymized"?: number | null,"contact_days"?: number | null,"error"?: string | null,"finished_at"?: string | null,"hr_anonymized"?: Json | null,"id"?: never,"ok"?: boolean | null,"receipts_queued"?: number | null,"reservations_anonymized"?: number | null,"source": string,"started_at"?: string,"tenant_id"?: string
                  }
                  Update: {
                    "abandoned_cancelled"?: number | null,"allergen_profiles_deleted"?: number | null,"billing_anonymized"?: number | null,"billing_years"?: number | null,"contact_anonymized"?: number | null,"contact_days"?: number | null,"error"?: string | null,"finished_at"?: string | null,"hr_anonymized"?: Json | null,"id"?: never,"ok"?: boolean | null,"receipts_queued"?: number | null,"reservations_anonymized"?: number | null,"source"?: string,"started_at"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "retention_runs_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"role_permissions": {
                  Row: {
                    "permission_key": string,"role_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "permission_key": string,"role_id": string
                  }
                  Update: {
                    "permission_key"?: string,"role_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "role_permissions_permission_key_fkey"
      columns: ["permission_key"]
isOneToOne: false
      referencedRelation: "permissions"
      referencedColumns: ["key"]
    },{
      foreignKeyName: "role_permissions_role_id_fkey"
      columns: ["role_id"]
isOneToOne: false
      referencedRelation: "roles"
      referencedColumns: ["id"]
    }
                  ]
                },"roles": {
                  Row: {
                    "created_at": string,"id": string,"name": string,"system_key": string | null,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: string,"name": string,"system_key"?: string | null,"tenant_id"?: string
                  }
                  Update: {
                    "created_at"?: string,"id"?: string,"name"?: string,"system_key"?: string | null,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "roles_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"source_runs": {
                  Row: {
                    "competitors": number,"fetched": number,"id": string,"inserted": number,"note": string | null,"platform": string,"started_at": string,"status": string,"tenant_id": string,"triggered_by": string,"updated": number
                  }
                  ComputedFields: never
                  Insert: {
                    "competitors"?: number,"fetched"?: number,"id"?: string,"inserted"?: number,"note"?: string | null,"platform": string,"started_at"?: string,"status": string,"tenant_id"?: string,"triggered_by"?: string,"updated"?: number
                  }
                  Update: {
                    "competitors"?: number,"fetched"?: number,"id"?: string,"inserted"?: number,"note"?: string | null,"platform"?: string,"started_at"?: string,"status"?: string,"tenant_id"?: string,"triggered_by"?: string,"updated"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "source_runs_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"sri_emission_points": {
                  Row: {
                    "cash_register_id": string,"code": string,"doc_type": string,"environment": number,"establishment_id": string,"id": string,"next_sequential": number,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "cash_register_id": string,"code": string,"doc_type": string,"environment": number,"establishment_id": string,"id"?: string,"next_sequential"?: number,"tenant_id"?: string
                  }
                  Update: {
                    "cash_register_id"?: string,"code"?: string,"doc_type"?: string,"environment"?: number,"establishment_id"?: string,"id"?: string,"next_sequential"?: number,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "sri_emission_points_cash_register_id_fkey"
      columns: ["cash_register_id"]
isOneToOne: false
      referencedRelation: "cash_registers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "sri_emission_points_establishment_id_fkey"
      columns: ["establishment_id"]
isOneToOne: false
      referencedRelation: "sri_establishments"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "sri_emission_points_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"sri_establishments": {
                  Row: {
                    "address": string,"branch_id": string,"code": string,"id": string,"legal_entity_id": string | null,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "address": string,"branch_id": string,"code": string,"id"?: string,"legal_entity_id"?: string | null,"tenant_id"?: string
                  }
                  Update: {
                    "address"?: string,"branch_id"?: string,"code"?: string,"id"?: string,"legal_entity_id"?: string | null,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "sri_establishments_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: true
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "sri_establishments_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: false
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "sri_establishments_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"sri_issuer_settings": {
                  Row: {
                    "card_payment_code": string,"cert_warning_days": number,"copy_email": string | null,"environment": number,"final_consumer_cap": number,"head_office_address": string,"legal_entity_id": string,"luaf_until": string | null,"provider_ruc": string | null,"sender_email": string | null,"service_charge_pct": number,"special_taxpayer": string | null,"tenant_id": string,"tourism_registry": boolean,"trade_name": string | null,"updated_at": string,"updated_by": string | null,"withholding_agent": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "card_payment_code"?: string,"cert_warning_days"?: number,"copy_email"?: string | null,"environment"?: number,"final_consumer_cap"?: number,"head_office_address"?: string,"legal_entity_id": string,"luaf_until"?: string | null,"provider_ruc"?: string | null,"sender_email"?: string | null,"service_charge_pct"?: number,"special_taxpayer"?: string | null,"tenant_id"?: string,"tourism_registry"?: boolean,"trade_name"?: string | null,"updated_at"?: string,"updated_by"?: string | null,"withholding_agent"?: string | null
                  }
                  Update: {
                    "card_payment_code"?: string,"cert_warning_days"?: number,"copy_email"?: string | null,"environment"?: number,"final_consumer_cap"?: number,"head_office_address"?: string,"legal_entity_id"?: string,"luaf_until"?: string | null,"provider_ruc"?: string | null,"sender_email"?: string | null,"service_charge_pct"?: number,"special_taxpayer"?: string | null,"tenant_id"?: string,"tourism_registry"?: boolean,"trade_name"?: string | null,"updated_at"?: string,"updated_by"?: string | null,"withholding_agent"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "sri_issuer_settings_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: true
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "sri_issuer_settings_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"sri_signing_certificates": {
                  Row: {
                    "expires_on": string,"fingerprint": string,"issuer_name": string | null,"legal_entity_id": string,"loaded_at": string,"loaded_by": string | null,"p12_secret_id": string,"password_secret_id": string,"ruc_in_cert": string | null,"serial_number": string | null,"subject": string | null,"tenant_id": string,"valid_from": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "expires_on": string,"fingerprint": string,"issuer_name"?: string | null,"legal_entity_id": string,"loaded_at"?: string,"loaded_by"?: string | null,"p12_secret_id": string,"password_secret_id": string,"ruc_in_cert"?: string | null,"serial_number"?: string | null,"subject"?: string | null,"tenant_id"?: string,"valid_from"?: string | null
                  }
                  Update: {
                    "expires_on"?: string,"fingerprint"?: string,"issuer_name"?: string | null,"legal_entity_id"?: string,"loaded_at"?: string,"loaded_by"?: string | null,"p12_secret_id"?: string,"password_secret_id"?: string,"ruc_in_cert"?: string | null,"serial_number"?: string | null,"subject"?: string | null,"tenant_id"?: string,"valid_from"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "sri_signing_certificates_legal_entity_id_fkey"
      columns: ["legal_entity_id"]
isOneToOne: true
      referencedRelation: "legal_entities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "sri_signing_certificates_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"staff_members": {
                  Row: {
                    "cedula": string | null,"created_at": string,"created_by": string | null,"email": string,"full_name": string,"hired_on": string,"id": string,"must_change_password": boolean,"password_reset_at": string | null,"password_reset_by": string | null,"pending_assignment": Json | null,"phone": string | null,"status": string,"tenant_id": string,"terminated_by": string | null,"terminated_on": string | null,"updated_at": string,"user_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "cedula"?: string | null,"created_at"?: string,"created_by"?: string | null,"email": string,"full_name": string,"hired_on"?: string,"id"?: string,"must_change_password"?: boolean,"password_reset_at"?: string | null,"password_reset_by"?: string | null,"pending_assignment"?: Json | null,"phone"?: string | null,"status"?: string,"tenant_id"?: string,"terminated_by"?: string | null,"terminated_on"?: string | null,"updated_at"?: string,"user_id"?: string | null
                  }
                  Update: {
                    "cedula"?: string | null,"created_at"?: string,"created_by"?: string | null,"email"?: string,"full_name"?: string,"hired_on"?: string,"id"?: string,"must_change_password"?: boolean,"password_reset_at"?: string | null,"password_reset_by"?: string | null,"pending_assignment"?: Json | null,"phone"?: string | null,"status"?: string,"tenant_id"?: string,"terminated_by"?: string | null,"terminated_on"?: string | null,"updated_at"?: string,"user_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "staff_members_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"staff_roles": {
                  Row: {
                    "branch_id": string | null,"created_at": string,"created_by": string | null,"ends_on": string | null,"id": string,"org_unit_id": string | null,"role_id": string,"starts_on": string,"tenant_id": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "branch_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"ends_on"?: string | null,"id"?: string,"org_unit_id"?: string | null,"role_id": string,"starts_on"?: string,"tenant_id"?: string,"user_id": string
                  }
                  Update: {
                    "branch_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"ends_on"?: string | null,"id"?: string,"org_unit_id"?: string | null,"role_id"?: string,"starts_on"?: string,"tenant_id"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "staff_roles_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "staff_roles_org_unit_id_fkey"
      columns: ["org_unit_id"]
isOneToOne: false
      referencedRelation: "org_units"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "staff_roles_role_id_fkey"
      columns: ["role_id"]
isOneToOne: false
      referencedRelation: "roles"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "staff_roles_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"tax_rate_periods": {
                  Row: {
                    "created_at": string,"decree": string | null,"ends_on": string | null,"id": string,"rate": number,"sri_code": string,"starts_on": string,"tenant_id": string,"tourism_only": boolean
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"decree"?: string | null,"ends_on"?: string | null,"id"?: string,"rate": number,"sri_code": string,"starts_on": string,"tenant_id"?: string,"tourism_only"?: boolean
                  }
                  Update: {
                    "created_at"?: string,"decree"?: string | null,"ends_on"?: string | null,"id"?: string,"rate"?: number,"sri_code"?: string,"starts_on"?: string,"tenant_id"?: string,"tourism_only"?: boolean
                  }
                  Relationships: [
                    {
      foreignKeyName: "tax_rate_periods_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"temporary_grants": {
                  Row: {
                    "branch_id": string,"created_at": string,"ends_at": string,"granted_by": string | null,"id": string,"permission_key": string,"reason": string,"starts_at": string,"tenant_id": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "branch_id": string,"created_at"?: string,"ends_at": string,"granted_by"?: string | null,"id"?: string,"permission_key": string,"reason": string,"starts_at": string,"tenant_id"?: string,"user_id": string
                  }
                  Update: {
                    "branch_id"?: string,"created_at"?: string,"ends_at"?: string,"granted_by"?: string | null,"id"?: string,"permission_key"?: string,"reason"?: string,"starts_at"?: string,"tenant_id"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "temporary_grants_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "temporary_grants_permission_key_fkey"
      columns: ["permission_key"]
isOneToOne: false
      referencedRelation: "permissions"
      referencedColumns: ["key"]
    },{
      foreignKeyName: "temporary_grants_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"tenants": {
                  Row: {
                    "created_at": string,"id": string,"name": string,"slug": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: string,"name": string,"slug": string
                  }
                  Update: {
                    "created_at"?: string,"id"?: string,"name"?: string,"slug"?: string
                  }
                  Relationships: [
                    
                  ]
                },"time_entries": {
                  Row: {
                    "branch_id": string,"clock_in": string,"clock_out": string | null,"clocked_out_at": string | null,"created_at": string,"created_by": string | null,"edited_at": string | null,"edited_by": string | null,"employee_id": string,"id": string,"note": string | null,"source": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "branch_id": string,"clock_in": string,"clock_out"?: string | null,"clocked_out_at"?: string | null,"created_at"?: string,"created_by"?: string | null,"edited_at"?: string | null,"edited_by"?: string | null,"employee_id": string,"id"?: string,"note"?: string | null,"source"?: string,"tenant_id"?: string
                  }
                  Update: {
                    "branch_id"?: string,"clock_in"?: string,"clock_out"?: string | null,"clocked_out_at"?: string | null,"created_at"?: string,"created_by"?: string | null,"edited_at"?: string | null,"edited_by"?: string | null,"employee_id"?: string,"id"?: string,"note"?: string | null,"source"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "time_entries_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "time_entries_employee_id_fkey"
      columns: ["employee_id"]
isOneToOne: false
      referencedRelation: "employees"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "time_entries_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"translation_jobs": {
                  Row: {
                    "attempts": number,"created_at": string,"done_at": string | null,"entity": string,"entity_id": string,"field": string,"id": string,"last_error": string | null,"source_fingerprint": string,"source_lang": string | null,"source_text": string,"status": string,"tenant_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "attempts"?: number,"created_at"?: string,"done_at"?: string | null,"entity": string,"entity_id": string,"field": string,"id"?: string,"last_error"?: string | null,"source_fingerprint": string,"source_lang"?: string | null,"source_text": string,"status"?: string,"tenant_id"?: string,"updated_at"?: string
                  }
                  Update: {
                    "attempts"?: number,"created_at"?: string,"done_at"?: string | null,"entity"?: string,"entity_id"?: string,"field"?: string,"id"?: string,"last_error"?: string | null,"source_fingerprint"?: string,"source_lang"?: string | null,"source_text"?: string,"status"?: string,"tenant_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "translation_jobs_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"uninvoiced_sales": {
                  Row: {
                    "attempts": number,"branch_id": string | null,"error": string,"first_failed_at": string,"last_attempt_at": string,"message": string,"note": string | null,"order_id": string,"resolution": string | null,"resolved_at": string | null,"resolved_by": string | null,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "attempts"?: number,"branch_id"?: string | null,"error": string,"first_failed_at"?: string,"last_attempt_at"?: string,"message": string,"note"?: string | null,"order_id": string,"resolution"?: string | null,"resolved_at"?: string | null,"resolved_by"?: string | null,"tenant_id"?: string
                  }
                  Update: {
                    "attempts"?: number,"branch_id"?: string | null,"error"?: string,"first_failed_at"?: string,"last_attempt_at"?: string,"message"?: string,"note"?: string | null,"order_id"?: string,"resolution"?: string | null,"resolved_at"?: string | null,"resolved_by"?: string | null,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "uninvoiced_sales_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "uninvoiced_sales_order_id_fkey"
      columns: ["order_id"]
isOneToOne: true
      referencedRelation: "order_history"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "uninvoiced_sales_order_id_fkey"
      columns: ["order_id"]
isOneToOne: true
      referencedRelation: "orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "uninvoiced_sales_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"weekly_briefs": {
                  Row: {
                    "created_at": string,"data_quality_note": string | null,"evidence": NonNullable<Json>,"id": string,"status": string,"summary_3_lines": string | null,"tenant_id": string,"week_start": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"data_quality_note"?: string | null,"evidence"?: NonNullable<Json>,"id"?: string,"status"?: string,"summary_3_lines"?: string | null,"tenant_id"?: string,"week_start": string
                  }
                  Update: {
                    "created_at"?: string,"data_quality_note"?: string | null,"evidence"?: NonNullable<Json>,"id"?: string,"status"?: string,"summary_3_lines"?: string | null,"tenant_id"?: string,"week_start"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "weekly_briefs_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"work_shifts": {
                  Row: {
                    "branch_id": string,"created_at": string,"created_by": string | null,"employee_id": string,"ends_at": string,"id": string,"starts_at": string,"tenant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "branch_id": string,"created_at"?: string,"created_by"?: string | null,"employee_id": string,"ends_at": string,"id"?: string,"starts_at": string,"tenant_id"?: string
                  }
                  Update: {
                    "branch_id"?: string,"created_at"?: string,"created_by"?: string | null,"employee_id"?: string,"ends_at"?: string,"id"?: string,"starts_at"?: string,"tenant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "work_shifts_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_shifts_employee_id_fkey"
      columns: ["employee_id"]
isOneToOne: false
      referencedRelation: "employees"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_shifts_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                }
          }
          Views: {
            "order_history": {
                  Row: {
                    "branch_id": string | null,"branch_name": string | null,"created_at": string | null,"customer_name": string | null,"id": string | null,"items": Json | null,"not_picked_up_at": string | null,"order_type": Database["public"]['Enums']["order_type"] | null,"payment_method": Database["public"]['Enums']["payment_method"] | null,"payment_status": Database["public"]['Enums']["payment_status"] | null,"people_count": number | null,"reservation_at": string | null,"status": Database["public"]['Enums']["order_status"] | null,"table_number": number | null,"total": number | null
                  }
                  ComputedFields: never
                  Insert: {
                           "branch_id"?: string | null,"branch_name"?: never,"created_at"?: string | null,"customer_name"?: string | null,"id"?: string | null,"items"?: never,"not_picked_up_at"?: string | null,"order_type"?: Database["public"]['Enums']["order_type"] | null,"payment_method"?: Database["public"]['Enums']["payment_method"] | null,"payment_status"?: Database["public"]['Enums']["payment_status"] | null,"people_count"?: number | null,"reservation_at"?: string | null,"status"?: Database["public"]['Enums']["order_status"] | null,"table_number"?: number | null,"total"?: number | null
                         }
                        Update: {
                           "branch_id"?: string | null,"branch_name"?: never,"created_at"?: string | null,"customer_name"?: string | null,"id"?: string | null,"items"?: never,"not_picked_up_at"?: string | null,"order_type"?: Database["public"]['Enums']["order_type"] | null,"payment_method"?: Database["public"]['Enums']["payment_method"] | null,"payment_status"?: Database["public"]['Enums']["payment_status"] | null,"people_count"?: number | null,"reservation_at"?: string | null,"status"?: Database["public"]['Enums']["order_status"] | null,"table_number"?: number | null,"total"?: number | null
                         }
                        Relationships: [
                    {
      foreignKeyName: "orders_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    }
                  ]
                },"order_items_sold": {
                  Row: {
                    "combo": boolean | null,"created_at": string | null,"id": string | null,"line_kind": string | null,"menu_item_id": string | null,"modifiers_label": string | null,"name": string | null,"notes": string | null,"order_id": string | null,"quantity": number | null,"subtotal": number | null,"unit_price": number | null,"variant_label": string | null
                  }
                  ComputedFields: never
                  Insert: {
                           "combo"?: boolean | null,"created_at"?: string | null,"id"?: string | null,"line_kind"?: string | null,"menu_item_id"?: string | null,"modifiers_label"?: string | null,"name"?: string | null,"notes"?: string | null,"order_id"?: string | null,"quantity"?: number | null,"subtotal"?: number | null,"unit_price"?: number | null,"variant_label"?: string | null
                         }
                        Update: {
                           "combo"?: boolean | null,"created_at"?: string | null,"id"?: string | null,"line_kind"?: string | null,"menu_item_id"?: string | null,"modifiers_label"?: string | null,"name"?: string | null,"notes"?: string | null,"order_id"?: string | null,"quantity"?: number | null,"subtotal"?: number | null,"unit_price"?: number | null,"variant_label"?: string | null
                         }
                        Relationships: [
                    {
      foreignKeyName: "order_items_menu_item_id_fkey"
      columns: ["menu_item_id"]
isOneToOne: false
      referencedRelation: "menu_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_items_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "order_history"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_items_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "orders"
      referencedColumns: ["id"]
    }
                  ]
                },"sri_emission_point_status": {
                  Row: {
                    "cash_register_id": string | null,"code": string | null,"doc_type": string | null,"emitted": boolean | null,"environment": number | null,"establishment_id": string | null,"id": string | null,"next_sequential": number | null,"tenant_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                           "cash_register_id"?: string | null,"code"?: string | null,"doc_type"?: string | null,"emitted"?: never,"environment"?: number | null,"establishment_id"?: string | null,"id"?: string | null,"next_sequential"?: number | null,"tenant_id"?: string | null
                         }
                        Update: {
                           "cash_register_id"?: string | null,"code"?: string | null,"doc_type"?: string | null,"emitted"?: never,"environment"?: number | null,"establishment_id"?: string | null,"id"?: string | null,"next_sequential"?: number | null,"tenant_id"?: string | null
                         }
                        Relationships: [
                    {
      foreignKeyName: "sri_emission_points_cash_register_id_fkey"
      columns: ["cash_register_id"]
isOneToOne: false
      referencedRelation: "cash_registers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "sri_emission_points_establishment_id_fkey"
      columns: ["establishment_id"]
isOneToOne: false
      referencedRelation: "sri_establishments"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "sri_emission_points_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    }
                  ]
                },"zone_daily_stats": {
                  Row: {
                    "day": string | null,"delivery_fee": number | null,"delivery_minutes": number | null,"driver_cost": number | null,"orders": number | null,"revenue": number | null,"tenant_id": string | null,"zone_id": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "order_delivery_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenants"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_delivery_zone_id_fkey"
      columns: ["zone_id"]
isOneToOne: false
      referencedRelation: "delivery_zones"
      referencedColumns: ["id"]
    }
                  ]
                }
          }
          Functions: {
            "accept_confidentiality":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"accounting_module_enabled":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"acct_account_balance":
{ Args: { "p_account": string,"p_entity": string,"p_to": string }; Returns: number
                           },
"acct_approve_entries":
{ Args: { "p": Json }; Returns: Json
                           },
"acct_asset_event_target":
{ Args: { "p_id": string }; Returns: Json
                           },
"acct_before_close":
{ Args: { "p_end": string,"p_entity": string,"p_period": string }; Returns: string
                           },
"acct_cash_close_target":
{ Args: { "p_session": string }; Returns: Json
                           },
"acct_cash_movement_target":
{ Args: { "p_id": string }; Returns: Json
                           },
"acct_chart":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"acct_classification_list":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"acct_classify_source":
{ Args: { "p": Json }; Returns: Json
                           },
"acct_close_year":
{ Args: { "p": Json }; Returns: Json
                           },
"acct_delete_draft":
{ Args: { "p_id": string }; Returns: Json
                           },
"acct_depreciation_target":
{ Args: { "p_period": string }; Returns: Json
                           },
"acct_driver_cost_target":
{ Args: { "p_order": string }; Returns: Json
                           },
"acct_entity":
{ Args: { "p_entity": string }; Returns: string
                           },
"acct_entries_list":
{ Args: { "p": Json }; Returns: Json
                           },
"acct_entry_detail":
{ Args: { "p": Json }; Returns: Json
                           },
"acct_entry_totals":
{ Args: { "p_entry": string }; Returns: {
              "credit": number,"debit": number,"lines": number
            }[]
                           },
"acct_expense_target":
{ Args: { "p_id": string }; Returns: Json
                           },
"acct_first_open_day":
{ Args: { "p_day": string,"p_entity": string }; Returns: string
                           },
"acct_generate":
{ Args: { "p": Json }; Returns: Json
                           },
"acct_generate_core":
{ Args: { "p_after"?: string,"p_from": string,"p_limit"?: number,"p_to": string }; Returns: Json
                           },
"acct_generate_scheduled":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"acct_guard":
{ Args: { "p_perm": string }; Returns: Json
                           },
"acct_inventory_day_target":
{ Args: { "p_id": string }; Returns: Json
                           },
"acct_journal":
{ Args: { "p": Json }; Returns: Json
                           },
"acct_ledger":
{ Args: { "p": Json }; Returns: Json
                           },
"acct_number_period":
{ Args: { "p_entity": string,"p_period": string }; Returns: number
                           },
"acct_order_target":
{ Args: { "p_order": string }; Returns: Json
                           },
"acct_overview":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"acct_payroll_target":
{ Args: { "p_id": string }; Returns: Json
                           },
"acct_period_closed":
{ Args: { "p_day": string,"p_entity": string }; Returns: boolean
                           },
"acct_preview":
{ Args: { "p": Json }; Returns: Json
                           },
"acct_profit_sharing_target":
{ Args: { "p_id": string }; Returns: Json
                           },
"acct_purchase_target":
{ Args: { "p_id": string }; Returns: Json
                           },
"acct_rebuild_entry_lines":
{ Args: { "p_entry": string }; Returns: undefined
                           },
"acct_reconciliation":
{ Args: { "p": Json }; Returns: Json
                           },
"acct_reservation_payment_target":
{ Args: { "p_payment": string }; Returns: Json
                           },
"acct_reservation_refund_target":
{ Args: { "p_request": string }; Returns: Json
                           },
"acct_reservation_retained_target":
{ Args: { "p_reservation": string }; Returns: Json
                           },
"acct_revenue_role":
{ Args: { "p_kind": string,"p_rate_code": string }; Returns: string
                           },
"acct_reverse_entry":
{ Args: { "p": Json }; Returns: Json
                           },
"acct_role_balance":
{ Args: { "p_entity": string,"p_role": string,"p_to": string }; Returns: number
                           },
"acct_role_movement":
{ Args: { "p_entity": string,"p_from": string,"p_role": string,"p_to": string }; Returns: number
                           },
"acct_save_account":
{ Args: { "p": Json }; Returns: Json
                           },
"acct_save_manual_entry":
{ Args: { "p": Json }; Returns: Json
                           },
"acct_save_settings":
{ Args: { "p": Json }; Returns: Json
                           },
"acct_seed_chart":
{ Args: { "p_tenant": string }; Returns: undefined
                           },
"acct_set_period_status":
{ Args: { "p": Json }; Returns: Json
                           },
"acct_set_role_account":
{ Args: { "p": Json }; Returns: Json
                           },
"acct_source_account":
{ Args: { "p_id": string,"p_type": string }; Returns: string
                           },
"acct_source_target":
{ Args: { "p_id": string,"p_type": string }; Returns: Json
                           },
"acct_statements":
{ Args: { "p": Json }; Returns: Json
                           },
"acct_sync_one":
{ Args: { "p_defer"?: boolean,"p_id": string,"p_type": string }; Returns: Json
                           },
"acct_sync_source":
{ Args: { "p_entity": string,"p_id": string,"p_lines": Json,"p_t": Json,"p_type": string }; Returns: Json
                           },
"acct_termination_target":
{ Args: { "p_id": string }; Returns: Json
                           },
"acct_trial_balance":
{ Args: { "p": Json }; Returns: Json
                           },
"acct_upsert_auto_entry":
{ Args: { "p_branch": string,"p_date": string,"p_entity": string,"p_family": string,"p_key": string,"p_memo": string }; Returns: string
                           },
"add_billing_to_order":
{ Args: { "p": Json }; Returns: Json
                           },
"add_business_days":
{ Args: { "p_days": number,"p_from": string,"p_scope"?: string }; Returns: string
                           },
"add_courtesy_item":
{ Args: { "p": Json }; Returns: Json
                           },
"add_order_items":
{ Args: { "p": Json }; Returns: Json
                           },
"add_reservation_account":
{ Args: { "p": Json }; Returns: Json
                           },
"adjust_stock":
{ Args: { "p": Json }; Returns: Json
                           },
"advance_payroll_run":
{ Args: { "p": Json }; Returns: Json
                           },
"advance_profit_sharing_run":
{ Args: { "p": Json }; Returns: Json
                           },
"advance_termination":
{ Args: { "p": Json }; Returns: Json
                           },
"advance_unused":
{ Args: { "r": Omit<Database["public"]['Tables']["reservations"]['Row'], Database["public"]['Tables']["reservations"]['ComputedFields']> }; Returns: number
                           },
"age_on":
{ Args: { "p_birth": string,"p_on": string }; Returns: number
                           },
"ai_actor_allowed":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"ai_add_proposal":
{ Args: { "p": Json }; Returns: Json
                           },
"ai_add_version":
{ Args: { "p_at"?: string,"p_author": string,"p_content": Json,"p_kind": string,"p_proposal": string }; Returns: number
                           },
"ai_budget_status":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"ai_confirm_label":
{ Args: { "p_id": string }; Returns: Json
                           },
"ai_decide_proposal":
{ Args: { "p_decision": string,"p_id": string,"p_reason": string }; Returns: Json
                           },
"ai_discard_media":
{ Args: { "p_id": string,"p_reason": string }; Returns: Json
                           },
"ai_edit_proposal":
{ Args: { "p": Json,"p_id": string }; Returns: Json
                           },
"ai_edit_script":
{ Args: { "p": Json,"p_proposal_id": string }; Returns: Json
                           },
"ai_image_spent_this_week":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"ai_image_weekly_cap":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"ai_image_weekly_cap_max":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"ai_insert_proposal":
{ Args: { "p": Json,"p_brief": string,"p_origin": string,"p_rejected_reason": string,"p_variant_of": string }; Returns: string
                           },
"ai_label_line":
{ Args: { "p_images": boolean,"p_video": boolean }; Returns: string
                           },
"ai_log_run":
{ Args: { "p": Json }; Returns: Json
                           },
"ai_mark_purchase":
{ Args: { "p_id": string,"p_status": string }; Returns: Json
                           },
"ai_media_context":
{ Args: { "p_id": string }; Returns: Json
                           },
"ai_media_editable":
{ Args: { "p_id": string }; Returns: {
              "bytes": number | null,
"cost_usd": number,
"created_at": string,
"discard_reason": string | null,
"discarded_at": string | null,
"discarded_by": string | null,
"error_note": string | null,
"file_removed_at": string | null,
"finished_at": string | null,
"id": string,
"kind": string,
"looks_real": boolean,
"looks_real_at": string | null,
"looks_real_by": string | null,
"made_with_ai": boolean,
"mime": string | null,
"model": string | null,
"prompt": string,
"proposal_id": string,
"requested_by": string | null,
"run_id": string | null,
"scene_index": number | null,
"source_photo_url": string | null,
"status": string,
"storage_path": string | null,
"tenant_id": string
            }
                          SetofOptions: {
        from: "*"
        to: "proposal_media"
        isOneToOne: true
        isSetofReturn: false
      } },
"ai_media_fail_stale":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"ai_media_finish":
{ Args: { "p": Json }; Returns: Json
                           },
"ai_media_mark_real":
{ Args: { "p_id": string,"p_value": boolean }; Returns: Json
                           },
"ai_media_mark_removed":
{ Args: { "p_ids": (string)[] }; Returns: number
                           },
"ai_media_mark_uploaded":
{ Args: { "p_id": string,"p_made_with_ai": boolean }; Returns: Json
                           },
"ai_media_to_remove":
{ Args: { "p_limit": number }; Returns: Json
                           },
"ai_media_upload_allowed":
{ Args: { "p_name": string }; Returns: boolean
                           },
"ai_monthly_cap":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"ai_monthly_cap_max":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"ai_proposal_context":
{ Args: { "p_proposal_id": string }; Returns: Json
                           },
"ai_proposal_snapshot":
{ Args: { "p": Omit<Database["public"]['Tables']["marketing_proposals"]['Row'], Database["public"]['Tables']["marketing_proposals"]['ComputedFields']> }; Returns: Json
                           },
"ai_quotas":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"ai_recent_stops":
{ Args: { "p_limit": number }; Returns: Json
                           },
"ai_request_media":
{ Args: { "p_kind": string,"p_mode"?: string,"p_proposal_id": string,"p_scene_index"?: number }; Returns: Json
                           },
"ai_reservation_owner":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"ai_reserve":
{ Args: { "p": Json }; Returns: Json
                           },
"ai_save_run_io":
{ Args: { "p": Json }; Returns: Json
                           },
"ai_save_script":
{ Args: { "p": Json }; Returns: Json
                           },
"ai_save_week":
{ Args: { "p": Json }; Returns: Json
                           },
"ai_script_prompts_error":
{ Args: { "p_images": Json,"p_scenes": Json,"p_video": Json }; Returns: string
                           },
"ai_script_snapshot":
{ Args: { "s": Omit<Database["public"]['Tables']["proposal_scripts"]['Row'], Database["public"]['Tables']["proposal_scripts"]['ComputedFields']> }; Returns: Json
                           },
"ai_spent_since":
{ Args: { "p_from": string,"p_provider"?: string,"p_step"?: string }; Returns: number
                           },
"ai_spent_this_month":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"ai_spent_this_week":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"ai_total_spent_this_month":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"ai_translation_cap":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"ai_translation_cap_max":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"ai_translation_spent_this_month":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"ai_usd_ceil":
{ Args: { "p_value": Json }; Returns: number
                           },
"ai_video_monthly_cap":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"ai_video_monthly_cap_max":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"ai_video_spent_this_month":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"ai_week_input":
{ Args: { "p_week_start": string }; Returns: Json
                           },
"ai_weekly_cap":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"ai_weekly_cap_max":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"allergens_in_account_enabled":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"anonymize_expired_contact":
{ Args: { "p_contact_days": number,"p_source": string }; Returns: Json
                           },
"anonymize_old_orders":
{ Args: { "p_billing_years"?: number,"p_contact_days"?: number }; Returns: Json
                           },
"answer_employee_request":
{ Args: { "p": Json }; Returns: Json
                           },
"app_storage_host":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"append_order_items":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_balances":
{ Args: { "p_to"?: string }; Returns: {
              "asset_id": string,"book_accumulated": number,"deductible_accumulated": number,"months_closed": number,"net_value": number,"opening_book": number,"opening_deductible": number
            }[]
                           },
"asset_cap_pct":
{ Args: { "p_class": string,"p_on": string }; Returns: number
                           },
"asset_category_save":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_close_month":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_close_year":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_count_close":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_count_detail":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_count_scan":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_count_start":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_detail":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_dispose":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_document_discard":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_document_finalize":
{ Args: { "p": Json,"p_id": string }; Returns: Json
                           },
"asset_document_finalize_authorize":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_document_open":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_document_prepare":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_document_release":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_documents_mark_removed":
{ Args: { "p_ids": (string)[] }; Returns: number
                           },
"asset_documents_to_remove":
{ Args: { "p_limit": number }; Returns: Json
                           },
"asset_first_period":
{ Args: { "p_available": string }; Returns: string
                           },
"asset_guard":
{ Args: { "p_perm": string }; Returns: Json
                           },
"asset_list":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_overview":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"asset_period_lines":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_reports":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_save":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_schedule":
{ Args: { "p_asset": string }; Returns: {
              "book_accumulated": number,"book_amount": number,"deductible_accumulated": number,"deductible_amount": number,"month_index": number,"period": string,"permanent_difference": number,"temporary_difference": number
            }[]
                           },
"asset_seed_accounts":
{ Args: { "p_tenant": string }; Returns: undefined
                           },
"asset_seed_categories":
{ Args: { "p_tenant": string }; Returns: undefined
                           },
"asset_settings_save":
{ Args: { "p": Json }; Returns: Json
                           },
"asset_year_ready":
{ Args: { "p_year": number }; Returns: boolean
                           },
"assign_staff_role":
{ Args: { "p": Json }; Returns: Json
                           },
"attach_order_receipt":
{ Args: { "p": Json }; Returns: Json
                           },
"audit_action_area":
{ Args: { "p_action": string }; Returns: string
                           },
"audit_areas_for_me":
{ Args: Record<PropertyKey, never>; Returns: (string)[]
                           },
"audit_log_can_view":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"audit_log_list":
{ Args: { "p"?: Json }; Returns: Json
                           },
"audit_redact_free_text":
{ Args: { "p_ids": (string)[],"p_target_type": string }; Returns: number
                           },
"authority_file_finalize":
{ Args: { "p": Json,"p_id": string }; Returns: Json
                           },
"authority_file_finalize_authorize":
{ Args: { "p": Json }; Returns: Json
                           },
"authority_file_open":
{ Args: { "p": Json }; Returns: Json
                           },
"authority_file_prepare":
{ Args: { "p": Json }; Returns: Json
                           },
"authority_file_release":
{ Args: { "p": Json }; Returns: Json
                           },
"authority_files_mark_removed":
{ Args: { "p_ids": (string)[] }; Returns: number
                           },
"authority_files_to_remove":
{ Args: { "p_limit": number }; Returns: Json
                           },
"authority_request_decide":
{ Args: { "p": Json }; Returns: Json
                           },
"authority_request_deliver":
{ Args: { "p": Json }; Returns: Json
                           },
"authority_request_export":
{ Args: { "p": Json }; Returns: Json
                           },
"authority_request_save":
{ Args: { "p": Json }; Returns: Json
                           },
"authority_requests_list":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"authority_subject_data":
{ Args: { "p_from": string,"p_identification": string,"p_phone": string,"p_profile": string,"p_to": string }; Returns: Json
                           },
"authority_subjects_error":
{ Args: { "p": Json }; Returns: string
                           },
"automation_catalog":
{ Args: Record<PropertyKey, never>; Returns: {
              "category": string,"description": string,"jobname": string,"pausable": boolean,"schedule_kind": string,"sort_order": number,"title": string
            }[]
                           },
"automation_schedule_ok":
{ Args: { "p_kind": string,"p_schedule": string }; Returns: boolean
                           },
"billing_buyer_lookup":
{ Args: { "p_id": string }; Returns: Json
                           },
"billing_required_response":
{ Args: { "p_branch": string,"p_public": boolean }; Returns: Json
                           },
"branch_hours_state":
{ Args: { "p_at": string,"p_branch": string }; Returns: Json
                           },
"branch_invoicing_gap":
{ Args: { "p_branch": string,"p_entity": string,"p_web": boolean }; Returns: string
                           },
"bump_panel_access":
{ Args: { "p_user": string }; Returns: undefined
                           },
"calculate_payroll":
{ Args: { "p": Json }; Returns: Json
                           },
"calculate_profit_sharing":
{ Args: { "p": Json }; Returns: Json
                           },
"calculate_termination":
{ Args: { "p": Json }; Returns: Json
                           },
"cancel_expired_unpaid":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"cancel_order":
{ Args: { "p": Json }; Returns: Json
                           },
"cancel_reservation":
{ Args: { "p": Json }; Returns: Json
                           },
"cancel_reservation_account":
{ Args: { "p": Json }; Returns: Json
                           },
"cancel_termination":
{ Args: { "p": Json }; Returns: Json
                           },
"cancel_unpaid_batch":
{ Args: { "p_notes": (string)[],"p_orders": (string)[] }; Returns: number
                           },
"cash_alert_check":
{ Args: { "p_kind": string,"p_person": string }; Returns: undefined
                           },
"cash_close":
{ Args: { "p_counted": number,"p_forced": boolean,"p_session": string }; Returns: Json
                           },
"cash_expected":
{ Args: { "p_session": string }; Returns: number
                           },
"cash_open_tab_ids":
{ Args: { "p_session": string }; Returns: (string)[]
                           },
"cash_open_tabs":
{ Args: { "p_session": string }; Returns: number
                           },
"cash_sessions_overview":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"cash_setting":
{ Args: { "p_default": number,"p_key": string }; Returns: number
                           },
"cash_voids":
{ Args: { "p_since": string }; Returns: {
              "at": string,"branch_id": string,"cash_session_id": string,"kind": string,"note": string,"order_id": string,"person": string,"total": number
            }[]
                           },
"cash_voids_report":
{ Args: { "p": Json }; Returns: Json
                           },
"classify_interval":
{ Args: { "p_day_cap": number,"p_day_worked": number,"p_end": string,"p_night_from": number,"p_night_to": number,"p_special_1": boolean,"p_special_2": boolean,"p_start": string,"p_week_left": number }; Returns: Json
                           },
"classify_work_hours":
{ Args: { "p_daily_hours"?: number,"p_end": string,"p_holiday_scope"?: string,"p_rest_days"?: (number)[],"p_start": string }; Returns: Json
                           },
"clear_old_delivery_coords":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"client_ip":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"clock_in_out":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"close_cash_session":
{ Args: { "p": Json }; Returns: Json
                           },
"close_no_show_reservation":
{ Args: { "p": Json }; Returns: Json
                           },
"close_not_picked_up":
{ Args: { "p": Json }; Returns: Json
                           },
"collector_record_run":
{ Args: { "p": Json }; Returns: Json
                           },
"collector_targets":
{ Args: { "p_platform": string }; Returns: Json
                           },
"collector_upsert_posts":
{ Args: { "p": Json }; Returns: Json
                           },
"competitor_board_rows":
{ Args: { "p_from": string,"p_to": string }; Returns: {
              "baseline_mean": number,"baseline_n": number,"baseline_sd": number,"comments": number,"competitor": string,"competitor_id": string,"engagement": number,"hook_type": string,"id": string,"is_outlier": boolean,"is_own": boolean,"likes": number,"platform": string,"post_type": string,"published_at": string,"saves": number,"shares": number,"tone": string,"topic": string,"url": string,"views": number
            }[]
                           },
"compliance_annual_start":
{ Args: { "p_kind": string,"p_region": string,"p_year": number }; Returns: string
                           },
"compliance_calendar":
{ Args: { "p": Json }; Returns: Json
                           },
"compliance_daily":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"compliance_data_sheet":
{ Args: { "p": Json }; Returns: Json
                           },
"compliance_dates":
{ Args: { "p_entity": string,"p_kind": string,"p_period_start": string,"p_region": string,"p_scope"?: string }; Returns: Json
                           },
"compliance_employee_sync":
{ Args: { "p_employee": string }; Returns: undefined
                           },
"compliance_filing_advance":
{ Args: { "p": Json }; Returns: Json
                           },
"compliance_filing_calculate":
{ Args: { "p": Json }; Returns: Json
                           },
"compliance_filing_correct":
{ Args: { "p": Json }; Returns: Json
                           },
"compliance_filing_dataset":
{ Args: { "p_end"?: string,"p_entity": string,"p_kind": string,"p_region"?: string,"p_start": string }; Returns: Json
                           },
"compliance_filing_detail":
{ Args: { "p": Json }; Returns: Json
                           },
"compliance_filing_export":
{ Args: { "p": Json }; Returns: Json
                           },
"compliance_filing_period":
{ Args: { "p_entity": string,"p_kind": string,"p_region"?: string,"p_start": string }; Returns: unknown
                           },
"compliance_filing_store":
{ Args: { "p_data": Json,"p_id": string }; Returns: undefined
                           },
"compliance_filing_store_file":
{ Args: { "p": Json,"p_id": string }; Returns: Json
                           },
"compliance_filings_list":
{ Args: { "p": Json }; Returns: Json
                           },
"compliance_guard":
{ Args: { "p_perms": (string)[] }; Returns: Json
                           },
"compliance_iess_dataset":
{ Args: { "p_entity": string,"p_month": string }; Returns: Json
                           },
"compliance_mark_done":
{ Args: { "p": Json }; Returns: Json
                           },
"compliance_modules_enabled":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"compliance_obligation_detail":
{ Args: { "p": Json }; Returns: Json
                           },
"compliance_obligation_json":
{ Args: { "p_id": string }; Returns: Json
                           },
"compliance_overview":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"compliance_receipt_discard":
{ Args: { "p": Json }; Returns: Json
                           },
"compliance_receipt_finalize":
{ Args: { "p": Json,"p_id": string }; Returns: Json
                           },
"compliance_receipt_finalize_authorize":
{ Args: { "p": Json }; Returns: Json
                           },
"compliance_receipt_open":
{ Args: { "p": Json }; Returns: Json
                           },
"compliance_receipt_prepare":
{ Args: { "p": Json }; Returns: Json
                           },
"compliance_receipt_release":
{ Args: { "p": Json }; Returns: Json
                           },
"compliance_receipts_mark_removed":
{ Args: { "p_ids": (string)[] }; Returns: number
                           },
"compliance_receipts_to_remove":
{ Args: { "p_limit": number }; Returns: Json
                           },
"compliance_reminder_recipients":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"compliance_reminder_thresholds":
{ Args: Record<PropertyKey, never>; Returns: (number)[]
                           },
"compliance_reminders_due":
{ Args: { "p_limit": number }; Returns: Json
                           },
"compliance_reminders_mark_sent":
{ Args: { "p_items": Json }; Returns: number
                           },
"compliance_reminders_pending":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"compliance_reminders_record":
{ Args: { "p": Json }; Returns: undefined
                           },
"compliance_resync_recent":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"compliance_retire":
{ Args: { "p_ids": (string)[],"p_note": string }; Returns: undefined
                           },
"compliance_runs_blockers":
{ Args: { "p_entity"?: string,"p_from": string,"p_to": string }; Returns: Json
                           },
"compliance_set_status":
{ Args: { "p": Json }; Returns: Json
                           },
"compliance_shift":
{ Args: { "p_day": string,"p_rule": string,"p_scope": string }; Returns: string
                           },
"compliance_start_on":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"compliance_sync":
{ Args: { "p_from": string,"p_to": string }; Returns: number
                           },
"compliance_threshold":
{ Args: { "p_days_left": number }; Returns: number
                           },
"compliance_upsert":
{ Args: { "p_dates": Json,"p_employee": string,"p_entity": string,"p_kind": string,"p_region": string }; Returns: string
                           },
"compliance_window":
{ Args: { "p_digit": number,"p_key": string,"p_on": string,"p_scope": string,"p_year": number }; Returns: unknown
                           },
"compliance_withholding_dataset":
{ Args: { "p_entity": string,"p_from": string,"p_to": string }; Returns: Json
                           },
"confirm_legal_notice":
{ Args: { "p": Json }; Returns: Json
                           },
"confirm_payment":
{ Args: { "p": Json }; Returns: Json
                           },
"contact_retention_daily":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"correct_order_item":
{ Args: { "p": Json }; Returns: Json
                           },
"covers_staff_member":
{ Args: { "p_extra": (string)[],"p_user": string,"p_with_roles": boolean }; Returns: boolean
                           },
"create_order":
{ Args: { "p_items": Json,"p_order": Json }; Returns: Json
                           },
"create_org_unit_kind":
{ Args: { "p_name": string }; Returns: Json
                           },
"create_payroll_run":
{ Args: { "p": Json }; Returns: Json
                           },
"create_profit_sharing_run":
{ Args: { "p": Json }; Returns: Json
                           },
"create_reservation":
{ Args: { "p_accounts": Json,"p_reservation": Json }; Returns: Json
                           },
"credit_note_fits":
{ Args: { "p_note": string }; Returns: boolean
                           },
"current_tenant_id":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"customer_record":
{ Args: { "p": Json }; Returns: Json
                           },
"customers_guard":
{ Args: { "p_mfa"?: boolean,"p_perm": string }; Returns: Json
                           },
"customers_search":
{ Args: { "p": Json }; Returns: Json
                           },
"daily_points":
{ Args: { "p_from": string,"p_to": string }; Returns: {
              "collected": number,"day": string,"orders_count": number,"payroll": number,"purchases": number,"revenue": number,"vat": number
            }[]
                           },
"days_360":
{ Args: { "p_from": string,"p_to": string }; Returns: number
                           },
"decide_cash_movement":
{ Args: { "p": Json }; Returns: Json
                           },
"decide_refund":
{ Args: { "p": Json }; Returns: Json
                           },
"decide_reservation_refund":
{ Args: { "p": Json }; Returns: Json
                           },
"default_branch_id":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"delete_branch_permit":
{ Args: { "p_id": string }; Returns: Json
                           },
"delete_cash_register":
{ Args: { "p_id": string }; Returns: Json
                           },
"delete_employee_leave":
{ Args: { "p_id": string }; Returns: Json
                           },
"delete_menu_item_model":
{ Args: { "p": Json }; Returns: Json
                           },
"delete_my_account":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"delete_org_unit":
{ Args: { "p_id": string }; Returns: Json
                           },
"delete_payroll_adjustment":
{ Args: { "p_id": string }; Returns: Json
                           },
"delete_payroll_run":
{ Args: { "p_id": string }; Returns: Json
                           },
"delete_profit_sharing_run":
{ Args: { "p_id": string }; Returns: Json
                           },
"delete_purchase":
{ Args: { "p_purchase_id": string }; Returns: Json
                           },
"delete_role":
{ Args: { "p_id": string }; Returns: Json
                           },
"delete_tax_rate_period":
{ Args: { "p_id": string,"p_reason"?: string }; Returns: Json
                           },
"delete_termination_line":
{ Args: { "p_id": string }; Returns: Json
                           },
"delete_test_invoice":
{ Args: { "p_id": string }; Returns: Json
                           },
"delete_work_shift":
{ Args: { "p_id": string }; Returns: Json
                           },
"delivery_costs":
{ Args: { "p_from": string,"p_to": string }; Returns: Json
                           },
"delivery_fee_quote":
{ Args: { "p_distance_km": number }; Returns: Json
                           },
"delivery_fee_tiers_error":
{ Args: { "p_value": Json }; Returns: string
                           },
"delivery_location_info":
{ Args: { "p_lat": number,"p_lng": number }; Returns: Json
                           },
"delivery_origin":
{ Args: { "p_branch": string,"p_lat": number,"p_lng": number }; Returns: Json
                           },
"delivery_zone_for":
{ Args: { "p_lat": number,"p_lng": number }; Returns: Json
                           },
"digits_only":
{ Args: { "p": string }; Returns: string
                           },
"discard_receipt":
{ Args: { "p_path": string }; Returns: Json
                           },
"dismiss_credit_note_request":
{ Args: { "p_id": string }; Returns: Json
                           },
"dismiss_uninvoiced_sale":
{ Args: { "p": Json }; Returns: Json
                           },
"dispatch_order":
{ Args: { "p_driver_cost": number,"p_driver_id": string,"p_order_id": string }; Returns: Json
                           },
"document_type_perm":
{ Args: { "p_type": string }; Returns: string
                           },
"employee_branch_on":
{ Args: { "p_employee": string,"p_on": string }; Returns: string
                           },
"employee_contracts":
{ Args: { "p_employee": string }; Returns: {
              "c_from": string,"c_to": string
            }[]
                           },
"employee_dependents_count":
{ Args: { "p_employee": string,"p_on": string,"p_purpose": string }; Returns: number
                           },
"employee_document_discard":
{ Args: { "p": Json }; Returns: Json
                           },
"employee_document_finalize":
{ Args: { "p": Json,"p_id": string }; Returns: Json
                           },
"employee_document_finalize_authorize":
{ Args: { "p": Json }; Returns: Json
                           },
"employee_document_hold":
{ Args: { "p": Json }; Returns: Json
                           },
"employee_document_open":
{ Args: { "p": Json }; Returns: Json
                           },
"employee_document_prepare":
{ Args: { "p": Json }; Returns: Json
                           },
"employee_document_release":
{ Args: { "p": Json }; Returns: Json
                           },
"employee_documents_mark_removed":
{ Args: { "p_ids": (string)[] }; Returns: number
                           },
"employee_documents_overview":
{ Args: { "p": Json }; Returns: Json
                           },
"employee_documents_to_remove":
{ Args: { "p_limit": number }; Returns: Json
                           },
"employee_earnings_months":
{ Args: { "p_employee": string,"p_from": string,"p_to": string }; Returns: Json
                           },
"employee_entity_on":
{ Args: { "p_employee": string,"p_on": string }; Returns: string
                           },
"employee_hours_detail":
{ Args: { "p_employee": string,"p_from": string,"p_to": string }; Returns: {
              "entry_id": string,"entry_in": string,"entry_out": string,"extraordinary": number,"inside": boolean,"late_supplementary": number,"minor": boolean,"night": number,"ordinary": number,"supplementary": number,"work_day": string
            }[]
                           },
"employee_month_hours":
{ Args: { "p_employee": string,"p_month": string }; Returns: Json
                           },
"employee_on_legal_hold":
{ Args: { "p_employee": string }; Returns: boolean
                           },
"employee_protected_status":
{ Args: { "p_employee": string }; Returns: boolean
                           },
"employee_schedule_overview":
{ Args: { "p": Json }; Returns: Json
                           },
"employee_tax_year_detail":
{ Args: { "p": Json }; Returns: Json
                           },
"employee_tax_year_keys":
{ Args: Record<PropertyKey, never>; Returns: (string)[]
                           },
"employee_vacation_balance":
{ Args: { "p_employee": string,"p_on": string }; Returns: Json
                           },
"employee_vacation_balance_safe":
{ Args: { "p_employee": string,"p_on": string }; Returns: Json
                           },
"employees_overview":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"enable_sri_production":
{ Args: { "p": Json }; Returns: Json
                           },
"end_expense":
{ Args: { "p_id": string,"p_last_day": string }; Returns: Json
                           },
"ensure_my_profile":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"entity_accumulates":
{ Args: { "p_entity": string,"p_from": string,"p_region"?: string,"p_to": string,"p_which": string }; Returns: boolean
                           },
"entity_has_staff":
{ Args: { "p_entity": string,"p_from": string,"p_region"?: string,"p_to": string }; Returns: boolean
                           },
"entity_holiday_scope":
{ Args: { "p_entity": string }; Returns: string
                           },
"entity_keeps_books":
{ Args: { "p_entity": string,"p_year": number }; Returns: boolean
                           },
"expense_amount_between":
{ Args: { "p_expense": string,"p_from": string,"p_to": string }; Returns: number
                           },
"export_my_data":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"finance_budget_report":
{ Args: { "p_month": string }; Returns: Json
                           },
"finance_cashflow":
{ Args: { "p_from": string,"p_to": string }; Returns: Json
                           },
"finance_day_detail":
{ Args: { "p_day": string }; Returns: Json
                           },
"finance_dish_margin":
{ Args: { "p_from": string,"p_to": string }; Returns: Json
                           },
"finance_guard":
{ Args: { "p_manage"?: boolean }; Returns: Json
                           },
"finance_household":
{ Args: { "p_from": string,"p_to": string }; Returns: Json
                           },
"finance_losses":
{ Args: { "p_from": string,"p_to": string }; Returns: Json
                           },
"finance_months_error":
{ Args: { "p_from": string,"p_to": string }; Returns: string
                           },
"finance_payroll_estimate":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"finance_pnl":
{ Args: { "p_from": string,"p_to": string }; Returns: Json
                           },
"finance_projection":
{ Args: { "p_month"?: string }; Returns: Json
                           },
"finance_range_breakdown":
{ Args: { "p_from": string,"p_to": string }; Returns: Json
                           },
"finance_sale_tax_lines":
{ Args: { "p_from": string,"p_to": string }; Returns: {
              "amount": number,"base": number,"day": string,"menu_item_id": string,"order_id": string,"order_item_id": string,"tax": number
            }[]
                           },
"finance_sales_heatmap":
{ Args: { "p_filters"?: Json,"p_from": string,"p_to": string }; Returns: Json
                           },
"finance_vat_between":
{ Args: { "p_from": string,"p_to": string }; Returns: {
              "day": string,"tax": number
            }[]
                           },
"find_loyalty_member":
{ Args: { "p_cedula": string }; Returns: Json
                           },
"forget_my_allergens":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"get_charge_rule":
{ Args: { "p_order": string }; Returns: Json
                           },
"get_guided_config":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"get_module_switches":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"get_my_allergens":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"get_order_sounds":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"get_payment_options":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"get_payment_settings":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"get_public_business_profile":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"get_push_config":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"get_push_status":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"get_retention_status":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"grant_temporary_permission":
{ Args: { "p": Json }; Returns: Json
                           },
"has_confidentiality":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"has_permission":
{ Args: { "p_branch"?: string,"p_key": string }; Returns: boolean
                           },
"has_tenant_permission":
{ Args: { "p_key": string }; Returns: boolean
                           },
"holds_all_permissions":
{ Args: { "p_keys": (string)[] }; Returns: boolean
                           },
"holds_permissions_in_scope":
{ Args: { "p_branch": string,"p_keys": (string)[],"p_unit": string }; Returns: boolean
                           },
"holiday_hours_list":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"holiday_scope":
{ Args: { "p_branch": string }; Returns: string
                           },
"holidays_loaded":
{ Args: { "p_day": string,"p_scope": string }; Returns: boolean
                           },
"household_purchase_totals":
{ Args: { "p_from": string,"p_to": string }; Returns: {
              "day": string,"total": number
            }[]
                           },
"hr_anonymize_expired":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"hr_anonymized_snapshot":
{ Args: { "p": Json }; Returns: Json
                           },
"integration_for":
{ Args: { "p_provider": string }; Returns: Json
                           },
"integration_input_error":
{ Args: { "p_config": Json,"p_provider": string,"p_value": string }; Returns: string
                           },
"inventory_apply":
{ Args: { "p_at"?: string,"p_branch"?: string,"p_item": string,"p_kind": string,"p_order"?: string,"p_purchase"?: string,"p_qty": number,"p_reason"?: string,"p_transfer"?: string,"p_unit_cost"?: number }; Returns: Json
                           },
"inventory_branch_quantity":
{ Args: { "p_branch": string,"p_item": string }; Returns: number
                           },
"inventory_branch_stock":
{ Args: { "p"?: Json }; Returns: Json
                           },
"inventory_coverage_rows":
{ Args: { "p_weeks": number }; Returns: {
              "coverage_days": number,"daily_demand": number,"dishes": Json,"forecast_confidence": string,"inventory_item_id": string,"lead_time_days": number,"min_quantity": number,"name": string,"safety_margin_days": number,"stock_now": number,"suggested_qty": number,"trend": string,"unit": string
            }[]
                           } |
{ Args: { "p_branch": string,"p_weeks": number }; Returns: {
              "coverage_days": number,"daily_demand": number,"dishes": Json,"forecast_confidence": string,"inventory_item_id": string,"lead_time_days": number,"min_quantity": number,"name": string,"safety_margin_days": number,"stock_now": number,"suggested_qty": number,"trend": string,"unit": string
            }[]
                           },
"inventory_movements_list":
{ Args: { "p"?: Json }; Returns: Json
                           },
"inventory_production_possible":
{ Args: { "p_weeks"?: number }; Returns: Json
                           } |
{ Args: { "p_branch": string,"p_weeks": number }; Returns: Json
                           },
"inventory_valuation":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"inventory_view_branches":
{ Args: Record<PropertyKey, never>; Returns: (string)[]
                           },
"invoice_for_signing":
{ Args: { "p_invoice": string }; Returns: Json
                           },
"invoice_orphan_files":
{ Args: { "p_limit": number }; Returns: Json
                           },
"invoice_send_allowed":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"invoice_send_denied":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"invoice_test_keep_until":
{ Args: { "p_issue": string }; Returns: string
                           },
"invoice_urgency":
{ Args: { "p_kind": string,"p_now"?: string,"p_since": string,"p_status": string }; Returns: Json
                           },
"invoices_expired":
{ Args: { "p_limit": number }; Returns: Json
                           },
"invoices_list":
{ Args: { "p"?: Json }; Returns: Json
                           },
"ir_exemptions":
{ Args: { "p_age_on": string,"p_employee": string,"p_on": string }; Returns: Json
                           },
"ir_personal_expense_rebate":
{ Args: { "p_dependents_on": string,"p_employee": string,"p_expenses": number,"p_on": string }; Returns: Json
                           },
"is_admin":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"is_business_day":
{ Args: { "p_day": string,"p_scope"?: string }; Returns: boolean
                           },
"is_holiday":
{ Args: { "p_day": string,"p_scope"?: string }; Returns: boolean
                           },
"is_module_enabled":
{ Args: { "p_key": string }; Returns: boolean
                           },
"is_non_working_day":
{ Args: { "p_day": string,"p_scope"?: string }; Returns: boolean
                           },
"is_own_employee":
{ Args: { "p_employee": string }; Returns: boolean
                           },
"is_own_id_number":
{ Args: { "p_id_number": string }; Returns: boolean
                           },
"is_platform_admin":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"is_receipt_url":
{ Args: { "p": string }; Returns: boolean
                           },
"is_translations":
{ Args: { "p": Json }; Returns: boolean
                           },
"is_valid_billing_id":
{ Args: { "p": string }; Returns: boolean
                           },
"is_valid_cedula":
{ Args: { "p": string }; Returns: boolean
                           },
"issue_credit_note":
{ Args: { "p": Json }; Returns: Json
                           },
"jobs_dispatch":
{ Args: { "p_function": string }; Returns: undefined
                           },
"jobs_post":
{ Args: { "p_body": Json,"p_function": string }; Returns: boolean
                           },
"jobs_token_ok":
{ Args: { "p_token": string }; Returns: boolean
                           },
"labor_scope":
{ Args: { "p_branch": string }; Returns: string
                           },
"leave_payers":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"legal_choice":
{ Args: { "p_allowed": (string)[],"p_key": string,"p_on": string,"p_scope": string }; Returns: string
                           },
"legal_digit_value":
{ Args: { "p_digit": number,"p_key": string,"p_on": string }; Returns: string
                           },
"legal_entity_tax_first_config":
{ Args: { "p_entity": string,"p_regime": string }; Returns: boolean
                           },
"legal_entity_tax_profile":
{ Args: { "p_entity": string,"p_on": string }; Returns: Json
                           },
"legal_month_day":
{ Args: { "p_key": string,"p_on": string,"p_scope": string,"p_year": number }; Returns: string
                           },
"legal_num":
{ Args: { "p_key": string,"p_on"?: string,"p_scope"?: string }; Returns: number
                           },
"legal_num_or_null":
{ Args: { "p_key": string,"p_on": string,"p_scope"?: string }; Returns: number
                           },
"legal_param":
{ Args: { "p_key": string,"p_on"?: string,"p_scope"?: string }; Returns: Json
                           },
"legal_param_full":
{ Args: { "p_key": string,"p_on"?: string,"p_scope"?: string }; Returns: Json
                           },
"legal_pending_notices":
{ Args: { "p_from": string,"p_keys": (string)[],"p_to": string }; Returns: Json
                           },
"legal_scope_in_use":
{ Args: { "p_scope": string }; Returns: boolean
                           },
"legal_value_in_text":
{ Args: { "p_text": string,"p_value": Json }; Returns: boolean
                           },
"legal_versions_signature":
{ Args: { "p_from": string,"p_keys": (string)[],"p_to": string }; Returns: string
                           },
"legal_watch_business_day":
{ Args: { "p_month": number,"p_n": number,"p_year": number }; Returns: string
                           },
"legal_watch_close_health":
{ Args: { "p_kind": string,"p_note": string,"p_source": string }; Returns: number
                           },
"legal_watch_coverage_gaps":
{ Args: { "p_horizon"?: number,"p_on": string }; Returns: Json
                           },
"legal_watch_evidence_expected":
{ Args: { "p_sha": string }; Returns: boolean
                           },
"legal_watch_evidence_path":
{ Args: { "p_detection": string }; Returns: string
                           },
"legal_watch_evidence_stored":
{ Args: { "p": Json }; Returns: Json
                           },
"legal_watch_expected_missing":
{ Args: { "p_on": string }; Returns: Json
                           },
"legal_watch_impact":
{ Args: { "p_from": string,"p_keys": (string)[],"p_scope": string }; Returns: Json
                           },
"legal_watch_mark_alerted":
{ Args: { "p": Json }; Returns: Json
                           },
"legal_watch_payroll_alerts":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"legal_watch_pending_alerts":
{ Args: { "p": Json }; Returns: Json
                           },
"legal_watch_record":
{ Args: { "p": Json }; Returns: Json
                           },
"legal_watch_scheduled_checks":
{ Args: { "p_on"?: string }; Returns: Json
                           },
"legal_watch_source_result":
{ Args: { "p": Json }; Returns: Json
                           },
"legal_watch_sources":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"legal_watch_token_ok":
{ Args: { "p_token": string }; Returns: boolean
                           },
"legal_watch_upsert_detection":
{ Args: { "p": Json }; Returns: Json
                           },
"legal_watch_url_ok":
{ Args: { "p_url": string }; Returns: boolean
                           },
"list_automations":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"log_audit":
{ Args: { "p_action": string,"p_detail"?: Json,"p_target_id"?: string,"p_target_type"?: string }; Returns: undefined
                           },
"loyalty_cedula_hmac":
{ Args: { "p_cedula": string }; Returns: string
                           },
"mark_driver_paid":
{ Args: { "p_order_id": string,"p_paid": boolean }; Returns: Json
                           },
"mark_receipts_removed":
{ Args: { "p_ids": (number)[] }; Returns: Json
                           },
"mark_reservation_seen":
{ Args: { "p_reservation": string }; Returns: Json
                           },
"marketing_text_list":
{ Args: { "p_items": number,"p_max": number,"p_min": number,"p_value": Json }; Returns: Json
                           },
"mdt_dataset":
{ Args: { "p_entity": string,"p_kind": string,"p_region": string,"p_start": string }; Returns: Json
                           },
"mdt_period":
{ Args: { "p_kind": string,"p_region": string,"p_start": string }; Returns: unknown
                           },
"mdt_row":
{ Args: { "p_amount": number,"p_days": number,"p_dependents": number,"p_employee": string,"p_hours": number,"p_monthly": boolean,"p_weekly": number }; Returns: Json
                           },
"mdt_slip_in_scope":
{ Args: { "p_entity": string,"p_region": string,"p_slip": string }; Returns: boolean
                           },
"mdt_termination_lines":
{ Args: { "p_concepts": (string)[],"p_employee": string }; Returns: {
              "amount": number,"covers_from": string,"covers_to": string,"labor_region": string,"legal_entity_id": string
            }[]
                           },
"menu_portions_available":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"menu_portions_compute":
{ Args: Record<PropertyKey, never>; Returns: {
              "combo": boolean,"menu_item_id": string,"portions": number,"variant_key": string
            }[]
                           } |
{ Args: { "p_branch": string }; Returns: {
              "combo": boolean,"menu_item_id": string,"portions": number,"variant_key": string
            }[]
                           },
"menu_portions_map":
{ Args: { "p_branch": string }; Returns: Json
                           },
"menu_sold_out":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"menu_sold_out_ids":
{ Args: { "p_branch": string }; Returns: Json
                           },
"menu_variant_key":
{ Args: { "p_label": string,"p_menu_item": string,"p_ref": string }; Returns: string
                           },
"menu_weekdays_text":
{ Args: { "p_days": (number)[] }; Returns: string
                           },
"merge_reservation_accounts":
{ Args: { "p": Json }; Returns: Json
                           },
"minutes_to_hours":
{ Args: { "p": Json }; Returns: Json
                           },
"mkt_archive_query":
{ Args: { "p_archived": boolean,"p_id": string }; Returns: Json
                           },
"mkt_competitor_board":
{ Args: { "p_from": string,"p_to": string }; Returns: Json
                           },
"mkt_customer_insights":
{ Args: { "p_filters"?: Json,"p_from": string,"p_to": string }; Returns: Json
                           },
"mkt_customer_weekday_regularity":
{ Args: { "p_filters"?: Json,"p_from": string,"p_to": string }; Returns: Json
                           },
"mkt_dish_quality":
{ Args: { "p_filters"?: Json,"p_from": string,"p_to": string }; Returns: Json
                           },
"mkt_explore":
{ Args: { "p_dimensions": (string)[],"p_filters"?: Json,"p_from": string,"p_metrics": (string)[],"p_to": string }; Returns: Json
                           },
"mkt_explore_error":
{ Args: { "p_dimensions": (string)[],"p_metrics": (string)[] }; Returns: string
                           },
"mkt_filters_error":
{ Args: { "p_filters": Json,"p_from": string,"p_to": string }; Returns: string
                           },
"mkt_frequent_min":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"mkt_inventory_coverage":
{ Args: { "p_weeks": number }; Returns: Json
                           },
"mkt_item_affinity":
{ Args: { "p_filters"?: Json,"p_from": string,"p_to": string }; Returns: Json
                           },
"mkt_orders":
{ Args: { "p_filters": Json,"p_from": string,"p_to": string }; Returns: {
              "channel": string,"hour": number,"order_id": string,"order_type": string,"total": number,"weekday": number
            }[]
                           },
"mkt_orders_by_sale":
{ Args: { "p_filters": Json,"p_from": string,"p_to": string }; Returns: {
              "channel": string,"hour": number,"order_id": string,"order_type": string,"total": number,"weekday": number
            }[]
                           },
"mkt_people_guard":
{ Args: { "p_filters": Json,"p_from": string,"p_to": string }; Returns: Json
                           },
"mkt_person_orders":
{ Args: { "p_filters": Json,"p_from": string,"p_to": string }; Returns: {
              "created_local": string,"hour": number,"order_id": string,"person_key": string,"person_kind": string,"person_label": string,"person_name": string,"person_tag": string,"total": number,"weekday": number
            }[]
                           },
"mkt_prep_suggestion":
{ Args: { "p_date"?: string }; Returns: Json
                           },
"mkt_refresh_zone_stats":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"mkt_sales_by_item":
{ Args: { "p_filters"?: Json,"p_from": string,"p_to": string }; Returns: Json
                           },
"mkt_sales_by_zone":
{ Args: { "p_filters"?: Json,"p_from": string,"p_to": string }; Returns: Json
                           },
"mkt_sales_heatmap":
{ Args: { "p_filters"?: Json,"p_from": string,"p_to": string }; Returns: Json
                           },
"mkt_save_query":
{ Args: { "p_dimensions": (string)[],"p_filters"?: Json,"p_from": string,"p_metrics": (string)[],"p_name": string,"p_to": string }; Returns: Json
                           },
"mkt_top_customers_by_item":
{ Args: { "p_filters"?: Json,"p_from": string,"p_to": string }; Returns: Json
                           },
"mkt_weekday_patterns":
{ Args: { "p_filters"?: Json,"p_from": string,"p_to": string }; Returns: Json
                           },
"mkt_zone_stats":
{ Args: { "p_from": string,"p_to": string }; Returns: Json
                           },
"move_branch":
{ Args: { "p": Json }; Returns: Json
                           },
"move_org_unit":
{ Args: { "p": Json }; Returns: Json
                           },
"move_reservation_item":
{ Args: { "p": Json }; Returns: Json
                           },
"my_cash_context":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"my_clock_status":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"my_employee_record":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"my_inventory_branches":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"my_known_cedulas":
{ Args: Record<PropertyKey, never>; Returns: (string)[]
                           },
"my_order_branches":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"my_payslips":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"my_permissions":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"my_purchase_branches":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"my_tax_certificates":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"my_vacation_balance":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"online_payment_confirm":
{ Args: { "p": Json }; Returns: Json
                           },
"online_payment_prepare":
{ Args: { "p": Json }; Returns: Json
                           },
"online_payment_reverse_info":
{ Args: { "p": Json }; Returns: Json
                           },
"online_payment_voided":
{ Args: { "p": Json }; Returns: Json
                           },
"online_payments_reverse_due":
{ Args: { "p_limit": number }; Returns: Json
                           },
"online_reverse_max_attempts":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"open_cash_session":
{ Args: { "p": Json }; Returns: Json
                           },
"operational_permission_keys":
{ Args: Record<PropertyKey, never>; Returns: (string)[]
                           },
"order_accepts_items":
{ Args: { "o": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']> }; Returns: boolean
                           },
"order_advance_applied":
{ Args: { "p_order": string }; Returns: number
                           },
"order_can_undo":
{ Args: { "o": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']> }; Returns: boolean
                           },
"order_cash_collected":
{ Args: { "o": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']> }; Returns: number
                           },
"order_delivered_paid":
{ Args: { "o": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']> }; Returns: boolean
                           },
"order_has_invoice":
{ Args: { "p_order": string }; Returns: boolean
                           },
"order_hours_check":
{ Args: { "p_at": string,"p_branch": string,"p_reservation": boolean }; Returns: Json
                           },
"order_hours_status":
{ Args: { "p"?: Json }; Returns: Json
                           },
"order_in_my_tenant":
{ Args: { "p_order_id": string }; Returns: boolean
                           },
"order_invoice_badge":
{ Args: { "o": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']> }; Returns: Json
                           },
"order_item_modifiers_error":
{ Args: { "p_menu_item": string,"p_mods": Json }; Returns: string
                           },
"order_items_blocker":
{ Args: { "o": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']> }; Returns: string
                           },
"order_kitchen_next":
{ Args: { "p_status": Database["public"]['Enums']["order_status"],"p_type": Database["public"]['Enums']["order_type"] }; Returns: Database["public"]['Enums']["order_status"]
                           },
"order_kitchen_started":
{ Args: { "p_order": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']> }; Returns: boolean
                           },
"order_line_stock_needs":
{ Args: { "p_line": string,"p_qty": number }; Returns: {
              "inventory_item_id": string,"needed": number
            }[]
                           },
"order_lines_service":
{ Args: { "p_branch": string,"p_lines": Json,"p_order_type": string }; Returns: number
                           },
"order_mark_paid":
{ Args: { "p_method": string,"p_order": string,"p_provider_ref"?: string }; Returns: boolean
                           },
"order_net_sale":
{ Args: { "o": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']> }; Returns: number
                           },
"order_online_reverse":
{ Args: { "o": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']> }; Returns: string
                           },
"order_payment_fix_apply":
{ Args: { "o": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']>,"r": Omit<Database["public"]['Tables']["refund_requests"]['Row'], Database["public"]['Tables']["refund_requests"]['ComputedFields']> }; Returns: Json
                           },
"order_payment_fix_case":
{ Args: { "o": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']> }; Returns: string
                           },
"order_reason_ok":
{ Args: { "p_action": string,"p_code": string,"p_note": string }; Returns: boolean
                           },
"order_receipt_deadline":
{ Args: { "o": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']> }; Returns: string
                           },
"order_receipt_missing":
{ Args: { "o": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']> }; Returns: boolean
                           },
"order_refund_execute":
{ Args: { "p_order": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']>,"p_request": Omit<Database["public"]['Tables']["refund_requests"]['Row'], Database["public"]['Tables']["refund_requests"]['ComputedFields']> }; Returns: Json
                           },
"order_refund_request":
{ Args: { "o": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']> }; Returns: Json
                           },
"order_refund_service":
{ Args: { "f": Omit<Database["public"]['Tables']["order_refunds"]['Row'], Database["public"]['Tables']["order_refunds"]['ComputedFields']> }; Returns: number
                           },
"order_removal_blocker":
{ Args: { "p_order": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']> }; Returns: string
                           },
"order_remove_item":
{ Args: { "p_order": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']>,"p_req": Omit<Database["public"]['Tables']["refund_requests"]['Row'], Database["public"]['Tables']["refund_requests"]['ComputedFields']> }; Returns: Json
                           },
"order_reservation_locked":
{ Args: { "p_order": string }; Returns: boolean
                           },
"order_sale_at":
{ Args: { "o": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']> }; Returns: string
                           },
"order_service_collected":
{ Args: { "o": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']> }; Returns: number
                           },
"order_service_share":
{ Args: { "p_amount": number,"p_menu_item": string,"p_order": string,"p_qty": number }; Returns: number
                           },
"order_take_stock":
{ Args: { "p_kind": string,"p_needs": Json,"p_order": string,"p_reason": string }; Returns: Json
                           },
"order_tax_lines":
{ Args: { "p_on": string,"p_order": string }; Returns: {
              "base": number,"description": string,"kind": string,"line_no": number,"main_code": string,"order_item_id": string,"quantity": number,"rate": number,"rate_code": string,"tax": number,"unit_price": number
            }[]
                           },
"order_visible_without_history":
{ Args: { "o": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']> }; Returns: boolean
                           },
"order_void_waste":
{ Args: { "p_code": string,"p_order": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']> }; Returns: boolean
                           },
"order_was_delivered":
{ Args: { "p_order": Omit<Database["public"]['Tables']["orders"]['Row'], Database["public"]['Tables']["orders"]['ComputedFields']> }; Returns: boolean
                           },
"orders_day_start":
{ Args: { "p_at": string }; Returns: string
                           },
"orders_kpis":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"orders_touch":
{ Args: { "p_ids": (string)[] }; Returns: undefined
                           },
"own_employee_refusal":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"password_reauth_required":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"payroll_calculate_slip":
{ Args: { "p_employee": string,"p_run": string }; Returns: undefined
                           },
"payroll_day_units":
{ Args: { "p_day": string }; Returns: number
                           },
"payroll_income_tax":
{ Args: { "p_base": number,"p_on": string }; Returns: number
                           },
"payroll_inputs_fingerprint":
{ Args: { "p_run": string }; Returns: string
                           },
"payroll_month_branches":
{ Args: { "p_from": string,"p_tenant": string,"p_to": string }; Returns: {
              "branch_id": string
            }[]
                           },
"payroll_monthly_remuneration":
{ Args: { "p_employee": string,"p_on": string }; Returns: number
                           },
"payroll_paid_units":
{ Args: { "p_employee": string,"p_from": string,"p_to": string }; Returns: number
                           },
"payroll_param_keys":
{ Args: Record<PropertyKey, never>; Returns: (string)[]
                           },
"payroll_params_changed":
{ Args: { "p_run": string }; Returns: boolean
                           },
"payroll_pending_notices":
{ Args: { "p_run": string }; Returns: Json
                           },
"payroll_period_locked":
{ Args: { "p_from": string,"p_to": string }; Returns: boolean
                           },
"payroll_read_guard":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"payroll_run_detail":
{ Args: { "p": Json }; Returns: Json
                           },
"payroll_run_export":
{ Args: { "p": Json }; Returns: Json
                           },
"payroll_runs_overview":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"payroll_slip_is_own_closed":
{ Args: { "p_employee": string,"p_run": string }; Returns: boolean
                           },
"payroll_slip_json":
{ Args: { "p_slip": string }; Returns: Json
                           },
"payroll_slip_month_costs":
{ Args: { "p_slip": string }; Returns: {
              "d13": number,"d14": number,"reserve_fund": number,"vacation_taken": number
            }[]
                           },
"payslip_detail":
{ Args: { "p": Json }; Returns: Json
                           },
"permission_branches":
{ Args: { "p_key": string }; Returns: (string)[]
                           },
"platform_detection_decide":
{ Args: { "p": Json }; Returns: Json
                           },
"platform_param_decide":
{ Args: { "p": Json }; Returns: Json
                           },
"platform_param_draft":
{ Args: { "p": Json }; Returns: Json
                           },
"platform_params_overview":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"platform_watch_overview":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"post_engagement":
{ Args: { "p_comments": number,"p_likes": number,"p_platform": string,"p_saves": number,"p_shares": number,"p_views": number }; Returns: number
                           },
"prepare_invoice":
{ Args: { "p_order": string }; Returns: Json
                           },
"prepare_uninvoiced":
{ Args: { "p": Json }; Returns: Json
                           },
"profit_sharing_compute":
{ Args: { "p_run": string }; Returns: undefined
                           },
"profit_sharing_inputs_fingerprint":
{ Args: { "p_run": string }; Returns: string
                           },
"profit_sharing_param_keys":
{ Args: Record<PropertyKey, never>; Returns: (string)[]
                           },
"profit_sharing_run_detail":
{ Args: { "p": Json }; Returns: Json
                           },
"profit_sharing_runs_overview":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"purge_cron_history":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"purge_inactive_drivers":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"purge_invoice":
{ Args: { "p_invoice": string }; Returns: boolean
                           },
"purge_legal_watch_snapshots":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"purge_old_audit_log":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"push_enabled_for":
{ Args: { "p_tenant": string }; Returns: boolean
                           },
"push_endpoint_ok":
{ Args: { "p_endpoint": string }; Returns: boolean
                           },
"push_ready_for":
{ Args: { "p_tenant": string }; Returns: Json
                           },
"push_result":
{ Args: { "p": Json }; Returns: Json
                           },
"push_store_keys":
{ Args: { "p": Json }; Returns: Json
                           },
"push_targets":
{ Args: { "p": Json }; Returns: Json
                           },
"quote_service_charge":
{ Args: { "p_branch"?: string,"p_lines": Json,"p_order_type": string }; Returns: Json
                           },
"raise_salaries_to_minimum":
{ Args: { "p": Json }; Returns: Json
                           },
"rate_limit_hit":
{ Args: { "p_key": string,"p_limit": number,"p_scope": string,"p_window_seconds": number }; Returns: boolean
                           },
"rate_limit_key":
{ Args: { "p": string }; Returns: string
                           },
"rate_limits_active":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"rdep_current_filing":
{ Args: { "p_entity": string,"p_year": number }; Returns: string
                           },
"rdep_dataset":
{ Args: { "p_entity": string,"p_year": number }; Returns: Json
                           },
"read_employee_sensitive":
{ Args: { "p": Json }; Returns: Json
                           },
"reauth_required":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"receipt_claim":
{ Args: { "p_url": string }; Returns: Json
                           },
"receipt_deadline_hours":
{ Args: { "p_kind": string }; Returns: number
                           },
"receipt_in_use":
{ Args: { "p_url": string }; Returns: boolean
                           },
"receipt_path":
{ Args: { "p": string }; Returns: string
                           },
"receipt_slot_ok":
{ Args: { "p_name": string }; Returns: boolean
                           },
"receipt_visible_to_staff":
{ Args: { "p_name": string }; Returns: boolean
                           },
"receipts_enqueue_orphans":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"receipts_mark_removed":
{ Args: { "p_ids": (number)[] }; Returns: number
                           },
"receipts_pending":
{ Args: { "p_limit": number }; Returns: Json
                           },
"recent_password_auth":
{ Args: { "p_max_age_seconds"?: number }; Returns: boolean
                           },
"recent_strong_auth":
{ Args: { "p_max_age_seconds"?: number }; Returns: boolean
                           },
"recipe_lines_for":
{ Args: { "p_combo": boolean,"p_menu_item": string,"p_variant_key": string }; Returns: {
              "inventory_item_id": string,"quantity_needed": number
            }[]
                           },
"record_integration_check":
{ Args: { "p_check": Json,"p_provider": string }; Returns: Json
                           },
"record_invoice_result":
{ Args: { "p": Json,"p_invoice": string }; Returns: Json
                           },
"refresh_zone_daily_stats":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"refund_requests_expire":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"register_cash_movement":
{ Args: { "p": Json }; Returns: Json
                           },
"register_loyalty_member":
{ Args: { "p_cedula": string,"p_form_signed": boolean,"p_name": string,"p_promotions": boolean }; Returns: Json
                           },
"register_purchase":
{ Args: { "p": Json,"p_apply_stock"?: boolean }; Returns: Json
                           },
"register_reservation_payment":
{ Args: { "p": Json }; Returns: Json
                           },
"rehire_employee":
{ Args: { "p": Json }; Returns: Json
                           },
"reissue_invoice":
{ Args: { "p_invoice": string,"p_reason": string }; Returns: Json
                           },
"remove_integration_secret":
{ Args: { "p_provider": string }; Returns: Json
                           },
"remove_signing_certificate":
{ Args: { "p_legal_entity": string,"p_reason"?: string }; Returns: Json
                           },
"remove_unpaid_item":
{ Args: { "p": Json }; Returns: Json
                           },
"rename_reservation_account":
{ Args: { "p": Json }; Returns: Json
                           },
"reopen_order":
{ Args: { "p": Json }; Returns: Json
                           },
"request_employee_correction":
{ Args: { "p": Json }; Returns: Json
                           },
"request_ip_headers":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"request_item_removal":
{ Args: { "p": Json }; Returns: Json
                           },
"request_payment_fix":
{ Args: { "p": Json }; Returns: Json
                           },
"request_refund":
{ Args: { "p": Json }; Returns: Json
                           },
"request_reservation_refund":
{ Args: { "p": Json }; Returns: Json
                           },
"request_revert":
{ Args: { "p": Json }; Returns: Json
                           },
"reschedule_reservation":
{ Args: { "p": Json }; Returns: Json
                           },
"reservation_advance_expected":
{ Args: { "p_reservation": string }; Returns: number
                           },
"reservation_advance_net":
{ Args: { "p_reservation": string }; Returns: number
                           },
"reservation_advance_unused":
{ Args: { "p_reservation": string }; Returns: number
                           },
"reservation_apply_advance":
{ Args: { "p_reservation": string }; Returns: undefined
                           },
"reservation_cancel_accounts":
{ Args: { "p_code": string,"p_note": string,"p_reservation": string }; Returns: number
                           },
"reservation_defer_stock":
{ Args: { "p_order": string }; Returns: undefined
                           },
"reservation_lock_accounts":
{ Args: { "p_reservation": string }; Returns: undefined
                           },
"reservation_money_blocker":
{ Args: { "p_reservation": string }; Returns: string
                           },
"reservation_receipt_deadline":
{ Args: { "p_reservation": string }; Returns: string
                           },
"reservation_refund_policy":
{ Args: { "p_code": string,"p_res": Omit<Database["public"]['Tables']["reservations"]['Row'], Database["public"]['Tables']["reservations"]['ComputedFields']> }; Returns: string
                           },
"reservation_summary":
{ Args: { "p_reservation": string }; Returns: Json
                           },
"reservation_touch_orders":
{ Args: { "p_reservation": string }; Returns: undefined
                           },
"reservations_closeout_daily":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"reserve_receipt_upload":
{ Args: { "p_mime": string }; Returns: Json
                           },
"revert_payment":
{ Args: { "p": Json }; Returns: Json
                           },
"review_cash_alert":
{ Args: { "p": Json }; Returns: Json
                           },
"review_cash_session":
{ Args: { "p": Json }; Returns: Json
                           },
"revoke_staff_role":
{ Args: { "p_id": string }; Returns: Json
                           },
"revoke_temporary_permission":
{ Args: { "p_id": string }; Returns: Json
                           },
"role_permission_branches":
{ Args: { "p_key": string }; Returns: (string)[]
                           },
"role_permission_branches_for":
{ Args: { "p_key": string,"p_user": string }; Returns: (string)[]
                           },
"rrhh_guard":
{ Args: { "p_perm": string }; Returns: Json
                           },
"ruc_mod11_ok":
{ Args: { "p": string,"p_weights": (number)[] }; Returns: boolean
                           },
"run_scheduled_retention":
{ Args: { "p_billing_years"?: number,"p_contact_days"?: number,"p_source"?: string }; Returns: Json
                           },
"save_branch":
{ Args: { "p": Json }; Returns: Json
                           },
"save_branch_permit":
{ Args: { "p": Json }; Returns: Json
                           },
"save_budget":
{ Args: { "p": Json }; Returns: Json
                           },
"save_cash_register":
{ Args: { "p": Json }; Returns: Json
                           },
"save_competitor_profile":
{ Args: { "p": Json }; Returns: Json
                           },
"save_compliance_entity":
{ Args: { "p": Json }; Returns: Json
                           },
"save_compliance_settings":
{ Args: { "p": Json }; Returns: Json
                           },
"save_compliance_template":
{ Args: { "p": Json }; Returns: Json
                           },
"save_delivery_driver":
{ Args: { "p": Json }; Returns: Json
                           },
"save_document_type":
{ Args: { "p": Json }; Returns: Json
                           },
"save_employee":
{ Args: { "p": Json }; Returns: Json
                           },
"save_employee_dependents":
{ Args: { "p": Json }; Returns: Json
                           },
"save_employee_leave":
{ Args: { "p": Json }; Returns: Json
                           },
"save_employee_rest_days":
{ Args: { "p": Json }; Returns: Json
                           },
"save_employee_sensitive":
{ Args: { "p": Json }; Returns: Json
                           },
"save_employee_tax_year":
{ Args: { "p": Json }; Returns: Json
                           },
"save_entity_tax_history":
{ Args: { "p": Json }; Returns: Json
                           },
"save_holiday_hours":
{ Args: { "p": Json }; Returns: Json
                           },
"save_job_position":
{ Args: { "p": Json }; Returns: Json
                           },
"save_legal_entity":
{ Args: { "p": Json }; Returns: Json
                           },
"save_menu_item_allergens":
{ Args: { "p_allergens": (string)[],"p_menu_item_id": string }; Returns: Json
                           },
"save_menu_item_components":
{ Args: { "p": Json }; Returns: Json
                           },
"save_menu_item_model":
{ Args: { "p": Json }; Returns: Json
                           },
"save_menu_item_tax":
{ Args: { "p": Json }; Returns: Json
                           },
"save_my_allergens":
{ Args: { "p": Json }; Returns: Json
                           },
"save_org_unit":
{ Args: { "p": Json }; Returns: Json
                           },
"save_payroll_adjustment":
{ Args: { "p": Json }; Returns: Json
                           },
"save_push_subscription":
{ Args: { "p": Json }; Returns: Json
                           },
"save_role":
{ Args: { "p": Json }; Returns: Json
                           },
"save_sri_emission_point":
{ Args: { "p": Json }; Returns: Json
                           },
"save_sri_establishment":
{ Args: { "p": Json }; Returns: Json
                           },
"save_sri_issuer":
{ Args: { "p": Json }; Returns: Json
                           },
"save_staff_member":
{ Args: { "p": Json }; Returns: Json
                           },
"save_tax_rate_period":
{ Args: { "p": Json }; Returns: Json
                           },
"save_termination":
{ Args: { "p": Json }; Returns: Json
                           },
"save_termination_line":
{ Args: { "p": Json }; Returns: Json
                           },
"save_time_entry":
{ Args: { "p": Json }; Returns: Json
                           },
"save_vacation_settlement":
{ Args: { "p": Json }; Returns: Json
                           },
"save_work_shift":
{ Args: { "p": Json }; Returns: Json
                           },
"service_charge_pct":
{ Args: { "p_branch": string }; Returns: number
                           },
"set_app_setting":
{ Args: { "p_key": string,"p_reason"?: string,"p_value": Json }; Returns: Json
                           },
"set_automation":
{ Args: { "p": Json }; Returns: Json
                           },
"set_branch_labor_region":
{ Args: { "p": Json }; Returns: Json
                           },
"set_branch_location":
{ Args: { "p": Json }; Returns: Json
                           },
"set_driver_active":
{ Args: { "p_active": boolean,"p_driver_id": string }; Returns: Json
                           },
"set_expense_category":
{ Args: { "p": Json }; Returns: Json
                           },
"set_internal_regulation":
{ Args: { "p": Json }; Returns: Json
                           },
"set_module_switch":
{ Args: { "p_enabled": boolean,"p_key": string,"p_reason"?: string }; Returns: Json
                           },
"set_my_consent":
{ Args: { "p_granted": boolean,"p_purpose": string }; Returns: Json
                           },
"set_recipe":
{ Args: { "p_menu_item_id": string,"p_rows": Json,"p_target_batch": number }; Returns: Json
                           },
"set_stock_minimum":
{ Args: { "p": Json }; Returns: Json
                           },
"setting_needs_strong_auth":
{ Args: { "p_key": string,"p_new": Json,"p_old": Json }; Returns: boolean
                           },
"signing_certificate_for":
{ Args: { "p_legal_entity": string }; Returns: Json
                           },
"simulate_termination":
{ Args: { "p": Json }; Returns: Json
                           },
"slip_legal_entity":
{ Args: { "p_slip": string }; Returns: string
                           },
"sri_access_key_check_digit":
{ Args: { "p_digits": string }; Returns: number
                           },
"sri_buyer_required":
{ Args: { "p_amount": number,"p_branch": string }; Returns: boolean
                           },
"sri_certificate_authorize":
{ Args: { "p_legal_entity": string }; Returns: Json
                           },
"sri_claim_invoices":
{ Args: { "p_force": boolean,"p_ids": (string)[],"p_limit": number }; Returns: (string)[]
                           },
"sri_dispatch_now":
{ Args: { "p_invoice": string }; Returns: boolean
                           },
"sri_due_invoices":
{ Args: { "p_limit": number }; Returns: (string)[]
                           },
"sri_final_consumer_cap":
{ Args: { "p_branch": string }; Returns: number
                           },
"sri_invoice_amount":
{ Args: { "p_branch": string,"p_fee": number,"p_lines": Json }; Returns: number
                           },
"sri_invoice_payments":
{ Args: { "p_card_code": string,"p_order": string,"p_payment": string,"p_total": number }; Returns: {
              "payment_code": string,"payments": Json
            }[]
                           },
"sri_issuer_snapshot":
{ Args: { "p_entity": string,"p_establishment": string }; Returns: Json
                           },
"sri_lines_totals":
{ Args: { "p_branch": string,"p_fee": number,"p_lines": Json }; Returns: {
              "bases": number,"taxes": number
            }[]
                           },
"sri_order_invoice_amount":
{ Args: { "p_order": string }; Returns: number
                           },
"sri_payment_code":
{ Args: { "p_card_code": string,"p_method": string,"p_order": string }; Returns: string
                           },
"sri_queue_authorize":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"sri_retry_delay":
{ Args: { "p_attempt": number }; Returns: string
                           },
"sri_rimpe_legend":
{ Args: { "p_regime": string }; Returns: string
                           },
"sri_send_authorize":
{ Args: { "p_invoice": string }; Returns: Json
                           },
"sri_tax_rate":
{ Args: { "p_category": string,"p_date": string,"p_regime": string,"p_tourism": boolean }; Returns: {
              "code": string,"rate": number
            }[]
                           },
"staff_access_overview":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"staff_account_authorize":
{ Args: { "p": Json,"p_action": string }; Returns: Json
                           },
"staff_account_complete":
{ Args: { "p_action": string,"p_actor": string,"p_member": string,"p_user": string }; Returns: Json
                           },
"staff_can_reset":
{ Args: { "p_user": string }; Returns: boolean
                           },
"staff_member_in_scope":
{ Args: { "p_pending": Json,"p_user": string }; Returns: boolean
                           },
"staff_permission_ok":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"staff_roles_all_operational":
{ Args: { "p_user": string }; Returns: boolean
                           },
"staff_spans":
{ Args: { "p_tenant": string }; Returns: {
              "employee_id": string,"labor_region": string,"legal_entity_id": string,"span_from": string,"span_to": string
            }[]
                           },
"store_integration_secret":
{ Args: { "p_actor": string,"p_check": Json,"p_config": Json,"p_provider": string,"p_value": string }; Returns: Json
                           },
"store_signing_certificate":
{ Args: { "p_actor": string,"p_legal_entity": string,"p_meta": Json,"p_p12_base64": string,"p_password": string }; Returns: Json
                           },
"submit_cash_count":
{ Args: { "p": Json }; Returns: Json
                           },
"tax_certificate":
{ Args: { "p": Json }; Returns: Json
                           },
"temporary_grants_overview":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"termination_calculate":
{ Args: { "p_id": string }; Returns: Json
                           },
"termination_compute":
{ Args: { "p_cause": string,"p_employee": string,"p_on": string,"p_opts": Json }; Returns: Json
                           },
"termination_detail":
{ Args: { "p": Json }; Returns: Json
                           },
"termination_guard":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"termination_inputs_fingerprint":
{ Args: { "p_id": string }; Returns: string
                           },
"termination_lock_account":
{ Args: { "p_employee": string,"p_on": string }; Returns: Json
                           },
"termination_options_error":
{ Args: { "p_opts": Json }; Returns: string
                           },
"termination_param_keys":
{ Args: Record<PropertyKey, never>; Returns: (string)[]
                           },
"termination_sensitive_hint":
{ Args: { "p_cause": string,"p_employee": string }; Returns: Json
                           },
"termination_unlock_account":
{ Args: { "p_employee": string,"p_state": Json }; Returns: undefined
                           },
"terminations_overview":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"track_orders":
{ Args: { "p_ids": (string)[] }; Returns: Json
                           },
"track_orders_v2":
{ Args: { "p_ids": (string)[] }; Returns: Json
                           },
"transfer_stock":
{ Args: { "p": Json }; Returns: Json
                           },
"translation_apply":
{ Args: { "p": Json }; Returns: Json
                           },
"translation_apply_category":
{ Args: { "p_job": Omit<Database["public"]['Tables']["translation_jobs"]['Row'], Database["public"]['Tables']["translation_jobs"]['ComputedFields']>,"p_lang": string,"p_spanish": string,"p_texts": Json }; Returns: string
                           },
"translation_apply_component":
{ Args: { "p_job": Omit<Database["public"]['Tables']["translation_jobs"]['Row'], Database["public"]['Tables']["translation_jobs"]['ComputedFields']>,"p_lang": string,"p_spanish": string,"p_texts": Json }; Returns: string
                           },
"translation_apply_dish":
{ Args: { "p_job": Omit<Database["public"]['Tables']["translation_jobs"]['Row'], Database["public"]['Tables']["translation_jobs"]['ComputedFields']>,"p_lang": string,"p_spanish": string,"p_texts": Json }; Returns: string
                           },
"translation_clean":
{ Args: { "p": string }; Returns: string
                           },
"translation_compact":
{ Args: { "p": Json }; Returns: Json
                           },
"translation_engine":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"translation_enqueue":
{ Args: { "p_entity": string,"p_field": string,"p_id": string,"p_text": string }; Returns: undefined
                           },
"translation_field_state":
{ Args: { "p_mark": string,"p_source": string,"p_text": string }; Returns: string
                           },
"translation_fingerprint":
{ Args: { "p": string }; Returns: string
                           },
"translation_from_api":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"translation_item_sources":
{ Args: { "p_item": Json }; Returns: Json
                           },
"translation_job_fail":
{ Args: { "p": Json }; Returns: Json
                           },
"translation_jobs_claim":
{ Args: { "p_limit"?: number }; Returns: Json
                           },
"translation_name_missing":
{ Args: { "p_tr": Json }; Returns: boolean
                           },
"translation_option_field":
{ Args: { "p_key": string }; Returns: string
                           },
"translation_queue_item":
{ Args: { "p_auto": Json,"p_id": string,"p_sources": Json,"p_tr": Json }; Returns: boolean
                           },
"translation_queue_status":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"translation_retry_failed":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"translation_supersede":
{ Args: { "p_entity": string,"p_field": string,"p_id": string,"p_keep_text": string }; Returns: undefined
                           },
"translation_targets":
{ Args: Record<PropertyKey, never>; Returns: (string)[]
                           },
"try_date":
{ Args: { "p": string }; Returns: string
                           },
"try_int":
{ Args: { "p": string }; Returns: number
                           },
"try_numeric":
{ Args: { "p": string }; Returns: number
                           },
"try_timestamptz":
{ Args: { "p": string }; Returns: string
                           },
"try_uuid":
{ Args: { "p": string }; Returns: string
                           },
"unlink_old_loyalty":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"unpaid_leave_units":
{ Args: { "p_employee": string,"p_from": string,"p_to": string }; Returns: number
                           },
"update_business_profile":
{ Args: { "p": Json }; Returns: Json
                           },
"update_marketing_profile":
{ Args: { "p": Json }; Returns: Json
                           },
"update_payment_options":
{ Args: { "p": Json }; Returns: Json
                           },
"update_payment_settings":
{ Args: { "p": Json }; Returns: Json
                           },
"user_covers_tenant":
{ Args: { "p_key": string,"p_user": string }; Returns: boolean
                           },
"vacation_balances_overview":
{ Args: { "p"?: Json }; Returns: Json
                           },
"validate_app_setting":
{ Args: { "p_key": string,"p_value": Json }; Returns: string
                           },
"verify_reservation_payment":
{ Args: { "p": Json }; Returns: Json
                           },
"void_expense":
{ Args: { "p_id": string,"p_reason": string }; Returns: Json
                           },
"void_order":
{ Args: { "p": Json }; Returns: Json
                           },
"void_purchase":
{ Args: { "p_purchase_id": string,"p_reason": string }; Returns: Json
                           },
"withdraw_member_consent":
{ Args: { "p_member_id": string,"p_purpose": string }; Returns: Json
                           },
"xml_safe_text":
{ Args: { "p": string }; Returns: string
                           }
          }
          Enums: {
            "allergen": "gluten"|"lacteos"|"huevo"|"frutos_secos"|"mani"|"soya"|"pescado"|"mariscos"|"sesamo"|"apio"|"mostaza"|"sulfitos"|"pina"|"ajo","billing_type": "consumidor_final"|"factura","expense_frequency": "unico"|"semanal"|"mensual"|"anual","expense_scope": "restaurante"|"hogar","order_status": "nueva"|"preparando"|"motorizado"|"retirada"|"entregado"|"cancelada","order_type": "restaurante"|"domicilio"|"reserva"|"para_llevar","payment_method": "efectivo"|"tarjeta"|"transferencia"|"pendiente","payment_status": "pendiente"|"pagada"|"reembolsada","profile_role": "cliente"|"admin"|"personal"
          }
          CompositeTypes: {
            [_ in never]: never
          }
        }
}

type DatabaseWithoutInternals = Omit<Database, '__InternalSupabase'>

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
  ? (DefaultSchema["Tables"] & DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
      Row: infer R
    }
    ? R
    : never
  : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
  ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
      Insert: infer I
    }
    ? I
    : never
  : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
  ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
      Update: infer U
    }
    ? U
    : never
  : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never = never
> = DefaultSchemaEnumNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
  ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
  : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never = never
> = PublicCompositeTypeNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
  ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
  : never

export const Constants = {
  "public": {
          Enums: {
            "allergen": ["gluten", "lacteos", "huevo", "frutos_secos", "mani", "soya", "pescado", "mariscos", "sesamo", "apio", "mostaza", "sulfitos", "pina", "ajo"],"billing_type": ["consumidor_final", "factura"],"expense_frequency": ["unico", "semanal", "mensual", "anual"],"expense_scope": ["restaurante", "hogar"],"order_status": ["nueva", "preparando", "motorizado", "retirada", "entregado", "cancelada"],"order_type": ["restaurante", "domicilio", "reserva", "para_llevar"],"payment_method": ["efectivo", "tarjeta", "transferencia", "pendiente"],"payment_status": ["pendiente", "pagada", "reembolsada"],"profile_role": ["cliente", "admin", "personal"]
          }
        }
} as const
