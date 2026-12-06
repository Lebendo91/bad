import { Container, Graphics } from 'pixi.js';
import { lighten, outlineOf, shade } from '../util/color';
import { type Blob, cloudBlobs, glow, heart, line, paint, softStar, zLetter } from '../util/shapes';
import { sideTable } from './food';
import { groundShadow } from './furniture';
import type { ItemDrawer } from './types';

const quadPoint = (p0: number, p1: number, p2: number, t: number): number => (1 - t) ** 2 * p0 + 2 * (1 - t) * t * p1 + t ** 2 * p2;

export const fairyLights: ItemDrawer = ({ palette: [warm, lav] }) => {
  const body = new Container();
  const g = new Graphics();
  const glowLayer = new Container();
  const swags = [
    { x0: -124, x1: 0, y: -16, dip: 46 },
    { x0: 0, x1: 124, y: -16, dip: 46 },
  ];
  for (const s of swags) g.moveTo(s.x0, s.y).quadraticCurveTo((s.x0 + s.x1) / 2, s.y + s.dip * 2 - 30, s.x1, s.y);
  g.stroke(line(0x8fae84, 2.6, 0.95));
  for (const x of [-124, 0, 124]) {
    g.circle(x, -18, 5);
    paint(g, 0xf8c9d8, { width: 1.8 });
  }
  const colors = [warm, lav, 0xf8c9d8];
  const bulbs: Graphics[] = [];
  let i = 0;
  for (const s of swags) {
    for (const t of [0.17, 0.39, 0.61, 0.83]) {
      const x = quadPoint(s.x0, (s.x0 + s.x1) / 2, s.x1, t);
      const y = quadPoint(s.y, s.y + s.dip * 2 - 30, s.y, t);
      const c = colors[i % colors.length] as number;
      g.roundRect(x - 3, y - 2, 6, 6, 1.5).fill(0x9fb98f);
      g.ellipse(x, y + 11, 6.5, 9);
      paint(g, c, { width: 1.8 });
      g.ellipse(x - 2, y + 8, 1.8, 3).fill({ color: 0xffffff, alpha: 0.7 });
      const halo = new Graphics();
      glow(halo, 0, 0, 30, 30, lighten(c, 0.3), 0.55, 7);
      halo.ellipse(0, 0, 6.5, 9).fill(lighten(c, 0.55));
      halo.position.set(x, y + 11);
      bulbs.push(halo);
      glowLayer.addChild(halo);
      i++;
    }
  }
  body.addChild(g);
  return {
    body,
    glow: glowLayer,
    box: { w: 260, h: 90 },
    update(t, env) {
      bulbs.forEach((b, k) => {
        b.alpha = env.lights * (env.reduced ? 1 : 0.7 + 0.3 * Math.sin(t * 2.3 + k * 1.7));
      });
    },
  };
};

export const catPoster: ItemDrawer = ({ palette: [bg, cat] }) => {
  const body = new Container();
  const g = new Graphics();
  g.roundRect(-56, -70, 112, 140, 12);
  paint(g, 0xf3e2cf, { width: 2.8 });
  g.roundRect(-46, -60, 92, 120, 8).fill(bg);
  softStar(g, -28, -40, 6).fill(0xffe9a8);
  softStar(g, 30, -30, 4.5).fill(0xffffff);
  const cloud: Blob[] = cloudBlobs(0, 30, 74, 30);
  for (const b of cloud) g.circle(b.x, b.y, b.r);
  g.fill(0xffffff);
  g.ellipse(4, 8, 28, 15);
  paint(g, cat, { width: 2.2 });
  g.moveTo(28, 10)
    .quadraticCurveTo(44, 14, 36, -4)
    .stroke(line(outlineOf(cat), 7, 1));
  g.moveTo(28, 10)
    .quadraticCurveTo(44, 14, 36, -4)
    .stroke(line(cat, 4, 1));
  for (const s of [-1, 1]) {
    g.moveTo(-16 + s * 8, -8)
      .lineTo(-16 + s * 12, -22)
      .lineTo(-16 + s * 2, -14)
      .closePath();
  }
  paint(g, cat, { width: 1.8 });
  g.circle(-16, -4, 13);
  paint(g, cat, { width: 2.2 });
  for (const s of [-1, 1]) g.moveTo(-16 + s * 5 - 3, -4).quadraticCurveTo(-16 + s * 5, -1, -16 + s * 5 + 3, -4);
  g.stroke(line(0x4a3a5a, 1.6));
  g.ellipse(-24, 1, 3, 1.8).fill({ color: 0xf4a0b6, alpha: 0.9 });
  g.ellipse(-8, 1, 3, 1.8).fill({ color: 0xf4a0b6, alpha: 0.9 });
  zLetter(g, 14, -28, 9, 0xb9a5e3);
  zLetter(g, 26, -40, 6, 0xb9a5e3);
  g.circle(0, -64, 6);
  paint(g, 0xf48fb1, { width: 1.8 });
  body.addChild(g);
  return { body, box: { w: 112, h: 140 } };
};

export const moonClock: ItemDrawer = ({ palette: [face, moon] }) => {
  const body = new Container();
  const g = new Graphics();
  const deg = Math.PI / 180;
  g.moveTo(58 * Math.cos(-100 * deg), 58 * Math.sin(-100 * deg))
    .arc(0, 0, 58, -100 * deg, 100 * deg, true)
    .arc(14, 0, 62, 113 * deg, 247 * deg, false)
    .closePath();
  paint(g, moon, { width: 2.6 });
  g.circle(10, 0, 44);
  paint(g, lighten(face, 0.55), { outline: outlineOf(face), width: 2.8 });
  g.circle(10, 0, 38).stroke(line(face, 3, 0.9));
  for (let k = 0; k < 12; k++) {
    const a = (k / 12) * Math.PI * 2;
    g.circle(10 + Math.cos(a) * 31, Math.sin(a) * 31, k % 3 === 0 ? 2.8 : 1.5).fill(shade(moon, 0.1));
  }
  softStar(g, -44, -22, 6).fill(0xfff1c2);
  softStar(g, -40, 26, 4.5).fill(0xfff1c2);
  g.circle(-50, 4, 2).fill(0xfff1c2);
  body.addChild(g);
  const hourHand = new Graphics().roundRect(-2.6, -22, 5.2, 24, 2.6).fill(shade(moon, 0.35));
  const minuteHand = new Graphics().roundRect(-2, -32, 4, 34, 2).fill(shade(moon, 0.2));
  hourHand.position.set(10, 0);
  minuteHand.position.set(10, 0);
  const cap = new Graphics().circle(10, 0, 4.5).fill(0xf48fb1);
  body.addChild(hourHand, minuteHand, cap);
  return {
    body,
    box: { w: 124, h: 124 },
    update(_t, env) {
      const h = ((env.hour % 12) + 12) % 12;
      hourHand.rotation = (h / 12) * Math.PI * 2;
      minuteHand.rotation = (env.hour % 1) * Math.PI * 2;
    },
  };
};

export const mushroomLamp: ItemDrawer = ({ palette: [cap, stem] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 80);
  g.ellipse(0, -6, 28, 8);
  paint(g, shade(stem, 0.06), { outline: 0xd9c7ae, width: 2.2 });
  g.roundRect(-15, -62, 30, 58, 13);
  paint(g, stem, { outline: 0xd9c7ae, width: 2.4 });
  const capPath = (gg: Graphics): Graphics =>
    gg.moveTo(-48, -58).quadraticCurveTo(-46, -118, 0, -120).quadraticCurveTo(46, -118, 48, -58).quadraticCurveTo(0, -46, -48, -58).closePath();
  capPath(g);
  paint(g, cap, { width: 2.8 });
  for (const [x, y, r] of [
    [-24, -84, 7],
    [8, -100, 8],
    [28, -76, 6],
    [-4, -72, 5],
  ] as const) {
    g.circle(x, y, r).fill(stem);
  }
  g.moveTo(-34, -94)
    .quadraticCurveTo(-28, -108, -12, -112)
    .stroke(line(0xffffff, 3.4, 0.55));
  g.circle(-5, -38, 2).fill(0x8a6f7f);
  g.circle(5, -38, 2).fill(0x8a6f7f);
  g.moveTo(-3, -32).quadraticCurveTo(0, -29, 3, -32).stroke(line(0x8a6f7f, 1.6));
  body.addChild(g);
  const light = new Container();
  const halo = new Graphics();
  glow(halo, 0, -82, 120, 96, 0xffd9c4, 0.75, 10);
  const lit = new Graphics();
  capPath(lit);
  lit.fill({ color: lighten(cap, 0.45), alpha: 0.85 });
  for (const [x, y, r] of [
    [-24, -84, 7],
    [8, -100, 8],
    [28, -76, 6],
    [-4, -72, 5],
  ] as const) {
    lit.circle(x, y, r).fill(0xfffbe8);
  }
  light.addChild(halo, lit);
  return {
    body,
    glow: light,
    box: { w: 100, h: 124 },
    update(t, env) {
      light.alpha = env.lights * (env.reduced ? 1 : 0.9 + 0.1 * Math.sin(t * 1.4));
    },
  };
};

export const cloudRug: ItemDrawer = ({ palette: [fill, edge] }) => {
  const body = new Container();
  const g = new Graphics();
  const o = outlineOf(edge);
  const cy = -34;
  // Tapis vu en perspective : couronne de bosses aplaties autour d'une ellipse centrale.
  const ring = Array.from({ length: 10 }, (_, i) => {
    const a = (i / 10) * Math.PI * 2;
    return { x: Math.cos(a) * 110, y: cy + Math.sin(a) * 21 };
  });
  const cloud = (grow: number, dy: number): Graphics => {
    g.ellipse(0, cy + dy, 112 + grow, 27 + grow * 0.5);
    for (const p of ring) g.ellipse(p.x, p.y + dy, 30 + grow, 15 + grow * 0.5);
    return g;
  };
  cloud(2, 7).fill({ color: o, alpha: 0.35 });
  cloud(2.4, 0).fill({ color: o, alpha: 0.9 });
  cloud(0, 0).fill(edge);
  g.ellipse(0, cy - 2, 104, 22);
  for (const p of ring) g.ellipse(p.x * 0.92, p.y - 2, 22, 10);
  g.fill(fill);
  for (const [x, y] of [
    [-62, -2],
    [-20, 6],
    [26, -4],
    [70, 4],
  ] as const) {
    heart(g, x, cy + y, 11).fill({ color: edge, alpha: 0.85 });
  }
  g.ellipse(-50, cy - 12, 26, 5).fill({ color: 0xffffff, alpha: 0.7 });
  body.addChild(g);
  return { body, box: { w: 290, h: 76 } };
};

export const goldfishBowl: ItemDrawer = ({ palette: [water, fishColor] }) => {
  const body = new Container();
  const g = new Graphics();
  sideTable(g, -54, 96);
  const cy = -102;
  const r = 40;
  g.circle(0, cy, r).fill({ color: 0xffffff, alpha: 0.35 });
  const wl = -16;
  const half = Math.sqrt(r * r - wl * wl);
  const a = Math.atan2(wl, half);
  g.moveTo(-half, cy + wl)
    .lineTo(half, cy + wl)
    .arc(0, cy, r, a, Math.PI - a, false)
    .closePath()
    .fill({ color: water, alpha: 0.85 });
  for (const [x, c] of [
    [-14, 0xf8c9d8],
    [-4, 0xd8ccf0],
    [8, 0xfffbf6],
    [18, 0xa9d69c],
  ] as const) {
    g.ellipse(x, cy + r - 8, 6, 4).fill(c);
  }
  g.moveTo(-20, cy + r - 8)
    .quadraticCurveTo(-28, cy + 14, -20, cy + 4)
    .quadraticCurveTo(-14, cy - 4, -22, cy - 10)
    .stroke(line(0x8fcf86, 4, 1));
  body.addChild(g);
  const fish = new Container();
  const fg = new Graphics();
  fg.moveTo(10, 0).lineTo(22, -9).lineTo(20, 0).lineTo(22, 9).closePath();
  paint(fg, lighten(fishColor, 0.2), { width: 1.8 });
  fg.ellipse(0, 0, 14, 10);
  paint(fg, fishColor, { width: 2 });
  fg.circle(-6, -2, 3).fill(0xffffff);
  fg.circle(-6.5, -2, 1.6).fill(0x4a3a5a);
  fg.ellipse(-2, 4, 2.6, 1.6).fill({ color: 0xffd2c2, alpha: 0.9 });
  fish.addChild(fg);
  body.addChild(fish);
  const bubbles = [0, 1, 2].map(() => {
    const b = new Graphics().circle(0, 0, 3).stroke(line(0xffffff, 1.6, 0.9));
    body.addChild(b);
    return b;
  });
  const glass = new Graphics();
  glass.circle(0, cy, r).stroke(line(0x9fcfe6, 3, 0.95));
  glass
    .ellipse(0, cy - r + 2, 22, 5)
    .fill({ color: 0xffffff, alpha: 0.6 })
    .stroke(line(0x9fcfe6, 2.4, 0.95));
  glass
    .moveTo(-28, cy - 18)
    .quadraticCurveTo(-30, cy - 30, -18, cy - 34)
    .stroke(line(0xffffff, 4, 0.75));
  body.addChild(glass);
  return {
    body,
    box: { w: 100, h: 150 },
    update(t, env) {
      const k = env.reduced ? 0 : Math.sin(t * 0.7);
      fish.position.set(k * 16, cy + 12 + (env.reduced ? 0 : Math.sin(t * 2.1) * 3));
      fish.scale.x = env.reduced ? 1 : Math.cos(t * 0.7) >= 0 ? -1 : 1;
      bubbles.forEach((b, i) => {
        const u = env.reduced ? 0.3 + i * 0.2 : (((t * 0.5 + i / 3) % 1) + 1) % 1;
        b.position.set(-8 + i * 7 + k * 10, cy + 16 - u * 26);
        b.alpha = env.reduced ? 0.8 : 1 - u;
      });
    },
  };
};

/** Paquet cadeau : dessin de repli pour un objet inconnu du catalogue. */
export const giftBox: ItemDrawer = ({ mount }) => {
  const body = new Container();
  const g = new Graphics();
  const y0 = mount === 'wall' ? 36 : 0;
  if (mount === 'floor') groundShadow(g, 84);
  const pink = 0xf4b6c2;
  const ribbon = 0xfffbf6;
  g.roundRect(-36, y0 - 62, 72, 60, 8);
  paint(g, pink, { width: 2.6 });
  g.roundRect(-6, y0 - 62, 12, 60, 2).fill(ribbon);
  g.roundRect(-42, y0 - 76, 84, 18, 7);
  paint(g, lighten(pink, 0.2), { width: 2.6 });
  g.roundRect(-6, y0 - 76, 12, 18, 2).fill(ribbon);
  for (const s of [-1, 1]) {
    g.moveTo(0, y0 - 78)
      .bezierCurveTo(s * 6, y0 - 104, s * 30, y0 - 100, s * 22, y0 - 82)
      .quadraticCurveTo(s * 12, y0 - 76, 0, y0 - 78)
      .closePath();
    paint(g, ribbon, { outline: 0xd9cfe0, width: 2.2 });
  }
  g.circle(0, y0 - 79, 5);
  paint(g, ribbon, { outline: 0xd9cfe0, width: 2 });
  heart(g, 24, y0 - 30, 14).fill(0xfffbf6);
  body.addChild(g);
  return { body, box: { w: 90, h: 110 } };
};
