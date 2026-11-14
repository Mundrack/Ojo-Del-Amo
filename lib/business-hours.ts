/**
 * Días de la semana del horario de atención (H02, docs/21). El horario vive
 * en la base desde H07 (Configuración → Negocio); desde DR43 el código ya no
 * guarda una copia fija que pueda quedar vieja.
 */
export type Weekday =
  "Monday" | "Tuesday" | "Wednesday" | "Thursday" | "Friday" | "Saturday" | "Sunday";
