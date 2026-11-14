"use client";

import { useId, useState } from "react";
import { useTranslations } from "next-intl";
import { Loader2 } from "lucide-react";
import { toast } from "sonner";
import Dialog from "@/components/ui/Dialog";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import { BUTTON, PRIMARY } from "@/components/admin/branches/ui";
import type { ContentScript } from "@/lib/content-pure";
import {
  DURATION_RANGE,
  FIELD_MAX,
  scriptEditPayload,
  scriptForm,
  type ScriptForm,
} from "@/lib/content-history-pure";
import { editScript } from "@/lib/services/content";
import { cn } from "@/lib/utils";

/** La clase de los campos fija la altura; un área de texto crece con sus filas. */
const AREA = cn(FIELD, "h-auto py-2");

type SceneText = "shot" | "on_screen" | "voice";
const SCENE_TEXTS: SceneText[] = ["shot", "on_screen", "voice"];
/** El largo de cada texto de una escena (lo mismo que mira `ai_edit_script`). */
const SCENE_TEXT_MAX = 1000;

/**
 * Corregir el guion de una propuesta elegida (B8.3): los textos de cada
 * escena (los tiempos quedan los de la IA), el texto de la publicación, los
 * hashtags y la duración. Como la propuesta: se manda solo lo que cambió con
 * la versión a la vista, y la base guarda la versión nueva y la bitácora.
 */
export default function ScriptEditor({
  proposalId,
  script,
  open,
  onClose,
}: {
  proposalId: string;
  script: ContentScript;
  open: boolean;
  onClose: () => void;
}) {
  const t = useTranslations("admin.content");
  const { busy, run } = useRpcRunner();
  const titleId = useId();
  const baseId = useId();
  const [before] = useState(() => scriptForm(script));
  const [form, setForm] = useState<ScriptForm>(before);
  const setScene = (index: number, field: SceneText, value: string) =>
    setForm((f) => ({
      ...f,
      scenes: f.scenes.map((s, i) => (i === index ? { ...s, [field]: value } : s)),
    }));
  const close = () => {
    setForm(before);
    onClose();
  };

  async function save() {
    const { fields, p } = scriptEditPayload(before, form, script.version);
    if (!fields.length) {
      toast.message(t("edit.no_changes"));
      return close();
    }
    const done = await run(editScript(proposalId, p));
    if (!done?.ok) return;
    toast.success(t("edit.saved", { version: Number(done.version) }));
    onClose();
  }

  return (
    <Dialog
      open={open}
      onClose={close}
      labelledBy={titleId}
      variant="dialog"
      panelClassName="w-full max-w-xl card-elevated rounded-3xl p-5 md:p-6 space-y-3"
    >
      <h2 id={titleId} className="font-display text-xl text-ojo-cream">
        {t("edit.script_title")}
      </h2>
      <p className="text-xs text-ojo-muted">{t("edit.hint")}</p>
      {form.scenes.map((scene, i) => (
        <fieldset key={i} className="rounded-2xl border border-ojo-line/70 p-3 space-y-2">
          <legend className="px-1 text-[10px] tracking-widest uppercase text-ojo-gold">
            {t("edit.scene", { n: i + 1, from: scene.from_s, to: scene.to_s })}
          </legend>
          {SCENE_TEXTS.map((field) => (
            <label
              key={field}
              className="block space-y-1"
              htmlFor={`${baseId}-${i}-${field}`}
            >
              <span className={LABEL}>{t(`field.${field}`)}</span>
              <input
                id={`${baseId}-${i}-${field}`}
                value={scene[field]}
                maxLength={SCENE_TEXT_MAX}
                onChange={(e) => setScene(i, field, e.target.value)}
                className={FIELD}
                data-testid={`edit-scene-${i}-${field}`}
              />
            </label>
          ))}
        </fieldset>
      ))}
      <label className="block space-y-1" htmlFor={`${baseId}-caption`}>
        <span className={LABEL}>{t("field.caption")}</span>
        <textarea
          id={`${baseId}-caption`}
          rows={4}
          value={form.caption}
          maxLength={FIELD_MAX.caption}
          onChange={(e) => setForm((f) => ({ ...f, caption: e.target.value }))}
          className={AREA}
          data-testid="edit-caption"
        />
      </label>
      <div className="grid gap-3 sm:grid-cols-[1fr_9rem]">
        <label className="block space-y-1" htmlFor={`${baseId}-hashtags`}>
          <span className={LABEL}>{t("field.hashtags")}</span>
          <input
            id={`${baseId}-hashtags`}
            value={form.hashtags}
            onChange={(e) => setForm((f) => ({ ...f, hashtags: e.target.value }))}
            className={FIELD}
            data-testid="edit-hashtags"
          />
          <span className="text-[11px] text-ojo-muted">{t("edit.hashtags_hint")}</span>
        </label>
        <label className="block space-y-1" htmlFor={`${baseId}-duration`}>
          <span className={LABEL}>{t("field.duration_s")}</span>
          <input
            id={`${baseId}-duration`}
            type="number"
            min={DURATION_RANGE.min}
            max={DURATION_RANGE.max}
            step={1}
            value={form.duration_s}
            onChange={(e) => setForm((f) => ({ ...f, duration_s: e.target.value }))}
            className={FIELD}
            data-testid="edit-duration"
          />
        </label>
      </div>
      {/* B8.4: los prompts; las reglas fijas las pone el código al usarlos. */}
      {form.image_prompts.map((img, i) => (
        <label key={i} className="block space-y-1" htmlFor={`${baseId}-image-${i}`}>
          <span className={LABEL}>
            {t("edit.image_prompt", { scene: img.scene_index + 1 })}
          </span>
          <textarea
            id={`${baseId}-image-${i}`}
            rows={3}
            value={img.prompt}
            maxLength={FIELD_MAX.image_prompt}
            onChange={(e) =>
              setForm((f) => ({
                ...f,
                image_prompts: f.image_prompts.map((p, j) =>
                  j === i ? { ...p, prompt: e.target.value } : p
                ),
              }))
            }
            className={AREA}
            data-testid={`edit-image-prompt-${i}`}
          />
        </label>
      ))}
      <label className="block space-y-1" htmlFor={`${baseId}-video`}>
        <span className={LABEL}>{t("field.video_prompt")}</span>
        <textarea
          id={`${baseId}-video`}
          rows={4}
          value={form.video_prompt}
          maxLength={FIELD_MAX.video_prompt}
          onChange={(e) => setForm((f) => ({ ...f, video_prompt: e.target.value }))}
          className={AREA}
          data-testid="edit-video-prompt"
        />
        <span className="text-[11px] text-ojo-muted">{t("edit.rules_hint")}</span>
      </label>
      <div className="flex flex-wrap justify-end gap-2 pt-1">
        <button type="button" onClick={close} className={BUTTON}>
          {t("edit.cancel")}
        </button>
        <button
          type="button"
          disabled={busy}
          onClick={() => void save()}
          className={PRIMARY}
          data-testid="edit-script-save"
        >
          {busy && <Loader2 className="w-3.5 h-3.5 animate-spin" aria-hidden />}
          {t("edit.save")}
        </button>
      </div>
    </Dialog>
  );
}
