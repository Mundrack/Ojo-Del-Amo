"use client";

import { useEffect, useState } from "react";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { Volume2, VolumeX } from "lucide-react";
import { TONE_IDS } from "@/lib/order-sounds-pure";
import { playTone, setSoundOn, soundOn, unlockSound } from "@/lib/order-sounds";

/**
 * 6.7: «Activar sonido» del seguimiento. El navegador solo deja sonar
 * después de un toque: el botón arranca el audio, toca un tono de prueba y
 * guarda la preferencia en este teléfono; al volver a la página, el primer
 * toque en cualquier parte lo arranca otra vez. Como los avisos del
 * navegador, se monta con el pedido ya cargado: leer la preferencia al crear
 * el estado no cambia lo que pintó el servidor.
 */
export default function SoundToggle() {
  const t = useTranslations("tracking");
  const [on, setOn] = useState(soundOn);

  useEffect(() => {
    if (!on) return;
    const wake = () => void unlockSound();
    window.addEventListener("pointerdown", wake, { once: true });
    return () => window.removeEventListener("pointerdown", wake);
  }, [on]);

  function toggle() {
    if (on) {
      setSoundOn(false);
      setOn(false);
      return;
    }
    if (!unlockSound()) {
      toast.error(t("sound_unsupported"));
      return;
    }
    setSoundOn(true);
    setOn(true);
    playTone(TONE_IDS[0]);
    toast.success(t("sound_enabled"));
  }

  return (
    <button
      type="button"
      onClick={toggle}
      data-testid="tracking-sound"
      className="h-12 rounded-full border border-ojo-line hover:border-ojo-gold text-ojo-cream/85 flex items-center justify-center gap-2 text-sm"
    >
      {on ? <VolumeX className="w-4 h-4" /> : <Volume2 className="w-4 h-4" />}
      {on ? t("sound_off") : t("sound_on")}
    </button>
  );
}
