"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { saveAuthorityRequest } from "@/lib/services/customers";
import {
  parseSubjects,
  subjectsToText,
  type AuthorityRequest,
} from "@/lib/customers-pure";
import { toEcuadorDateKey } from "@/lib/utils";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { BUTTON, FIELD } from "@/components/admin/customers/ui";
import FieldMessage from "@/components/admin/FieldMessage";
import { useFieldErrors } from "@/lib/use-field-errors";

/**
 * Registrar (o corregir, mientras sigue registrado) el oficio de una
 * autoridad (G06): quién lo pide, número, fundamento, fecha, plazo, alcance,
 * los titulares y el periodo. La base valida y exige `customers.export`.
 * Una línea de titulares que no se entiende marca el campo (B9.4).
 */
export default function AuthorityRequestForm({
  request,
  onDone,
}: {
  request: AuthorityRequest | null;
  onDone: () => void;
}) {
  const t = useTranslations("admin.management.customers.form");
  const { busy, run } = useRpcRunner();
  const errors = useFieldErrors();
  const [subjectsText, setSubjectsText] = useState(
    request ? subjectsToText(request.subjects) : ""
  );

  async function submit(form: HTMLFormElement) {
    errors.clear();
    const d = new FormData(form);
    const field = (name: string) => String(d.get(name) ?? "").trim() || null;
    const { subjects, invalid } = parseSubjects(subjectsText);
    if (invalid.length > 0)
      return errors.show(
        "subjects",
        t("invalid_subjects", { lines: invalid.join(", ") })
      );
    const r = await run(
      saveAuthorityRequest({
        id: request?.id ?? null,
        authority: field("authority"),
        reference: field("reference"),
        legal_basis: field("legal_basis"),
        requested_on: field("requested_on"),
        due_on: field("due_on"),
        scope: field("scope"),
        subjects,
        period_from: field("period_from"),
        period_to: field("period_to"),
        notes: field("notes"),
      }),
      t("saved")
    );
    if (r) onDone();
  }

  return (
    <form
      className="grid gap-3 sm:grid-cols-2 rounded-2xl border border-ojo-line/70 p-4"
      data-testid="authority-form"
      onSubmit={(ev) => {
        ev.preventDefault();
        void submit(ev.currentTarget);
      }}
    >
      <label className="text-xs text-ojo-cream/70">
        {t("authority")}
        <input
          name="authority"
          defaultValue={request?.authority ?? ""}
          required
          minLength={2}
          maxLength={120}
          className={FIELD}
        />
      </label>
      <label className="text-xs text-ojo-cream/70">
        {t("reference")}
        <input
          name="reference"
          defaultValue={request?.reference ?? ""}
          required
          maxLength={80}
          className={FIELD}
        />
      </label>
      <label className="text-xs text-ojo-cream/70 sm:col-span-2">
        {t("legal_basis")}
        <input
          name="legal_basis"
          defaultValue={request?.legal_basis ?? ""}
          required
          minLength={3}
          maxLength={300}
          className={FIELD}
        />
      </label>
      <label className="text-xs text-ojo-cream/70">
        {t("requested_on")}
        <input
          name="requested_on"
          type="date"
          defaultValue={request?.requested_on ?? toEcuadorDateKey(new Date())}
          required
          className={FIELD}
        />
      </label>
      <label className="text-xs text-ojo-cream/70">
        {t("due_on")}
        <input
          name="due_on"
          type="date"
          defaultValue={request?.due_on ?? ""}
          className={FIELD}
        />
      </label>
      <label className="text-xs text-ojo-cream/70 sm:col-span-2">
        {t("scope")}
        <textarea
          name="scope"
          defaultValue={request?.scope ?? ""}
          required
          minLength={3}
          maxLength={1000}
          rows={2}
          className={FIELD}
        />
      </label>
      <div className="sm:col-span-2">
        <label className="block text-xs text-ojo-cream/70">
          {t("subjects")}
          <textarea
            {...errors.field("subjects")}
            name="subjects"
            value={subjectsText}
            onChange={(e) => setSubjectsText(e.target.value)}
            required
            rows={3}
            className={FIELD}
          />
          <span className="block mt-1 text-ojo-cream/65">{t("subjects_hint")}</span>
        </label>
        <FieldMessage message={errors.message("subjects")} />
      </div>
      <label className="text-xs text-ojo-cream/70">
        {t("period_from")}
        <input
          name="period_from"
          type="date"
          defaultValue={request?.period_from ?? ""}
          className={FIELD}
        />
      </label>
      <label className="text-xs text-ojo-cream/70">
        {t("period_to")}
        <input
          name="period_to"
          type="date"
          defaultValue={request?.period_to ?? ""}
          className={FIELD}
        />
      </label>
      <label className="text-xs text-ojo-cream/70 sm:col-span-2">
        {t("notes")}
        <input
          name="notes"
          defaultValue={request?.notes ?? ""}
          maxLength={1000}
          className={FIELD}
        />
      </label>
      <div className="sm:col-span-2 flex gap-2">
        <button
          type="submit"
          disabled={busy}
          className={`${BUTTON} border-ojo-gold/50 text-ojo-gold`}
        >
          {t("save")}
        </button>
        <button
          type="button"
          onClick={onDone}
          className={`${BUTTON} border-ojo-line text-ojo-cream/70`}
        >
          {t("cancel")}
        </button>
      </div>
    </form>
  );
}
