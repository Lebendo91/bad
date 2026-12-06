import { Container, Graphics } from 'pixi.js';
import { lighten, outlineOf, shade } from '../util/color';
import { heart, line, musicNote, paint, softStar } from '../util/shapes';
import { groundShadow } from './furniture';
import type { ItemDrawer } from './types';

export const radio: ItemDrawer = ({ palette: [shell, accent] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 100);
  g.moveTo(26, -84)
    .lineTo(44, -124)
    .stroke(line(outlineOf(shell), 3, 1));
  g.circle(44, -126, 5);
  paint(g, accent, { width: 2 });
  g.moveTo(-30, -82)
    .quadraticCurveTo(0, -112, 30, -82)
    .stroke(line(outlineOf(shell), 9, 1));
  g.moveTo(-30, -82)
    .quadraticCurveTo(0, -112, 30, -82)
    .stroke(line(shell, 5, 1));
  for (const x of [-36, 26]) g.roundRect(x, -14, 10, 14, 4);
  paint(g, shade(shell, 0.2), { width: 2 });
  g.roundRect(-48, -86, 96, 74, 20);
  paint(g, shell, { width: 2.8 });
  g.circle(-16, -48, 22);
  paint(g, accent, { width: 2.4 });
  for (let i = 0; i < 3; i++) g.circle(-16, -48, 6 + i * 5).stroke(line(shade(accent, 0.15), 1.6, 0.6));
  g.roundRect(12, -72, 28, 18, 6);
  paint(g, 0xfffbf6, { outline: outlineOf(shell), width: 2 });
  g.moveTo(22, -70)
    .lineTo(26, -57)
    .stroke(line(0xef6f92, 2, 1));
  for (const x of [18, 34]) {
    g.circle(x, -38, 7);
    paint(g, 0xfffbf6, { outline: outlineOf(shell), width: 2 });
  }
  heart(g, 26, -22, 10).fill(0xf8c9d8);
  g.moveTo(-40, -76)
    .quadraticCurveTo(-36, -82, -28, -82)
    .stroke(line(0xffffff, 3, 0.6));
  body.addChild(g);
  const note = new Graphics();
  musicNote(note, 0, 0, 22, 0xef8fb0);
  body.addChild(note);
  return {
    body,
    box: { w: 100, h: 130 },
    update(t, env) {
      const k = env.reduced ? 0.5 : (t % 3) / 3;
      note.position.set(-30 - k * 14, -96 - k * 34);
      note.alpha = env.reduced ? 0.8 : k < 0.2 ? k / 0.2 : 1 - (k - 0.2) / 0.8;
    },
  };
};

export const ball: ItemDrawer = ({ palette: [main, dots] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 70, 0.12);
  g.circle(0, -32, 32);
  paint(g, main, { width: 3 });
  for (const [x, y, r] of [
    [-12, -42, 7],
    [12, -24, 8],
    [-6, -14, 5],
    [16, -48, 5],
    [-22, -26, 4.5],
  ] as const) {
    g.circle(x, y, r).fill(dots);
  }
  g.moveTo(-22, -40)
    .quadraticCurveTo(-18, -54, -6, -58)
    .stroke(line(0xffffff, 4, 0.7));
  body.addChild(g);
  return { body, box: { w: 76, h: 70 } };
};

export const watercolorSet: ItemDrawer = ({ palette: [box, water] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 104);
  g.moveTo(-46, -36).lineTo(40, -36).lineTo(44, -86).lineTo(-42, -86).closePath();
  paint(g, box, { outline: 0xcfc3dc, width: 2.4 });
  g.moveTo(-36, -44)
    .lineTo(32, -44)
    .lineTo(35, -78)
    .lineTo(-33, -78)
    .closePath()
    .fill({ color: lighten(water, 0.6), alpha: 0.7 });
  g.moveTo(-50, -2).lineTo(48, -2).lineTo(40, -36).lineTo(-46, -36).closePath();
  paint(g, box, { outline: 0xcfc3dc, width: 2.4 });
  const pans = [0xf8c9d8, 0xffe08a, 0xa9d69c, 0x81d4fa, 0xb9a5e3, 0xf9c6a8];
  pans.forEach((c, i) => {
    const col = i % 3;
    const row = Math.floor(i / 3);
    g.ellipse(-26 + col * 24 + row * 3, -10 - row * 14, 9, 4.6)
      .fill(c)
      .stroke(line(outlineOf(c), 1.4, 0.8));
  });
  // Pinceau et gobelet d'eau.
  g.moveTo(-40, -12)
    .lineTo(14, -66)
    .stroke(line(0xb9a5e3, 4, 1));
  g.moveTo(14, -66)
    .lineTo(20, -72)
    .stroke(line(water, 6, 1));
  g.roundRect(36, -42, 22, 40, 6);
  paint(g, 0xffffff, { outline: 0xcfc3dc, width: 2.2, alpha: 0.85 });
  g.roundRect(38, -28, 18, 24, 5).fill({ color: water, alpha: 0.6 });
  body.addChild(g);
  return { body, box: { w: 110, h: 96 } };
};

export const ukulele: ItemDrawer = ({ palette: [wood, dark] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 80);
  g.moveTo(-26, 0)
    .lineTo(-8, -40)
    .stroke(line(shade(wood, 0.3), 5, 1));
  g.moveTo(26, 0)
    .lineTo(8, -40)
    .stroke(line(shade(wood, 0.3), 5, 1));
  const u = new Graphics();
  u.roundRect(-5, -118, 10, 62, 3);
  paint(u, dark, { width: 2 });
  u.roundRect(-8, -132, 16, 18, 5);
  paint(u, dark, { width: 2 });
  for (const s of [-1, 1]) {
    u.circle(s * 11, -126, 2.6).fill(0xfffbf6);
  }
  u.circle(0, -30, 28);
  u.circle(0, -62, 21);
  u.fill(wood);
  u.circle(0, -30, 28).stroke(line(outlineOf(wood), 2.8));
  u.circle(0, -62, 21).stroke(line(outlineOf(wood), 2.8));
  u.circle(0, -30, 26.6).fill(wood);
  u.circle(0, -62, 19.6).fill(wood);
  u.circle(0, -46, 9).fill(dark);
  u.roundRect(-11, -22, 22, 6, 2).fill(dark);
  for (const x of [-3, -1, 1, 3]) u.moveTo(x, -126).lineTo(x * 1.6, -18);
  u.stroke(line(0xfffbf6, 1, 0.9));
  heart(u, 14, -18, 9).fill(0xf8c9d8);
  u.rotation = 0.12;
  body.addChild(g, u);
  return { body, box: { w: 90, h: 136 } };
};

export const musicBox: ItemDrawer = ({ palette: [box, gold] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 100);
  g.moveTo(-40, -52).lineTo(40, -52).lineTo(48, -98).lineTo(-32, -98).closePath();
  paint(g, lighten(box, 0.25), { outline: outlineOf(box), width: 2.4 });
  g.moveTo(-36, -58).lineTo(36, -58).lineTo(42, -92).lineTo(-29, -92).closePath().fill({ color: 0xfce4ec, alpha: 0.9 });
  g.roundRect(-44, -54, 88, 52, 10);
  paint(g, box, { width: 2.8 });
  g.moveTo(-44, -40)
    .lineTo(44, -40)
    .stroke(line(gold, 4, 1));
  g.moveTo(-44, -14)
    .lineTo(44, -14)
    .stroke(line(gold, 4, 1));
  heart(g, 0, -28, 16).fill(gold);
  g.circle(46, -28, 5);
  paint(g, gold, { width: 1.8 });
  g.ellipse(0, -56, 16, 4).fill(gold);
  body.addChild(g);
  // Petite danseuse qui tourne sur elle-même.
  const dancer = new Graphics();
  dancer
    .moveTo(0, 0)
    .lineTo(0, -14)
    .stroke(line(0xf3d8c8, 3, 1));
  dancer.moveTo(-14, -16).quadraticCurveTo(0, -8, 14, -16).lineTo(6, -26).lineTo(-6, -26).closePath();
  paint(dancer, 0xf8c9d8, { width: 1.6 });
  dancer.roundRect(-4, -36, 8, 12, 3).fill(0xf4b6c2);
  dancer.circle(0, -42, 6);
  paint(dancer, 0xfde3d3, { outline: 0xd9a7a0, width: 1.6 });
  dancer.circle(0, -47, 4).fill(0x8a6f9e);
  dancer
    .moveTo(-4, -34)
    .lineTo(-12, -44)
    .moveTo(4, -34)
    .lineTo(12, -44)
    .stroke(line(0xf3d8c8, 2.4, 1));
  dancer.position.set(0, -58);
  body.addChild(dancer);
  return {
    body,
    box: { w: 104, h: 112 },
    update(t, env) {
      dancer.scale.x = env.reduced ? 1 : Math.cos(t * 2.2);
    },
  };
};

export const plushBunny: ItemDrawer = ({ palette: [fur, pink] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 80);
  const o = 0xd8cfe2;
  for (const s of [-1, 1]) {
    g.ellipse(s * 12, -104, 9, 26)
      .fill(fur)
      .stroke(line(o, 2.4));
    g.ellipse(s * 12, -101, 4.5, 17).fill(pink);
  }
  g.ellipse(0, -30, 32, 28).fill(fur).stroke(line(o, 2.6));
  for (const s of [-1, 1])
    g.ellipse(s * 20, -6, 12, 8)
      .fill(fur)
      .stroke(line(o, 2.4));
  g.circle(0, -70, 27).fill(fur).stroke(line(o, 2.6));
  g.circle(-9, -72, 3).fill(0x4a3a5a);
  g.circle(9, -72, 3).fill(0x4a3a5a);
  g.circle(-8, -73, 1).fill(0xffffff);
  g.circle(10, -73, 1).fill(0xffffff);
  g.moveTo(-3, -63).quadraticCurveTo(0, -59, 3, -63).stroke(line(0x8a4a62, 1.8));
  g.ellipse(-16, -64, 5, 3).fill({ color: pink, alpha: 0.95 });
  g.ellipse(16, -64, 5, 3).fill({ color: pink, alpha: 0.95 });
  heart(g, 0, -30, 18).fill(pink);
  body.addChild(g);
  return { body, box: { w: 84, h: 132 } };
};

export const puzzle: ItemDrawer = ({ palette: [sky, hill] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 104);
  g.roundRect(-40, -96, 72, 88, 6);
  paint(g, 0xfffbf6, { outline: outlineOf(sky), width: 2.4 });
  g.roundRect(-34, -90, 60, 60, 4).fill(sky);
  g.circle(10, -74, 8).fill(0xffe08a);
  g.moveTo(-34, -30).lineTo(-12, -62).lineTo(4, -44).lineTo(14, -56).lineTo(26, -30).closePath().fill(hill);
  g.moveTo(-12, -62).lineTo(-7, -55).lineTo(-17, -55).closePath().fill(0xffffff);
  g.roundRect(-30, -24, 52, 8, 3).fill(0xf8c9d8);
  const pieces: Graphics[] = [];
  for (const [x, y, r, c] of [
    [38, -12, 0.4, sky],
    [22, -4, -0.3, hill],
    [-44, -6, 0.2, 0xf8c9d8],
  ] as const) {
    const p = new Graphics();
    p.roundRect(-8, -8, 16, 16, 3).circle(8, 0, 4).circle(0, -8, 4).fill(c);
    p.roundRect(-8, -8, 16, 16, 3).stroke(line(outlineOf(c), 1.8));
    p.position.set(x, y);
    p.rotation = r;
    pieces.push(p);
  }
  body.addChild(g, ...pieces);
  return { body, box: { w: 104, h: 104 } };
};

/** Cerf-volant poisson sur son mât : il ondule doucement dans le vent. */
export const kite: ItemDrawer = ({ palette: [fish, fin] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 60);
  g.ellipse(0, -4, 16, 6);
  paint(g, 0xe8cba8, { width: 2 });
  g.moveTo(0, -4)
    .lineTo(0, -150)
    .stroke(line(0xb08f73, 6, 1));
  g.moveTo(0, -4)
    .lineTo(0, -150)
    .stroke(line(0xe8cba8, 3, 1));
  softStar(g, 0, -156, 9);
  paint(g, 0xffe08a, { width: 1.8 });
  body.addChild(g);
  const streamer = new Graphics();
  streamer
    .moveTo(0, -14)
    .bezierCurveTo(30, -24, 66, -18, 84, -4)
    .lineTo(98, -16)
    .lineTo(94, 2)
    .lineTo(98, 18)
    .lineTo(84, 6)
    .bezierCurveTo(66, 18, 30, 22, 0, 14)
    .closePath();
  paint(streamer, fish, { width: 2.4 });
  streamer.moveTo(84, -4).lineTo(98, -16).lineTo(94, 2).lineTo(98, 18).lineTo(84, 6).closePath();
  paint(streamer, fin, { width: 2 });
  for (const x of [26, 44, 62]) streamer.moveTo(x - 6, -10).quadraticCurveTo(x + 2, 0, x - 6, 10);
  streamer.stroke(line(outlineOf(fish), 1.8, 0.7));
  streamer
    .circle(12, -2, 6)
    .fill(0xffffff)
    .stroke(line(outlineOf(fish), 1.6));
  streamer.circle(13, -2, 3).fill(0x4a3a5a);
  streamer.position.set(2, -132);
  body.addChild(streamer);
  return {
    body,
    box: { w: 110, h: 170 },
    update(t, env) {
      streamer.rotation = env.reduced ? 0.05 : 0.05 + Math.sin(t * 1.7) * 0.12;
      streamer.scale.y = env.reduced ? 1 : 1 + Math.sin(t * 3.4) * 0.06;
    },
  };
};

export const telescope: ItemDrawer = ({ palette: [navy, ring] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 160);
  const legC = 0xd8ccf0;
  for (const [x2] of [[-56], [0], [56]] as const) {
    g.moveTo(0, -84)
      .lineTo(x2, 0)
      .stroke(line(outlineOf(legC), 8, 1));
    g.moveTo(0, -84)
      .lineTo(x2, 0)
      .stroke(line(legC, 4.5, 1));
  }
  g.circle(0, -86, 10);
  paint(g, legC, { width: 2.2 });
  const tube = new Graphics();
  tube.roundRect(-70, -16, 150, 32, 14);
  paint(tube, navy, { width: 2.8 });
  tube.roundRect(66, -22, 26, 44, 9);
  paint(tube, navy, { width: 2.6 });
  tube.roundRect(-84, -11, 18, 22, 6);
  paint(tube, ring, { width: 2.2 });
  for (const x of [-30, 40]) tube.roundRect(x, -17, 10, 34, 3).fill(ring);
  softStar(tube, 6, 0, 9).fill(0xffe9a8);
  tube
    .moveTo(-60, -9)
    .lineTo(50, -9)
    .stroke(line(0xffffff, 3, 0.3));
  tube.position.set(4, -100);
  tube.rotation = -0.5;
  body.addChild(g, tube);
  return { body, box: { w: 190, h: 176 } };
};
