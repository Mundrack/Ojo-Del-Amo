/**
 * Gerencia → Clientes (G06): los tipos de la ficha del cliente y de los
 * requerimientos de autoridad, y lo puro que comparten la pantalla y las
 * pruebas (leer los titulares escritos a mano, la huella SHA-256 del
 * archivo exportado, el nombre del archivo). La base decide todo lo demás
 * (`customers_guard`, permisos y MFA).
 */
import { DAY_MS } from "@/lib/time-pure";

/** F-371: también el RUC (13 dígitos) del comprador de una factura. */
export type SubjectKind = "email" | "cedula" | "ruc" | "phone" | "account";
export type Subject = {
  kind: SubjectKind;
  value: string;
};

export type RequestStatus = "registered" | "approved" | "delivered" | "rejected";
export type FileStatus = "none" | "uploading" | "pending_scan" | "clean" | "deleted";
export const DELIVERY_CHANNELS = ["oficio", "correo", "presencial", "sistema"] as const;
export type DeliveryChannel = (typeof DELIVERY_CHANNELS)[number];

export interface Disclosure {
  id: string;
  delivered_at: string;
  recipient: string;
  channel: DeliveryChannel;
  export_sha256: string;
  subjects_count: number;
  orders_count: number;
  notes: string | null;
}

export interface AuthorityRequest {
  id: string;
  authority: string;
  reference: string;
  legal_basis: string;
  requested_on: string;
  due_on: string | null;
  scope: string;
  subjects: Subject[];
  period_from: string | null;
  period_to: string | null;
  status: RequestStatus;
  approved_by: string | null;
  approved_at: string | null;
  decision_note: string | null;
  file_name: string | null;
  file_mime: string | null;
  file_size: number | null;
  file_sha256: string | null;
  file_status: FileStatus;
  file_note: string | null;
  last_export_sha256: string | null;
  last_exported_at: string | null;
  last_export_found: number | null;
  last_export_orders: number | null;
  notes: string | null;
  created_at: string;
  disclosures: Disclosure[];
}

/** Lo que devuelve `authority_requests_list`. */
export interface RequestsOverview {
  data: AuthorityRequest[];
  can_export: boolean;
  can_release: boolean;
  mfa: boolean;
}

export interface CustomerHit {
  id: string;
  full_name: string | null;
  email: string | null;
  phone: string | null;
  created_at: string;
  orders: number;
  last_order: string | null;
}

export interface CustomerConsent {
  purpose: string;
  granted_at: string;
  withdrawn_at: string | null;
  channel: string | null;
}

/** La ficha (`customer_record`): lo por persona solo con consentimiento. */
export interface CustomerRecord {
  customer: {
    id: string;
    full_name: string | null;
    email: string | null;
    phone: string | null;
    cedula: string | null;
    created_at: string;
    consent_version: string | null;
    consent_at: string | null;
  };
  consents: CustomerConsent[];
  stats: {
    orders: number;
    total: number;
    first_order: string | null;
    last_order: string | null;
    cancelled: number;
  };
  by_branch: { branch: string | null; orders: number; total: number }[];
  by_weekday: { weekday: number; orders: number }[];
  by_hour: { hour: number; orders: number }[];
  recent: {
    id: string;
    created_at: string;
    total: number;
    status: string;
    order_type: string;
    payment_method: string | null;
    branch: string | null;
  }[];
  profile_allowed: boolean;
  favorites: { item: string; units: number }[] | null;
  window_months: number;
}

/** Lo que devuelve `authority_request_export`: el archivo como texto y su huella. */
export interface ExportReply {
  ok: boolean;
  error?: string;
  message?: string;
  content?: string;
  sha256?: string;
  found?: number;
  orders?: number;
}

const EMAIL = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const CEDULA_DIGITS = 10;
/** F-371: un RUC tiene 13 dígitos (el de una sociedad no se valida por algoritmo, docs/22 §2.4). */
const RUC_DIGITS = 13;
/** Los tres últimos de un RUC (su establecimiento): así no se confunde con un teléfono. */
const RUC_SUFFIX = "001";
/** Tercer dígito de una cédula: 0–5; un celular (09 8x/9x) lleva 8 o 9. */
const CEDULA_MAX_THIRD_DIGIT = 5;
const PHONE_MIN = 7;
const PHONE_MAX = 15;
const MAX_SUBJECTS = 50;
/** Prefijos que admite cada línea («cédula: 9900000001»). */
const PREFIXES: Record<string, SubjectKind> = {
  correo: "email",
  email: "email",
  cedula: "cedula",
  cédula: "cedula",
  ruc: "ruc",
  tel: "phone",
  telefono: "phone",
  teléfono: "phone",
  celular: "phone",
  cuenta: "account",
  account: "account",
};

/** Un titular por línea; el prefijo es opcional y, sin él, se deduce la clase. */
function parseSubjectLine(line: string): Subject | null {
  let text = line.trim();
  let kind: SubjectKind | null = null;
  const m = /^([a-záéíóú]+)\s*:\s*(.+)$/i.exec(text);
  if (m && PREFIXES[m[1].toLowerCase()]) {
    kind = PREFIXES[m[1].toLowerCase()];
    text = m[2].trim();
  }
  const digits = text.replace(/[^0-9]/g, "");
  if (!kind) {
    if (EMAIL.test(text)) kind = "email";
    else if (UUID.test(text)) kind = "account";
    else if (
      /^[0-9 .-]+$/.test(text) &&
      digits.length === CEDULA_DIGITS &&
      Number(digits[2]) <= CEDULA_MAX_THIRD_DIGIT
    )
      kind = "cedula";
    else if (
      /^[0-9 .-]+$/.test(text) &&
      digits.length === RUC_DIGITS &&
      digits.endsWith(RUC_SUFFIX)
    )
      kind = "ruc";
    else if (/^\+?[0-9 .-]+$/.test(text) && digits.length >= PHONE_MIN) kind = "phone";
    else return null;
  }
  if (kind === "email" && !EMAIL.test(text)) return null;
  if (kind === "account" && !UUID.test(text)) return null;
  if (kind === "cedula" && digits.length !== CEDULA_DIGITS) return null;
  if (kind === "ruc" && digits.length !== RUC_DIGITS) return null;
  if (kind === "phone" && (digits.length < PHONE_MIN || digits.length > PHONE_MAX))
    return null;
  return { kind, value: kind === "email" || kind === "account" ? text : digits };
}

/**
 * Los titulares escritos en el formulario (uno por línea). Devuelve los
 * válidos y las líneas que no se entendieron; la base vuelve a validar.
 */
export function parseSubjects(text: string): { subjects: Subject[]; invalid: string[] } {
  const subjects: Subject[] = [];
  const invalid: string[] = [];
  for (const raw of text.split(/\r?\n/)) {
    const line = raw.trim();
    if (!line) continue;
    const s = parseSubjectLine(line);
    if (s) subjects.push(s);
    else invalid.push(line);
  }
  return { subjects: subjects.slice(0, MAX_SUBJECTS), invalid };
}

/** Los titulares de una fila, listos para volver al formulario. */
export function subjectsToText(subjects: Subject[]): string {
  const prefix: Record<SubjectKind, string> = {
    email: "correo",
    cedula: "cedula",
    ruc: "ruc",
    phone: "tel",
    account: "cuenta",
  };
  return subjects.map((s) => `${prefix[s.kind]}: ${s.value}`).join("\n");
}

/** La huella SHA-256 (hex) de un texto, con el mismo UTF-8 que usa la base. */
export async function sha256Hex(text: string): Promise<string> {
  const bytes = new TextEncoder().encode(text);
  const digest = await globalThis.crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

/** Nombre del archivo exportado: el oficio y el día, sin caracteres raros. */
export function exportFileName(reference: string, exportedAt: string): string {
  const slug = reference
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .replace(/[^A-Za-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .toLowerCase();
  return `requerimiento-${slug || "oficio"}-${exportedAt.slice(0, 10)}.json`;
}

/** Días que faltan para el plazo (negativo si venció); null sin plazo. */
export function daysUntil(dateKey: string | null, today: string): number | null {
  if (!dateKey) return null;
  const a = Date.parse(`${dateKey}T00:00:00Z`);
  const b = Date.parse(`${today}T00:00:00Z`);
  if (Number.isNaN(a) || Number.isNaN(b)) return null;
  return Math.round((a - b) / DAY_MS);
}

/** Qué puede hacerse con un requerimiento según su estado y lo exportado. */
export function requestAbilities(r: AuthorityRequest, canExport: boolean) {
  return {
    edit: canExport && r.status === "registered",
    decide: canExport && r.status === "registered",
    export: canExport && (r.status === "approved" || r.status === "delivered"),
    deliver:
      canExport &&
      (r.status === "approved" || r.status === "delivered") &&
      r.last_export_sha256 !== null,
    upload: canExport && (r.file_status === "none" || r.file_status === "deleted"),
    open: r.file_status === "clean",
  };
}
