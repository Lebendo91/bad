import { Container, Graphics } from 'pixi.js';
import { lighten, outlineOf, shade } from '../util/color';
import { flower, heart, line, paint } from '../util/shapes';
import { groundShadow } from './furniture';
import type { ItemDrawer } from './types';

const LEAF = 0xa9d69c;

function leaf(g: Graphics, x: number, y: number, len: number, angle: number, color = LEAF): void {
  const c = Math.cos(angle);
  const s = Math.sin(angle);
  const tip = { x: x + c * len, y: y + s * len };
  const n = { x: -s * len * 0.32, y: c * len * 0.32 };
  const m = { x: x + c * len * 0.5, y: y + s * len * 0.5 };
  g.moveTo(x, y)
    .quadraticCurveTo(m.x + n.x, m.y + n.y, tip.x, tip.y)
    .quadraticCurveTo(m.x - n.x, m.y - n.y, x, y)
    .closePath();
  paint(g, color, { width: 2 });
  g.moveTo(x, y)
    .lineTo(x + c * len * 0.8, y + s * len * 0.8)
    .stroke(line(shade(color, 0.25), 1.4, 0.6));
}

export const wateringCan: ItemDrawer = ({ palette: [can, deco] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 100);
  g.moveTo(-26, -66)
    .quadraticCurveTo(-4, -104, 18, -66)
    .stroke(line(outlineOf(can), 10, 1));
  g.moveTo(-26, -66)
    .quadraticCurveTo(-4, -104, 18, -66)
    .stroke(line(can, 5.5, 1));
  g.moveTo(14, -36).lineTo(50, -70).lineTo(56, -62).lineTo(18, -18).closePath();
  paint(g, can, { width: 2.4 });
  g.ellipse(56, -70, 8, 11);
  paint(g, lighten(can, 0.3), { width: 2.2 });
  g.roundRect(-40, -70, 64, 66, 18);
  paint(g, can, { width: 2.8 });
  flower(g, -8, -38, 14, deco, 0xffe08a);
  g.moveTo(-30, -56)
    .quadraticCurveTo(-30, -64, -22, -64)
    .stroke(line(0xffffff, 3, 0.6));
  body.addChild(g);
  return { body, box: { w: 100, h: 100 } };
};

/** Tige + fleur dans un conteneur qui ondule autour de sa base. */
function swayingStem(x: number, h: number, draw: (g: Graphics, top: number) => void): Container {
  const c = new Container();
  const g = new Graphics();
  g.moveTo(0, 0)
    .quadraticCurveTo(4, -h / 2, 0, -h)
    .stroke(line(0x86b97c, 3.4, 1));
  leaf(g, 0, -h * 0.35, 18, -2.4);
  leaf(g, 0, -h * 0.55, 16, -0.7);
  draw(g, -h);
  c.addChild(g);
  c.position.set(x, 0);
  return c;
}

export const flowerBed: ItemDrawer = ({ palette: [pink, yellow] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 200);
  body.addChild(g);
  const stems: Container[] = [];
  const specs = [
    { x: -72, h: 58, kind: 'tulip', c: pink },
    { x: -44, h: 76, kind: 'daisy', c: 0xffffff },
    { x: -14, h: 64, kind: 'tulip', c: 0xd8ccf0 },
    { x: 14, h: 84, kind: 'tulip', c: pink },
    { x: 42, h: 62, kind: 'daisy', c: yellow },
    { x: 70, h: 74, kind: 'tulip', c: 0xf9c6a8 },
  ] as const;
  for (const s of specs) {
    const stem = swayingStem(s.x, s.h, (sg, top) => {
      if (s.kind === 'tulip') {
        sg.moveTo(-12, top + 2)
          .quadraticCurveTo(-14, top - 18, -7, top - 22)
          .lineTo(-3, top - 12)
          .lineTo(0, top - 24)
          .lineTo(3, top - 12)
          .lineTo(7, top - 22)
          .quadraticCurveTo(14, top - 18, 12, top + 2)
          .quadraticCurveTo(0, top + 10, -12, top + 2)
          .closePath();
        paint(sg, s.c, { width: 2.2 });
      } else {
        flower(sg, 0, top - 6, 15, s.c, 0xffd77a);
      }
    });
    stem.y = -22;
    stems.push(stem);
    body.addChild(stem);
  }
  const soil = new Graphics();
  soil.ellipse(0, -16, 98, 22);
  paint(soil, 0xc9a98c, { width: 2.6 });
  soil.ellipse(0, -22, 86, 12).fill(0xb38f72);
  for (let i = 0; i < 9; i++) {
    const x = -88 + i * 22;
    soil.ellipse(x, -6 - Math.sin((i / 8) * Math.PI) * 4, 12, 8);
  }
  paint(soil, 0xfbf3e4, { outline: 0xd9c7ae, width: 2 });
  body.addChild(soil);
  return {
    body,
    box: { w: 200, h: 120 },
    update(t, env) {
      stems.forEach((s, i) => {
        s.rotation = env.reduced ? 0 : Math.sin(t * 1.3 + i * 0.9) * 0.06;
      });
    },
  };
};

export const housePlant: ItemDrawer = ({ palette: [green, pot] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 80);
  const crown = new Container();
  const leaves = new Graphics();
  for (const [x, y, r, a] of [
    [-30, -58, 22, -0.4],
    [28, -62, 22, 0.4],
    [-8, -82, 24, -0.1],
    [16, -90, 20, 0.2],
    [-24, -94, 18, -0.3],
  ] as const) {
    leaves
      .moveTo(0, 0)
      .quadraticCurveTo(x * 0.4, y * 0.6, x, y)
      .stroke(line(0x86b97c, 3, 1));
    leaves.ellipse(x, y, r, r * 0.72);
    paint(leaves, green, { width: 2.2 });
    leaves.moveTo(x - r * 0.6 * Math.cos(a), y - r * 0.6 * Math.sin(a)).lineTo(x + r * 0.6 * Math.cos(a), y + r * 0.6 * Math.sin(a));
    leaves.stroke(line(shade(green, 0.22), 1.6, 0.6));
    leaves.ellipse(x - r * 0.3, y - r * 0.25, r * 0.25, r * 0.12).fill({ color: 0xffffff, alpha: 0.35 });
  }
  crown.addChild(leaves);
  crown.position.set(0, -44);
  body.addChild(crown);
  g.moveTo(-32, -50).lineTo(32, -50).lineTo(24, -2).quadraticCurveTo(0, 4, -24, -2).closePath();
  paint(g, pot, { outline: outlineOf(shade(pot, 0.1)), width: 2.6 });
  g.roundRect(-36, -56, 72, 12, 5);
  paint(g, lighten(pot, 0.3), { outline: outlineOf(shade(pot, 0.1)), width: 2.4 });
  // Monsieur Feuille : petit visage sur le pot.
  g.circle(-9, -28, 2.6).fill(0x4a3a5a);
  g.circle(9, -28, 2.6).fill(0x4a3a5a);
  g.moveTo(-4, -22).quadraticCurveTo(0, -18, 4, -22).stroke(line(0x8a4a62, 1.8));
  g.ellipse(-15, -22, 4.5, 2.6).fill({ color: 0xf4a0b6, alpha: 0.75 });
  g.ellipse(15, -22, 4.5, 2.6).fill({ color: 0xf4a0b6, alpha: 0.75 });
  body.addChild(g);
  return {
    body,
    box: { w: 90, h: 140 },
    update(t, env) {
      crown.rotation = env.reduced ? 0 : Math.sin(t * 0.9) * 0.04;
    },
  };
};

export const sunflowerPot: ItemDrawer = ({ palette: [petal, pot] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 130);
  const heads: Container[] = [];
  const specs = [
    { x: -34, h: 92, r: 22, face: false },
    { x: 4, h: 128, r: 28, face: true },
    { x: 40, h: 100, r: 20, face: false },
  ];
  for (const s of specs) {
    const stem = new Container();
    const sg = new Graphics();
    sg.moveTo(0, 0)
      .quadraticCurveTo(6, -s.h / 2, 0, -s.h)
      .stroke(line(0x86b97c, 4, 1));
    leaf(sg, 0, -s.h * 0.4, 24, -2.5);
    leaf(sg, 0, -s.h * 0.6, 22, -0.6);
    for (let i = 0; i < 12; i++) {
      const a = (i / 12) * Math.PI * 2;
      sg.ellipse(Math.cos(a) * s.r * 0.9, -s.h + Math.sin(a) * s.r * 0.9, s.r * 0.42, s.r * 0.22);
    }
    sg.fill(petal);
    sg.circle(0, -s.h, s.r * 0.62);
    paint(sg, 0xa1785e, { width: 2 });
    if (s.face) {
      sg.circle(-6, -s.h - 2, 2.4).fill(0x4a3a5a);
      sg.circle(6, -s.h - 2, 2.4).fill(0x4a3a5a);
      sg.moveTo(-4, -s.h + 5)
        .quadraticCurveTo(0, -s.h + 9, 4, -s.h + 5)
        .stroke(line(0x4a3a5a, 1.8));
      sg.ellipse(-11, -s.h + 4, 3.6, 2.2).fill({ color: 0xf4a0b6, alpha: 0.85 });
      sg.ellipse(11, -s.h + 4, 3.6, 2.2).fill({ color: 0xf4a0b6, alpha: 0.85 });
    }
    stem.addChild(sg);
    stem.position.set(s.x, -56);
    heads.push(stem);
    body.addChild(stem);
  }
  g.moveTo(-44, -62).lineTo(44, -62).lineTo(34, -4).quadraticCurveTo(0, 2, -34, -4).closePath();
  paint(g, pot, { width: 2.6 });
  g.roundRect(-50, -68, 100, 14, 6);
  paint(g, lighten(pot, 0.2), { width: 2.4 });
  heart(g, 0, -32, 20).fill(lighten(pot, 0.45));
  body.addChild(g);
  return {
    body,
    box: { w: 140, h: 200 },
    update(t, env) {
      heads.forEach((h, i) => {
        h.rotation = env.reduced ? 0 : Math.sin(t * 1.1 + i) * 0.04;
      });
    },
  };
};
