import { Container, Graphics } from 'pixi.js';
import { INK } from '../constants';
import { lighten, outlineOf, shade } from '../util/color';
import { blobs, flower, heart, line, paint, softStar } from '../util/shapes';
import type { ItemDrawer } from './types';

export const groundShadow = (g: Graphics, w: number, alpha = 0.1): Graphics => g.ellipse(0, -2, w / 2, Math.max(6, w * 0.045)).fill({ color: INK, alpha });

const WOOD = 0xf3e2cf;

export const bed: ItemDrawer = ({ palette: [duvet, sheet] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 400);
  // Pieds et cadre.
  for (const x of [-168, 150]) g.roundRect(x, -42, 18, 42, 7);
  paint(g, shade(WOOD, 0.12), { width: 2.6 });
  g.roundRect(-176, -96, 352, 60, 16);
  paint(g, WOOD, { width: 3 });
  g.moveTo(-160, -60)
    .lineTo(160, -60)
    .stroke(line(shade(WOOD, 0.18), 2, 0.5));
  // Tête de lit arrondie avec un cœur, pied de lit plus bas.
  g.roundRect(-200, -246, 44, 246, 20);
  paint(g, WOOD, { width: 3 });
  g.circle(-178, -252, 13);
  paint(g, lighten(duvet, 0.2), { width: 2.6 });
  heart(g, -178, -200, 24).fill(duvet);
  g.roundRect(160, -150, 38, 150, 16);
  paint(g, WOOD, { width: 3 });
  g.circle(179, -156, 11);
  paint(g, lighten(duvet, 0.2), { width: 2.6 });
  // Matelas et oreiller.
  g.roundRect(-160, -128, 326, 44, 20);
  paint(g, sheet, { outline: 0xd9cfe0, width: 2.6 });
  g.roundRect(-158, -176, 112, 56, 26);
  paint(g, 0xfffbf6, { outline: 0xd9cfe0, width: 2.6 });
  g.moveTo(-146, -152)
    .quadraticCurveTo(-102, -146, -58, -152)
    .stroke(line(0xe9e0ef, 2.4, 0.9));
  body.addChild(g);

  // Couette pliée quand le lit est vide.
  const flat = new Graphics();
  flat
    .moveTo(-62, -142)
    .quadraticCurveTo(50, -154, 168, -140)
    .lineTo(170, -78)
    .quadraticCurveTo(150, -66, 130, -76)
    .quadraticCurveTo(110, -66, 90, -76)
    .quadraticCurveTo(70, -66, 50, -76)
    .quadraticCurveTo(30, -66, 10, -76)
    .quadraticCurveTo(-10, -66, -30, -76)
    .quadraticCurveTo(-50, -66, -66, -78)
    .closePath();
  paint(flat, duvet, { width: 3 });
  for (const [x, y] of [
    [-20, -120],
    [30, -104],
    [80, -122],
    [126, -100],
    [8, -90],
  ] as const) {
    heart(flat, x, y, 13).fill({ color: lighten(duvet, 0.55), alpha: 0.9 });
  }
  flat.roundRect(-76, -146, 34, 74, 14);
  paint(flat, sheet, { outline: 0xd9cfe0, width: 2.4 });
  body.addChild(flat);

  // Couette bombée par-dessus le personnage endormi : bordée sous le menton, le visage reste visible.
  const front = new Container();
  const mound = new Graphics();
  mound
    .moveTo(-124, -96)
    .quadraticCurveTo(-86, -116, -48, -134)
    .bezierCurveTo(-10, -188, 70, -208, 112, -170)
    .quadraticCurveTo(146, -150, 170, -144)
    .lineTo(172, -78)
    .quadraticCurveTo(150, -66, 128, -76)
    .quadraticCurveTo(106, -66, 84, -76)
    .quadraticCurveTo(62, -66, 40, -76)
    .quadraticCurveTo(18, -66, -4, -76)
    .quadraticCurveTo(-26, -66, -48, -76)
    .quadraticCurveTo(-90, -66, -126, -80)
    .closePath();
  paint(mound, duvet, { width: 3 });
  for (const [x, y] of [
    [30, -164],
    [90, -150],
    [10, -112],
    [140, -104],
    [64, -98],
  ] as const) {
    heart(mound, x, y, 14).fill({ color: lighten(duvet, 0.55), alpha: 0.9 });
  }
  // Revers du drap, juste sous le menton.
  mound
    .moveTo(-128, -98)
    .quadraticCurveTo(-88, -120, -48, -138)
    .quadraticCurveTo(-30, -147, -16, -160)
    .lineTo(-2, -142)
    .quadraticCurveTo(-20, -126, -42, -116)
    .quadraticCurveTo(-82, -96, -124, -80)
    .closePath();
  paint(mound, sheet, { outline: 0xd9cfe0, width: 2.6 });
  front.addChild(mound);
  front.visible = false;

  return {
    body,
    front,
    box: { w: 400, h: 260 },
    // Point du cou : la tête (inclinée vers l'oreiller) se pose sur l'oreiller.
    anchors: { sleep: { x: -62, y: -119 } },
    setOccupied(occupied) {
      flat.visible = !occupied;
      front.visible = occupied;
    },
  };
};

export const sofa: ItemDrawer = ({ palette: [main, light] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 420);
  for (const x of [-176, 160]) g.roundRect(x, -30, 16, 30, 6);
  paint(g, shade(WOOD, 0.2), { width: 2.4 });
  g.roundRect(-186, -206, 372, 128, 50);
  paint(g, main, { width: 3 });
  for (const x of [-168, 6]) {
    g.roundRect(x, -192, 162, 96, 38);
    paint(g, light, { outline: outlineOf(main), width: 2.6 });
    g.circle(x + 81, -146, 4).fill(shade(main, 0.15));
  }
  g.roundRect(-192, -80, 384, 54, 20);
  paint(g, main, { width: 3 });
  g.roundRect(-176, -112, 352, 46, 20);
  paint(g, light, { outline: outlineOf(main), width: 2.6 });
  g.moveTo(0, -108)
    .lineTo(0, -72)
    .stroke(line(outlineOf(main), 2, 0.5));
  for (const s of [-1, 1]) {
    g.roundRect(s > 0 ? 152 : -212, -156, 60, 128, 30);
    paint(g, main, { width: 3 });
    g.ellipse(s * 182, -138, 20, 9).fill({ color: lighten(main, 0.4), alpha: 0.8 });
  }
  heart(g, -110, -132, 64);
  paint(g, 0xf4b6c2, { width: 2.6 });
  heart(g, -110, -136, 26).fill({ color: 0xfce4ec, alpha: 0.9 });
  body.addChild(g);
  return { body, box: { w: 430, h: 215 }, anchors: { seat: { x: 40, y: -60 } } };
};

export const fridge: ItemDrawer = ({ palette: [main, edge] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 200);
  for (const x of [-80, 64]) g.roundRect(x, -16, 16, 16, 5);
  paint(g, shade(edge, 0.2), { width: 2 });
  g.roundRect(-96, -376, 192, 364, 30);
  paint(g, main, { outline: outlineOf(edge), width: 3 });
  g.moveTo(-92, -262)
    .lineTo(92, -262)
    .stroke(line(outlineOf(edge), 2.6, 0.8));
  g.roundRect(-84, -366, 22, 340, 11).fill({ color: 0xffffff, alpha: 0.45 });
  for (const [y, h] of [
    [-336, 52],
    [-238, 92],
  ] as const) {
    g.roundRect(62, y, 14, h, 7);
    paint(g, edge, { width: 2.2 });
  }
  heart(g, -30, -170, 26);
  paint(g, 0xf8c9d8, { width: 2 });
  softStar(g, 20, -118, 14, 0.2);
  paint(g, 0xffe08a, { width: 2 });
  flower(g, -34, -318, 13, 0xd8ccf0, 0xffe08a);
  // Petit mot aimanté.
  g.roundRect(-6, -232, 44, 52, 4);
  paint(g, 0xfffbf6, { outline: 0xd9cfe0, width: 2 });
  for (const y of [-218, -206, -194]) g.moveTo(2, y).lineTo(30, y);
  g.stroke(line(0xc9bce8, 2, 0.8));
  g.circle(16, -232, 5).fill(0xa9d69c);
  // Petite pousse posée sur le frigo.
  g.roundRect(-58, -400, 34, 26, 8);
  paint(g, 0xf9c6a8, { width: 2.2 });
  for (const s of [-1, 1]) {
    g.ellipse(-41 + s * 9, -410, 9, 5);
  }
  paint(g, 0xa9d69c, { width: 2 });
  body.addChild(g);
  return { body, box: { w: 196, h: 400 } };
};

export const stove: ItemDrawer = ({ palette: [main, accent] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 270);
  for (const x of [-116, 100]) g.roundRect(x, -16, 16, 16, 5);
  paint(g, shade(accent, 0.2), { width: 2 });
  g.roundRect(-132, -206, 264, 194, 22);
  paint(g, main, { outline: 0xcfc3dc, width: 3 });
  g.roundRect(-140, -220, 280, 22, 9);
  paint(g, 0xece6f4, { outline: 0xcfc3dc, width: 2.6 });
  g.roundRect(-118, -192, 236, 32, 12);
  paint(g, accent, { width: 2.4 });
  for (const x of [-84, -38, 38, 84]) {
    g.circle(x, -176, 9);
    paint(g, 0xffffff, { outline: outlineOf(accent), width: 2.2 });
    g.moveTo(x, -176)
      .lineTo(x, -182)
      .stroke(line(outlineOf(accent), 2.2));
  }
  g.circle(0, -176, 6).fill(0xfff1c2);
  g.roundRect(-110, -150, 220, 124, 18);
  paint(g, 0xfffbf6, { outline: 0xcfc3dc, width: 2.6 });
  g.roundRect(-60, -146, 120, 10, 5);
  paint(g, accent, { width: 2 });
  g.roundRect(-84, -124, 168, 82, 14);
  paint(g, 0x8f80ad, { outline: 0x6b5878, width: 2.4 });
  g.moveTo(-70, -60)
    .lineTo(-36, -114)
    .stroke(line(0xffffff, 6, 0.25));
  g.moveTo(-50, -56)
    .lineTo(-26, -96)
    .stroke(line(0xffffff, 3, 0.2));
  // Casserole rose et bouilloire menthe posées sur les feux.
  g.roundRect(-112, -262, 92, 46, 16);
  paint(g, 0xf4b6c2, { width: 2.6 });
  g.roundRect(-118, -270, 104, 12, 6);
  paint(g, 0xf8c9d8, { width: 2.2 });
  g.circle(-66, -276, 6);
  paint(g, 0xffffff, { width: 2 });
  g.roundRect(-20, -246, 26, 8, 4);
  paint(g, 0xf4b6c2, { width: 2 });
  g.ellipse(70, -248, 44, 34);
  paint(g, 0xcdebdd, { width: 2.6 });
  g.moveTo(108, -252)
    .quadraticCurveTo(132, -262, 136, -280)
    .stroke(line(outlineOf(0xcdebdd), 9, 1));
  g.moveTo(108, -252)
    .quadraticCurveTo(132, -262, 136, -280)
    .stroke(line(0xcdebdd, 5, 1));
  g.moveTo(42, -276)
    .quadraticCurveTo(70, -312, 98, -276)
    .stroke(line(outlineOf(0xcdebdd), 4, 1));
  g.circle(70, -284, 7);
  paint(g, 0xffffff, { width: 2 });
  heart(g, 70, -246, 18).fill({ color: 0xffffff, alpha: 0.8 });
  body.addChild(g);

  const steam = new Graphics();
  for (const x of [-80, -52])
    steam
      .moveTo(x, -284)
      .quadraticCurveTo(x - 8, -298, x, -312)
      .quadraticCurveTo(x + 8, -326, x, -340);
  steam.stroke(line(0xffffff, 4, 0.8));
  body.addChild(steam);
  return {
    body,
    box: { w: 280, h: 300 },
    update(t, env) {
      steam.alpha = env.reduced ? 0.6 : 0.35 + 0.35 * (0.5 + 0.5 * Math.sin(t * 1.8));
      steam.y = env.reduced ? 0 : -((t * 8) % 10);
    },
  };
};

export const kitchenTable: ItemDrawer = ({ palette: [wood, cloth] }) => {
  const body = new Container();
  const g = new Graphics();
  groundShadow(g, 380);
  for (const x of [-138, 120]) g.roundRect(x, -122, 18, 122, 8);
  paint(g, shade(wood, 0.12), { width: 2.4 });
  for (const x of [-170, 152]) g.roundRect(x, -122, 20, 122, 8);
  paint(g, wood, { width: 2.6 });
  g.roundRect(-186, -150, 372, 26, 11);
  paint(g, wood, { width: 2.6 });
  g.moveTo(-180, -150);
  const scallops = 12;
  const w = 360 / scallops;
  g.lineTo(180, -150).lineTo(180, -112);
  for (let i = scallops - 1; i >= 0; i--) {
    const x0 = -180 + (i + 1) * w;
    const x1 = -180 + i * w;
    g.quadraticCurveTo((x0 + x1) / 2, -92, x1, -112);
  }
  g.closePath();
  paint(g, cloth, { outline: 0xe0cdb2, width: 2.6 });
  for (let i = 0; i < scallops; i++) g.circle(-180 + (i + 0.5) * w, -112, 3.2).fill(0xf4b6c2);
  for (let x = -160; x <= 160; x += 40) {
    g.moveTo(x, -146).lineTo(x, -118);
  }
  g.stroke(line(0xf8c9d8, 6, 0.35));
  // Vase et petit gâteau sur la nappe.
  g.moveTo(70, -150).quadraticCurveTo(58, -176, 74, -192).lineTo(94, -192).quadraticCurveTo(110, -176, 98, -150).closePath();
  paint(g, 0xc9e4f6, { width: 2.4 });
  for (const [x, y, c] of [
    [72, -222, 0xf8c9d8],
    [96, -228, 0xffe9a8],
    [84, -244, 0xd8ccf0],
  ] as const) {
    g.moveTo(84, -192)
      .quadraticCurveTo((84 + x) / 2, (y - 192) / 2 - 4, x, y)
      .stroke(line(0x8fbf84, 2.6));
    flower(g, x, y, 12, c, 0xffe08a);
  }
  g.ellipse(-70, -152, 42, 8);
  paint(g, 0xffffff, { outline: 0xd9cfe0, width: 2.2 });
  blobs(
    g,
    [
      { x: -84, y: -162, r: 12 },
      { x: -66, y: -166, r: 13 },
      { x: -50, y: -160, r: 10 },
    ],
    0xf9d3b0,
    0xd9ab84,
    2.4,
  );
  heart(g, -66, -168, 10).fill(0xf48fb1);
  body.addChild(g);
  return { body, box: { w: 380, h: 250 } };
};
