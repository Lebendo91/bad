import { INK } from '../constants';

/** Convertit « #RRGGBB » ou « #RGB » en entier ; couleur de repli si la chaîne est invalide. */
export function hex(value: string, fallback = 0xf8c9d8): number {
  const raw = value.trim().replace(/^#/, '');
  const full =
    raw.length === 3
      ? raw
          .split('')
          .map((c) => c + c)
          .join('')
      : raw;
  if (!/^[0-9a-fA-F]{6}$/.test(full)) return fallback;
  return Number.parseInt(full, 16);
}

const channels = (c: number): [number, number, number] => [(c >> 16) & 0xff, (c >> 8) & 0xff, c & 0xff];

export function mix(a: number, b: number, t: number): number {
  const [ar, ag, ab] = channels(a);
  const [br, bg, bb] = channels(b);
  const k = Math.max(0, Math.min(1, t));
  const r = Math.round(ar + (br - ar) * k);
  const g = Math.round(ag + (bg - ag) * k);
  const bl = Math.round(ab + (bb - ab) * k);
  return (r << 16) | (g << 8) | bl;
}

export const lighten = (c: number, t: number): number => mix(c, 0xffffff, t);

/** Assombrit vers la prune plutôt que vers le noir, pour garder des ombres douces. */
export const shade = (c: number, t: number): number => mix(c, INK, t);

/** Contour doux : teinte plus foncée de la couleur de remplissage. */
export const outlineOf = (c: number): number => mix(c, INK, 0.42);

export function luminance(c: number): number {
  const [r, g, b] = channels(c);
  return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;
}

/**
 * Assombrit en gardant la teinte (espace TSL) : évite les ombres ternes
 * qu'on obtient en mélangeant une couleur chaude avec la prune.
 */
export function deepen(c: number, t: number): number {
  const [r, g, b] = channels(c).map((v) => v / 255) as [number, number, number];
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const l = (max + min) / 2;
  const d = max - min;
  let h = 0;
  let s = 0;
  if (d > 0) {
    s = d / (1 - Math.abs(2 * l - 1));
    if (max === r) h = ((g - b) / d) % 6;
    else if (max === g) h = (b - r) / d + 2;
    else h = (r - g) / d + 4;
    h *= 60;
    if (h < 0) h += 360;
  }
  const l2 = l * (1 - t);
  const s2 = Math.min(1, s * (1 + t * 0.25));
  const c2 = (1 - Math.abs(2 * l2 - 1)) * s2;
  const x = c2 * (1 - Math.abs(((h / 60) % 2) - 1));
  const m = l2 - c2 / 2;
  const [r1, g1, b1] = h < 60 ? [c2, x, 0] : h < 120 ? [x, c2, 0] : h < 180 ? [0, c2, x] : h < 240 ? [0, x, c2] : h < 300 ? [x, 0, c2] : [c2, 0, x];
  const to = (v: number): number => Math.round(Math.max(0, Math.min(1, v + m)) * 255);
  return (to(r1) << 16) | (to(g1) << 8) | to(b1);
}
