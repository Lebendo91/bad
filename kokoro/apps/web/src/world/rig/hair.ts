import type { HairStyle } from '@kokoro/shared';
import type { Graphics } from 'pixi.js';
import { type Blob, blobs, line } from '../util/shapes';
import type { RigPalette } from './palette';

/**
 * Coiffures en coordonnées locales de la tête (centre 0,0 ; rx 80, ry 74).
 * `back` est dessiné derrière le crâne, `front` (frange, mèches) par-dessus le visage.
 */
export interface HairDrawer {
  back(g: Graphics, p: RigPalette): void;
  front(g: Graphics, p: RigPalette): void;
}

const W = 2.6;

function bangsShine(g: Graphics, p: RigPalette): void {
  g.moveTo(-58, -50)
    .quadraticCurveTo(-30, -78, 4, -77)
    .stroke(line(p.hairLight, 7, 0.7));
  g.moveTo(16, -77)
    .quadraticCurveTo(28, -76, 38, -71)
    .stroke(line(p.hairLight, 5, 0.55));
}

function strands(g: Graphics, p: RigPalette, xs: number[]): void {
  for (const x of xs) g.moveTo(x * 0.7, -66).quadraticCurveTo(x * 0.9, -42, x, -22);
  g.stroke(line(p.hairShade, 2, 0.4));
}

const bob: HairDrawer = {
  back(g, p) {
    g.moveTo(-86, 52)
      .bezierCurveTo(-106, 10, -104, -60, -60, -86)
      .bezierCurveTo(-26, -104, 26, -104, 60, -86)
      .bezierCurveTo(104, -60, 106, 10, 86, 52)
      .quadraticCurveTo(72, 64, 54, 56)
      .lineTo(-54, 56)
      .quadraticCurveTo(-72, 64, -86, 52)
      .closePath()
      .fill(p.hairShade)
      .stroke(line(p.hairLine, W));
  },
  front(g, p) {
    const notches = [66, 41, 15, -11, -37, -62];
    g.moveTo(-88, 44)
      .bezierCurveTo(-100, -10, -94, -68, -52, -86)
      .bezierCurveTo(-20, -99, 20, -99, 52, -86)
      .bezierCurveTo(94, -68, 100, -10, 88, 44)
      .quadraticCurveTo(74, 22, 68, -18);
    for (let i = 0; i < notches.length - 1; i++) {
      const a = notches[i] as number;
      const b = notches[i + 1] as number;
      g.quadraticCurveTo((a + b) / 2, 7, b, Math.abs(b) > 55 ? -18 : -25);
    }
    g.quadraticCurveTo(-74, 22, -88, 44).closePath().fill(p.hair).stroke(line(p.hairLine, W));
    strands(g, p, [-48, -22, 4, 28, 52]);
    bangsShine(g, p);
  },
};

const twintails: HairDrawer = {
  back(g, p) {
    for (const s of [-1, 1]) {
      g.moveTo(s * 66, -66)
        .bezierCurveTo(s * 136, -76, s * 146, 14, s * 122, 74)
        .quadraticCurveTo(s * 112, 104, s * 90, 116)
        .quadraticCurveTo(s * 106, 92, s * 100, 66)
        .bezierCurveTo(s * 96, 26, s * 88, -6, s * 70, -30)
        .closePath()
        .fill(p.hair)
        .stroke(line(p.hairLine, W));
      g.moveTo(s * 98, -40)
        .bezierCurveTo(s * 124, -14, s * 124, 30, s * 112, 66)
        .stroke(line(p.hairLight, 5, 0.55));
      g.moveTo(s * 86, -20)
        .bezierCurveTo(s * 104, 10, s * 106, 50, s * 100, 84)
        .stroke(line(p.hairShade, 2, 0.45));
    }
    g.moveTo(-82, 24)
      .bezierCurveTo(-102, -18, -100, -66, -58, -88)
      .bezierCurveTo(-22, -103, 22, -103, 58, -88)
      .bezierCurveTo(100, -66, 102, -18, 82, 24)
      .quadraticCurveTo(0, 44, -82, 24)
      .closePath()
      .fill(p.hairShade)
      .stroke(line(p.hairLine, W));
    for (const s of [-1, 1]) {
      g.circle(s * 74, -64, 12)
        .fill(p.accent)
        .stroke(line(p.accentLine, 2.5));
      g.circle(s * 74 - 4, -68, 3.5).fill({ color: 0xffffff, alpha: 0.7 });
    }
  },
  front(g, p) {
    const pts: [number, number][] = [
      [64, -22],
      [38, -28],
      [10, -30],
      [-18, -28],
      [-44, -24],
      [-66, -18],
    ];
    g.moveTo(-86, 30)
      .bezierCurveTo(-98, -14, -92, -68, -52, -87)
      .bezierCurveTo(-20, -100, 20, -100, 52, -87)
      .bezierCurveTo(92, -68, 98, -14, 86, 30)
      .quadraticCurveTo(74, 8, 64, -22);
    for (let i = 0; i < pts.length - 1; i++) {
      const [ax] = pts[i] as [number, number];
      const [bx, by] = pts[i + 1] as [number, number];
      // Point de contrôle décalé : mèches balayées sur le côté.
      g.quadraticCurveTo((ax + bx) / 2 - 8, 8, bx, by);
    }
    g.quadraticCurveTo(-76, 6, -86, 30).closePath().fill(p.hair).stroke(line(p.hairLine, W));
    strands(g, p, [-46, -20, 6, 32]);
    bangsShine(g, p);
  },
};

const fluffyBack: Blob[] = (() => {
  const out: Blob[] = [];
  for (const deg of [188, 212, 238, 264, 290, 316, 342]) {
    const a = (deg * Math.PI) / 180;
    out.push({ x: Math.cos(a) * 70, y: -6 + Math.sin(a) * 70, r: 33 });
  }
  for (const s of [-1, 1]) {
    out.push({ x: s * 88, y: -8, r: 30 }, { x: s * 88, y: 26, r: 27 }, { x: s * 76, y: 54, r: 23 });
  }
  out.push({ x: 0, y: 10, r: 70 });
  return out;
})();

const fluffyFront: Blob[] = [
  { x: 0, y: -52, r: 46 },
  { x: -42, y: -44, r: 36 },
  { x: 42, y: -44, r: 36 },
  { x: -64, y: -20, r: 17 },
  { x: -41, y: -17, r: 16 },
  { x: -15, y: -16, r: 16 },
  { x: 11, y: -16, r: 16 },
  { x: 37, y: -17, r: 16 },
  { x: 62, y: -20, r: 17 },
  { x: -80, y: 8, r: 15 },
  { x: -82, y: 32, r: 13 },
  { x: 80, y: 8, r: 15 },
  { x: 82, y: 32, r: 13 },
];

const fluffy: HairDrawer = {
  back(g, p) {
    blobs(g, fluffyBack, p.hairShade, p.hairLine, W);
  },
  front(g, p) {
    blobs(g, fluffyFront, p.hair, p.hairLine, W);
    for (const b of fluffyFront.slice(3, 9)) {
      g.moveTo(b.x - b.r * 0.55, b.y - b.r * 0.1).quadraticCurveTo(b.x, b.y + b.r * 0.55, b.x + b.r * 0.55, b.y - b.r * 0.1);
    }
    g.stroke(line(p.hairShade, 2, 0.45));
    bangsShine(g, p);
  },
};

function spikyRing(): { x: number; y: number }[] {
  const pts: { x: number; y: number }[] = [{ x: -84, y: 40 }];
  const n = 11;
  for (let i = 0; i <= n; i++) {
    const a = Math.PI * (0.98 + (i / n) * 1.04);
    const r = i % 2 === 0 ? 92 : 116;
    pts.push({ x: Math.cos(a) * r, y: -8 + Math.sin(a) * r });
  }
  pts.push({ x: 84, y: 40 }, { x: 60, y: 50 }, { x: -60, y: 50 });
  return pts;
}

const spiky: HairDrawer = {
  back(g, p) {
    g.roundShape(spikyRing(), 9).fill(p.hairShade).stroke(line(p.hairLine, W));
  },
  front(g, p) {
    const pts = [
      { x: -88, y: 34 },
      { x: -96, y: -28 },
      { x: -70, y: -80 },
      { x: -28, y: -98 },
      { x: 28, y: -98 },
      { x: 70, y: -80 },
      { x: 96, y: -28 },
      { x: 88, y: 34 },
      { x: 72, y: -4 },
      { x: 62, y: -28 },
      { x: 47, y: -2 },
      { x: 32, y: -30 },
      { x: 16, y: 0 },
      { x: 1, y: -32 },
      { x: -15, y: -1 },
      { x: -30, y: -30 },
      { x: -46, y: -3 },
      { x: -61, y: -27 },
      { x: -72, y: -4 },
    ];
    g.roundShape(pts, 7).fill(p.hair).stroke(line(p.hairLine, W));
    strands(g, p, [-46, -22, 1, 24, 47]);
    bangsShine(g, p);
  },
};

export const HAIR_STYLES: Record<HairStyle, HairDrawer> = { bob, twintails, fluffy, spiky };
