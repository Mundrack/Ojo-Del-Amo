"use client";

/** Valor de la opción «crear nueva opción». */
export const CREATE_OPTION = "__nueva__";

/**
 * Lista de un catálogo del negocio con «crear nueva opción» (R30, regla 19 de
 * docs/21). Nace en G03 con los roles y la usan también los niveles del
 * árbol (G02) y las fases que vienen. Si se elige crear, aparece el campo del
 * nombre nuevo (`newName` en el formulario); quien la usa crea la opción al
 * guardar, con su RPC.
 */
export default function SelectWithCreate({
  options,
  value,
  onChange,
  label,
  createLabel,
  newNameLabel,
  newName = "new_name",
  className,
}: {
  options: readonly { id: string; name: string }[];
  value: string;
  onChange: (value: string) => void;
  label: string;
  createLabel: string;
  newNameLabel: string;
  newName?: string;
  className?: string;
}) {
  return (
    <>
      <select
        value={value}
        onChange={(ev) => onChange(ev.target.value)}
        className={className}
        aria-label={label}
      >
        {options.map((o) => (
          <option key={o.id} value={o.id}>
            {o.name}
          </option>
        ))}
        <option value={CREATE_OPTION}>{createLabel}</option>
      </select>
      {value === CREATE_OPTION && (
        <input
          name={newName}
          required
          maxLength={60}
          placeholder={newNameLabel}
          className={className}
          aria-label={newNameLabel}
        />
      )}
    </>
  );
}
