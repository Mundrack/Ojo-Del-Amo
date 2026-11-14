import {
  LABOR_REGIONS,
  regimeIn,
  type ComplianceEntity,
  type FilingKind,
  type LaborRegion,
} from "@/lib/compliance-pure";

/**
 * Lo que propone el formulario «Calcular» de RRHH → Declaraciones (D110;
 * revisión visual del 3-nov, hallazgos 60 y 65). Puro: la base vuelve a
 * validar el periodo y la región (`compliance_filing_period`).
 */

/** Los semestres del 103 del RIMPE: enero a junio y julio a diciembre. */
const JUNE = 6;
const JULY = 7;
const DECEMBER = 12;

const pad = (m: number) => String(m).padStart(2, "0");

/** El semestre que contiene un mes (YYYY-MM): enero o julio de su año. */
export function semesterStartOf(month: string): string {
  const [y, m] = month.split("-").map(Number);
  return `${y}-${pad(m < JULY ? 1 : JULY)}`;
}

/**
 * El último semestre que terminó con ese mes o antes: con el mes anterior al
 * de hoy, el que se declara (enero a junio se presenta en julio; julio a
 * diciembre, en enero).
 */
export function lastClosedSemesterStart(month: string): string {
  const [y, m] = month.split("-").map(Number);
  if (m === DECEMBER) return `${y}-${pad(JULY)}`;
  return m >= JUNE ? `${y}-01` : `${y - 1}-${pad(JULY)}`;
}

/** ¿El 103 de ese RUC va por semestre en el año de ese mes? */
export function semiannualWithholding(
  kind: FilingKind,
  entity: ComplianceEntity | undefined,
  month: string
): boolean {
  return (
    kind === "sri_withholding" &&
    !!entity &&
    regimeIn(entity, Number(month.slice(0, 4))) !== "general"
  );
}

/**
 * El mes que propone el formulario: el de la dirección (`periodo`) o el mes
 * anterior al de hoy. Con un 103 semestral, el semestre de ese mes si vino
 * en la dirección o, si no, el último semestre cerrado: «Calcular» con un mes
 * que no es enero ni julio respondía un error para un RIMPE. El semestre
 * cerrado puede ser del año anterior (en marzo, julio a diciembre): se
 * propone solo si ese año el 103 también iba por semestre; si no, el mes.
 */
export function presetFilingMonth(
  kind: FilingKind,
  entity: ComplianceEntity | undefined,
  month: string,
  fromUrl: boolean
): string {
  if (!semiannualWithholding(kind, entity, month)) return month;
  if (fromUrl) return semesterStartOf(month);
  const closed = lastClosedSemesterStart(month);
  return semiannualWithholding(kind, entity, closed) ? closed : month;
}

/**
 * La región que propone el décimo cuarto: la de la dirección si el RUC la
 * tuvo; si no, la de sus sucursales de hoy, la de su domicilio y, al final,
 * la primera en el orden de siempre. Antes era la primera en orden alfabético
 * de todas las que tuvo alguna vez («Galápagos» antes que «Sierra»).
 */
export function defaultD14Region(
  entity: ComplianceEntity | undefined,
  regions: LaborRegion[],
  preset: string | null
): LaborRegion | undefined {
  const has = (r: string | null | undefined): r is LaborRegion =>
    !!r && (regions as string[]).includes(r);
  if (has(preset)) return preset;
  const current = LABOR_REGIONS.find(
    (r) => entity?.current_regions?.includes(r) && has(r)
  );
  if (current) return current;
  const domicile = entity?.domicile_region;
  if (has(domicile)) return domicile;
  return LABOR_REGIONS.find((r) => has(r));
}
