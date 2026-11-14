"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, Save, Sparkles } from "lucide-react";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import {
  EMPTY_POST_FORM,
  HOOK_TYPES,
  POST_TYPES,
  postFormError,
  postFromForm,
  suggestLabels,
  TONES,
  TOPICS,
  type Competitor,
  type PostForm,
} from "@/lib/competition-pure";
import { addPost } from "@/lib/services/competition";
import ConfigField from "@/components/admin/config/ConfigField";

const SELECT =
  "w-full h-11 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm";
const LABEL =
  "text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-1.5 block";
const METRICS = ["views", "likes", "comments", "shares", "saves"] as const;
const LABEL_FIELDS = [
  ["topic", "topic", TOPICS],
  ["hookType", "hook_type", HOOK_TYPES],
  ["tone", "tone", TONES],
] as const;

/**
 * Captura asistida (H21, docs/16 §5): la persona pega el enlace público y las
 * métricas que ve, y elige formato, tema, gancho y tono de listas cerradas.
 * «Sugerir» propone etiquetas por reglas sobre el texto (DR24, sin IA); la
 * persona decide. Nunca se guardan datos de quienes comentan.
 */
export default function PostCaptureForm({ competitors }: { competitors: Competitor[] }) {
  const t = useTranslations("admin.competition");
  const router = useRouter();
  const active = competitors.filter((c) => c.active);
  const [f, setF] = useState<PostForm>({
    ...EMPTY_POST_FORM,
    competitorId: active[0]?.id ?? "",
  });
  const [saving, setSaving] = useState(false);
  const set = <K extends keyof PostForm>(key: K, value: PostForm[K]) =>
    setF((d) => ({ ...d, [key]: value }));

  function suggest() {
    const s = suggestLabels(f.caption);
    setF((d) => ({
      ...d,
      topic: d.topic || s.topic || "",
      hookType: d.hookType || s.hook_type || "",
      tone: d.tone || s.tone || "",
    }));
  }

  async function save(e: React.FormEvent) {
    e.preventDefault();
    const problem = postFormError(f);
    if (problem) return toast.error(t(`errors.${problem}`));
    setSaving(true);
    const { error } = await addPost(postFromForm(f));
    setSaving(false);
    if (error) return toast.error(friendlyError(error));
    toast.success(t("post_saved"));
    setF({ ...EMPTY_POST_FORM, competitorId: f.competitorId });
    router.refresh();
  }

  if (active.length === 0) {
    return <p className="text-sm text-ojo-cream/70">{t("no_accounts")}</p>;
  }

  return (
    <form
      onSubmit={save}
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="post-capture"
    >
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("capture_title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("capture_hint")}</p>
      </div>
      <div className="grid gap-3 sm:grid-cols-3">
        <label className="block">
          <span className={LABEL}>{t("account")}</span>
          <select
            value={f.competitorId}
            onChange={(e) => set("competitorId", e.target.value)}
            className={SELECT}
          >
            {active.map((c) => (
              <option key={c.id} value={c.id} className="bg-ojo-charcoal">
                {c.name} · {t(`labels.platform.${c.platform}`)}
              </option>
            ))}
          </select>
        </label>
        <label className="block">
          <span className={LABEL}>{t("post_type")}</span>
          <select
            value={f.postType}
            onChange={(e) => set("postType", e.target.value as PostForm["postType"])}
            className={SELECT}
          >
            {POST_TYPES.map((p) => (
              <option key={p} value={p} className="bg-ojo-charcoal">
                {t(`labels.post_type.${p}`)}
              </option>
            ))}
          </select>
        </label>
        <ConfigField
          id="post-published"
          label={t("published_at")}
          type="datetime-local"
          required
          value={f.publishedAt}
          onChange={(value) => set("publishedAt", value)}
        />
      </div>
      <ConfigField
        id="post-url"
        label={t("url")}
        type="url"
        required
        maxLength={500}
        value={f.url}
        onChange={(value) => set("url", value)}
      />
      <div className="grid gap-3 grid-cols-2 sm:grid-cols-5">
        {METRICS.map((m) => (
          <ConfigField
            key={m}
            id={`post-${m}`}
            label={t(`metrics.${m}`)}
            type="number"
            value={f[m]}
            onChange={(value) => set(m, value)}
          />
        ))}
      </div>
      <label htmlFor="post-caption" className="block">
        <span className={LABEL}>{t("caption")}</span>
        <textarea
          id="post-caption"
          rows={2}
          maxLength={2200}
          value={f.caption}
          onChange={(e) => set("caption", e.target.value)}
          className="w-full px-3 py-2 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm"
        />
      </label>
      <div className="grid gap-3 sm:grid-cols-[1fr_1fr_1fr_auto] items-end">
        {LABEL_FIELDS.map(([key, labelKey, values]) => (
          <label key={key} className="block">
            <span className={LABEL}>{t(labelKey)}</span>
            <select
              value={f[key]}
              onChange={(e) => set(key, e.target.value as never)}
              className={SELECT}
            >
              <option value="" className="bg-ojo-charcoal">
                —
              </option>
              {values.map((v) => (
                <option key={v} value={v} className="bg-ojo-charcoal">
                  {t(`labels.${labelKey}.${v}`)}
                </option>
              ))}
            </select>
          </label>
        ))}
        <button
          type="button"
          onClick={suggest}
          className="h-11 inline-flex items-center gap-1.5 rounded-xl border border-ojo-line hover:border-ojo-gold px-3 text-sm text-ojo-cream/85"
        >
          <Sparkles className="w-4 h-4" /> {t("suggest")}
        </button>
      </div>
      <button
        type="submit"
        disabled={saving}
        className="inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-6 py-3 text-sm font-medium disabled:opacity-50"
      >
        {saving ? (
          <Loader2 className="w-4 h-4 animate-spin" />
        ) : (
          <Save className="w-4 h-4" />
        )}
        {t("save_post")}
      </button>
    </form>
  );
}
