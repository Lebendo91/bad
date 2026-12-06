import { Container, Graphics } from 'pixi.js';
import { lighten, outlineOf, shade } from '../util/color';
import { heart, line, paint, softStar } from '../util/shapes';
import { groundShadow } from './furniture';
import type { ItemDrawer } from './types';

/** Livre debout légèrement penché, couverture vue de face. */
function standingBook(g: Graphics, cover: number, w: number, h: number, x = 0, tilt = -0.1): { cx: number; cy: number } {
  const pts = [
    { x: -w / 2, y: 0 },
    { x: w / 2, y: 0 },
    { x: w / 2, y: -h },
    { x: -w / 2, y: -h },
  ].map((p) => ({ x: x + p.x * Math.cos(tilt) - p.y * Math.sin(tilt), y: p.x * Math.sin(tilt) + p.y * Math.cos(tilt) - 14 }));
  const [a, b, c, d] = pts as [(typeof pts)[0], (typeof pts)[0], (typeof pts)[0], (typeof pts)[0]];
  g.moveTo(b.x, b.y)
    .lineTo(b.x + 7, b.y - 4)
    .lineTo(c.x + 7, c.y - 4)
    .lineTo(c.x, c.y)
    .closePath();
  paint(g, 0xfffbf6, { outline: 0xd9cfe0, width: 2 });
  g.roundShape([a, b, c, d], 6);
  paint(g, cover, { width: 2.6 });
  g.moveTo(a.x + 9 * Math.cos(tilt), a.y + 9 * Math.sin(tilt))
    .lineTo(d.x + 9 * Math.cos(tilt), d.y + 9 * Math.sin(tilt))
    .stroke(line(shade(cover, 0.18), 3, 0.7));
  return { cx: (a.x + c.x) / 2 + 4, cy: (a.y + c.y) / 2 };
}

function lyingBook(g: Graphics, cover: number, w: number, y: number, h = 14): void {
  g.roundRect(-w / 2, y - h, w, h, 4);
  paint(g, cover, { width: 2.4 });
  g.roundRect(-w / 2 + 6, y - h + 3, w - 14, h - 6, 2).fill(0xfffbf6);
}

export const pictureBook: ItemDrawer = ({ palette: [cover, accent] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 96);
  lyingBook(g, accent, 90, 0);
  const { cx, cy } = standingBook(g, cover, 64, 84, 2);
  // Petit dragon gentil sur la couverture.
  g.circle(cx, cy + 4, 14);
  paint(g, 0xbfe3b4, { width: 2 });
  for (const s of [-1, 1]) {
    g.moveTo(cx + s * 6, cy - 7)
      .lineTo(cx + s * 10, cy - 17)
      .lineTo(cx + s * 12, cy - 6)
      .closePath();
  }
  paint(g, 0xffe9a8, { width: 1.6 });
  g.circle(cx - 5, cy + 2, 2).fill(0x4a3a5a);
  g.circle(cx + 5, cy + 2, 2).fill(0x4a3a5a);
  g.ellipse(cx - 9, cy + 8, 3, 1.8).fill({ color: 0xf4a0b6, alpha: 0.8 });
  g.ellipse(cx + 9, cy + 8, 3, 1.8).fill({ color: 0xf4a0b6, alpha: 0.8 });
  softStar(g, cx + 16, cy - 26, 6).fill(0xffe9a8);
  heart(g, cx - 16, cy - 24, 9).fill(accent);
  body.addChild(g);
  return { body, box: { w: 96, h: 108 } };
};

export const mangaVolume: ItemDrawer = ({ palette: [paper, accent] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 96);
  const spines = [
    { y: 0, w: 84, c: accent },
    { y: -18, w: 78, c: 0xc9e4f6 },
    { y: -36, w: 82, c: accent },
  ];
  for (const s of spines) {
    g.roundRect(-s.w / 2, s.y - 18, s.w, 18, 4);
    paint(g, paper, { outline: outlineOf(s.c), width: 2.2 });
    g.roundRect(-s.w / 2, s.y - 18, 16, 18, 3).fill(s.c);
    g.circle(s.w / 2 - 14, s.y - 9, 4.5).fill(s.c);
    g.moveTo(-s.w / 2 + 24, s.y - 9)
      .lineTo(s.w / 2 - 26, s.y - 9)
      .stroke(line(shade(s.c, 0.1), 2.4, 0.6));
  }
  // Tome debout : un chat samouraï sur la couverture.
  g.roundRect(-30, -126, 56, 70, 5);
  paint(g, paper, { outline: outlineOf(accent), width: 2.4 });
  g.roundRect(-30, -126, 56, 14, 4).fill(accent);
  g.circle(-2, -80, 13).fill(0xd8d4dc);
  for (const s of [-1, 1])
    g.moveTo(-2 + s * 5, -90)
      .lineTo(-2 + s * 11, -100)
      .lineTo(-2 + s * 13, -86)
      .closePath();
  g.fill(0xd8d4dc);
  g.circle(-7, -81, 1.8).fill(0x4a3a5a);
  g.circle(3, -81, 1.8).fill(0x4a3a5a);
  g.moveTo(-14, -92)
    .lineTo(10, -92)
    .stroke(line(accent, 3, 1));
  body.addChild(g);
  return { body, box: { w: 96, h: 130 } };
};

export const starAtlas: ItemDrawer = ({ palette: [navy, gold] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 100);
  lyingBook(g, lighten(navy, 0.5), 92, 0, 12);
  const { cx, cy } = standingBook(g, navy, 70, 90, 0, -0.08);
  const stars = [
    { x: -18, y: -18 },
    { x: 4, y: -26 },
    { x: 16, y: -6 },
    { x: -2, y: 10 },
    { x: 18, y: 22 },
  ].map((s) => ({ x: cx + s.x, y: cy + s.y }));
  g.moveTo(stars[0]?.x ?? 0, stars[0]?.y ?? 0);
  for (const s of stars.slice(1)) g.lineTo(s.x, s.y);
  g.stroke(line(gold, 1.6, 0.7));
  for (const [i, s] of stars.entries()) softStar(g, s.x, s.y, i === 1 ? 7 : 4.5).fill(gold);
  g.circle(cx - 16, cy + 22, 8).fill(gold);
  g.circle(cx - 12, cy + 19, 7.5).fill(navy);
  body.addChild(g);
  return { body, box: { w: 100, h: 116 } };
};

export const cookbook: ItemDrawer = ({ palette: [cover, band] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 96);
  const { cx, cy } = standingBook(g, cover, 66, 86, 0, 0.08);
  g.moveTo(cx - 30, cy - 26)
    .lineTo(cx + 34, cy - 21)
    .stroke(line(band, 9, 0.95));
  // Lapin pâtissier : oreilles, toque et petit gâteau.
  for (const s of [-1, 1]) g.ellipse(cx + s * 6, cy - 8, 4, 10).fill(0xffffff);
  g.circle(cx, cy + 6, 12)
    .fill(0xffffff)
    .stroke(line(0xe0cdb2, 1.6));
  g.circle(cx - 4, cy + 5, 1.6).fill(0x4a3a5a);
  g.circle(cx + 4, cy + 5, 1.6).fill(0x4a3a5a);
  g.ellipse(cx, cy + 30, 16, 5).fill(0xf8c9d8);
  heart(g, cx, cy + 25, 10).fill(0xe57373);
  g.moveTo(cx + 18, cy - 40)
    .lineTo(cx + 22, cy - 18)
    .lineTo(cx + 26, cy - 40)
    .stroke(line(0xe57373, 3, 1));
  body.addChild(g);
  return { body, box: { w: 96, h: 110 } };
};

export const sketchbook: ItemDrawer = ({ palette: [paper, accent] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 100);
  const wood = 0xe8cba8;
  g.moveTo(-34, 0)
    .lineTo(-8, -118)
    .stroke(line(outlineOf(wood), 9, 1));
  g.moveTo(34, 0)
    .lineTo(8, -118)
    .stroke(line(outlineOf(wood), 9, 1));
  g.moveTo(-34, 0)
    .lineTo(-8, -118)
    .stroke(line(wood, 5, 1));
  g.moveTo(34, 0)
    .lineTo(8, -118)
    .stroke(line(wood, 5, 1));
  g.roundRect(-42, -44, 84, 10, 4);
  paint(g, wood, { width: 2.2 });
  g.roundRect(-38, -112, 76, 66, 5);
  paint(g, 0xffffff, { outline: outlineOf(paper), width: 2.4 });
  g.roundRect(-38, -118, 76, 10, 3);
  paint(g, paper, { width: 2 });
  for (let x = -30; x <= 30; x += 10) g.circle(x, -112, 2.4).stroke(line(0x9b8fb0, 1.6, 1));
  heart(g, -12, -80, 22).stroke(line(accent, 2.6, 1));
  g.moveTo(4, -64)
    .quadraticCurveTo(14, -84, 28, -66)
    .stroke(line(0xa9d6e5, 2.4, 1));
  g.circle(18, -92, 6).stroke(line(0xffe08a, 2.4, 1));
  g.roundRect(14, -52, 26, 6, 3);
  paint(g, 0xffe08a, { width: 1.8 });
  body.addChild(g);
  return { body, box: { w: 100, h: 126 } };
};
