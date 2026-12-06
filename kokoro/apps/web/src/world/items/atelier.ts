import { type ArtworkDrawing, drawArtwork } from '@kokoro/shared';
import { Container, Graphics } from 'pixi.js';
import { INK } from '../constants';
import { paintArtwork } from '../util/artworkGraphics';
import { lighten, shade } from '../util/color';
import { flower, line, paint } from '../util/shapes';
import { groundShadow } from './furniture';
import type { ItemDrawer, ItemEnv } from './types';

/** Objets de l'atelier : chevalet, table à dessin, chaise, corde à dessins, pots, vase, étagère. */

const WOOD = 0xeed3b4;
const WOOD_DARK = shade(WOOD, 0.2);

/** Dessin mis en cache par (sujet, graine) : le calcul des formes ne se fait qu'une fois. */
const drawings = new Map<string, ArtworkDrawing>();
function drawingFor(subject: Parameters<typeof drawArtwork>[0], seed: number): ArtworkDrawing {
  const key = `${subject}:${seed}`;
  let d = drawings.get(key);
  if (!d) {
    d = drawArtwork(subject, seed);
    if (drawings.size > 64) drawings.clear();
    drawings.set(key, d);
  }
  return d;
}

/**
 * Chevalet : pendant un dessin, la toile se remplit forme après forme (même dessin que celui qui
 * sera enregistré) ; le reste du temps, elle montre la dernière création terminée, ou une toile vierge.
 */
export const easel: ItemDrawer = () => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 170);
  // Trois pieds en A, traverse et rebord.
  g.moveTo(-70, 0)
    .lineTo(-18, -318)
    .stroke(line(WOOD_DARK, 13, 1));
  g.moveTo(-70, 0)
    .lineTo(-18, -318)
    .stroke(line(WOOD, 8, 1));
  g.moveTo(70, 0)
    .lineTo(18, -318)
    .stroke(line(WOOD_DARK, 13, 1));
  g.moveTo(70, 0)
    .lineTo(18, -318)
    .stroke(line(WOOD, 8, 1));
  g.moveTo(0, -300)
    .lineTo(0, -10)
    .stroke(line(WOOD_DARK, 9, 0.9));
  g.roundRect(-30, -326, 60, 16, 7);
  paint(g, WOOD, { width: 2.4 });
  g.roundRect(-96, -104, 192, 15, 6);
  paint(g, WOOD, { width: 2.6 });
  // Petits pots sur le rebord.
  for (const [x, c] of [
    [-70, 0xf6b9c9],
    [-48, 0xa9cdeb],
  ] as const) {
    g.roundRect(x, -122, 16, 18, 4);
    paint(g, lighten(c, 0.2), { width: 1.8 });
    g.ellipse(x + 8, -122, 7, 2.6).fill(c);
  }
  body.addChild(g);

  // Toile : cadre bois, papier, dessin.
  const frame = new Graphics();
  frame.roundRect(-92, -298, 184, 196, 6);
  paint(frame, 0xfaf3e8, { outline: WOOD_DARK, width: 3 });
  body.addChild(frame);
  // Les dessins peuvent déborder de leur cadre (lavis, collines) : la toile les découpe.
  const canvas = new Graphics();
  const canvasMask = new Graphics().rect(-84, -265, 168, 126).fill(0xffffff);
  canvas.mask = canvasMask;
  body.addChild(canvas, canvasMask);
  const canvasEdge = new Graphics().rect(-84, -265, 168, 126).stroke(line(shade(0xfaf3e8, 0.12), 1.6, 0.9));
  body.addChild(canvasEdge);
  const sheen = new Graphics();
  sheen
    .moveTo(-80, -288)
    .lineTo(-60, -288)
    .stroke(line(0xffffff, 3, 0.5));
  body.addChild(sheen);

  let shownKey = '';
  const update = (_t: number, env: ItemEnv) => {
    let key = 'blank';
    let drawing: ArtworkDrawing | null = null;
    let count = 0;
    if (env.drawing) {
      drawing = drawingFor(env.drawing.subject, env.drawing.seed);
      count = Math.round(Math.max(0, Math.min(1, env.drawing.progress)) * drawing.shapes.length);
      key = `${env.drawing.subject}:${env.drawing.seed}:${count}`;
    } else if (env.artworks[0]) {
      const last = env.artworks[0];
      drawing = drawingFor(last.subject, last.seed);
      count = drawing.shapes.length;
      key = `${last.id}:done`;
    }
    if (key === shownKey) return;
    shownKey = key;
    canvas.clear();
    // Toile 4:3 (comme le cadre des créations), centrée dans le cadre.
    if (drawing) paintArtwork(canvas, drawing, count, -84, -265, 168, 126);
    else canvas.rect(-84, -265, 168, 126).fill(0xfffbf4);
  };
  update(0, { reduced: true, hour: 12, lights: 0, drawing: null, artworks: [] });
  return { body, box: { w: 200, h: 330 }, update };
};

/** Table de travail : feuilles, pot à crayons, tasse de pinceaux. */
export const artTable: ItemDrawer = () => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 280);
  for (const x of [-118, 104]) g.roundRect(x, -112, 14, 112, 6);
  paint(g, shade(WOOD, 0.1), { width: 2.4 });
  g.roundRect(-140, -128, 280, 22, 9);
  paint(g, WOOD, { width: 3 });
  g.moveTo(-128, -112)
    .lineTo(128, -112)
    .stroke(line(WOOD_DARK, 2, 0.4));
  // Feuilles éparpillées, un dessin commencé.
  g.moveTo(-106, -130).lineTo(-30, -136).lineTo(-26, -128).lineTo(-104, -124).closePath();
  paint(g, 0xfffbf4, { outline: 0xd9cfc2, width: 1.8 });
  g.moveTo(-96, -131)
    .quadraticCurveTo(-74, -138, -50, -132)
    .stroke(line(0xf4b6c2, 2.2, 0.9));
  g.moveTo(-20, -131).lineTo(40, -134).lineTo(42, -128).lineTo(-18, -126).closePath();
  paint(g, 0xfdf3e6, { outline: 0xd9cfc2, width: 1.8 });
  // Pot à crayons.
  for (const [dx, c] of [
    [-8, 0xf6b9c9],
    [0, 0xa9cdeb],
    [8, 0xfbe3a1],
    [4, 0xbfe5d2],
  ] as const) {
    g.moveTo(80 + dx, -150)
      .lineTo(80 + dx * 1.8, -186)
      .stroke(line(c, 4.5, 1));
  }
  g.roundRect(64, -166, 34, 38, 8);
  paint(g, 0xd8ccf0, { width: 2.2 });
  g.ellipse(81, -152, 9, 4).fill({ color: 0xffffff, alpha: 0.45 });
  body.addChild(g);
  return { body, box: { w: 290, h: 190 } };
};

/** Chaise d'atelier avec un coussin : le personnage peut s'y asseoir. */
export const artChair: ItemDrawer = () => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 100);
  for (const x of [-34, 26]) g.roundRect(x, -62, 9, 62, 4);
  paint(g, shade(WOOD, 0.12), { width: 2.2 });
  // Dossier à barreaux arrondis.
  g.roundRect(-38, -150, 9, 96, 4);
  paint(g, WOOD, { width: 2.2 });
  g.roundRect(-38, -156, 60, 16, 7);
  paint(g, WOOD, { width: 2.4 });
  g.roundRect(-42, -72, 84, 14, 6);
  paint(g, WOOD, { width: 2.6 });
  // Coussin.
  g.roundRect(-38, -84, 76, 16, 8);
  paint(g, 0xf8c9d8, { width: 2.2 });
  g.circle(0, -76, 2.2).fill({ color: 0xffffff, alpha: 0.7 });
  body.addChild(g);
  return { body, box: { w: 110, h: 165 }, anchors: { seat: { x: 0, y: -72 } } };
};

/**
 * Corde à dessins : les dernières créations y sont accrochées avec des pinces à linge.
 * Sans création, deux feuilles blanches attendent.
 */
export const artworkLine: ItemDrawer = () => {
  const body = new Container();
  const g = new Graphics();
  // Clous et corde qui ploie un peu.
  for (const x of [-170, 170])
    g.circle(x, -48, 5)
      .fill(shade(WOOD, 0.3))
      .stroke(line(INK, 1.4, 0.4));
  g.moveTo(-170, -48)
    .quadraticCurveTo(0, -24, 170, -48)
    .stroke(line(0xc9a982, 2.4, 1));
  body.addChild(g);
  const sheets = new Container();
  body.addChild(sheets);

  let shownKey = '';
  const update = (_t: number, env: ItemEnv) => {
    const shown = env.artworks.slice(0, 4);
    const key = shown.map((a) => a.id).join('|');
    if (key === shownKey && shownKey !== '') return;
    shownKey = key || 'empty';
    for (const c of sheets.removeChildren()) c.destroy();
    const count = Math.max(2, shown.length);
    for (let i = 0; i < count; i++) {
      const art = shown[i];
      const u = (i + 0.5) / count;
      const x = -170 + 340 * u;
      // Hauteur de la corde (même courbe que ci-dessus).
      const y = (1 - u) * (1 - u) * -48 + 2 * u * (1 - u) * -24 + u * u * -48;
      const sheet = new Container();
      const shadow = new Graphics().rect(-34, 2, 68, 51).fill({ color: INK, alpha: 0.12 });
      const paper = new Graphics();
      if (art) paintArtwork(paper, drawingFor(art.subject, art.seed), Number.POSITIVE_INFINITY, -36, -2, 68, 51);
      else paper.rect(-36, -2, 68, 51).fill(0xfffbf4);
      const clip = new Graphics().rect(-36, -2, 68, 51).fill(0xffffff);
      paper.mask = clip;
      const edge = new Graphics().rect(-36, -2, 68, 51).stroke(line(0xd9cfc2, 1.4, 1));
      // Pince à linge.
      edge.roundRect(-4, -10, 8, 16, 2);
      paint(edge, [0xf6b9c9, 0xa9cdeb, 0xfbe3a1, 0xbfe5d2][i % 4] ?? 0xf6b9c9, { width: 1.4 });
      sheet.addChild(shadow, paper, clip, edge);
      sheet.position.set(x, y);
      sheet.rotation = ((i % 3) - 1) * 0.05;
      sheets.addChild(sheet);
    }
  };
  update(0, { reduced: true, hour: 12, lights: 0, drawing: null, artworks: [] });
  return { body, box: { w: 360, h: 120 }, update };
};

/** Pots de peinture et pinceaux. */
export const paintPots: ItemDrawer = () => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 96);
  const pots: [number, number, number, number][] = [
    [-28, 30, 34, 0xf6b9c9],
    [8, 26, 44, 0xa9cdeb],
    [34, 22, 26, 0xfbe3a1],
  ];
  for (const [x, w, h, c] of pots) {
    if (x === 8) {
      g.moveTo(x - 4, -h)
        .lineTo(x - 14, -h - 40)
        .stroke(line(WOOD_DARK, 4, 1));
      g.moveTo(x + 6, -h)
        .lineTo(x + 12, -h - 36)
        .stroke(line(WOOD_DARK, 4, 1));
      g.ellipse(x - 14, -h - 42, 3.5, 6).fill(0xf6b9c9);
      g.ellipse(x + 12, -h - 38, 3.5, 6).fill(0xbfe5d2);
    }
    g.roundRect(x - w / 2, -h, w, h, 6);
    paint(g, 0xfdf6ee, { outline: 0xcfc3b8, width: 2 });
    g.roundRect(x - w / 2 + 3, -h * 0.62, w - 6, h * 0.5, 4).fill({ color: c, alpha: 0.9 });
    g.ellipse(x, -h, w / 2 - 1, 4.5)
      .fill(c)
      .stroke(line(shade(c, 0.2), 1.6, 0.9));
    // Une coulure.
    g.moveTo(x + w / 4, -h)
      .quadraticCurveTo(x + w / 4 + 2, -h + 8, x + w / 4, -h + 12)
      .stroke(line(c, 3.4, 1));
  }
  body.addChild(g);
  return { body, box: { w: 110, h: 100 } };
};

/** Vase de fleurs (modèle du dessin « Les fleurs de l'atelier »). */
export const flowerVase: ItemDrawer = ({ palette: [main] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 70);
  const stems: [number, number, number][] = [
    [-22, -92, 0xfde2ea],
    [0, -104, 0xfff1c2],
    [20, -90, 0xf6b9c9],
    [-8, -80, 0xe0d4f5],
  ];
  for (const [x, y] of stems)
    g.moveTo(0, -46)
      .quadraticCurveTo(x * 0.4, (y - 46) / 2, x, y)
      .stroke(line(0x86b97c, 3, 1));
  g.ellipse(-14, -66, 8, 4).fill(0xa9d69c);
  g.ellipse(14, -62, 8, 4).fill(0xa9d69c);
  for (const [x, y, c] of stems) flower(g, x, y, 12, c, 0xffd77a);
  // Vase rond à petits pois.
  g.moveTo(-12, -48)
    .quadraticCurveTo(-30, -36, -26, -16)
    .quadraticCurveTo(-22, 0, 0, 0)
    .quadraticCurveTo(22, 0, 26, -16)
    .quadraticCurveTo(30, -36, 12, -48)
    .closePath();
  paint(g, main, { width: 2.4 });
  for (const [x, y] of [
    [-12, -22],
    [0, -14],
    [12, -24],
  ] as const)
    g.circle(x, y, 2.6).fill({ color: 0xffffff, alpha: 0.8 });
  body.addChild(g);
  return { body, box: { w: 90, h: 120 } };
};

/** Petite étagère à livres. */
export const bookshelf: ItemDrawer = () => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 170);
  g.roundRect(-80, -170, 160, 170, 10);
  paint(g, WOOD, { width: 3 });
  g.roundRect(-70, -160, 140, 150, 6).fill(shade(WOOD, 0.14));
  for (const y of [-110, -60])
    g.roundRect(-72, y, 144, 8, 3)
      .fill(WOOD)
      .stroke(line(WOOD_DARK, 1.6, 0.6));
  const colors = [0xf6b9c9, 0xa9cdeb, 0xfbe3a1, 0xbfe5d2, 0xd8ccf0, 0xf9c6a8];
  let k = 0;
  for (const shelfY of [-110, -60, -10]) {
    let x = -66;
    while (x < 56) {
      const w = 12 + ((k * 7) % 9);
      const h = 34 + ((k * 13) % 12);
      const c = colors[k % colors.length] ?? 0xf6b9c9;
      if (k % 5 === 4) {
        // Un livre penché.
        g.moveTo(x, shelfY)
          .lineTo(x + 10, shelfY - h)
          .lineTo(x + 10 + w, shelfY - h + 4)
          .lineTo(x + w + 2, shelfY)
          .closePath();
        paint(g, c, { width: 1.8 });
        x += w + 16;
      } else {
        g.roundRect(x, shelfY - h, w, h, 3);
        paint(g, c, { width: 1.8 });
        g.moveTo(x + 3, shelfY - h + 8)
          .lineTo(x + w - 3, shelfY - h + 8)
          .stroke(line(0xffffff, 1.6, 0.6));
        x += w + 2;
      }
      k++;
    }
  }
  body.addChild(g);
  return { body, box: { w: 170, h: 180 } };
};
