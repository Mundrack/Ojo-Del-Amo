"use client";

import { useTranslations } from "next-intl";
import {
  CONTRACT_TYPES,
  MARITAL_STATUSES,
  type EmployeeRow,
  type EmployeesOverview,
} from "@/lib/rrhh-pure";

export const FIELD =
  "w-full h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";
const LABEL = "text-xs text-ojo-cream/70";
const GROUP = "grid gap-3 sm:grid-cols-3";
const TITLE = "sm:col-span-3 text-sm font-medium text-ojo-gold";
/** El primer año de datos del IR que acepta la base. */
const FIRST_IR_YEAR = 2016;
/** El formato del teléfono que acepta la base (números, espacios y «+»). */
const PHONE_PATTERN = "[0-9+ ]{7,20}";
/** Los valores del IR de la ficha (gastos personales y otros empleadores). */
const IR_AMOUNTS = [
  "ir_personal_expenses",
  "ir_other_income",
  "ir_other_iess",
  "ir_other_withheld",
] as const;

/** Un campo de texto con su etiqueta (los nombres son los de save_employee). */
function Text({
  name,
  label,
  value,
  type = "text",
  required = false,
  min,
  pattern,
}: {
  name: string;
  label: string;
  value?: string | number | null;
  type?: string;
  required?: boolean;
  /** Para números: el mínimo (la base vuelve a validar). */
  min?: number;
  /** Para texto: el formato que acepta la base. */
  pattern?: string;
}) {
  return (
    <label className={LABEL}>
      {label}
      <input
        name={name}
        type={type}
        required={required}
        defaultValue={value ?? ""}
        step={type === "number" ? "0.01" : undefined}
        min={min}
        pattern={pattern}
        className={FIELD}
      />
    </label>
  );
}

/** Identidad y residencia (registro del Código del Trabajo, art. 42.7). */
export function IdentityFields({ e }: { e: EmployeeRow | null }) {
  const t = useTranslations("admin.hr.form");
  return (
    <div className={GROUP}>
      <p className={TITLE}>{t("identity")}</p>
      <Text name="first_names" label={t("first_names")} value={e?.first_names} required />
      <Text name="last_names" label={t("last_names")} value={e?.last_names} required />
      <label className={LABEL}>
        {t("id_type")}
        <select name="id_type" defaultValue={e?.id_type ?? "cedula"} className={FIELD}>
          <option value="cedula">{t("cedula")}</option>
          <option value="pasaporte">{t("passport")}</option>
        </select>
      </label>
      <Text name="id_number" label={t("id_number")} value={e?.id_number} required />
      <Text
        name="birth_date"
        label={t("birth_date")}
        value={e?.birth_date}
        type="date"
        required
      />
      <label className={LABEL}>
        {t("marital_status")}
        <select
          name="marital_status"
          defaultValue={e?.marital_status ?? ""}
          className={FIELD}
        >
          <option value="">—</option>
          {MARITAL_STATUSES.map((m) => (
            <option key={m} value={m}>
              {t(`marital.${m}`)}
            </option>
          ))}
        </select>
      </label>
      <label className={LABEL}>
        {t("gender")}
        <select name="gender" defaultValue={e?.gender ?? ""} className={FIELD}>
          <option value="">{t("gender_options.none")}</option>
          <option value="M">{t("gender_options.M")}</option>
          <option value="F">{t("gender_options.F")}</option>
        </select>
      </label>
      <Text name="origin" label={t("origin")} value={e?.origin} />
      <Text name="email" label={t("email")} value={e?.email} type="email" />
      <Text name="phone" label={t("phone")} value={e?.phone} pattern={PHONE_PATTERN} />
      <label className={`${LABEL} sm:col-span-3`}>
        {t("address")}
        <input name="address" defaultValue={e?.address ?? ""} className={FIELD} />
      </label>
    </div>
  );
}

/** La relación laboral: sucursal, cargo, fechas, contrato y jornada. */
export function RelationFields({
  e,
  data,
}: {
  e: EmployeeRow | null;
  data: EmployeesOverview;
}) {
  const t = useTranslations("admin.hr.form");
  const p = e?.payroll;
  return (
    <div className={GROUP}>
      <p className={TITLE}>{t("relation")}</p>
      <label className={LABEL}>
        {t("branch")}
        <select
          name="branch_id"
          defaultValue={e?.branch_id ?? data.branches[0]?.id}
          className={FIELD}
        >
          {data.branches.map((b) => (
            <option key={b.id} value={b.id}>
              {b.name}
            </option>
          ))}
        </select>
      </label>
      {e && <Text name="branch_since" label={t("branch_since")} type="date" />}
      <label className={LABEL}>
        {t("position")}
        <select name="position_id" defaultValue={e?.position_id ?? ""} className={FIELD}>
          <option value="">—</option>
          {data.positions.map((j) => (
            <option key={j.id} value={j.id}>
              {j.name}
            </option>
          ))}
        </select>
      </label>
      <Text name="new_position" label={t("new_position")} />
      <Text
        name="hired_on"
        label={t("hired_on")}
        value={e?.hired_on}
        type="date"
        required
      />
      <label className={LABEL}>
        {t("contract_type")}
        <select
          name="contract_type"
          defaultValue={p?.contract_type ?? "indefinido"}
          className={FIELD}
        >
          {CONTRACT_TYPES.map((c) => (
            <option key={c} value={c}>
              {t(`contract.${c}`)}
            </option>
          ))}
        </select>
      </label>
      <Text
        name="hours_per_week"
        label={t("hours_per_week")}
        value={p?.hours_per_week ?? 40}
        type="number"
      />
      <Text
        name="iess_affiliated_on"
        label={t("iess_affiliated_on")}
        value={p?.iess_affiliated_on}
        type="date"
      />
      <Text
        name="mdt_registered_on"
        label={t("mdt_registered_on")}
        value={p?.mdt_registered_on}
        type="date"
      />
      <div className="flex flex-col justify-end gap-1 text-xs text-ojo-cream/70">
        <label className="flex items-center gap-2">
          <input
            type="checkbox"
            name="trusted_position"
            defaultChecked={p?.trusted_position}
          />
          {t("trusted_position")}
        </label>
        <label className="flex items-center gap-2">
          <input
            type="checkbox"
            name="efficient_schedule"
            defaultChecked={p?.efficient_schedule}
          />
          {t("efficient_schedule")}
        </label>
        <label className="flex items-center gap-2">
          <input
            type="checkbox"
            name="service_charge"
            defaultChecked={p?.service_charge ?? true}
          />
          {t("service_charge")}
        </label>
      </div>
    </div>
  );
}

/** Lo de la nómina: sueldo, décimos, fondos, banco e impuesto a la renta. */
export function PayrollFields({ e }: { e: EmployeeRow | null }) {
  const t = useTranslations("admin.hr.form");
  const p = e?.payroll;
  const mode = (name: string, value: string | undefined) => (
    <label className={LABEL}>
      {t(name)}
      <select name={name} defaultValue={value ?? "monthly"} className={FIELD}>
        <option value="monthly">{t("monthly")}</option>
        <option value="accumulated">{t("accumulated")}</option>
      </select>
    </label>
  );
  return (
    <div className={GROUP}>
      <p className={TITLE}>{t("payroll")}</p>
      <Text
        name="base_salary"
        label={t("base_salary")}
        value={p?.base_salary}
        type="number"
        required
      />
      {p && <Text name="salary_since" label={t("salary_since")} type="date" />}
      {mode("d13_mode", p?.d13_mode)}
      {mode("d14_mode", p?.d14_mode)}
      <Text
        name="decimos_request_on"
        label={t("decimos_request_on")}
        value={p?.decimos_request_on}
        type="date"
      />
      {mode("reserve_fund_mode", p?.reserve_fund_mode)}
      <Text name="bank_name" label={t("bank_name")} value={p?.bank_name} />
      <Text
        name="bank_account"
        label={
          p?.bank_account_last4
            ? t("bank_account_saved", { last4: p.bank_account_last4 })
            : t("bank_account")
        }
      />
      <Text
        name="ir_year"
        label={t("ir_year")}
        value={p?.ir_year ?? new Date().getFullYear()}
        type="number"
        min={FIRST_IR_YEAR}
      />
      {IR_AMOUNTS.map((k) => (
        <Text key={k} name={k} label={t(k)} value={p?.[k] ?? 0} type="number" min={0} />
      ))}
      <label className="flex items-center gap-2 self-end text-xs text-ojo-cream/70">
        <input
          type="checkbox"
          name="ir_withholding_agent"
          defaultChecked={p?.ir_withholding_agent ?? true}
        />
        {t("ir_withholding_agent")}
      </label>
    </div>
  );
}
