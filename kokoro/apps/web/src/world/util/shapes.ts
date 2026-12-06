import type { Graphics, StrokeStyle } from 'pixi.js';
import { outlineOf } from './color';

/** Trait doux à extrémités arrondies. */
export const line = (color: number, width = 3, alpha = 0.9): StrokeStyle => ({
  color,
  width,
  alpha,
  join: 'round',
  cap: 'round',
});

/** Remplit la forme courante puis la cerne d'un contour doux dérivé de sa couleur. */
export function paint(g: Graphics, color: number, opts: { outline?: number | null; width?: number; alpha?: number } = {}): Graphics {
  g.fill({ color, alpha: opts.alpha ?? 1 });
  if (opts.outline !== null) g.stroke(line(opts.outline ?? outlineOf(color), opts.width ?? 3, 0.9));
  return g;
}

export interface Blob {
  x: number;
  y: number;
  r: number;
}

/**
 * Union de cercles avec un contour unique : on dessine d'abord les cercles agrandis
 * dans la couleur du contour, puis les cercles de remplissage par-dessus.
 */
export function blobs(g: Graphics, items: Blob[], fill: number, outline: number | null, width = 3, alpha = 1): void {
  if (outline !== null) {
    for (const b of items) g.circle(b.x, b.y, b.r + width / 2);
    g.fill({ color: outline, alpha: 0.9 * alpha });
  }
  for (const b of items) g.circle(b.x, b.y, outline !== null ? b.r - width / 2 : b.r);
  g.fill({ color: fill, alpha });
}

/** Silhouette de nuage centrée en (x, y). */
export function cloudBlobs(x: number, y: number, w: number, h: number): Blob[] {
  const r = h * 0.5;
  return [
    { x: x - w * 0.32, y: y + h * 0.12, r: r * 0.78 },
    { x: x - w * 0.12, y: y - h * 0.12, r: r * 1.0 },
    { x: x + w * 0.12, y: y - h * 0.2, r: r * 0.92 },
    { x: x + w * 0.32, y: y + h * 0.06, r: r * 0.8 },
    { x: x, y: y + h * 0.18, r: r * 0.86 },
  ];
}

export function heart(g: Graphics, x: number, y: number, s: number): Graphics {
  return g
    .moveTo(x, y + 0.42 * s)
    .bezierCurveTo(x - 0.1 * s, y + 0.32 * s, x - 0.5 * s, y + 0.1 * s, x - 0.5 * s, y - 0.15 * s)
    .bezierCurveTo(x - 0.5 * s, y - 0.42 * s, x - 0.14 * s, y - 0.5 * s, x, y - 0.24 * s)
    .bezierCurveTo(x + 0.14 * s, y - 0.5 * s, x + 0.5 * s, y - 0.42 * s, x + 0.5 * s, y - 0.15 * s)
    .bezierCurveTo(x + 0.5 * s, y + 0.1 * s, x + 0.1 * s, y + 0.32 * s, x, y + 0.42 * s)
    .closePath();
}

/** Étincelle à quatre branches aux côtés concaves. */
export function sparkle(g: Graphics, x: number, y: number, r: number, k = 0.14): Graphics {
  const c = r * k;
  return g
    .moveTo(x, y - r)
    .quadraticCurveTo(x + c, y - c, x + r, y)
    .quadraticCurveTo(x + c, y + c, x, y + r)
    .quadraticCurveTo(x - c, y + c, x - r, y)
    .quadraticCurveTo(x - c, y - c, x, y - r)
    .closePath();
}

export function drop(g: Graphics, x: number, y: number, s: number): Graphics {
  return g
    .moveTo(x, y - s)
    .bezierCurveTo(x + s * 0.25, y - s * 0.55, x + s * 0.62, y - s * 0.05, x + s * 0.62, y + s * 0.32)
    .bezierCurveTo(x + s * 0.62, y + s * 0.72, x + s * 0.3, y + s * 0.92, x, y + s * 0.92)
    .bezierCurveTo(x - s * 0.3, y + s * 0.92, x - s * 0.62, y + s * 0.72, x - s * 0.62, y + s * 0.32)
    .bezierCurveTo(x - s * 0.62, y - s * 0.05, x - s * 0.25, y - s * 0.55, x, y - s)
    .closePath();
}

/** Croche (♪) : tête pleine, hampe et drapeau tracés. */
export function musicNote(g: Graphics, x: number, y: number, s: number, color: number): void {
  g.ellipse(x, y, s * 0.3, s * 0.22).fill(color);
  g.moveTo(x + s * 0.26, y - s * 0.04)
    .lineTo(x + s * 0.26, y - s * 0.95)
    .quadraticCurveTo(x + s * 0.62, y - s * 0.78, x + s * 0.58, y - s * 0.42)
    .stroke(line(color, s * 0.12, 1));
}

export function zLetter(g: Graphics, x: number, y: number, s: number, color: number, extraWidth = 0): void {
  const h = s / 2;
  g.moveTo(x - h, y - h)
    .lineTo(x + h, y - h)
    .lineTo(x - h, y + h)
    .lineTo(x + h, y + h)
    .stroke({ color, width: Math.max(2, s * 0.2) + extraWidth, join: 'round', cap: 'round' });
}

/** Halo doux obtenu par ellipses concentriques translucides. */
export function glow(g: Graphics, x: number, y: number, rx: number, ry: number, color: number, alpha: number, steps = 8): void {
  for (let i = 0; i < steps; i++) {
    const k = 1 - i / steps;
    g.ellipse(x, y, rx * k, ry * k).fill({ color, alpha: alpha / steps });
  }
}

/** Petite fleur à cinq pétales. */
export function flower(g: Graphics, x: number, y: number, r: number, petal: number, center: number, outline = true): void {
  for (let i = 0; i < 5; i++) {
    const a = (i / 5) * Math.PI * 2 - Math.PI / 2;
    g.circle(x + Math.cos(a) * r * 0.62, y + Math.sin(a) * r * 0.62, r * 0.48);
  }
  g.fill(petal);
  if (outline) {
    for (let i = 0; i < 5; i++) {
      const a = (i / 5) * Math.PI * 2 - Math.PI / 2;
      g.circle(x + Math.cos(a) * r * 0.62, y + Math.sin(a) * r * 0.62, r * 0.48);
    }
    g.stroke(line(outlineOf(petal), Math.max(1.2, r * 0.12), 0.55));
  }
  g.circle(x, y, r * 0.36).fill(center);
}

/** Étoile à cinq branches aux pointes adoucies. */
export function softStar(g: Graphics, x: number, y: number, r: number, rotation = 0): Graphics {
  const pts: { x: number; y: number }[] = [];
  for (let i = 0; i < 10; i++) {
    const a = rotation - Math.PI / 2 + (i * Math.PI) / 5;
    const rr = i % 2 === 0 ? r : r * 0.5;
    pts.push({ x: x + Math.cos(a) * rr, y: y + Math.sin(a) * rr });
  }
  return g.roundShape(pts, r * 0.16);
}
