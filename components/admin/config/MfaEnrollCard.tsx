"use client";

import { useEffect, useState } from "react";
import Image from "next/image";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, ShieldCheck, Smartphone, Trash2 } from "lucide-react";
import { toast } from "sonner";
import { createClient } from "@/lib/supabase/client";
import { friendlyError } from "@/lib/errors";
import { verifiedByAge } from "@/lib/strong-auth-pure";
import { BRAND } from "@/lib/brand";
import { useConfirm } from "@/lib/use-confirm";
import MfaExtraFactors from "@/components/admin/config/MfaExtraFactors";
import { useStrongSettings } from "@/components/admin/config/use-strong-settings";

const CODE_LENGTH = 6;
const FACTOR_NAME = BRAND.mfaIssuer;

interface Factor {
  id: string;
  friendly_name?: string;
  status: "verified" | "unverified";
  created_at: string;
}

interface Enrollment {
  id: string;
  qrCode: string;
  secret: string;
}

/**
 * Configuración → Seguridad (H09): registrar la app autenticadora (TOTP),
 * quitarla y encender la exigencia `admin_mfa_required`. Con la exigencia
 * encendida, la base (is_admin) rechaza a un admin sin el código; por eso
 * el interruptor solo se puede encender con una app ya verificada. Desde D56
 * apagarlo pide la reautenticación fuerte (la base responde reauth_required y
 * se abre el cuadro con la contraseña, el código y el motivo).
 */
export default function MfaEnrollCard({ required }: { required: boolean }) {
  const t = useTranslations("admin.config.security");
  const router = useRouter();
  const ask = useConfirm();
  const [factors, setFactors] = useState<Factor[] | null>(null);
  const [enrollment, setEnrollment] = useState<Enrollment | null>(null);
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState<"enroll" | "verify" | "remove" | "switch" | null>(
    null
  );
  // D56: apagar la exigencia abre el cuadro de la reautenticación; al terminar
  // bien, el aviso dice cómo quedó.
  const [requested, setRequested] = useState<boolean | null>(null);
  const strong = useStrongSettings(() => {
    toast.success(requested ? t("switch_on") : t("switch_off"));
    router.refresh();
  }, t("strong_summary"));

  async function refresh() {
    const { data } = await createClient().auth.mfa.listFactors();
    setFactors((data?.totp ?? []) as Factor[]);
  }
  useEffect(() => {
    // La lectura es asíncrona: el estado se fija cuando responde Supabase,
    // no dentro del efecto (regla react-hooks/set-state-in-effect).
    let active = true;
    createClient()
      .auth.mfa.listFactors()
      .then(({ data }) => {
        if (active) setFactors((data?.totp ?? []) as Factor[]);
      });
    return () => {
      active = false;
    };
  }, []);

  // La más vieja es la que acepta la reautenticación fuerte (2.5); las demás
  // se avisan y se pueden quitar (el panel registra una sola).
  const [verified = null, ...extras] = verifiedByAge(factors ?? []);

  async function startEnroll() {
    setBusy("enroll");
    const supabase = createClient();
    // Un registro a medias de una vez anterior se descarta antes de empezar.
    for (const f of factors ?? []) {
      if (f.status === "unverified") await supabase.auth.mfa.unenroll({ factorId: f.id });
    }
    const { data, error } = await supabase.auth.mfa.enroll({
      factorType: "totp",
      friendlyName: FACTOR_NAME,
    });
    setBusy(null);
    if (error || !data) return toast.error(friendlyError(error));
    setEnrollment({ id: data.id, qrCode: data.totp.qr_code, secret: data.totp.secret });
  }

  async function verifyEnrollment(e: React.FormEvent) {
    e.preventDefault();
    if (!enrollment || code.length !== CODE_LENGTH) return;
    setBusy("verify");
    const supabase = createClient();
    const { data: challenge, error: challengeError } = await supabase.auth.mfa.challenge({
      factorId: enrollment.id,
    });
    if (challengeError || !challenge) {
      setBusy(null);
      return toast.error(friendlyError(challengeError));
    }
    const { error } = await supabase.auth.mfa.verify({
      factorId: enrollment.id,
      challengeId: challenge.id,
      code,
    });
    setBusy(null);
    if (error) {
      setCode("");
      return toast.error(t("wrong_code"));
    }
    setEnrollment(null);
    setCode("");
    toast.success(t("enrolled"));
    await refresh();
    router.refresh();
  }

  async function removeFactor() {
    if (!verified) return;
    if (required) return toast.error(t("remove_blocked"));
    const ok = await ask({
      message: t("remove_confirm"),
      danger: true,
      okLabel: t("remove"),
    });
    if (!ok) return;
    setBusy("remove");
    const { error } = await createClient().auth.mfa.unenroll({ factorId: verified.id });
    setBusy(null);
    if (error) return toast.error(friendlyError(error));
    toast.success(t("removed"));
    await refresh();
    router.refresh();
  }

  async function removeExtra(factor: { id: string }) {
    const ok = await ask({
      message: t("extra_remove_confirm"),
      danger: true,
      okLabel: t("extra_remove"),
    });
    if (!ok) return;
    setBusy("remove");
    const { error } = await createClient().auth.mfa.unenroll({ factorId: factor.id });
    setBusy(null);
    if (error) return toast.error(friendlyError(error));
    toast.success(t("extra_removed"));
    await refresh();
    router.refresh();
  }

  async function toggleRequired(next: boolean) {
    if (next && !verified) return toast.error(t("switch_needs_factor"));
    if (next && !(await ask({ message: t("switch_confirm") }))) return;
    setBusy("switch");
    setRequested(next);
    const outcome = await strong.save([["admin_mfa_required", next]]);
    setBusy(null);
    if (outcome.kind === "failed") return toast.error(outcome.message);
    if (outcome.kind === "strong") return;
    toast.success(next ? t("switch_on") : t("switch_off"));
    router.refresh();
  }

  return (
    <div className="space-y-6">
      <section className="card-elevated rounded-3xl p-5 md:p-6">
        <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("hint")}</p>

        {factors === null ? (
          <Loader2 className="mt-4 w-5 h-5 animate-spin text-ojo-gold" />
        ) : verified ? (
          <div className="mt-4 flex items-start gap-3 text-sm text-ojo-cream/80">
            <ShieldCheck className="w-5 h-5 flex-none text-ojo-ok" aria-hidden />
            <div>
              <p data-testid="mfa-status">
                {t("active", { name: verified.friendly_name ?? FACTOR_NAME })}
              </p>
              <button
                type="button"
                onClick={removeFactor}
                disabled={busy !== null}
                className="mt-3 inline-flex items-center gap-2 rounded-full border border-ojo-danger/40 hover:bg-ojo-danger/10 px-4 py-2 text-xs text-ojo-danger disabled:opacity-50"
              >
                {busy === "remove" ? (
                  <Loader2 className="w-4 h-4 animate-spin" />
                ) : (
                  <Trash2 className="w-4 h-4" />
                )}
                {t("remove")}
              </button>
              <MfaExtraFactors
                factors={extras}
                disabled={busy !== null}
                onRemove={(f) => void removeExtra(f)}
              />
            </div>
          </div>
        ) : enrollment ? (
          <form onSubmit={verifyEnrollment} className="mt-4 space-y-4">
            <p className="text-sm text-ojo-cream/80">{t("scan")}</p>
            {/* El QR viene de Supabase como imagen SVG embebida (data URL): no se descarga ni se optimiza. */}
            <Image
              src={enrollment.qrCode}
              unoptimized
              alt={t("qr_alt")}
              width={192}
              height={192}
              className="rounded-xl bg-white p-2"
            />
            <p className="text-xs text-ojo-cream/70">
              {t("secret_hint")}{" "}
              <code data-testid="mfa-secret" className="select-all text-ojo-cream">
                {enrollment.secret}
              </code>
            </p>
            <input
              inputMode="numeric"
              autoComplete="one-time-code"
              maxLength={CODE_LENGTH}
              value={code}
              onChange={(e) => setCode(e.target.value.replace(/\D/g, ""))}
              placeholder={t("code_placeholder")}
              data-testid="mfa-enroll-code"
              className="w-full max-w-xs h-11 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream tracking-[0.4em] text-center focus:outline-none focus:border-ojo-gold"
            />
            <div className="flex gap-3">
              <button
                type="submit"
                disabled={busy !== null || code.length !== CODE_LENGTH}
                className="inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-5 py-2.5 text-sm font-medium disabled:opacity-50"
              >
                {busy === "verify" && <Loader2 className="w-4 h-4 animate-spin" />}
                {t("confirm")}
              </button>
              <button
                type="button"
                onClick={() => setEnrollment(null)}
                className="text-sm text-ojo-cream/70 hover:text-ojo-cream"
              >
                {t("cancel")}
              </button>
            </div>
          </form>
        ) : (
          <button
            type="button"
            onClick={startEnroll}
            disabled={busy !== null}
            className="mt-4 inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-5 py-2.5 text-sm font-medium disabled:opacity-50"
          >
            {busy === "enroll" ? (
              <Loader2 className="w-4 h-4 animate-spin" />
            ) : (
              <Smartphone className="w-4 h-4" />
            )}
            {t("enroll")}
          </button>
        )}
      </section>

      <section className="card-elevated rounded-3xl p-5 md:p-6">
        <h2 className="font-display text-xl text-ojo-cream">{t("switch_title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("switch_hint")}</p>
        <label className="mt-4 flex items-start gap-3 text-sm text-ojo-cream/80">
          <input
            type="checkbox"
            checked={required}
            disabled={busy !== null || (!required && !verified)}
            onChange={(e) => toggleRequired(e.target.checked)}
            data-testid="mfa-required"
            className="mt-1 accent-ojo-gold"
          />
          <span>
            {t("switch_label")}
            <span className="block text-xs text-ojo-cream/65">
              {t("switch_recovery")}
            </span>
          </span>
        </label>
      </section>
      {strong.dialog}
    </div>
  );
}
