import { ITEMS } from '@kokoro/shared';
import { Container, Graphics } from 'pixi.js';
import { hex, lighten, outlineOf, shade } from '../util/color';
import { drop, heart, line, paint, softStar } from '../util/shapes';
import type { PropKey } from './types';

export interface PropView {
  view: Container;
  update?: (t: number, phase: number, reduced: boolean) => void;
}

type Pal = [number, number];

const itemPal = (id: string, fallback: Pal): Pal => {
  const def = ITEMS[id];
  return def ? [hex(def.palette[0]), hex(def.palette[1])] : fallback;
};

/** Utilise la palette de l'objet de l'activité seulement s'il correspond à l'accessoire. */
const palFor = (itemId: string | null, palette: Pal | null, ids: string[], fallbackId: string, fallback: Pal): Pal =>
  itemId && palette && ids.includes(itemId) ? palette : itemPal(fallbackId, fallback);

function bowl(): PropView {
  const g = new Graphics();
  g.moveTo(-25, -14).quadraticCurveTo(-23, 10, 0, 10).quadraticCurveTo(23, 10, 25, -14).closePath();
  paint(g, 0xfffbf6, { width: 2.6 });
  g.ellipse(0, -14, 25, 6.5)
    .fill(0xfde7dc)
    .stroke(line(outlineOf(0xfde7dc), 2.4));
  g.ellipse(0, -15, 19, 4).fill(0xffffff);
  for (const x of [-14, 0, 14]) heart(g, x, -1, 7).fill(0xf4b6c2);
  const steam = new Graphics();
  for (const x of [-8, 8])
    steam
      .moveTo(x, -22)
      .quadraticCurveTo(x - 5, -30, x, -38)
      .quadraticCurveTo(x + 5, -46, x, -52);
  steam.stroke(line(0xffffff, 3, 0.7));
  const view = new Container();
  view.addChild(g, steam);
  return {
    view,
    update: (t, _p, reduced) => {
      steam.alpha = reduced ? 0.6 : 0.4 + 0.3 * Math.sin(t * 2.4);
      steam.y = reduced ? 0 : -((t * 6) % 6);
    },
  };
}

function utensil(kind: 'spoon' | 'fork'): PropView {
  const g = new Graphics();
  const c = 0xe6def2;
  g.moveTo(0, 10)
    .lineTo(0, -16)
    .stroke(line(shade(c, 0.25), 5.5, 1));
  g.moveTo(0, 10)
    .lineTo(0, -16)
    .stroke(line(c, 3, 1));
  if (kind === 'spoon') {
    g.ellipse(0, -23, 6, 8)
      .fill(c)
      .stroke(line(shade(c, 0.3), 2));
  } else {
    g.roundRect(-5.5, -24, 11, 9, 3)
      .fill(c)
      .stroke(line(shade(c, 0.3), 2));
    for (const x of [-4, 0, 4]) g.moveTo(x, -24).lineTo(x, -33);
    g.stroke(line(shade(c, 0.3), 2.4, 1));
  }
  const view = new Container();
  view.addChild(g);
  return { view };
}

function onigiri(pal: Pal): PropView {
  const g = new Graphics();
  g.roundShape(
    [
      { x: 0, y: -24 },
      { x: 22, y: 13 },
      { x: -22, y: 13 },
    ],
    10,
  );
  paint(g, pal[0], { outline: 0xc9bfd4, width: 2.4 });
  g.roundRect(-10, 1, 20, 13, 3).fill(pal[1]);
  g.circle(-5, -7, 1.8).fill(0x4a3a5a);
  g.circle(5, -7, 1.8).fill(0x4a3a5a);
  g.ellipse(-9, -3, 3, 1.8).fill({ color: 0xf4a0b6, alpha: 0.7 });
  g.ellipse(9, -3, 3, 1.8).fill({ color: 0xf4a0b6, alpha: 0.7 });
  const view = new Container();
  view.addChild(g);
  return { view };
}

function cakePlate(pal: Pal): PropView {
  const g = new Graphics();
  g.ellipse(0, 6, 28, 7).fill(0xffffff).stroke(line(0xd9cfe0, 2.2));
  g.moveTo(-18, 4).lineTo(-18, -12).lineTo(16, -20).lineTo(18, 4).closePath();
  paint(g, 0xfde7dc, { width: 2.2 });
  g.moveTo(-18, -4)
    .lineTo(18, -6)
    .stroke(line(pal[0], 4, 1));
  g.moveTo(-18, -12)
    .lineTo(16, -20)
    .stroke(line(0xffffff, 5, 1));
  heart(g, 2, -26, 15)
    .fill(pal[1])
    .stroke(line(outlineOf(pal[1]), 1.6));
  g.ellipse(2, -33, 5, 2.4).fill(0x8fcf86);
  const view = new Container();
  view.addChild(g);
  return { view };
}

function mug(): PropView {
  const c = 0xc9e4f6;
  const g = new Graphics();
  g.circle(16, -2, 8).stroke(line(outlineOf(c), 6, 1));
  g.circle(16, -2, 8).stroke(line(c, 3, 1));
  g.roundRect(-14, -16, 28, 30, 7);
  paint(g, c, { width: 2.4 });
  heart(g, 0, -2, 11).fill(0xf8c9d8);
  g.ellipse(0, -16, 12, 3).fill(0xfde7dc);
  const view = new Container();
  view.addChild(g);
  return { view };
}

function teacup(pal: Pal): PropView {
  const g = new Graphics();
  g.ellipse(0, 10, 24, 5.5)
    .fill(pal[0])
    .stroke(line(outlineOf(pal[1]), 2));
  g.circle(17, -1, 6).stroke(line(outlineOf(pal[1]), 5, 1));
  g.circle(17, -1, 6).stroke(line(pal[0], 2.5, 1));
  g.moveTo(-16, -10).quadraticCurveTo(-15, 9, 0, 9).quadraticCurveTo(15, 9, 16, -10).closePath();
  paint(g, pal[0], { outline: outlineOf(pal[1]), width: 2.2 });
  g.ellipse(0, -10, 16, 4).fill(0xe8c9a0);
  g.circle(-6, 0, 3).fill(pal[1]);
  g.circle(6, 1, 2.4).fill(pal[1]);
  const view = new Container();
  view.addChild(g);
  return { view };
}

function bubbleTea(pal: Pal): PropView {
  const g = new Graphics();
  g.moveTo(5, -26)
    .lineTo(12, -54)
    .stroke(line(0xd96f96, 7, 1));
  g.moveTo(5, -26)
    .lineTo(12, -54)
    .stroke(line(0xf4a6c0, 4, 1));
  g.moveTo(-15, -22).lineTo(15, -22).lineTo(12, 22).quadraticCurveTo(0, 26, -12, 22).closePath();
  paint(g, pal[0], { outline: outlineOf(pal[0]), width: 2.4 });
  for (const [x, y] of [
    [-7, 16],
    [0, 18],
    [7, 16],
    [-4, 10],
    [4, 10],
  ] as const) {
    g.circle(x, y, 3.4).fill(pal[1]);
  }
  g.ellipse(0, -24, 17, 6).fill({ color: 0xffffff, alpha: 0.9 }).stroke(line(0xd9cfe0, 2));
  g.moveTo(-10, -14)
    .lineTo(-8, 4)
    .stroke(line(0xffffff, 3, 0.55));
  heart(g, 3, -6, 9).fill({ color: 0xf8c9d8, alpha: 0.95 });
  const view = new Container();
  view.addChild(g);
  return { view };
}

function bookMotif(g: Graphics, itemId: string | null, c: number): void {
  switch (itemId) {
    case 'manga_volume':
      g.circle(22, 0, 10).fill(c);
      g.moveTo(14, -6).lineTo(15, -16).lineTo(21, -9).closePath().fill(c);
      g.moveTo(30, -6).lineTo(29, -16).lineTo(23, -9).closePath().fill(c);
      g.circle(18.5, 0, 1.6).fill(0xffffff);
      g.circle(25.5, 0, 1.6).fill(0xffffff);
      break;
    case 'star_atlas':
      softStar(g, 22, -4, 9).fill(c);
      for (const [x, y] of [
        [10, 10],
        [34, 8],
        [30, -16],
      ] as const) {
        g.circle(x, y, 1.8).fill(c);
      }
      break;
    case 'cookbook':
      g.ellipse(22, 4, 12, 5).fill(c);
      g.roundRect(13, -8, 18, 12, 4).fill(lighten(c, 0.3));
      heart(g, 22, -12, 8).fill(0xe57373);
      break;
    default:
      heart(g, 22, 0, 18).fill(c);
      g.circle(22, 0, 2.5).fill({ color: 0xffffff, alpha: 0.8 });
  }
}

/** Livre ouvert vu de dos : on voit la couverture et le motif du livre lu. */
function book(itemId: string | null, pal: Pal): PropView {
  const cover = pal[0];
  const g = new Graphics();
  g.moveTo(-46, -27).lineTo(0, -23).lineTo(0, 27).lineTo(-46, 23).closePath();
  paint(g, shade(cover, 0.08), { width: 2.6 });
  g.moveTo(0, -23).lineTo(46, -27).lineTo(46, 23).lineTo(0, 27).closePath();
  paint(g, cover, { width: 2.6 });
  g.moveTo(-44, -29)
    .lineTo(0, -25)
    .lineTo(44, -29)
    .stroke(line(0xfffbf6, 4, 1));
  g.moveTo(0, -24)
    .lineTo(0, 27)
    .stroke(line(outlineOf(cover), 3, 0.9));
  g.moveTo(-40, -18)
    .lineTo(-6, -15)
    .stroke(line(lighten(cover, 0.4), 3, 0.6));
  bookMotif(g, itemId, pal[1]);
  const view = new Container();
  view.addChild(g);
  return { view };
}

function sketchbook(pal: Pal): PropView {
  const view = new Container();
  const g = new Graphics();
  g.roundRect(-36, -28, 72, 54, 5);
  paint(g, 0xffffff, { outline: outlineOf(pal[0]), width: 2.6 });
  g.roundRect(-36, -33, 72, 9, 3)
    .fill(pal[0])
    .stroke(line(outlineOf(pal[0]), 2));
  for (let x = -30; x <= 30; x += 10) g.circle(x, -28, 2.6).stroke(line(0x9b8fb0, 1.8, 1));
  view.addChild(g);
  // Le dessin apparaît trait par trait au fil du griffonnage.
  const strokes: Graphics[] = [];
  const c = pal[1];
  const s1 = new Graphics();
  heart(s1, -14, -4, 20).stroke(line(c, 2.6, 1));
  const s2 = new Graphics()
    .moveTo(4, 8)
    .quadraticCurveTo(14, -6, 26, 6)
    .stroke(line(c, 2.4, 1));
  const s3 = new Graphics().circle(14, -10, 6).stroke(line(0xa9d6e5, 2.4, 1));
  const s4 = new Graphics()
    .moveTo(-26, 16)
    .quadraticCurveTo(0, 10, 26, 16)
    .stroke(line(0xa9d69c, 2.4, 1));
  strokes.push(s1, s2, s3, s4);
  view.addChild(...strokes);
  return {
    view,
    update: (_t, phase) => {
      strokes.forEach((s, i) => {
        s.visible = phase >= i / strokes.length;
      });
    },
  };
}

function pencil(): PropView {
  const g = new Graphics();
  g.roundRect(-4, -34, 8, 34, 2);
  paint(g, 0xffe08a, { width: 2 });
  g.roundRect(-4, -40, 8, 8, 3)
    .fill(0xf8c9d8)
    .stroke(line(outlineOf(0xf8c9d8), 1.8));
  g.moveTo(-4, 0).lineTo(4, 0).lineTo(0, 11).closePath().fill(0xf3dcc0).stroke(line(0xcdb08f, 1.6));
  g.moveTo(-1.5, 6).lineTo(1.5, 6).lineTo(0, 11).closePath().fill(0x6b5878);
  const view = new Container();
  view.addChild(g);
  return { view };
}

function brush(pal: Pal): PropView {
  const g = new Graphics();
  g.moveTo(0, -36)
    .lineTo(0, 0)
    .stroke(line(0xb9a5e3, 4, 1));
  g.roundRect(-3, -2, 6, 6, 2).fill(0xd9cfe0);
  g.moveTo(-3, 4).quadraticCurveTo(0, 18, 3, 4).closePath().fill(pal[1]);
  const view = new Container();
  view.addChild(g);
  return { view };
}

function ball(pal: Pal): PropView {
  const g = new Graphics();
  g.circle(0, 0, 18);
  paint(g, pal[0], { width: 2.6 });
  for (const [x, y, r] of [
    [-7, -6, 4],
    [7, 4, 4.5],
    [-4, 10, 3],
    [10, -9, 2.6],
  ] as const) {
    g.circle(x, y, r).fill(pal[1]);
  }
  g.moveTo(-12, -6)
    .quadraticCurveTo(-10, -13, -3, -14)
    .stroke(line(0xffffff, 3, 0.7));
  const view = new Container();
  view.addChild(g);
  return { view };
}

function wateringCan(pal: Pal): PropView {
  const view = new Container();
  const g = new Graphics();
  g.moveTo(4, 6)
    .quadraticCurveTo(19, -18, 34, 6)
    .stroke(line(outlineOf(pal[0]), 8, 1));
  g.moveTo(4, 6)
    .quadraticCurveTo(19, -18, 34, 6)
    .stroke(line(pal[0], 4.5, 1));
  g.moveTo(36, 10).lineTo(62, -10).lineTo(67, -3).lineTo(38, 22).closePath();
  paint(g, pal[0], { width: 2.4 });
  g.ellipse(67, -8, 5, 8)
    .fill(lighten(pal[0], 0.3))
    .stroke(line(outlineOf(pal[0]), 2.2));
  g.roundRect(0, 2, 42, 34, 11);
  paint(g, pal[0], { width: 2.6 });
  g.circle(14, 18, 5).fill(pal[1]);
  for (let i = 0; i < 5; i++) {
    const a = (i / 5) * Math.PI * 2;
    g.circle(14 + Math.cos(a) * 6, 18 + Math.sin(a) * 6, 3.4).fill(pal[1]);
  }
  g.circle(14, 18, 2.6).fill(0xffe08a);
  g.moveTo(6, 10)
    .quadraticCurveTo(6, 4, 12, 4)
    .stroke(line(0xffffff, 2.6, 0.6));
  view.addChild(g);
  const drops: Graphics[] = [];
  for (let i = 0; i < 6; i++) {
    const d = new Graphics();
    drop(d, 0, 0, 5)
      .fill(0xbfe6f7)
      .stroke(line(0x86c3e0, 1.2, 0.9));
    drops.push(d);
    view.addChild(d);
  }
  return {
    view,
    update: (t, phase, reduced) => {
      const pouring = phase > 0.5;
      drops.forEach((d, i) => {
        d.visible = pouring;
        if (!pouring) return;
        const k = reduced ? (i + 0.5) / drops.length : (t * 1.3 + i / drops.length) % 1;
        d.position.set(70 + k * 20 + (i % 2) * 5, -4 + k * k * 70);
        d.alpha = k < 0.85 ? 1 : 1 - (k - 0.85) / 0.15;
      });
    },
  };
}

function ukulele(pal: Pal): PropView {
  const g = new Graphics();
  const wood = pal[0];
  const dark = pal[1];
  g.roundRect(-4.5, -70, 9, 46, 3);
  paint(g, dark, { width: 2 });
  g.roundRect(-7, -82, 14, 14, 4);
  paint(g, dark, { width: 2 });
  g.circle(0, 10, 23);
  g.circle(0, -14, 17);
  g.fill(wood);
  g.circle(0, 10, 23).stroke(line(outlineOf(wood), 2.6));
  g.circle(0, -14, 17).stroke(line(outlineOf(wood), 2.6));
  g.circle(0, 10, 21.5).fill(wood);
  g.circle(0, -14, 15.5).fill(wood);
  g.circle(0, -4, 7).fill(dark);
  g.roundRect(-9, 18, 18, 5, 2).fill(dark);
  for (const x of [-2.6, -0.9, 0.9, 2.6]) g.moveTo(x, -78).lineTo(x * 1.8, 20);
  g.stroke(line(0xfffbf6, 0.9, 0.9));
  heart(g, 12, 18, 7).fill(0xf8c9d8);
  const view = new Container();
  view.addChild(g);
  return { view };
}

function plush(pal: Pal): PropView {
  const g = new Graphics();
  const c = pal[0];
  const o = 0xd8cfe2;
  for (const s of [-1, 1]) {
    g.ellipse(s * 8, -38, 6, 16)
      .fill(c)
      .stroke(line(o, 2.2));
    g.ellipse(s * 8, -36, 3, 10).fill(pal[1]);
  }
  g.ellipse(0, 12, 19, 16).fill(c).stroke(line(o, 2.4));
  g.circle(0, -12, 17).fill(c).stroke(line(o, 2.4));
  g.circle(-6, -13, 2).fill(0x4a3a5a);
  g.circle(6, -13, 2).fill(0x4a3a5a);
  g.moveTo(-2.5, -7).quadraticCurveTo(0, -4.5, 2.5, -7).stroke(line(0x8a4a62, 1.6));
  g.ellipse(-10, -8, 3.5, 2).fill({ color: pal[1], alpha: 0.9 });
  g.ellipse(10, -8, 3.5, 2).fill({ color: pal[1], alpha: 0.9 });
  const view = new Container();
  view.addChild(g);
  return { view };
}

function kite(pal: Pal): PropView {
  const view = new Container();
  const flyer = new Container();
  const g = new Graphics();
  g.moveTo(0, 0)
    .quadraticCurveTo(70, -60, 96, -176)
    .stroke(line(0xfffbf6, 1.8, 0.9));
  flyer.addChild(g);
  const fish = new Graphics();
  fish.moveTo(-30, 0).quadraticCurveTo(0, -22, 30, 0).quadraticCurveTo(0, 22, -30, 0).closePath();
  paint(fish, pal[0], { width: 2.4 });
  fish.moveTo(28, 0).lineTo(46, -14).lineTo(42, 0).lineTo(46, 14).closePath();
  paint(fish, pal[1], { width: 2.2 });
  for (const x of [-6, 6, 18]) fish.moveTo(x - 6, -8).quadraticCurveTo(x, 0, x - 6, 8);
  fish.stroke(line(outlineOf(pal[0]), 1.8, 0.7));
  fish
    .circle(-18, -3, 5)
    .fill(0xffffff)
    .stroke(line(outlineOf(pal[0]), 1.6));
  fish.circle(-18, -3, 2.4).fill(0x4a3a5a);
  fish.position.set(96, -190);
  fish.rotation = 0.5;
  flyer.addChild(fish);
  view.addChild(flyer);
  return {
    view,
    update: (t, _p, reduced) => {
      flyer.rotation = reduced ? 0 : Math.sin(t * 1.3) * 0.05;
      fish.rotation = 0.5 + (reduced ? 0 : Math.sin(t * 3.1) * 0.12);
    },
  };
}

function puzzlePiece(pal: Pal): PropView {
  const g = new Graphics();
  g.roundRect(-9, -9, 18, 18, 3).circle(9, 0, 4.5).circle(0, -9, 4.5);
  g.fill(pal[0]);
  g.roundRect(-9, -9, 18, 18, 3).stroke(line(outlineOf(pal[0]), 2));
  const view = new Container();
  view.addChild(g);
  return { view };
}

function puzzleBoard(pal: Pal): PropView {
  const g = new Graphics();
  g.moveTo(-60, 0).lineTo(60, 0).lineTo(48, -26).lineTo(-48, -26).closePath();
  paint(g, pal[0], { width: 2.4 });
  g.moveTo(-34, -6).lineTo(-10, -22).lineTo(10, -6).closePath().fill(pal[1]);
  g.moveTo(0, -6).lineTo(22, -20).lineTo(40, -6).closePath().fill(shade(pal[1], 0.1));
  g.circle(-36, -18, 5).fill(0xffe08a);
  for (const x of [-30, 0, 30]) g.moveTo(x, -26).lineTo(x * 1.2, 0);
  g.moveTo(-54, -13).lineTo(54, -13);
  g.stroke(line(0xffffff, 1.4, 0.6));
  const view = new Container();
  view.addChild(g);
  return { view };
}

export function buildProp(key: PropKey, itemId: string | null, palette: Pal | null): PropView {
  switch (key) {
    case 'bowl':
      return bowl();
    case 'spoon':
      return utensil('spoon');
    case 'fork':
      return utensil('fork');
    case 'onigiri':
      return onigiri(palFor(itemId, palette, ['onigiri'], 'onigiri', [0xffffff, 0x37474f]));
    case 'cakePlate':
      return cakePlate(palFor(itemId, palette, ['strawberry_cake'], 'strawberry_cake', [0xfce4ec, 0xe57373]));
    case 'mug':
      return mug();
    case 'teacup':
      return teacup(palFor(itemId, palette, ['tea_set'], 'tea_set', [0xffffff, 0xb9a5e3]));
    case 'bubbleTea':
      return bubbleTea(palFor(itemId, palette, ['bubble_tea'], 'bubble_tea', [0xe8d5c4, 0x6d4c41]));
    case 'book':
      return book(itemId, palFor(itemId, palette, ['picture_book', 'manga_volume', 'star_atlas', 'cookbook'], 'picture_book', [0xb9a5e3, 0xfce4ec]));
    case 'sketchbook':
      return sketchbook(palFor(itemId, palette, ['sketchbook'], 'sketchbook', [0xfde7dc, 0xf4b6c2]));
    case 'pencil':
      return pencil();
    case 'brush':
      return brush(palFor(itemId, palette, ['watercolor_set'], 'watercolor_set', [0xffffff, 0x81d4fa]));
    case 'ball':
      return ball(palFor(itemId, palette, ['ball'], 'ball', [0xf9c6a8, 0xffffff]));
    case 'wateringCan':
      return wateringCan(itemPal('watering_can', [0xa9d6e5, 0xffffff]));
    case 'ukulele':
      return ukulele(itemPal('ukulele', [0xe8cba8, 0x8d6e63]));
    case 'plush':
      return plush(itemPal('plush_bunny', [0xffffff, 0xf8c9d8]));
    case 'kite':
      return kite(itemPal('kite', [0xf9c6a8, 0x81d4fa]));
    case 'puzzlePiece':
      return puzzlePiece(itemPal('puzzle', [0xc9e4f6, 0xa9d69c]));
    case 'puzzleBoard':
      return puzzleBoard(itemPal('puzzle', [0xc9e4f6, 0xa9d69c]));
  }
}
