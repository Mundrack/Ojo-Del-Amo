import { readRrhh } from "@/lib/rrhh";
import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import type {
  ComplianceCalendar,
  ComplianceDataSheet,
  ComplianceOverview,
  FilingDetail,
  FilingKind,
  FilingsList,
} from "@/lib/compliance-pure";
import type { MdtTemplate, TaxCertificate } from "@/lib/tax-filings-pure";

/** RRHH → Declaraciones (G14a): los ajustes, los RUC y los umbrales de los avisos. */
export const loadComplianceOverview = () =>
  readRrhh<ComplianceOverview>("compliance_overview", undefined, "rrhh.declaraciones");

/** El calendario de un año (la base lo genera al día antes de leerlo). */
export const loadComplianceCalendar = (year: number, entityId: string | null) =>
  readRrhh<ComplianceCalendar>(
    "compliance_calendar",
    { p: { year, legal_entity_id: entityId } },
    "rrhh.calendario"
  );

/** Las declaraciones de un tipo y un año. */
export const loadFilings = (kind: FilingKind, year: number) =>
  readRrhh<FilingsList>(
    "compliance_filings_list",
    { p: { kind, year } },
    "rrhh.declaraciones_lista"
  );

/** Una declaración con sus filas por persona, comprobantes y versiones. */
export const loadFiling = (id: string) =>
  readRrhh<FilingDetail>("compliance_filing_detail", { p: { id } }, "rrhh.declaracion");

/** La hoja de datos de un aviso (deja huella en la bitácora). */
export const loadDataSheet = (id: string) =>
  readRrhh<{ sheet: ComplianceDataSheet }>(
    "compliance_data_sheet",
    { p: { id } },
    "rrhh.hoja_de_datos"
  );

/** G14b: los encabezados del CSV de Salarios en Línea (la RLS pide nómina). */
export async function loadComplianceTemplates(): Promise<MdtTemplate[]> {
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("compliance_templates")
    .select("kind, header_line, file_name, uploaded_at");
  if (error) logError("rrhh.plantillas", error);
  return (data as MdtTemplate[] | null) ?? [];
}

/** G14b: el formulario 107 de una persona (o el propio, sin persona). */
export const loadTaxCertificate = (employeeId: string | null, year: number) =>
  readRrhh<{ certificates: TaxCertificate[] }>(
    "tax_certificate",
    { p: { employee_id: employeeId, year } },
    "rrhh.formulario_107"
  );

/** G14b: los años con un 107 propio disponible (Mi ficha). */
export const loadMyTaxCertificates = () =>
  readRrhh<{ years: number[] }>("my_tax_certificates", undefined, "rrhh.mis_107");
