import { toneNotes, type ToneChoice } from "@/lib/order-sounds-pure";

/**
 * 6.7: el sonido del seguimiento en el navegador. El audio solo arranca
 * después de un toque (regla de los navegadores): «Activar sonido» llama a
 * `unlockSound`. La preferencia vive en este teléfono (localStorage) y todo
 * falla en silencio: un navegador sin audio, sin voz o sin vibración sigue
 * mostrando el aviso en pantalla.
 */

const STORAGE_KEY = "ojo-sound";
/** Volumen del tono (de 0 a 1): se oye sin asustar. */
const TONE_GAIN = 0.2;
/** Subida y bajada de cada nota, en segundos, para que no haga «clic». */
const RAMP_S = 0.01;
const MS_PER_S = 1000;
/** Dos pulsos cortos (Android; el iPhone no vibra desde la web). */
const VIBRATION_MS = [200, 100, 200];

let audio: AudioContext | null = null;

/** ¿Este teléfono pidió sonido? */
export function soundOn(): boolean {
  try {
    return window.localStorage.getItem(STORAGE_KEY) === "1";
  } catch {
    return false;
  }
}

/** Guarda en este teléfono si quiere sonido. */
export function setSoundOn(on: boolean): void {
  try {
    if (on) window.localStorage.setItem(STORAGE_KEY, "1");
    else window.localStorage.removeItem(STORAGE_KEY);
  } catch {
    /* sin almacenamiento: dura solo esta visita */
  }
}

/** Arranca el audio con el toque de la persona; false si el navegador no tiene. */
export function unlockSound(): boolean {
  try {
    const Ctor =
      window.AudioContext ??
      (window as unknown as { webkitAudioContext?: typeof AudioContext })
        .webkitAudioContext;
    if (!Ctor) return false;
    audio ??= new Ctor();
    void audio.resume();
    return true;
  } catch {
    return false;
  }
}

/** Toca un tono de la lista; nada si es «ninguno» o si el audio no arrancó. */
export function playTone(choice: ToneChoice): void {
  const ctx = audio;
  if (!ctx) return;
  try {
    let at = ctx.currentTime;
    for (const note of toneNotes(choice)) {
      const seconds = note.ms / MS_PER_S;
      if (note.hz > 0) {
        const osc = ctx.createOscillator();
        const gain = ctx.createGain();
        osc.frequency.value = note.hz;
        gain.gain.setValueAtTime(0, at);
        gain.gain.linearRampToValueAtTime(TONE_GAIN, at + RAMP_S);
        gain.gain.linearRampToValueAtTime(0, at + seconds);
        osc.connect(gain).connect(ctx.destination);
        osc.start(at);
        osc.stop(at + seconds);
      }
      at += seconds;
    }
  } catch {
    /* sin audio: queda el aviso en pantalla */
  }
}

/** Dice un texto en voz alta con la voz del navegador, en el idioma de la página. */
export function speak(text: string, lang: string): void {
  try {
    if (!("speechSynthesis" in window)) return;
    const utterance = new SpeechSynthesisUtterance(text);
    utterance.lang = lang;
    window.speechSynthesis.cancel();
    window.speechSynthesis.speak(utterance);
  } catch {
    /* sin voz */
  }
}

/** Vibra en los teléfonos que lo permiten. */
export function vibrate(): void {
  try {
    navigator.vibrate?.(VIBRATION_MS);
  } catch {
    /* no-op */
  }
}
