import type { RoomId } from '@kokoro/shared';
import { Container, Graphics } from 'pixi.js';
import { BLEED_TOP, FLOOR_Y, WORLD_W } from '../constants';
import { lighten, shade } from '../util/color';
import { glow, line, paint } from '../util/shapes';
import { drawOvalRug, FLOOR_TOP, type WallColors } from './surfaces';

export type DoorTarget = { kind: 'indoor'; wall: WallColors; floor: WallColors } | { kind: 'garden' } | { kind: 'house' };

const DOOR_W = 150;
const DOOR_TOP = 250;

/** Rectangle de l'arche (zone de toucher de la porte). */
export function doorwayBox(side: 'left' | 'right'): { x: number; y: number; w: number; h: number } {
  const x = side === 'left' ? -58 : WORLD_W + 58 - DOOR_W;
  return { x, y: DOOR_TOP, w: DOOR_W, h: FLOOR_TOP - DOOR_TOP };
}

/** Arche ouverte au bord de la pièce, avec un aperçu de la pièce voisine. */
export function drawDoorway(g: Graphics, side: 'left' | 'right', target: DoorTarget): void {
  const w = DOOR_W;
  const x0 = doorwayBox(side).x;
  const x1 = x0 + w;
  const top = DOOR_TOP;
  const r = w / 2;
  const arch = (gg: Graphics): Graphics =>
    gg
      .moveTo(x0, FLOOR_TOP)
      .lineTo(x0, top + r)
      .arc(x0 + r, top + r, r, Math.PI, Math.PI * 2)
      .lineTo(x1, FLOOR_TOP);
  if (target.kind === 'indoor') {
    arch(g).closePath().fill(shade(target.wall.base, 0.1));
    g.rect(x0, FLOOR_TOP - 34, w, 34).fill(shade(target.floor.base, 0.08));
  } else {
    arch(g).closePath().fill(0xbfe2f5);
    g.rect(x0, 470, w, FLOOR_TOP - 470).fill(0xbfe3b4);
    g.circle(x0 + w * 0.6, 470, 36).fill(0xa9d69c);
  }
  const inner = side === 'left' ? x1 - 22 : x0;
  g.rect(inner, top + 30, 22, FLOOR_TOP - top - 30).fill({ color: 0x5b4b6b, alpha: 0.08 });
  arch(g).stroke(line(0xfffbf6, 20, 1));
  arch(g).stroke(line(0xd9cfe0, 2.4, 0.9));
  // Battant ouvert, plaqué contre le mur.
  const leafX = side === 'left' ? x1 + 12 : x0 - 40;
  g.moveTo(leafX, top + 64)
    .lineTo(leafX + 28, top + 52)
    .lineTo(leafX + 28, FLOOR_TOP - 6)
    .lineTo(leafX, FLOOR_TOP + 4)
    .closePath();
  paint(g, 0xf3e2cf, { width: 2.4 });
  g.circle(leafX + 14, top + 130, 8)
    .fill(0xc9e4f6)
    .stroke(line(0xd9c7ae, 1.8));
}

export interface RoomDecor {
  back: Container;
  glow: Container | null;
}

function bunting(g: Graphics): void {
  const colors = [0xf8c9d8, 0xd8ccf0, 0xc9e4f6, 0xf9c6a8, 0xffe9a8];
  const swags = [
    { x0: 150, x1: 790 },
    { x0: 810, x1: 1450 },
  ];
  let k = 0;
  for (const s of swags) {
    const mid = (s.x0 + s.x1) / 2;
    g.moveTo(s.x0, 46)
      .quadraticCurveTo(mid, 110, s.x1, 46)
      .stroke(line(0xd9c7ae, 2.4, 1));
    for (let i = 1; i < 10; i++) {
      const t = i / 10;
      const x = (1 - t) ** 2 * s.x0 + 2 * (1 - t) * t * mid + t * t * s.x1;
      const y = (1 - t) ** 2 * 46 + 2 * (1 - t) * t * 110 + t * t * 46;
      const c = colors[k % colors.length] as number;
      g.moveTo(x - 18, y)
        .lineTo(x + 18, y)
        .lineTo(x, y + 34)
        .closePath();
      paint(g, c, { width: 2 });
      k++;
    }
  }
}

function pendantLamp(back: Graphics, x: number, shadeColor: number): Container {
  // Abat-jour haut placé : il ne doit pas toucher les objets accrochés au mur.
  const y = -58;
  back
    .moveTo(x, BLEED_TOP)
    .lineTo(x, 120 + y)
    .stroke(line(0xb9a5c9, 2.4, 1));
  back
    .moveTo(x - 58, 186 + y)
    .quadraticCurveTo(x - 54, 120 + y, x, 118 + y)
    .quadraticCurveTo(x + 54, 120 + y, x + 58, 186 + y)
    .closePath();
  paint(back, shadeColor, { width: 2.8 });
  back
    .moveTo(x - 58, 186 + y)
    .quadraticCurveTo(x, 196 + y, x + 58, 186 + y)
    .stroke(line(lighten(shadeColor, 0.4), 4, 1));
  back
    .circle(x, 192 + y, 9)
    .fill(0xfff6d6)
    .stroke(line(0xe8d6a8, 1.6));
  back
    .moveTo(x - 38, 168 + y)
    .quadraticCurveTo(x - 34, 138 + y, x - 14, 130 + y)
    .stroke(line(0xffffff, 3, 0.5));
  const light = new Container();
  const halo = new Graphics();
  glow(halo, x, 230 + y, 210, 150, 0xffe2b8, 0.6, 10);
  glow(halo, x, 196 + y, 70, 40, 0xfff6d6, 0.8, 6);
  light.addChild(halo);
  return light;
}

function kitchenShelf(g: Graphics): void {
  g.roundRect(330, 330, 300, 14, 6);
  paint(g, 0xf3e2cf, { width: 2.4 });
  for (const x of [360, 600])
    g.moveTo(x, 344)
      .lineTo(x + 12, 364)
      .stroke(line(0xd9c7ae, 4, 1));
  const jars = [
    { x: 380, h: 56, lid: 0xf4b6c2, fill: 0xfde7dc },
    { x: 440, h: 70, lid: 0xcdebdd, fill: 0xfff1c2 },
    { x: 500, h: 50, lid: 0xd8ccf0, fill: 0xf8c9d8 },
  ];
  for (const j of jars) {
    g.roundRect(j.x - 22, 330 - j.h, 44, j.h, 10);
    paint(g, 0xffffff, { outline: 0xcfc3dc, width: 2.2, alpha: 0.85 });
    g.roundRect(j.x - 18, 330 - j.h * 0.6, 36, j.h * 0.6 - 4, 7).fill(j.fill);
    g.roundRect(j.x - 24, 322 - j.h, 48, 12, 5);
    paint(g, j.lid, { width: 2 });
  }
  g.roundRect(560, 290, 40, 40, 10);
  paint(g, 0xf9c6a8, { width: 2.2 });
  for (const [dx, dy] of [
    [-12, -16],
    [0, -26],
    [12, -16],
  ] as const) {
    g.ellipse(580 + dx, 290 + dy, 8, 14);
    paint(g, 0xa9d69c, { width: 1.8 });
  }
}

/** Éléments propres à chaque pièce, pour qu'elles soient reconnaissables au premier coup d'œil. */
export function buildRoomDecor(roomId: RoomId): RoomDecor {
  const back = new Container();
  const g = new Graphics();
  back.addChild(g);
  let light: Container | null = null;
  switch (roomId) {
    case 'bedroom':
      bunting(g);
      break;
    case 'living': {
      drawOvalRug(g, 820, FLOOR_Y + 36, 260, 46, 0xfde7dc, 0xf9c6a8);
      light = pendantLamp(g, 540, 0xf9c6a8);
      break;
    }
    case 'kitchen':
      kitchenShelf(g);
      break;
    case 'garden':
      break;
  }
  return { back, glow: light };
}
