"use client";

import { useState, type RefObject } from "react";
import { useTranslations } from "next-intl";
import { draftLegalParam } from "@/lib/services/legal-params";
import {
  LEGAL_SCOPES,
  isAmbiguousNumber,
  parseLegalValue,
  type DraftPrefill,
  type LegalParameter,
} from "@/lib/legal-params-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { useLegalValue } from "@/components/platform/use-legal-value";

const FIELD =
  "w-full h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";
const AREA =
  "w-full min-h-24 px-3 py-2 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";

/** SHA-256 en hexadecimal de un archivo (la huella de la evidencia). */
async function sha256(file: File): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", await file.arrayBuffer());
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join(
    ""
  );
}

/**
 * Un valor nuevo de un parámetro legal (G07), en borrador. Lo teclea el
 * desarrollador (nunca una IA). El valor tiene que aparecer en el extracto
 * de la norma o se justifica por escrito; la base lo comprueba. Desde la
 * bandeja del vigilante (G08) llega lleno todo menos el valor, con la clave
 * del valor sugerido elegida (si no hay una, se elige a mano). Junto al
 * campo se ve el número que se va a guardar (un monto se lee como en una
 * norma: «12.336» es doce mil trescientos treinta y seis).
 */
export default function LegalParamDraftForm({
  parameters,
  prefill = null,
  titleRef,
  onDone,
}: {
  parameters: LegalParameter[];
  prefill?: DraftPrefill | null;
  titleRef?: RefObject<HTMLHeadingElement | null>;
  onDone?: () => void;
}) {
  const t = useTranslations("admin.platform");
  const legalValue = useLegalValue();
  const { busy, run } = useRpcRunner();
  const choices = prefill
    ? parameters.filter((p) => prefill.keys.includes(p.key))
    : parameters;
  const [key, setKey] = useState(
    prefill
      ? prefill.suggested_key && prefill.keys.includes(prefill.suggested_key)
        ? prefill.suggested_key
        : ""
      : (choices[0]?.key ?? "")
  );
  const [typed, setTyped] = useState("");
  const chosen = parameters.find((p) => p.key === key);
  const kind = chosen?.value_kind ?? "number";
  const current = chosen?.versions.find((v) => v.current && v.scope === "EC");
  const parsed = typed.trim() === "" ? null : parseLegalValue(kind, typed);
  const ambiguous = isAmbiguousNumber(kind, typed);
  const showSuggested = prefill?.suggested != null && prefill.suggested_key === key;
  const differs =
    showSuggested && parsed !== null && String(parsed) !== prefill?.suggested;

  async function submit(form: HTMLFormElement) {
    const d = new FormData(form);
    const field = (name: string) => String(d.get(name) ?? "").trim();
    const file = d.get("evidence");
    const hash =
      file instanceof File && file.size > 0
        ? await sha256(file)
        : (prefill?.evidence_hash ?? "");
    const result = await run(
      draftLegalParam({
        key,
        scope: field("scope"),
        value: parseLegalValue(kind, field("value")) as never,
        applies_from: field("applies_from"),
        applies_to: field("applies_to") || null,
        legal_basis: field("legal_basis"),
        source_url: field("source_url"),
        evidence_excerpt: field("evidence_excerpt"),
        evidence_hash: hash,
        justification: field("justification"),
        provisional: d.get("provisional") === "on",
        ...(prefill ? { detection_id: prefill.detection_id } : {}),
      }),
      t("drafted")
    );
    if (result) {
      form.reset();
      setTyped("");
      onDone?.();
    }
  }

  return (
    <form
      className="card-elevated rounded-3xl p-5 md:p-6 grid gap-3 sm:grid-cols-2"
      data-testid="legal-draft"
      onSubmit={(ev) => {
        ev.preventDefault();
        void submit(ev.currentTarget);
      }}
    >
      <h2
        ref={titleRef}
        tabIndex={-1}
        className="sm:col-span-2 font-display text-xl text-ojo-cream"
      >
        {t("draft_title")}
      </h2>
      <p className="sm:col-span-2 text-xs text-ojo-cream/70">{t("draft_hint")}</p>
      {prefill && (
        <p className="sm:col-span-2 text-xs text-ojo-gold">{t("watch.from_detection")}</p>
      )}
      <label className="text-xs text-ojo-cream/70">
        {t("param")}
        <select
          value={key}
          required
          onChange={(e) => setKey(e.target.value)}
          className={FIELD}
        >
          {prefill && !key && <option value="">{t("watch.choose_key")}</option>}
          {choices.map((p) => (
            <option key={p.key} value={p.key}>
              {p.label}
            </option>
          ))}
        </select>
      </label>
      <label className="text-xs text-ojo-cream/70">
        {t("scope")}
        <select name="scope" defaultValue={prefill?.scope ?? "EC"} className={FIELD}>
          {LEGAL_SCOPES.map((s) => (
            <option key={s} value={s}>
              {s}
            </option>
          ))}
        </select>
      </label>
      <label className="sm:col-span-2 text-xs text-ojo-cream/70">
        {t(
          kind === "table" || kind === "dates" || kind === "json" ? "value_json" : "value"
        )}
        {kind === "table" || kind === "dates" || kind === "json" ? (
          <textarea
            name="value"
            required
            value={typed}
            onChange={(e) => setTyped(e.target.value)}
            className={AREA}
          />
        ) : (
          <input
            name="value"
            required
            inputMode="decimal"
            value={typed}
            onChange={(e) => setTyped(e.target.value)}
            className={FIELD}
          />
        )}
        {current && (
          <span className="block mt-1 text-ojo-cream/70">
            {t("current_value_hint", {
              value: legalValue(kind, current.value, chosen?.unit ?? null),
            })}
          </span>
        )}
        {kind !== "table" && kind !== "dates" && kind !== "json" && parsed !== null && (
          <span className="block mt-1 text-ojo-cream" data-testid="draft-will-save">
            {t("will_save", { value: String(parsed) })}
          </span>
        )}
        {ambiguous && (
          <span className="block mt-1 text-ojo-ember">{t("ambiguous_number")}</span>
        )}
        {showSuggested && (
          <span className="block mt-1 text-ojo-cream/70">
            {t("watch.suggested_hint", { value: prefill?.suggested ?? "" })}
          </span>
        )}
        {differs && (
          <span className="block mt-1 text-ojo-ember">{t("watch.typed_differs")}</span>
        )}
      </label>
      <label className="text-xs text-ojo-cream/70">
        {t("applies_from")}
        <input
          name="applies_from"
          type="date"
          required
          defaultValue={prefill?.applies_from}
          className={FIELD}
        />
      </label>
      <label className="text-xs text-ojo-cream/70">
        {t("applies_to")}
        <input name="applies_to" type="date" className={FIELD} />
      </label>
      <label className="sm:col-span-2 text-xs text-ojo-cream/70">
        {t("legal_basis")}
        <input
          name="legal_basis"
          required
          minLength={3}
          maxLength={300}
          defaultValue={prefill?.legal_basis}
          className={FIELD}
        />
      </label>
      <label className="sm:col-span-2 text-xs text-ojo-cream/70">
        {t("source_url")}
        <input
          name="source_url"
          type="url"
          pattern="https://.*"
          defaultValue={prefill?.source_url}
          className={FIELD}
        />
      </label>
      <label className="sm:col-span-2 text-xs text-ojo-cream/70">
        {t("evidence_excerpt")}
        <textarea
          name="evidence_excerpt"
          maxLength={4000}
          defaultValue={prefill?.evidence_excerpt}
          className={AREA}
        />
      </label>
      <label className="text-xs text-ojo-cream/70">
        {t("evidence_file")}
        <input name="evidence" type="file" className="text-xs text-ojo-cream/70" />
      </label>
      <label className="flex items-center gap-2 text-xs text-ojo-cream/70">
        <input name="provisional" type="checkbox" defaultChecked={prefill?.provisional} />{" "}
        {t("provisional_check")}
      </label>
      <label className="sm:col-span-2 text-xs text-ojo-cream/70">
        {t("justification")}
        <textarea name="justification" maxLength={1000} className={AREA} />
      </label>
      <button
        type="submit"
        disabled={busy}
        className="sm:col-span-2 h-10 rounded-full border border-ojo-gold/50 text-sm text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-50"
      >
        {t("save_draft")}
      </button>
    </form>
  );
}
