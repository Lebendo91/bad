export const TAU = Math.PI * 2;

export const clamp = (v: number, lo: number, hi: number): number => Math.max(lo, Math.min(hi, v));
export const lerp = (a: number, b: number, t: number): number => a + (b - a) * t;

/** Sinus de période `period` secondes. */
export const osc = (t: number, period: number, phase = 0): number => Math.sin(TAU * (t / period + phase));

/** Rebond positif (0..1) de période `period`. */
export const hop = (t: number, period: number): number => Math.abs(Math.sin((Math.PI * t) / period));

export const easeInOut = (t: number): number => {
  const k = clamp(t, 0, 1);
  return k < 0.5 ? 2 * k * k : 1 - (-2 * k + 2) ** 2 / 2;
};

export const easeOutBack = (t: number): number => {
  const k = clamp(t, 0, 1);
  const c1 = 1.70158;
  const c3 = c1 + 1;
  return 1 + c3 * (k - 1) ** 3 + c1 * (k - 1) ** 2;
};

/** Interpolation exponentielle indépendante du nombre d'images par seconde. */
export const damp = (current: number, target: number, rate: number, dtSec: number): number => lerp(current, target, 1 - Math.exp(-rate * dtSec));

/** Générateur pseudo-aléatoire déterministe (mulberry32) pour des décors stables. */
export function seeded(seed: number): () => number {
  let s = seed >>> 0;
  return () => {
    s = (s + 0x6d2b79f5) >>> 0;
    let t = s;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
