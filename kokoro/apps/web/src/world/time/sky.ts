import type { DayPhase } from '@kokoro/shared';
import { mix } from '../util/color';
import { clamp } from '../util/math';

interface SkyKey {
  h: number;
  top: number;
  bottom: number;
}

// Ciel pastel le long de la journée ; interpolé entre les clés pour éviter les sauts.
const SKY_KEYS: SkyKey[] = [
  { h: 0, top: 0x2b2a5e, bottom: 0x4a4b8c },
  { h: 4.5, top: 0x2e2d63, bottom: 0x55508f },
  { h: 6, top: 0x9d97d4, bottom: 0xf9c6a8 },
  { h: 7.5, top: 0xa9d6e5, bottom: 0xfde7dc },
  { h: 10, top: 0x9fd0ec, bottom: 0xe3f1fa },
  { h: 15.5, top: 0xa9d6e5, bottom: 0xe8f4fb },
  { h: 17.5, top: 0xb9a5e3, bottom: 0xf9c6a8 },
  { h: 19, top: 0x8279c2, bottom: 0xf4b6c2 },
  { h: 20.5, top: 0x403e7c, bottom: 0x8a7cc0 },
  { h: 22, top: 0x2b2a5e, bottom: 0x4a4b8c },
  { h: 24, top: 0x2b2a5e, bottom: 0x4a4b8c },
];

export interface SkyState {
  top: number;
  bottom: number;
  /** 0 = plein jour, 1 = nuit noire. */
  darkness: number;
  /** Position du soleil (0..1 sur la largeur, 0 = au zénith, 1 = à l'horizon), null s'il est couché. */
  sun: { x: number; y: number } | null;
  moon: { x: number; y: number } | null;
  stars: number;
}

const wrapHour = (h: number): number => ((h % 24) + 24) % 24;

export function skyAt(hour: number): SkyState {
  const h = wrapHour(hour);
  let a = SKY_KEYS[0] as SkyKey;
  let b = SKY_KEYS[SKY_KEYS.length - 1] as SkyKey;
  for (let i = 0; i < SKY_KEYS.length - 1; i++) {
    const k0 = SKY_KEYS[i] as SkyKey;
    const k1 = SKY_KEYS[i + 1] as SkyKey;
    if (h >= k0.h && h <= k1.h) {
      a = k0;
      b = k1;
      break;
    }
  }
  const t = b.h === a.h ? 0 : (h - a.h) / (b.h - a.h);
  const top = mix(a.top, b.top, t);
  const bottom = mix(a.bottom, b.bottom, t);

  const darkness = h >= 21 || h < 4.5 ? 1 : h < 7 ? clamp(1 - (h - 4.5) / 2.5, 0, 1) : h > 18.5 ? clamp((h - 18.5) / 2.5, 0, 1) : 0;

  const sunUp = h >= 5.6 && h <= 19.6;
  const sunT = (h - 5.6) / 14;
  const sun = sunUp ? { x: 0.08 + sunT * 0.84, y: 1 - Math.sin(sunT * Math.PI) } : null;

  const moonH = h >= 18.5 ? h - 18.5 : h + 5.5;
  const moonUp = h >= 18.5 || h <= 6.5;
  const moonT = moonH / 12;
  const moon = moonUp ? { x: 0.1 + moonT * 0.8, y: 1 - Math.sin(clamp(moonT, 0, 1) * Math.PI) * 0.9 } : null;

  return { top, bottom, darkness, sun, moon, stars: clamp(darkness * 1.2 - 0.2, 0, 1) };
}

export interface PhaseMood {
  /** Couleur multipliée sur toute la scène (blanc = neutre). */
  multiply: number;
  /** Voile coloré léger posé par-dessus (alpha 0 = aucun). */
  veil: number;
  veilAlpha: number;
  /** Intensité des lumières décoratives (guirlandes, lampes). */
  lights: number;
}

export function phaseMood(phase: DayPhase): PhaseMood {
  switch (phase) {
    case 'morning':
      return { multiply: 0xffffff, veil: 0xffe6cf, veilAlpha: 0.06, lights: 0 };
    case 'afternoon':
      return { multiply: 0xffffff, veil: 0xffffff, veilAlpha: 0, lights: 0 };
    case 'evening':
      return { multiply: 0xf6e4ec, veil: 0xf9c6a8, veilAlpha: 0.07, lights: 0.65 };
    case 'night':
      return { multiply: 0xbebbe8, veil: 0x4b4890, veilAlpha: 0.06, lights: 1 };
  }
}

/** Heure représentative d'une phase, utile quand seule la phase est connue. */
export const PHASE_HOUR: Record<DayPhase, number> = { morning: 9, afternoon: 14.5, evening: 18.6, night: 22.5 };
