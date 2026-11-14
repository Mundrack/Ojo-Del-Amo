import { HUMAN_LOCALES, LOCALES } from "@/i18n/config";
import { MACHINE_REASONS } from "@/i18n/pending";
import { loadTranslatableMenu, loadTranslationQueue } from "@/lib/settings";
import type { MenuSource } from "@/lib/translate/menu-batch";
import type { MenuTranslations } from "@/lib/types";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import LanguagesPanel from "@/components/admin/config/LanguagesPanel";
import type { PendingCounts } from "@/components/admin/config/LanguageRow";

export const dynamic = "force-dynamic";

/**
 * Lo que dejó la traducción automática sin revisar por idioma
 * (`messages/pendientes/<idioma>.json`, lo escriben `npm run i18n:add` y,
 * desde B7.6, `npm run i18n:completar`): lo de una máquina por un lado y lo
 * que necesita a una persona por el otro.
 */
async function pendingCounts(): Promise<Record<string, PendingCounts>> {
  const out: Record<string, PendingCounts> = {};
  for (const locale of LOCALES) {
    if (HUMAN_LOCALES.includes(locale)) continue;
    try {
      const file = (await import(`@/messages/pendientes/${locale}.json`)) as {
        default: Record<string, string>;
      };
      const reasons = Object.values(file.default);
      out[locale] = {
        auto: reasons.filter((r) => MACHINE_REASONS.has(r)).length,
        manual: reasons.filter((r) => !MACHINE_REASONS.has(r)).length,
      };
    } catch {
      out[locale] = { auto: 0, manual: 0 };
    }
  }
  return out;
}

/** Configuración → Idiomas (H10): estado por idioma y «Traducir lo pendiente». */
export default async function ConfiguracionIdiomasPage() {
  const [{ rows, degraded }, pending, queue] = await Promise.all([
    loadTranslatableMenu(),
    pendingCounts(),
    loadTranslationQueue(),
  ]);
  const items: MenuSource[] = rows.map((row) => ({
    ...row,
    translations: (row.translations ?? null) as MenuTranslations | null,
    translations_auto: (row.translations_auto ?? null) as MenuTranslations | null,
  }));
  return (
    <div>
      {degraded && <LoadErrorAlert />}
      <LanguagesPanel items={items} pending={pending} server={queue.status} />
    </div>
  );
}
