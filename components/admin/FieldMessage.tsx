import type { FieldNote } from "@/lib/field-errors-pure";
import { cn } from "@/lib/utils";

/**
 * El mensaje de un campo con error, debajo de él (B9.4, regla F2). El campo
 * lo nombra con `aria-describedby` (`useFieldErrors`), así el lector lo lee al
 * recibir el foco.
 */
export default function FieldMessage({
  message,
  className,
}: {
  message: FieldNote | null;
  className?: string;
}) {
  if (!message) return null;
  return (
    <p
      id={message.id}
      className={cn("mt-1 text-xs text-ojo-danger", className)}
      data-testid="field-error"
    >
      {message.text}
    </p>
  );
}

/**
 * Una etiqueta con su campo y, debajo, su aviso (B9.4). El mensaje queda
 * fuera de la etiqueta: dentro, el lector lo repetiría en el nombre del campo.
 */
export function LabeledField({
  label,
  message = null,
  children,
}: {
  label: string;
  message?: FieldNote | null;
  children: React.ReactNode;
}) {
  return (
    <div>
      <label className="block">
        <span className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-1.5 block">
          {label}
        </span>
        {children}
      </label>
      <FieldMessage message={message} />
    </div>
  );
}
