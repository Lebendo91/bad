import { Container, Graphics } from 'pixi.js';
import { lighten, outlineOf, shade } from '../util/color';
import { flower, heart, line, paint } from '../util/shapes';
import { groundShadow } from './furniture';
import type { ItemDrawer } from './types';

/** Guéridon crème : la nourriture n'est jamais posée par terre. */
export function sideTable(g: Graphics, top = -58, w = 104): void {
  groundShadow(g, w * 0.8);
  g.ellipse(0, -4, w * 0.3, 7);
  paint(g, 0xf3e2cf, { width: 2.4 });
  g.roundRect(-7, top + 4, 14, -top - 8, 6);
  paint(g, 0xf3e2cf, { width: 2.4 });
  g.ellipse(0, top + 4, w / 2, 9);
  paint(g, shade(0xfbf3e4, 0.08), { width: 2.4 });
  g.ellipse(0, top, w / 2, 9);
  paint(g, 0xfffbf6, { outline: 0xd9c7ae, width: 2.4 });
}

export const strawberryCake: ItemDrawer = ({ palette: [cream, berry] }) => {
  const body = new Container();
  const g = new Graphics();
  sideTable(g, -50);
  g.ellipse(0, -56, 44, 8);
  paint(g, 0xffffff, { outline: 0xd9cfe0, width: 2.2 });
  g.roundRect(-36, -96, 72, 42, 10);
  paint(g, cream, { outline: outlineOf(0xf4b6c2), width: 2.6 });
  g.moveTo(-36, -78)
    .lineTo(36, -78)
    .stroke(line(0xf4b6c2, 5, 0.9));
  g.moveTo(-36, -94)
    .quadraticCurveTo(-30, -82, -24, -94)
    .quadraticCurveTo(-18, -80, -10, -94)
    .quadraticCurveTo(-2, -84, 6, -94)
    .quadraticCurveTo(14, -80, 22, -94)
    .quadraticCurveTo(30, -84, 36, -94)
    .lineTo(36, -98)
    .lineTo(-36, -98)
    .closePath()
    .fill(0xffffff);
  g.ellipse(0, -98, 36, 8).fill(0xffffff).stroke(line(0xe6dcea, 2));
  for (const x of [-18, 0, 18]) {
    heart(g, x, -108, 16);
    paint(g, berry, { width: 1.8 });
    g.ellipse(x, -114, 5, 2.4).fill(0x8fcf86);
    g.circle(x - 3, -107, 1).fill(0xffe9a8);
    g.circle(x + 3, -104, 1).fill(0xffe9a8);
  }
  body.addChild(g);
  return { body, box: { w: 104, h: 120 } };
};

export const onigiri: ItemDrawer = ({ palette: [rice, nori] }) => {
  const body = new Container();
  const g = new Graphics();
  sideTable(g, -50);
  g.ellipse(0, -56, 46, 9);
  paint(g, 0xc9e4f6, { width: 2.2 });
  for (const [x, s, face] of [
    [-20, 0.8, false],
    [14, 1, true],
  ] as const) {
    g.roundShape(
      [
        { x, y: -58 - 50 * s },
        { x: x + 27 * s, y: -58 },
        { x: x - 27 * s, y: -58 },
      ],
      12 * s,
    );
    paint(g, rice, { outline: 0xc9bfd4, width: 2.4 });
    g.roundRect(x - 12 * s, -58 - 18 * s, 24 * s, 18 * s, 3).fill(nori);
    if (face) {
      g.circle(x - 7, -86, 2.4).fill(0x4a3a5a);
      g.circle(x + 7, -86, 2.4).fill(0x4a3a5a);
      g.moveTo(x - 3, -81)
        .quadraticCurveTo(x, -78, x + 3, -81)
        .stroke(line(0x8a4a62, 1.8));
      g.ellipse(x - 12, -81, 4, 2.4).fill({ color: 0xf4a0b6, alpha: 0.75 });
      g.ellipse(x + 12, -81, 4, 2.4).fill({ color: 0xf4a0b6, alpha: 0.75 });
    }
  }
  body.addChild(g);
  return { body, box: { w: 104, h: 112 } };
};

export const bubbleTea: ItemDrawer = ({ palette: [tea, pearls] }) => {
  const body = new Container();
  const g = new Graphics();
  sideTable(g, -46);
  g.moveTo(8, -128)
    .lineTo(18, -162)
    .stroke(line(0xd96f96, 9, 1));
  g.moveTo(8, -128)
    .lineTo(18, -162)
    .stroke(line(0xf4a6c0, 5, 1));
  g.moveTo(-24, -120).lineTo(24, -120).lineTo(19, -52).quadraticCurveTo(0, -46, -19, -52).closePath();
  paint(g, tea, { width: 2.6 });
  for (const [x, y] of [
    [-10, -60],
    [0, -57],
    [10, -60],
    [-14, -68],
    [-4, -68],
    [6, -68],
    [14, -70],
    [-8, -76],
    [3, -76],
  ] as const) {
    g.circle(x, y, 4.6).fill(pearls);
  }
  g.moveTo(-16, -112)
    .lineTo(-12, -84)
    .stroke(line(0xffffff, 4, 0.5));
  g.ellipse(0, -122, 27, 9);
  paint(g, 0xffffff, { outline: 0xd9cfe0, width: 2.4 });
  heart(g, 4, -98, 16).fill({ color: 0xf8c9d8, alpha: 0.95 });
  body.addChild(g);
  return { body, box: { w: 104, h: 160 } };
};

export const teaSet: ItemDrawer = ({ palette: [porcelain, motif] }) => {
  const body = new Container();
  const g = new Graphics();
  sideTable(g, -46, 112);
  const o = outlineOf(motif);
  g.moveTo(-6, -88)
    .quadraticCurveTo(-30, -92, -40, -112)
    .stroke(line(o, 8, 1));
  g.moveTo(-6, -88)
    .quadraticCurveTo(-30, -92, -40, -112)
    .stroke(line(porcelain, 4, 1));
  g.circle(22, -78, 11).stroke(line(o, 6, 1));
  g.circle(22, -78, 11).stroke(line(porcelain, 2.5, 1));
  g.ellipse(4, -78, 28, 26);
  paint(g, porcelain, { outline: o, width: 2.6 });
  g.ellipse(4, -102, 15, 6);
  paint(g, lighten(motif, 0.5), { outline: o, width: 2 });
  g.circle(4, -110, 5);
  paint(g, motif, { width: 1.8 });
  flower(g, -6, -76, 9, motif, 0xffe08a, false);
  flower(g, 14, -66, 6, lighten(motif, 0.3), 0xffe08a, false);
  g.ellipse(36, -52, 18, 4.5);
  paint(g, porcelain, { outline: o, width: 2 });
  g.moveTo(24, -64).quadraticCurveTo(26, -52, 36, -52).quadraticCurveTo(46, -52, 48, -64).closePath();
  paint(g, porcelain, { outline: o, width: 2 });
  g.circle(36, -58, 2.6).fill(motif);
  body.addChild(g);
  return { body, box: { w: 112, h: 120 } };
};
