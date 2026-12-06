import type { ArtworkDrawing, ArtworkShape, ArtworkSubject } from './artwork.ts';

/**
 * Dessins « doodle » du personnage, entièrement déterminés par (sujet, graine).
 * Les formes sont émises dans l'ordre du tracé (lavis de fond, grandes formes, détails) : la toile
 * du chevalet affiche les n premières pendant le dessin. Chemins limités aux commandes M, L, C, Q, Z.
 */

/** Encre sépia-prune : jamais de noir dans les dessins. */
const INK = '#6B5468';
const PAPERS = ['#FFFBF4', '#FFF8EE', '#FDF6F1', '#FBF8F2'] as const;
const SKY = ['#CFE6F7', '#D6E9F8', '#DCE3F7'] as const;
const NIGHT = ['#7F7DC2', '#8A82C9', '#7486C0'] as const;
const GRASS = ['#C9E6BD', '#D3ECC4', '#C2E2CE'] as const;
const PINKS = ['#F6B9C9', '#F4C3D2', '#F9C6A8', '#F2AFC0'] as const;
const YELLOWS = ['#FBE3A1', '#FFE7A8', '#F9DC8E'] as const;
const LAVENDERS = ['#D8CCF0', '#C9B8EC', '#E0D4F5'] as const;
const BLUES = ['#A9CDEB', '#B5D3F0', '#9EC3E6'] as const;
const MINTS = ['#BFE5D2', '#CBEBC9', '#B7E0DA'] as const;
const CREAMS = ['#FFF3DD', '#FCEBD3', '#FFF6E8'] as const;
const WOODS = ['#E8CBA8', '#E2C29C', '#EBD3B4'] as const;

type Pt = readonly [number, number];
type Rand = () => number;

/** mulberry32 : générateur déterministe rapide (même graine, même suite partout). */
function makeRand(seed: number): Rand {
  let a = seed >>> 0 || 0x9e3779b9;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const num = (v: number): string => {
  const r = Math.round(v * 10) / 10;
  return Object.is(r, -0) ? '0' : String(r);
};
const pt = (p: Pt): string => `${num(p[0])} ${num(p[1])}`;

// --- Chemins -------------------------------------------------------------------------------

function polyline(pts: readonly Pt[], close: boolean): string {
  const [first, ...rest] = pts;
  if (!first) return '';
  return `M${pt(first)}${rest.map((p) => ` L${pt(p)}`).join('')}${close ? ' Z' : ''}`;
}

/** Catmull-Rom → Bézier cubiques : courbes souples passant par les points. */
function smooth(pts: readonly Pt[], close: boolean): string {
  const m = pts.length;
  if (m < 3) return polyline(pts, close);
  const at = (i: number): Pt => (close ? (pts[(i + m) % m] as Pt) : (pts[Math.max(0, Math.min(m - 1, i))] as Pt));
  let d = `M${pt(at(0))}`;
  const segments = close ? m : m - 1;
  for (let i = 0; i < segments; i++) {
    const p0 = at(i - 1);
    const p1 = at(i);
    const p2 = at(i + 1);
    const p3 = at(i + 2);
    const c1: Pt = [p1[0] + (p2[0] - p0[0]) / 6, p1[1] + (p2[1] - p0[1]) / 6];
    const c2: Pt = [p2[0] - (p3[0] - p1[0]) / 6, p2[1] - (p3[1] - p1[1]) / 6];
    d += ` C${pt(c1)} ${pt(c2)} ${pt(p2)}`;
  }
  return close ? `${d} Z` : d;
}

/** Ellipse exacte en 4 arcs cubiques ; la rotation s'applique aux points de contrôle. */
function ellipse(cx: number, cy: number, rx: number, ry: number, rot = 0): string {
  const k = 0.5523;
  const c = Math.cos(rot);
  const s = Math.sin(rot);
  const p = (x: number, y: number): string => pt([cx + x * c - y * s, cy + x * s + y * c]);
  return (
    `M${p(rx, 0)}` +
    ` C${p(rx, k * ry)} ${p(k * rx, ry)} ${p(0, ry)}` +
    ` C${p(-k * rx, ry)} ${p(-rx, k * ry)} ${p(-rx, 0)}` +
    ` C${p(-rx, -k * ry)} ${p(-k * rx, -ry)} ${p(0, -ry)}` +
    ` C${p(k * rx, -ry)} ${p(rx, -k * ry)} ${p(rx, 0)} Z`
  );
}

const circle = (cx: number, cy: number, r: number): string => ellipse(cx, cy, r, r);

function roundRect(x: number, y: number, w: number, h: number, r: number): string {
  return (
    `M${pt([x + r, y])} L${pt([x + w - r, y])} Q${pt([x + w, y])} ${pt([x + w, y + r])}` +
    ` L${pt([x + w, y + h - r])} Q${pt([x + w, y + h])} ${pt([x + w - r, y + h])}` +
    ` L${pt([x + r, y + h])} Q${pt([x, y + h])} ${pt([x, y + h - r])}` +
    ` L${pt([x, y + r])} Q${pt([x, y])} ${pt([x + r, y])} Z`
  );
}

function heart(cx: number, cy: number, s: number): string {
  return (
    `M${pt([cx, cy + s * 0.9])}` +
    ` C${pt([cx - s * 1.3, cy + s * 0.1])} ${pt([cx - s * 0.9, cy - s * 0.95])} ${pt([cx, cy - s * 0.35])}` +
    ` C${pt([cx + s * 0.9, cy - s * 0.95])} ${pt([cx + s * 1.3, cy + s * 0.1])} ${pt([cx, cy + s * 0.9])} Z`
  );
}

function star(cx: number, cy: number, r: number, inner = 0.45, spikes = 5, rot = -Math.PI / 2): string {
  const pts: Pt[] = [];
  for (let i = 0; i < spikes * 2; i++) {
    const rr = i % 2 === 0 ? r : r * inner;
    const a = rot + (i * Math.PI) / spikes;
    pts.push([cx + Math.cos(a) * rr, cy + Math.sin(a) * rr]);
  }
  return polyline(pts, true);
}

function arcPts(cx: number, cy: number, rx: number, ry: number, a0: number, a1: number, steps: number): Pt[] {
  const pts: Pt[] = [];
  for (let i = 0; i <= steps; i++) {
    const a = a0 + ((a1 - a0) * i) / steps;
    pts.push([cx + Math.cos(a) * rx, cy + Math.sin(a) * ry]);
  }
  return pts;
}

/** Contour de nuage festonné (lobes arrondis). */
function cloudPts(cx: number, cy: number, rx: number, ry: number, bumps: number): Pt[] {
  const pts: Pt[] = [];
  const n = bumps * 4;
  for (let i = 0; i < n; i++) {
    const a = (i / n) * Math.PI * 2;
    const f = 0.86 + 0.16 * Math.abs(Math.sin((a * bumps) / 2));
    pts.push([cx + Math.cos(a) * rx * f, cy + Math.sin(a) * ry * f]);
  }
  return pts;
}

/** Fleur à pétales arrondis (une seule forme). */
function flowerPts(cx: number, cy: number, r: number, petals: number, rot: number): Pt[] {
  const pts: Pt[] = [];
  const n = petals * 6;
  for (let i = 0; i < n; i++) {
    const a = rot + (i / n) * Math.PI * 2;
    const f = 0.55 + 0.45 * Math.abs(Math.cos((a - rot) * (petals / 2)));
    pts.push([cx + Math.cos(a) * r * f, cy + Math.sin(a) * r * f]);
  }
  return pts;
}

/** Croissant de lune (cercle privé d'un cercle décalé vers la gauche). */
function crescent(cx: number, cy: number, r: number, cut: number): string {
  const alpha = Math.PI - Math.acos(cut / (2 * r));
  const beta = Math.acos(cut / (2 * r));
  const outer = arcPts(cx, cy, r, r, -alpha, alpha, 14);
  const inner = arcPts(cx - cut, cy, r, r, beta, -beta, 10);
  return polyline([...outer, ...inner], true);
}

// --- Atelier du dessin ---------------------------------------------------------------------

class Doodle {
  readonly shapes: ArtworkShape[] = [];
  constructor(private readonly rand: Rand) {}

  r(a: number, b: number): number {
    return a + (b - a) * this.rand();
  }

  int(a: number, b: number): number {
    return Math.min(b, Math.floor(this.r(a, b + 1)));
  }

  pick<T>(list: readonly T[]): T {
    return list[Math.min(list.length - 1, Math.floor(this.rand() * list.length))] as T;
  }

  chance(p: number): boolean {
    return this.rand() < p;
  }

  shape(d: string, fill: string | null, stroke: string | null = INK, strokeWidth = 1.6, opacity?: number): void {
    const s: ArtworkShape = { d, fill, stroke, strokeWidth: stroke ? strokeWidth : 0 };
    if (opacity !== undefined) s.opacity = opacity;
    this.shapes.push(s);
  }

  /** Lavis aquarelle : tache colorée sans contour, semi-transparente. */
  wash(d: string, color: string, opacity = 0.5): void {
    this.shape(d, color, null, 0, opacity);
  }

  line(d: string, color = INK, width = 1.5, opacity?: number): void {
    this.shape(d, null, color, width, opacity);
  }

  blob(cx: number, cy: number, rx: number, ry: number, wobble = 0.1, count = 8): string {
    const pts: Pt[] = [];
    const turn = this.r(0, Math.PI * 2);
    for (let i = 0; i < count; i++) {
      const a = turn + (i / count) * Math.PI * 2 + this.r(-0.15, 0.15);
      const f = 1 + this.r(-wobble, wobble);
      pts.push([cx + Math.cos(a) * rx * f, cy + Math.sin(a) * ry * f]);
    }
    return smooth(pts, true);
  }

  sparkle(cx: number, cy: number, s: number, color = '#FFFFFF'): void {
    this.shape(star(cx, cy, s, 0.32, 4), color, INK, 1);
  }

  flower(cx: number, cy: number, r: number, petal: string, heart = '#F9DC8E'): void {
    this.shape(smooth(flowerPts(cx, cy, r, this.int(5, 6), this.r(0, 1)), true), petal, INK, 1.1);
    this.shape(circle(cx, cy, r * 0.32), heart, INK, 0.9);
  }

  cloud(cx: number, cy: number, rx: number, ry: number, color = '#FFFFFF'): void {
    this.shape(smooth(cloudPts(cx, cy, rx, ry, this.int(5, 7)), true), color, INK, 1.3);
  }

  face(cx: number, cy: number, s: number, happy: boolean, blush = '#F4A6BA'): void {
    const dx = 5 * s;
    if (happy) {
      for (const side of [-1, 1]) {
        this.line(smooth(arcPts(cx + side * dx, cy + s * 0.6, 2.2 * s, 2 * s, Math.PI * 1.15, Math.PI * 1.85, 4), false), INK, 1.3);
      }
    } else {
      for (const side of [-1, 1]) this.shape(circle(cx + side * dx, cy, 1.5 * s), INK, null);
    }
    for (const side of [-1, 1]) this.shape(ellipse(cx + side * (dx + 3 * s), cy + 3 * s, 2.4 * s, 1.4 * s), blush, null, 0, 0.75);
    this.line(smooth(arcPts(cx, cy + 2.5 * s, 2.2 * s, 1.8 * s, Math.PI * 0.15, Math.PI * 0.85, 4), false), INK, 1.2);
  }
}

// --- Sujets --------------------------------------------------------------------------------

type Painter = (d: Doodle) => void;

const catSwing: Painter = (d) => {
  d.wash(d.blob(80, 40, 96, 52, 0.06), d.pick(SKY), 0.55);
  d.wash(d.blob(80, 114, 104, 24, 0.08), d.pick(GRASS), 0.6);
  d.wash(circle(d.r(18, 40), d.r(18, 30), d.r(11, 15)), d.pick(YELLOWS), 0.6);
  const by = d.r(9, 14);
  d.line(
    smooth(
      [
        [-4, by + 3],
        [50, by - 1],
        [110, by + 2],
        [164, by - 2],
      ],
      false,
    ),
    '#B98E6A',
    4,
  );
  for (let i = 0; i < 4; i++) {
    const x = d.r(10, 150);
    d.shape(ellipse(x, by + d.r(-4, 4), d.r(5, 7), d.r(2.6, 3.4), d.r(-0.6, 0.6)), d.pick(MINTS), INK, 1);
  }
  const a = d.r(-0.22, 0.22);
  const pivot: Pt = [80, by + 1];
  const len = d.r(54, 62);
  const at = (dx: number, l: number): Pt => [pivot[0] + dx * Math.cos(a) - l * Math.sin(a), pivot[1] + dx * Math.sin(a) + l * Math.cos(a)];
  d.line(polyline([at(-18, 0), at(-18, len)], false), INK, 1.3);
  d.line(polyline([at(18, 0), at(18, len)], false), INK, 1.3);
  d.shape(polyline([at(-24, len - 2), at(24, len - 2), at(24, len + 3), at(-24, len + 3)], true), d.pick(WOODS), INK, 1.4);
  const seat = at(0, len - 2);
  const fur = d.pick(['#F6D7B0', '#ECE6F2', '#FFFFFF', '#F3C9A0'] as const);
  const [cx, cy] = seat;
  d.line(
    smooth(
      [
        [cx + 10, cy - 6],
        [cx + 22, cy - 10],
        [cx + 24, cy - 22],
        [cx + 18, cy - 28],
      ],
      false,
    ),
    fur,
    4.5,
  );
  d.line(
    smooth(
      [
        [cx + 10, cy - 6],
        [cx + 22, cy - 10],
        [cx + 24, cy - 22],
        [cx + 18, cy - 28],
      ],
      false,
    ),
    INK,
    1,
  );
  d.shape(ellipse(cx, cy - 10, 13, 11), fur, INK, 1.5);
  d.shape(
    polyline(
      [
        [cx - 10, cy - 31],
        [cx - 12, cy - 44],
        [cx - 2, cy - 36],
      ],
      true,
    ),
    fur,
    INK,
    1.4,
  );
  d.shape(
    polyline(
      [
        [cx + 10, cy - 31],
        [cx + 12, cy - 44],
        [cx + 2, cy - 36],
      ],
      true,
    ),
    fur,
    INK,
    1.4,
  );
  d.shape(circle(cx, cy - 27, 11.5), fur, INK, 1.5);
  d.shape(
    polyline(
      [
        [cx - 9.5, cy - 35],
        [cx - 10.5, cy - 41],
        [cx - 5, cy - 37],
      ],
      true,
    ),
    d.pick(PINKS),
    null,
  );
  d.shape(
    polyline(
      [
        [cx + 9.5, cy - 35],
        [cx + 10.5, cy - 41],
        [cx + 5, cy - 37],
      ],
      true,
    ),
    d.pick(PINKS),
    null,
  );
  d.face(cx, cy - 27, 0.85, d.chance(0.6));
  d.shape(heart(cx, cy - 24.5, 1.4), '#F2AFC0', null);
  d.shape(circle(cx - 6, cy - 1, 3), fur, INK, 1.1);
  d.shape(circle(cx + 6, cy - 1, 3), fur, INK, 1.1);
  const side = a > 0 ? -1 : 1;
  for (let i = 0; i < 3; i++) {
    const mx = cx + side * (34 + i * 5);
    d.line(smooth(arcPts(mx, cy - 18, 6, 10 + i * 3, side > 0 ? -0.6 : Math.PI - 0.6, side > 0 ? 0.6 : Math.PI + 0.6, 4), false), INK, 1, 0.55);
  }
  for (let i = 0; i < d.int(3, 5); i++) d.flower(d.r(8, 152), d.r(100, 114), d.r(3.5, 5), d.pick(PINKS));
};

const cloudBunny: Painter = (d) => {
  d.wash(d.blob(80, 50, 98, 64, 0.05), d.pick(SKY), 0.6);
  d.wash(d.blob(80, 112, 100, 18, 0.1), d.pick(PINKS), 0.35);
  const sx = d.chance(0.5) ? d.r(16, 30) : d.r(130, 144);
  d.shape(circle(sx, 20, 9), d.pick(YELLOWS), INK, 1.3);
  for (let i = 0; i < 6; i++) {
    const ang = (i / 6) * Math.PI * 2 + 0.3;
    d.line(
      polyline(
        [
          [sx + Math.cos(ang) * 12, 20 + Math.sin(ang) * 12],
          [sx + Math.cos(ang) * 16, 20 + Math.sin(ang) * 16],
        ],
        false,
      ),
      '#E9B85C',
      1.3,
    );
  }
  const bx = d.r(70, 90);
  const by = d.r(66, 74);
  const tilt = d.r(-0.25, 0.1);
  d.shape(ellipse(bx - 12, by - 34, 7, 20, -0.25 + tilt), '#FFFFFF', INK, 1.5);
  d.shape(ellipse(bx + 10, by - 36, 7, 21, 0.2 + tilt), '#FFFFFF', INK, 1.5);
  d.shape(ellipse(bx - 12, by - 33, 3.2, 13, -0.25 + tilt), d.pick(PINKS), null, 0, 0.8);
  d.shape(ellipse(bx + 10, by - 35, 3.2, 14, 0.2 + tilt), d.pick(PINKS), null, 0, 0.8);
  d.cloud(bx, by, 40, 22);
  d.face(bx, by - 4, 1.1, d.chance(0.5));
  d.shape(heart(bx, by - 1, 1.6), '#F2AFC0', null);
  for (let i = 0; i < 3; i++) d.cloud(d.pick([22, 40, 128, 142]) + d.r(-6, 6), d.r(44, 100), d.r(10, 15), d.r(5, 7));
  for (let i = 0; i < d.int(2, 3); i++) {
    const x = d.r(30, 140);
    const y = d.r(12, 34);
    d.line(`M${pt([x - 5, y])} Q${pt([x - 2.5, y - 3])} ${pt([x, y])} Q${pt([x + 2.5, y - 3])} ${pt([x + 5, y])}`, INK, 1.1);
  }
  for (let i = 0; i < 3; i++) d.sparkle(d.r(12, 148), d.r(10, 60), d.r(2.5, 4), d.pick(YELLOWS));
};

const starRainGarden: Painter = (d) => {
  d.wash(d.blob(80, 44, 100, 60, 0.05), d.pick(NIGHT), 0.65);
  d.wash(d.blob(80, 110, 104, 22, 0.08), d.pick(GRASS), 0.75);
  d.shape(crescent(d.r(120, 140), d.r(20, 28), 11, 8), d.pick(YELLOWS), INK, 1.3);
  const stars = d.int(5, 7);
  for (let i = 0; i < stars; i++) {
    const x = 12 + (i + d.r(0.1, 0.9)) * (136 / stars);
    const y = d.r(12, 62);
    const len = d.r(10, 18);
    d.line(
      polyline(
        [
          [x - len * 0.6, y - len],
          [x - 2, y - 3],
        ],
        false,
      ),
      '#FFFFFF',
      1.2,
      0.7,
    );
    d.shape(star(x, y, d.r(3.5, 5.5), 0.45, 5, d.r(-1.8, -1.3)), d.pick(YELLOWS), INK, 1);
  }
  const flowers = d.int(4, 5);
  for (let i = 0; i < flowers; i++) {
    const x = 16 + (i + d.r(0.2, 0.8)) * (128 / flowers);
    const top = d.r(78, 92);
    d.line(
      smooth(
        [
          [x + d.r(-3, 3), 116],
          [x + d.r(-2, 2), (116 + top) / 2],
          [x, top],
        ],
        false,
      ),
      '#8DBF84',
      1.4,
    );
    d.flower(x, top, d.r(4.5, 6.5), d.pick([...PINKS, ...LAVENDERS, '#FFFFFF']));
  }
  for (let i = 0; i < 4; i++) d.shape(circle(d.r(6, 154), d.r(6, 66), d.r(0.8, 1.4)), '#FFFFFF', null, 0, 0.9);
};

const teacupHouse: Painter = (d) => {
  d.wash(d.blob(80, 56, 90, 54, 0.08), d.pick(PINKS), 0.35);
  d.wash(d.blob(80, 108, 100, 16, 0.06), d.pick(WOODS), 0.55);
  const cx = d.r(74, 86);
  const top = d.r(58, 64);
  d.shape(ellipse(cx, top + 44, 50, 9), '#FFFFFF', INK, 1.5);
  d.shape(ellipse(cx, top, 36, 7), '#E9C08F', INK, 1.4);
  const hx = cx + d.r(-6, 6);
  const roof = d.pick([...PINKS, ...LAVENDERS]);
  d.shape(roundRect(hx - 6, top - 42, 6, 14, 1), d.pick(WOODS), INK, 1.2);
  d.shape(roundRect(hx - 15, top - 24, 30, 30, 3), d.pick(CREAMS), INK, 1.5);
  d.shape(
    polyline(
      [
        [hx - 20, top - 22],
        [hx, top - 40],
        [hx + 20, top - 22],
      ],
      true,
    ),
    roof,
    INK,
    1.5,
  );
  d.shape(roundRect(hx + 2, top - 12, 8, 14, 3), '#C9A27A', INK, 1.2);
  d.shape(roundRect(hx - 11, top - 16, 9, 8, 1.5), d.pick(SKY), INK, 1.1);
  for (let i = 0; i < 2; i++) {
    const y = top - 48 - i * 10;
    d.line(
      smooth(
        [
          [hx - 3, y + 4],
          [hx + 1, y],
          [hx - 2, y - 4],
          [hx + 2, y - 8],
        ],
        false,
      ),
      INK,
      1,
      0.5,
    );
  }
  const cup = d.pick(['#FFFFFF', '#E7F1FA', '#FBEFF4'] as const);
  d.shape(
    `M${pt([cx - 37, top])} L${pt([cx + 37, top])} C${pt([cx + 37, top + 30])} ${pt([cx + 26, top + 42])} ${pt([cx + 14, top + 42])}` +
      ` L${pt([cx - 14, top + 42])} C${pt([cx - 26, top + 42])} ${pt([cx - 37, top + 30])} ${pt([cx - 37, top])} Z`,
    cup,
    INK,
    1.6,
  );
  const handle = smooth(
    [
      [cx + 35, top + 8],
      [cx + 48, top + 8],
      [cx + 47, top + 24],
      [cx + 31, top + 28],
    ],
    false,
  );
  d.line(handle, cup, 5);
  d.line(handle, INK, 1.3);
  const deco = d.pick(PINKS);
  for (let i = 0; i < 4; i++) {
    const x = cx - 24 + i * 16 + d.r(-2, 2);
    const y = top + 18 + d.r(-3, 3);
    if (d.chance(0.5)) d.shape(heart(x, y, 3), deco, null);
    else d.shape(circle(x, y, 2.4), deco, null);
  }
  for (const side of [-1, 1]) {
    const x = cx + side * d.r(18, 30);
    d.line(
      smooth(
        [
          [x, top - 4],
          [x + 4, top - 12],
          [x - 3, top - 19],
          [x + 2, top - 27],
        ],
        false,
      ),
      INK,
      1,
      0.45,
    );
  }
  d.sparkle(d.r(14, 34), d.r(16, 40), 3.5, d.pick(YELLOWS));
  d.sparkle(d.r(126, 148), d.r(16, 40), 3, d.pick(YELLOWS));
};

const moonCrepe: Painter = (d) => {
  d.wash(d.blob(80, 56, 102, 66, 0.04), d.pick(NIGHT), 0.6);
  const mx = d.r(62, 74);
  const my = d.r(54, 60);
  d.wash(circle(mx, my, 40), d.pick(YELLOWS), 0.35);
  d.shape(circle(mx, my, 30), d.pick(YELLOWS), INK, 1.8);
  d.shape(circle(mx - 14, my - 14, 4), '#F2D27D', null, 0, 0.8);
  d.shape(circle(mx + 12, my + 15, 3), '#F2D27D', null, 0, 0.8);
  d.face(mx - 2, my - 4, 1.4, true);
  d.shape(ellipse(mx + 3, my + 6, 3, 2.4), '#E58FA6', INK, 1);
  const cx = mx + 32;
  const cy = my + 10;
  d.shape(circle(cx, cy, 16), '#F6D08F', INK, 1.5);
  d.shape(`M${pt([cx - 16, cy])} Q${pt([cx, cy + 10])} ${pt([cx + 16, cy])} Q${pt([cx, cy + 20])} ${pt([cx - 16, cy])} Z`, '#EDBE77', INK, 1.2);
  for (let i = 0; i < 3; i++) d.shape(heart(cx - 8 + i * 8, cy - 5 + d.r(-2, 2), 2.8), '#F08FA7', INK, 0.8);
  d.shape(d.blob(cx + 1, cy - 9, 6, 3.4, 0.15, 6), '#FFFFFF', INK, 1);
  for (let i = 0; i < 4; i++) d.shape(circle(cx + d.r(-16, 14), cy + d.r(20, 30), d.r(0.8, 1.5)), '#EDBE77', null);
  for (let i = 0; i < d.int(5, 7); i++) {
    const x = d.pick([d.r(8, 34), d.r(120, 154)]);
    d.shape(star(x, d.r(8, 100), d.r(2.5, 4.5)), d.pick(YELLOWS), INK, 0.9);
  }
  d.cloud(d.r(20, 40), d.r(98, 108), 18, 8);
  d.cloud(d.r(120, 140), d.r(98, 108), 16, 7);
};

const sleepyDragon: Painter = (d) => {
  d.wash(d.blob(80, 50, 98, 58, 0.06), d.pick(LAVENDERS), 0.45);
  d.wash(d.blob(80, 112, 100, 16, 0.08), d.pick(GRASS), 0.55);
  d.shape(d.blob(82, 98, 58, 14, 0.06, 9), d.pick(PINKS), INK, 1.5);
  const skin = d.pick(MINTS);
  const bx = d.r(86, 94);
  const by = 78;
  d.line(
    smooth(
      [
        [bx + 30, by + 10],
        [bx + 46, by + 2],
        [bx + 44, by - 14],
        [bx + 34, by - 12],
      ],
      false,
    ),
    skin,
    6,
  );
  d.line(
    smooth(
      [
        [bx + 30, by + 10],
        [bx + 46, by + 2],
        [bx + 44, by - 14],
        [bx + 34, by - 12],
      ],
      false,
    ),
    INK,
    1.2,
  );
  d.shape(heart(bx + 34, by - 15, 3.2), d.pick(PINKS), INK, 1);
  for (let i = 0; i < 5; i++) {
    const a = Math.PI * (1.12 + i * 0.17);
    const x = bx + Math.cos(a) * 30;
    const y = by + Math.sin(a) * 20;
    d.shape(
      polyline(
        [
          [x - 4, y + 2],
          [x + Math.cos(a) * 6, y + Math.sin(a) * 7],
          [x + 4, y + 2],
        ],
        true,
      ),
      d.pick(PINKS),
      INK,
      1,
    );
  }
  d.shape(ellipse(bx, by, 32, 20), skin, INK, 1.7);
  d.shape(ellipse(bx - 2, by + 8, 20, 9), d.pick(CREAMS), null, 0, 0.9);
  d.shape(d.blob(bx + 6, by - 14, 12, 8, 0.12, 6), d.pick(LAVENDERS), INK, 1.3);
  const hx = bx - 36;
  const hy = by + 2;
  d.shape(
    polyline(
      [
        [hx - 6, hy - 12],
        [hx - 10, hy - 24],
        [hx - 1, hy - 15],
      ],
      true,
    ),
    d.pick(YELLOWS),
    INK,
    1.1,
  );
  d.shape(
    polyline(
      [
        [hx + 5, hy - 13],
        [hx + 7, hy - 25],
        [hx + 11, hy - 13],
      ],
      true,
    ),
    d.pick(YELLOWS),
    INK,
    1.1,
  );
  d.shape(circle(hx, hy, 15), skin, INK, 1.7);
  d.shape(ellipse(hx - 12, hy + 5, 8, 6), skin, INK, 1.4);
  d.shape(circle(hx - 15, hy + 3, 1), INK, null);
  d.shape(circle(hx - 11, hy + 2.5, 1), INK, null);
  d.face(hx + 3, hy - 2, 1, true);
  for (let i = 0; i < 3; i++) {
    const s = 3 + i * 1.6;
    const x = hx + 8 + i * 9;
    const y = hy - 26 - i * 9;
    d.line(
      polyline(
        [
          [x, y],
          [x + s, y],
          [x, y + s],
          [x + s, y + s],
        ],
        false,
      ),
      INK,
      1.2,
      0.8,
    );
  }
  for (let i = 0; i < 3; i++) d.sparkle(d.r(10, 150), d.r(8, 40), d.r(2.5, 3.5), d.pick(YELLOWS));
};

const flyingWhale: Painter = (d) => {
  d.wash(d.blob(80, 46, 100, 60, 0.05), d.pick(SKY), 0.6);
  d.wash(d.blob(80, 96, 100, 14, 0.1), d.pick(PINKS), 0.35);
  const houses = d.int(4, 5);
  for (let i = 0; i < houses; i++) {
    const w = d.r(20, 26);
    const x = i * (160 / houses) + d.r(0, 6);
    const h = d.r(14, 24);
    const base = 121;
    d.shape(roundRect(x, base - h, w, h + 2, 1.5), d.pick(CREAMS), INK, 1.3);
    d.shape(
      polyline(
        [
          [x - 3, base - h],
          [x + w / 2, base - h - d.r(10, 15)],
          [x + w + 3, base - h],
        ],
        true,
      ),
      d.pick([...PINKS, ...LAVENDERS, ...BLUES]),
      INK,
      1.3,
    );
    d.shape(roundRect(x + w / 2 - 3, base - h + 4, 6, 6, 1.2), d.pick(YELLOWS), INK, 0.9);
  }
  const wx = d.r(70, 86);
  const wy = d.r(46, 54);
  const body = d.pick(BLUES);
  d.shape(
    smooth(
      [
        [wx - 44, wy + 2],
        [wx - 30, wy - 18],
        [wx, wy - 22],
        [wx + 28, wy - 12],
        [wx + 40, wy + 2],
        [wx + 24, wy + 16],
        [wx - 10, wy + 18],
        [wx - 36, wy + 14],
      ],
      true,
    ),
    body,
    INK,
    1.8,
  );
  d.shape(
    `M${pt([wx + 36, wy])} Q${pt([wx + 48, wy - 4])} ${pt([wx + 56, wy - 16])} Q${pt([wx + 52, wy - 2])} ${pt([wx + 60, wy + 6])} Q${pt([wx + 48, wy + 6])} ${pt([wx + 36, wy + 6])} Z`,
    body,
    INK,
    1.5,
  );
  d.shape(
    smooth(
      [
        [wx - 34, wy + 10],
        [wx - 8, wy + 6],
        [wx + 20, wy + 10],
        [wx - 6, wy + 16],
      ],
      true,
    ),
    '#EAF4FB',
    null,
    0,
    0.9,
  );
  for (let i = 0; i < 3; i++)
    d.line(
      polyline(
        [
          [wx - 22 + i * 10, wy + 9],
          [wx - 20 + i * 10, wy + 15],
        ],
        false,
      ),
      INK,
      1,
      0.6,
    );
  d.shape(d.blob(wx + 2, wy + 6, 8, 4, 0.1, 6), body, INK, 1.2);
  d.shape(circle(wx - 28, wy - 2, 2), INK, null);
  d.shape(ellipse(wx - 24, wy + 4, 3, 1.6), '#F4A6BA', null, 0, 0.8);
  d.line(smooth(arcPts(wx - 33, wy + 5, 3, 2.2, 0.2, 2.6, 4), false), INK, 1.1);
  d.line(
    smooth(
      [
        [wx - 22, wy - 22],
        [wx - 24, wy - 30],
        [wx - 30, wy - 36],
      ],
      false,
    ),
    d.pick(SKY),
    2,
  );
  d.line(
    smooth(
      [
        [wx - 22, wy - 22],
        [wx - 18, wy - 31],
        [wx - 12, wy - 36],
      ],
      false,
    ),
    d.pick(SKY),
    2,
  );
  d.shape(heart(wx - 22, wy - 36, 2.4), '#FFFFFF', INK, 0.9);
  d.cloud(d.r(16, 34), d.r(16, 30), 14, 6);
  d.cloud(d.r(124, 146), d.r(14, 26), 12, 5);
  for (let i = 0; i < 2; i++) {
    const x = d.r(100, 150);
    const y = d.r(34, 52);
    d.line(`M${pt([x - 4, y])} Q${pt([x - 2, y - 2.5])} ${pt([x, y])} Q${pt([x + 2, y - 2.5])} ${pt([x + 4, y])}`, INK, 1);
  }
};

const constellation: Painter = (d) => {
  d.wash(d.blob(80, 60, 104, 66, 0.04), d.pick(NIGHT), 0.75);
  d.wash(d.blob(d.r(50, 110), d.r(40, 80), 46, 26, 0.2), d.pick([...LAVENDERS, ...PINKS]), 0.35);
  const count = d.int(6, 8);
  const pts: Pt[] = [];
  for (let i = 0; i < count; i++) {
    const x = 18 + (i / (count - 1)) * 124 + d.r(-8, 8);
    const y = 60 + Math.sin(i * 1.3 + d.r(0, 3)) * 26 + d.r(-8, 8);
    pts.push([x, y]);
  }
  d.line(polyline(pts, false), '#FFFFFF', 1, 0.7);
  const branch = pts[Math.floor(count / 2)] as Pt;
  d.line(polyline([branch, [branch[0] + d.r(-12, 12), branch[1] - d.r(18, 26)]], false), '#FFFFFF', 1, 0.7);
  for (const [x, y] of pts) d.shape(star(x, y, d.r(3.5, 5.5)), d.pick(YELLOWS), INK, 1);
  d.shape(star(branch[0], branch[1] - 22, 3.5), '#FFFFFF', INK, 1);
  for (let i = 0; i < 9; i++) d.shape(circle(d.r(6, 154), d.r(6, 114), d.r(0.7, 1.4)), '#FFFFFF', null, 0, 0.85);
  d.shape(crescent(d.r(16, 30), d.r(14, 22), 8, 6), d.pick(YELLOWS), INK, 1.2);
  const sx = d.r(110, 140);
  const sy = d.r(12, 24);
  d.line(
    polyline(
      [
        [sx - 26, sy + 10],
        [sx - 3, sy + 1],
      ],
      false,
    ),
    '#FFFFFF',
    1.4,
    0.75,
  );
  d.shape(star(sx, sy, 4.2), '#FFFFFF', INK, 1);
  for (let i = 0; i < 2; i++) d.sparkle(d.r(20, 140), d.r(90, 112), 3, d.pick(PINKS));
};

const flowerVase: Painter = (d) => {
  d.wash(d.blob(80, 46, 96, 56, 0.06), d.pick([...PINKS, ...CREAMS]), 0.4);
  d.wash(roundRect(-4, 92, 168, 32, 6), d.pick(WOODS), 0.6);
  d.line(
    smooth(
      [
        [-2, 93],
        [80, 91],
        [162, 93],
      ],
      false,
    ),
    INK,
    1.3,
  );
  const vx = d.r(74, 86);
  const n = d.int(5, 6);
  const heads: Pt[] = [];
  for (let i = 0; i < n; i++) {
    const a = -Math.PI / 2 + (i - (n - 1) / 2) * 0.32 + d.r(-0.08, 0.08);
    const l = d.r(38, 52);
    heads.push([vx + Math.cos(a) * l * 0.95, 66 + Math.sin(a) * l]);
  }
  for (const [x, y] of heads)
    d.line(
      smooth(
        [
          [vx + d.r(-3, 3), 70],
          [(vx + x) / 2, (70 + y) / 2 + 4],
          [x, y],
        ],
        false,
      ),
      '#8DBF84',
      1.5,
    );
  for (let i = 0; i < 3; i++) {
    const side = i % 2 === 0 ? -1 : 1;
    d.shape(ellipse(vx + side * d.r(8, 14), d.r(46, 58), 7, 3, side * 0.6), d.pick(MINTS), INK, 1);
  }
  const vase = d.pick(BLUES);
  d.shape(
    `M${pt([vx - 9, 62])} L${pt([vx + 9, 62])} C${pt([vx + 10, 68])} ${pt([vx + 22, 74])} ${pt([vx + 20, 86])}` +
      ` C${pt([vx + 18, 94])} ${pt([vx + 10, 96])} ${pt([vx, 96])} C${pt([vx - 10, 96])} ${pt([vx - 18, 94])} ${pt([vx - 20, 86])}` +
      ` C${pt([vx - 22, 74])} ${pt([vx - 10, 68])} ${pt([vx - 9, 62])} Z`,
    vase,
    INK,
    1.6,
  );
  d.shape(ellipse(vx, 62, 10, 2.6), '#DCEBF7', INK, 1.1);
  for (let i = 0; i < 3; i++) d.shape(circle(vx - 9 + i * 9, 84 + d.r(-2, 2), 2.2), '#FFFFFF', null, 0, 0.9);
  heads.forEach(([x, y], i) => {
    if (i % 2 === 0) d.flower(x, y, d.r(6, 8), '#FFFFFF');
    else {
      const c = d.pick([...PINKS, ...YELLOWS]);
      d.shape(
        `M${pt([x - 6, y - 4])} Q${pt([x - 3, y])} ${pt([x, y - 5])} Q${pt([x + 3, y])} ${pt([x + 6, y - 4])} C${pt([x + 7, y + 6])} ${pt([x - 7, y + 6])} ${pt([x - 6, y - 4])} Z`,
        c,
        INK,
        1.2,
      );
    }
  });
  for (let i = 0; i < 2; i++) d.shape(ellipse(d.r(30, 130), d.r(100, 110), 3, 1.6, d.r(-1, 1)), d.pick(PINKS), INK, 0.8);
  d.sparkle(d.r(14, 40), d.r(14, 40), 3.5, d.pick(YELLOWS));
  d.sparkle(d.r(120, 146), d.r(14, 40), 3, d.pick(YELLOWS));
};

const selfPortrait: Painter = (d) => {
  d.wash(d.blob(80, 60, 70, 54, 0.1), d.pick([...LAVENDERS, ...SKY, ...PINKS]), 0.5);
  const hair = d.pick(['#8DB4EA', '#B9A5E3', '#F4B6C2', '#A9D6E5', '#F3D9A4'] as const);
  const outfit = d.pick(['#A58AD8', '#F8C9D8', '#B5D3F0', '#C9E6BD'] as const);
  const cx = d.r(76, 84);
  const cy = 58;
  d.shape(d.blob(cx, cy + 6, 27, 26, 0.06, 8), hair, INK, 1.6);
  d.shape(
    smooth(
      [
        [cx - 18, 120],
        [cx - 14, cy + 30],
        [cx, cy + 24],
        [cx + 14, cy + 30],
        [cx + 18, 120],
      ],
      true,
    ),
    outfit,
    INK,
    1.6,
  );
  d.shape(
    polyline(
      [
        [cx - 7, cy + 24],
        [cx, cy + 30],
        [cx + 7, cy + 24],
      ],
      true,
    ),
    '#FFFFFF',
    INK,
    1.1,
  );
  d.line(
    smooth(
      [
        [cx - 14, cy + 34],
        [cx - 22, cy + 46],
        [cx - 18, cy + 54],
      ],
      false,
    ),
    INK,
    1.3,
  );
  d.line(
    smooth(
      [
        [cx + 14, cy + 34],
        [cx + 22, cy + 44],
        [cx + 26, cy + 40],
      ],
      false,
    ),
    INK,
    1.3,
  );
  d.shape(circle(cx, cy, 21), '#FCE3D6', INK, 1.7);
  const bangs: Pt[] = [];
  for (let i = 0; i <= 8; i++) {
    const a = Math.PI * (1.05 + (i / 8) * 0.9);
    const r = i % 2 === 0 ? 22 : 17;
    bangs.push([cx + Math.cos(a) * r, cy - 2 + Math.sin(a) * r]);
  }
  d.shape(smooth([...bangs, [cx + 22, cy - 12], [cx, cy - 26], [cx - 22, cy - 12]], true), hair, INK, 1.4);
  for (const side of [-1, 1]) {
    d.shape(ellipse(cx + side * 8, cy + 3, 3.4, 4.6), '#6E5D80', null);
    d.shape(circle(cx + side * 8 + 1, cy + 1.5, 1.3), '#FFFFFF', null);
    d.shape(ellipse(cx + side * 13, cy + 9, 3.2, 1.8), '#F4A6BA', null, 0, 0.8);
  }
  d.line(smooth(arcPts(cx, cy + 10, 3, 2.4, 0.3, 2.8, 4), false), INK, 1.2);
  if (d.chance(0.65)) {
    const hat = d.pick(['#A58AD8', '#8E7AC8', '#7F8FD0'] as const);
    d.shape(ellipse(cx, cy - 18, 30, 6, d.r(-0.12, 0.12)), hat, INK, 1.5);
    d.shape(
      smooth(
        [
          [cx - 16, cy - 19],
          [cx - 6, cy - 34],
          [cx + 2, cy - 50],
          [cx + 14, cy - 54],
          [cx + 10, cy - 44],
          [cx + 16, cy - 19],
        ],
        true,
      ),
      hat,
      INK,
      1.5,
    );
    d.shape(
      polyline(
        [
          [cx - 15, cy - 23],
          [cx + 15, cy - 23],
          [cx + 15, cy - 19],
          [cx - 15, cy - 19],
        ],
        true,
      ),
      d.pick(YELLOWS),
      INK,
      1,
    );
    d.shape(star(cx + 6, cy - 33, 3.4), d.pick(YELLOWS), INK, 0.9);
  } else {
    d.shape(heart(cx + 14, cy - 20, 4.5), d.pick(PINKS), INK, 1.2);
  }
  for (let i = 0; i < 3; i++) d.sparkle(d.pick([d.r(12, 40), d.r(120, 148)]), d.r(12, 108), d.r(2.5, 4), d.pick(YELLOWS));
  d.shape(heart(d.r(14, 34), d.r(80, 104), 3.5), d.pick(PINKS), INK, 1);
  d.shape(heart(d.r(126, 146), d.r(80, 104), 3), d.pick(PINKS), INK, 1);
};

const rainbowHill: Painter = (d) => {
  d.wash(d.blob(80, 44, 100, 60, 0.05), d.pick(SKY), 0.55);
  d.shape(d.blob(d.r(110, 130), 108, 62, 28, 0.06), d.pick(MINTS), INK, 1.4);
  const rx = d.r(72, 88);
  const colors = ['#F4B6C2', '#F9C6A8', '#FBE3A1', '#C9E6BD', '#B5D3F0', '#D8CCF0'];
  colors.forEach((c, i) => {
    const r = 52 - i * 4.6;
    d.line(smooth(arcPts(rx, 96, r, r * 0.95, Math.PI, Math.PI * 2, 8), false), c, 4.6);
  });
  d.shape(d.blob(d.r(40, 56), 112, 70, 26, 0.06), d.pick(GRASS), INK, 1.5);
  d.cloud(rx - 50, 92, 14, 7);
  d.cloud(rx + 50, 92, 14, 7);
  const sx = d.chance(0.5) ? 20 : 140;
  d.shape(circle(sx, 18, 8), d.pick(YELLOWS), INK, 1.2);
  for (let i = 0; i < 5; i++) {
    const a = (i / 5) * Math.PI * 2;
    d.line(
      polyline(
        [
          [sx + Math.cos(a) * 11, 18 + Math.sin(a) * 11],
          [sx + Math.cos(a) * 15, 18 + Math.sin(a) * 15],
        ],
        false,
      ),
      '#E9B85C',
      1.2,
    );
  }
  const tx = d.r(24, 44);
  d.shape(roundRect(tx - 2, 86, 4, 12, 1.5), '#C9A27A', INK, 1);
  d.shape(d.blob(tx, 82, 9, 8, 0.12, 7), d.pick(GRASS), INK, 1.2);
  for (let i = 0; i < 4; i++) d.shape(circle(d.r(10, 150), d.r(104, 116), 1.8), d.pick([...PINKS, '#FFFFFF', ...YELLOWS]), INK, 0.7);
  for (let i = 0; i < 2; i++) {
    const x = d.r(40, 120);
    const y = d.r(14, 30);
    d.line(`M${pt([x - 4, y])} Q${pt([x - 2, y - 2.5])} ${pt([x, y])} Q${pt([x + 2, y - 2.5])} ${pt([x + 4, y])}`, INK, 1);
  }
};

const strawberryCake: Painter = (d) => {
  d.wash(d.blob(80, 50, 94, 56, 0.06), d.pick([...PINKS, ...LAVENDERS]), 0.35);
  d.wash(d.blob(80, 110, 100, 16, 0.06), d.pick(WOODS), 0.5);
  const cx = d.r(74, 86);
  d.shape(ellipse(cx, 104, 52, 9), '#FFFFFF', INK, 1.5);
  const sponge = d.pick(CREAMS);
  d.shape(roundRect(cx - 40, 76, 80, 26, 6), sponge, INK, 1.6);
  d.shape(
    smooth(
      [
        [cx - 40, 86],
        [cx - 20, 84],
        [cx, 87],
        [cx + 20, 84],
        [cx + 40, 86],
        [cx + 40, 90],
        [cx - 40, 90],
      ],
      true,
    ),
    d.pick(PINKS),
    INK,
    1.1,
  );
  d.shape(roundRect(cx - 34, 56, 68, 22, 6), sponge, INK, 1.6);
  const drips: Pt[] = [[cx - 36, 58]];
  for (let i = 0; i <= 6; i++) {
    const x = cx - 34 + i * (68 / 6);
    drips.push([x, 62 + (i % 2 === 0 ? d.r(6, 10) : d.r(1, 3))]);
  }
  drips.push([cx + 36, 58], [cx + 30, 52], [cx - 30, 52]);
  d.shape(smooth(drips, true), '#FFFFFF', INK, 1.4);
  for (let i = 0; i < 3; i++) d.shape(heart(cx - 24 + i * 24, 94, 3.4), '#F08FA7', INK, 0.9);
  const berries = d.int(3, 4);
  for (let i = 0; i < berries; i++) {
    const x = cx - 22 + (i * 44) / (berries - 1) + d.r(-2, 2);
    const y = 50 + d.r(-2, 1);
    d.shape(
      `M${pt([x, y + 7])} C${pt([x - 9, y + 1])} ${pt([x - 6, y - 7])} ${pt([x, y - 5])} C${pt([x + 6, y - 7])} ${pt([x + 9, y + 1])} ${pt([x, y + 7])} Z`,
      '#F28CA5',
      INK,
      1.2,
    );
    d.shape(star(x, y - 6, 3.6, 0.4, 5), '#9ED19A', INK, 0.8);
    d.shape([circle(x - 2.5, y - 1, 0.5), circle(x + 2.5, y, 0.5), circle(x, y + 3, 0.5)].join(' '), '#FFF3DD', null);
  }
  const kx = cx + d.r(-4, 4);
  d.shape(roundRect(kx - 2.5, 30, 5, 16, 1.5), d.pick([...BLUES, ...LAVENDERS]), INK, 1);
  d.wash(circle(kx, 25, 7), d.pick(YELLOWS), 0.5);
  d.shape(
    `M${pt([kx, 20])} C${pt([kx + 4, 24])} ${pt([kx + 3, 29])} ${pt([kx, 29])} C${pt([kx - 3, 29])} ${pt([kx - 4, 24])} ${pt([kx, 20])} Z`,
    '#F9C66B',
    INK,
    1,
  );
  for (let i = 0; i < 3; i++) d.sparkle(d.pick([d.r(10, 36), d.r(124, 150)]), d.r(14, 70), d.r(2.5, 4), d.pick(YELLOWS));
  d.shape(heart(d.r(14, 30), d.r(84, 96), 3), d.pick(PINKS), INK, 1);
};

const PAINTERS: Record<ArtworkSubject, Painter> = {
  cat_swing: catSwing,
  cloud_bunny: cloudBunny,
  star_rain_garden: starRainGarden,
  teacup_house: teacupHouse,
  moon_crepe: moonCrepe,
  sleepy_dragon: sleepyDragon,
  flying_whale: flyingWhale,
  constellation: constellation,
  flower_vase: flowerVase,
  self_portrait: selfPortrait,
  rainbow_hill: rainbowHill,
  strawberry_cake: strawberryCake,
};

/** Dessin complet d'une création. Pure : mêmes (sujet, graine) → même dessin, au dixième près. */
export function drawArtwork(subject: ArtworkSubject, seed: number): ArtworkDrawing {
  const rand = makeRand(seed);
  const doodle = new Doodle(rand);
  const background = doodle.pick(PAPERS);
  PAINTERS[subject](doodle);
  return { background, shapes: doodle.shapes };
}

/** Nombre de formes visibles pour un avancement (0..1) : la toile se remplit dans l'ordre du tracé. */
export function artworkShapesAt(drawing: ArtworkDrawing, progress: number): number {
  const p = Math.max(0, Math.min(1, Number.isFinite(progress) ? progress : 0));
  return Math.round(p * drawing.shapes.length);
}
