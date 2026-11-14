import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import type {
  ClockStatus,
  DocumentsOverview,
  EmployeesOverview,
  ScheduleOverview,
} from "@/lib/rrhh-pure";

/** Lo que devuelve una lectura de RRHH: los datos, o por qué no (sin lanzar). */
export interface RrhhRead<T> {
  data: T | null;
  /** module_disabled, forbidden, confidentiality_required… o null si salió bien. */
  error: string | null;
  /** El mensaje del servidor cuando no salió (se muestra tal cual). */
  message: string | null;
  degraded: boolean;
}

/** Una RPC de lectura de RRHH: {ok, …} o {ok:false, error, message}. */
export async function readRrhh<T>(
  fn: string,
  args: Record<string, unknown> | undefined,
  tag: string
): Promise<RrhhRead<T>> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc(fn as "employees_overview", args as never);
  const r = data as ({ ok?: boolean; error?: string; message?: string } & T) | null;
  if (error) logError(tag, error);
  // Un error que la base escribió para la persona (P0001, por ejemplo un
  // parámetro legal que falta) se muestra tal cual.
  const written = error?.code === "P0001" ? error.message : null;
  return {
    data: r?.ok ? r : null,
    error: r?.ok ? null : (r?.error ?? (error ? "server_error" : null)),
    message: r?.ok ? null : (r?.message ?? written),
    degraded: !!error,
  };
}

/**
 * RRHH → Personal (G09): las fichas que la persona puede ver según su
 * permiso. La base decide qué nivel entrega (el sueldo solo con permiso de
 * nómina) y exige el acuerdo de confidencialidad.
 */
export const loadEmployeesOverview = () =>
  readRrhh<EmployeesOverview>("employees_overview", undefined, "rrhh.personal");

/** Mi ficha (G09): lo que la persona tiene registrado, para verlo y descargarlo. */
export const loadMyEmployeeRecord = () =>
  readRrhh<Record<string, unknown>>("my_employee_record", undefined, "rrhh.mi_ficha");

/** RRHH → Documentos (G10): los de una persona, sin el archivo (la base filtra los de salud). */
export const loadEmployeeDocuments = (employeeId: string) =>
  readRrhh<DocumentsOverview>(
    "employee_documents_overview",
    { p: { employee_id: employeeId } },
    "rrhh.documentos"
  );

/** RRHH → Horarios (G11): el mes de una persona, con sus horas clasificadas. */
export const loadEmployeeSchedule = (employeeId: string, month: string) =>
  readRrhh<ScheduleOverview>(
    "employee_schedule_overview",
    { p: { employee_id: employeeId, month } },
    "rrhh.horarios"
  );

/** Mi ficha (G11): si la persona tiene una marcación abierta y sus horas del mes. */
export async function loadMyClockStatus(): Promise<ClockStatus | null> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("my_clock_status");
  if (error) logError("rrhh.marcacion", error);
  const r = data as ({ ok?: boolean } & ClockStatus) | null;
  return r?.ok ? r : null;
}
