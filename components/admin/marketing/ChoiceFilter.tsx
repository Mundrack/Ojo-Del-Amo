import { FILTER_FIELD, FILTER_LABEL } from "./filter-styles";

/**
 * Un filtro de Marketing cuya lista viene de la base (plato, persona o
 * sector; mapa por sectores, 2026-10-15): «Todos…» y las opciones. Si lo
 * elegido en la dirección no está en la lista (la consulta falló o ya no
 * existe), queda como «… elegido»: así aplicar no lo pierde sin avisar.
 * Componente de servidor, sin JavaScript.
 */
export default function ChoiceFilter({
  id,
  label,
  anyLabel,
  selectedLabel,
  value,
  options,
}: {
  /** También es el nombre del campo en la dirección. */
  id: string;
  label: string;
  anyLabel: string;
  selectedLabel: string;
  value: string | undefined;
  options: { value: string; label: string }[];
}) {
  const missing = Boolean(value) && !options.some((o) => o.value === value);
  return (
    <div>
      <label htmlFor={id} className={FILTER_LABEL}>
        {label}
      </label>
      <select
        id={id}
        name={id}
        defaultValue={value ?? ""}
        className={`${FILTER_FIELD} w-full`}
      >
        <option value="">{anyLabel}</option>
        {missing && <option value={value}>{selectedLabel}</option>}
        {options.map((o) => (
          <option key={o.value} value={o.value}>
            {o.label}
          </option>
        ))}
      </select>
    </div>
  );
}
