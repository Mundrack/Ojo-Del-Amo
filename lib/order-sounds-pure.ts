/**
 * 6.7 y 6.8: los tonos del seguimiento del pedido, sin React ni navegador.
 * Cada tono de fábrica es una secuencia corta de notas (frecuencia en Hz y
 * duración en ms; 0 Hz es un silencio) que el navegador sintetiza: no hay
 * archivos de audio que descargar. El dueño elige uno por estado en
 * Configuración → Avisos y la base guarda solo su id (`order_sounds`); un id
 * que la web no conoce suena con el de fábrica.
 */

export interface ToneNote {
  hz: number;
  ms: number;
}

/**
 * Lo que suena: los estados del seguimiento (claves de `kitchenStatusKey`;
 * «completed» de una reserva suena como «delivered») y el pago confirmado.
 * `validate_app_setting` repite esta lista y una prueba las compara.
 */
export const SOUND_EVENTS = [
  "preparing",
  "on_the_way",
  "ready_for_pickup",
  "delivered",
  "cancelled",
  "paid",
] as const;
export type SoundEvent = (typeof SOUND_EVENTS)[number];

/** Un estado que no suena (el aviso en pantalla sigue). */
export const SILENT_TONE = "ninguno";

/** La lista de fábrica (6.8): notas cortas, ninguna pasa de un segundo en total. */
export const TONES = {
  campana: [
    { hz: 880, ms: 140 },
    { hz: 1320, ms: 260 },
  ],
  doble: [
    { hz: 660, ms: 120 },
    { hz: 0, ms: 70 },
    { hz: 660, ms: 160 },
  ],
  subida: [
    { hz: 523, ms: 120 },
    { hz: 659, ms: 120 },
    { hz: 784, ms: 220 },
  ],
  fiesta: [
    { hz: 523, ms: 100 },
    { hz: 659, ms: 100 },
    { hz: 784, ms: 100 },
    { hz: 1047, ms: 260 },
  ],
  bajada: [
    { hz: 784, ms: 140 },
    { hz: 622, ms: 140 },
    { hz: 466, ms: 300 },
  ],
  suave: [{ hz: 587, ms: 320 }],
} as const satisfies Record<string, readonly ToneNote[]>;
export type ToneId = keyof typeof TONES;
export type ToneChoice = ToneId | typeof SILENT_TONE;

/** Los ids de la lista de fábrica, en el orden en que el panel los ofrece. */
export const TONE_IDS = Object.keys(TONES) as ToneId[];

/** El tono de fábrica de cada estado: lo que suena si el dueño no eligió otro. */
export const DEFAULT_ORDER_TONES: Record<SoundEvent, ToneChoice> = {
  preparing: "campana",
  on_the_way: "subida",
  ready_for_pickup: "doble",
  delivered: "fiesta",
  cancelled: "bajada",
  paid: "suave",
};

export interface OrderSounds {
  tones: Record<SoundEvent, ToneChoice>;
  voice: boolean;
}

/** Los avisos de fábrica: un tono por estado y la voz encendida. */
export const DEFAULT_ORDER_SOUNDS: OrderSounds = {
  tones: DEFAULT_ORDER_TONES,
  voice: true,
};

function isToneChoice(value: unknown): value is ToneChoice {
  return value === SILENT_TONE || (typeof value === "string" && value in TONES);
}

/**
 * Lee `get_order_sounds()` (o lo que guarda Configuración → Avisos): cada
 * estado toma el tono elegido si es de la lista, o el de fábrica; la voz,
 * encendida salvo que el dueño la apague.
 */
export function parseOrderSounds(raw: unknown): OrderSounds {
  const record = raw && typeof raw === "object" ? (raw as Record<string, unknown>) : {};
  const chosen =
    record.tones && typeof record.tones === "object"
      ? (record.tones as Record<string, unknown>)
      : {};
  const tones = { ...DEFAULT_ORDER_TONES };
  for (const event of SOUND_EVENTS) {
    if (isToneChoice(chosen[event])) tones[event] = chosen[event] as ToneChoice;
  }
  return { tones, voice: record.voice !== false };
}

/** El evento que suena para una clave de estado del seguimiento, o null si no suena. */
export function soundEventFor(statusKey: string): SoundEvent | null {
  if (statusKey === "completed") return "delivered";
  return (SOUND_EVENTS as readonly string[]).includes(statusKey)
    ? (statusKey as SoundEvent)
    : null;
}

/** Las notas de un tono, o ninguna si el estado no suena. */
export function toneNotes(choice: ToneChoice): readonly ToneNote[] {
  return choice === SILENT_TONE ? [] : TONES[choice];
}
