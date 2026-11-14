"use client";

import FieldMessage from "@/components/admin/FieldMessage";
import type { FieldNote } from "@/lib/field-errors-pure";
import type { FieldProps } from "@/lib/use-field-errors";

/**
 * Campo de texto de los formularios de Configuración (H07): etiqueta + input
 * del tema. Desde B9.4, con el aviso del campo debajo, fuera de la etiqueta.
 */
export default function ConfigField({
  id,
  label,
  value,
  onChange,
  type = "text",
  required,
  maxLength,
  step,
  hint,
  field,
  message,
}: {
  id: string;
  label: string;
  value: string;
  onChange: (value: string) => void;
  type?: string;
  required?: boolean;
  maxLength?: number;
  /** Para `type="number"`: el paso que acepta el navegador (sin él, solo enteros). */
  step?: number;
  hint?: string;
  /** El aviso del campo (B9.4): marca, enlace y foco de `useFieldErrors`. */
  field?: FieldProps;
  message?: FieldNote | null;
}) {
  return (
    <div>
      <label htmlFor={id} className="block">
        <span className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-1.5 block">
          {label}
        </span>
        <input
          {...field}
          id={id}
          type={type}
          required={required}
          maxLength={maxLength}
          step={step}
          value={value}
          onChange={(e) => onChange(e.target.value)}
          className="w-full h-11 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold"
        />
        {hint && <span className="mt-1 block text-[11px] text-ojo-cream/65">{hint}</span>}
      </label>
      <FieldMessage message={message ?? null} />
    </div>
  );
}
