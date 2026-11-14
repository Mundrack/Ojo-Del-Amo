/**
 * Activos fijos (G15a y G15b, docs/37): los tipos de lo que devuelven las
 * RPC y las reglas puras del panel (la vista previa de la depreciación en
 * el formulario). La base decide y vuelve a calcular todo; aquí solo se
 * ayuda a escribir y a leer.
 */
export type FiscalClass =
  | "buildings"
  | "installations"
  | "machinery"
  | "equipment"
  | "furniture"
  | "vehicles"
  | "it"
  | "software"
  | "land";
export const FISCAL_CLASSES: readonly FiscalClass[] = [
  "buildings",
  "installations",
  "machinery",
  "equipment",
  "furniture",
  "vehicles",
  "it",
  "software",
  "land",
];
/** Ejemplo del código que la base da a cada bien (`'AF-' || lpad(número, 4, '0')`). */
export const ASSET_CODE_EXAMPLE = "AF-0001";

export type AssetStatus = "active" | "disposed";
export type DisposalKind = "sale" | "scrap" | "donation" | "theft" | "loss";
export const DISPOSAL_KINDS: readonly DisposalKind[] = [
  "sale",
  "scrap",
  "donation",
  "theft",
  "loss",
];
export type AssetDocType =
  "invoice" | "photo" | "warranty" | "disposal_act" | "police_report" | "other";
export const ASSET_DOC_TYPES: readonly AssetDocType[] = [
  "invoice",
  "photo",
  "warranty",
  "disposal_act",
  "police_report",
  "other",
];

export interface AssetCategory {
  id: string;
  name: string;
  fiscal_class: FiscalClass;
  default_life_months: number | null;
  active: boolean;
  system: boolean;
  cap_pct: number;
  assets: number;
}

export interface AssetSettings {
  start_period: string | null;
  deferred_tax_rate: number;
  capitalization_threshold: number | null;
  locked: boolean;
}

export interface AssetPeriodSummary {
  period: string;
  entities: number;
  lines: number;
  book_total: number;
  deductible_total: number;
  closed_at: string;
}

export interface AssetClassSummary {
  fiscal_class: FiscalClass;
  assets: number;
  cost: number;
  book_accumulated: number;
  net_value: number;
}

export interface AssetsOverview {
  today: string;
  can_manage: boolean;
  can_close: boolean;
  settings: AssetSettings;
  next_period: string | null;
  next_period_ready: boolean;
  counts: { active: number; disposed: number; pending: number };
  by_class: AssetClassSummary[];
  periods: AssetPeriodSummary[];
  categories: AssetCategory[];
  branches: { id: string; name: string; legal_entity_id: string }[];
  entities: { id: string; legal_name: string; is_default: boolean }[];
  employees: { id: string; name: string }[];
}

export interface AssetRow {
  id: string;
  code: string;
  name: string;
  category: string;
  category_id: string;
  fiscal_class: FiscalClass;
  branch: string;
  branch_id: string;
  legal_entity_id: string;
  responsible: string | null;
  available_for_use_on: string;
  cost: number;
  useful_life_months: number | null;
  book_accumulated: number;
  net_value: number;
  months_closed: number;
  status: AssetStatus;
  disposed_on: string | null;
  parent_asset_id: string | null;
}

export interface AssetListData {
  assets: AssetRow[];
  total: number;
  truncated: boolean;
}

export interface ScheduleRow {
  month_index: number;
  period: string;
  book_amount: number;
  deductible_amount: number;
  permanent_difference: number;
  temporary_difference: number;
  book_accumulated: number;
  deductible_accumulated: number;
  opening: boolean;
  closed: boolean;
}

export interface AssetEvent {
  id: number;
  at: string;
  event: string;
  details: Record<string, unknown>;
  actor: string | null;
}

export interface AssetDocument {
  id: string;
  doc_type: AssetDocType;
  file_name: string;
  status: "uploading" | "pending_scan" | "clean" | "infected" | "deleted";
  status_note: string | null;
  uploaded_at: string;
  size_bytes: number | null;
}

export interface AssetDisposal {
  kind: DisposalKind;
  disposed_on: string;
  sale_price: number;
  counterpart_account_id: string | null;
  invoice_number: string | null;
  police_report: string | null;
  notes: string | null;
  book_value: number;
  fiscal_value: number;
  book_gain_loss: number;
  fiscal_gain_loss: number;
  temporary_reversed: number;
}

/** Un bien como lo devuelve `asset_detail` (la fila más sus nombres). */
export interface AssetRecord {
  id: string;
  code: string;
  name: string;
  description: string | null;
  serial_number: string | null;
  location: string | null;
  category_id: string;
  category: string;
  fiscal_class: FiscalClass;
  branch_id: string;
  branch: string;
  legal_entity_id: string;
  legal_entity: string;
  responsible_employee_id: string | null;
  responsible: string | null;
  supplier_name: string | null;
  invoice_number: string | null;
  invoice_access_key: string | null;
  purchased_on: string | null;
  available_for_use_on: string;
  cost: number;
  residual_value: number;
  revaluation_amount: number;
  useful_life_months: number | null;
  vehicle_appraisal: number | null;
  parent_asset_id: string | null;
  parent: { id: string; code: string; name: string } | null;
  status: AssetStatus;
  disposed_on: string | null;
  notes: string | null;
  cap_pct: number | null;
  first_period: string | null;
}

export interface AssetDetailData {
  asset: AssetRecord;
  balances: {
    opening_book: number;
    opening_deductible: number;
    book_accumulated: number;
    deductible_accumulated: number;
    net_value: number;
    months_closed: number;
    start_period: string | null;
  };
  editable: boolean;
  frozen: boolean;
  components: {
    id: string;
    code: string;
    name: string;
    cost: number;
    status: AssetStatus;
  }[];
  schedule: ScheduleRow[];
  events: AssetEvent[];
  documents: AssetDocument[];
  disposal: AssetDisposal | null;
  can_release: boolean;
  accounts: { id: string; code: string; name: string }[];
}
