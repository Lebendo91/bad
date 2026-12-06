import { FLOORS, WALLPAPERS } from '@kokoro/shared';
import type { Graphics } from 'pixi.js';
import { BLEED_BOTTOM, BLEED_SIDE, BLEED_TOP, INK, WALL_BOTTOM, WORLD_W } from '../constants';
import { hex, lighten, mix, outlineOf } from '../util/color';
import { heart, line } from '../util/shapes';

const X0 = -BLEED_SIDE;
const X1 = WORLD_W + BLEED_SIDE;
export const FLOOR_TOP = WALL_BOTTOM + 20;

export interface WallColors {
  base: number;
  accent: number;
}

export function wallColors(key: string): WallColors {
  const w = WALLPAPERS[key] ?? WALLPAPERS.lavender_dots;
  return { base: hex(w?.base ?? '#E9E1F7'), accent: hex(w?.accent ?? '#D8CCF0') };
}

export function floorColors(key: string): WallColors {
  const f = FLOORS[key] ?? FLOORS.wood_light;
  return { base: hex(f?.base ?? '#EBD9C2'), accent: hex(f?.accent ?? '#DFC8AC') };
}

/** Papier peint sur toute la hauteur du mur, débord compris. */
export function drawWallpaper(g: Graphics, key: string): void {
  const pattern = WALLPAPERS[key]?.pattern ?? 'plain';
  const { base, accent } = wallColors(key);
  g.rect(X0, BLEED_TOP, X1 - X0, WALL_BOTTOM - BLEED_TOP).fill(base);
  switch (pattern) {
    case 'dots': {
      const step = 64;
      for (let row = 0, y = BLEED_TOP + 20; y < WALL_BOTTOM - 10; y += step * 0.75, row++) {
        for (let x = X0 + (row % 2 ? step / 2 : 0); x < X1; x += step) g.circle(x, y, 7);
      }
      g.fill(accent);
      for (let row = 0, y = BLEED_TOP + 44; y < WALL_BOTTOM - 10; y += step * 0.75, row++) {
        for (let x = X0 + 16 + (row % 2 ? step / 2 : 0); x < X1; x += step) g.circle(x, y, 2.4);
      }
      g.fill({ color: 0xffffff, alpha: 0.7 });
      break;
    }
    case 'stripes': {
      for (let x = X0; x < X1; x += 72) g.rect(x, BLEED_TOP, 30, WALL_BOTTOM - BLEED_TOP);
      g.fill(accent);
      for (let x = X0 + 51; x < X1; x += 72) g.rect(x, BLEED_TOP, 3, WALL_BOTTOM - BLEED_TOP);
      g.fill({ color: 0xffffff, alpha: 0.65 });
      break;
    }
    case 'tiles': {
      const s = 58;
      for (let y = WALL_BOTTOM - s; y > BLEED_TOP - s; y -= s) {
        for (let x = X0; x < X1; x += s) g.roundRect(x + 2.5, y + 2.5, s - 5, s - 5, 9);
      }
      g.fill(lighten(base, 0.35));
      for (let y = WALL_BOTTOM - s; y > BLEED_TOP - s; y -= s) {
        for (let x = X0; x < X1; x += s) g.roundRect(x + 2.5, y + 2.5, s - 5, s - 5, 9);
      }
      g.stroke(line(accent, 2.4, 0.9));
      for (let y = WALL_BOTTOM - s; y > BLEED_TOP - s; y -= s * 3) {
        for (let x = X0 + s; x < X1; x += s * 4) heart(g, x + s / 2, y + s / 2, 16);
      }
      g.fill({ color: 0xf8c9d8, alpha: 0.55 });
      break;
    }
    case 'wash': {
      // Lavis aquarelle : grandes taches pâles qui se chevauchent, bords adoucis par superposition.
      const blot = (i: number) => {
        const h = Math.sin(i * 12.9898) * 43758.5453;
        return h - Math.floor(h);
      };
      for (let i = 0; i < 26; i++) {
        const x = X0 + blot(i) * (X1 - X0);
        const y = -260 + blot(i + 100) * (WALL_BOTTOM + 200);
        const rx = 120 + blot(i + 200) * 180;
        const ry = rx * (0.45 + blot(i + 300) * 0.35);
        const c = i % 3 === 0 ? 0xf8dfe6 : i % 3 === 1 ? accent : 0xdcecf5;
        for (const [k, a] of [
          [1, 0.16],
          [0.78, 0.14],
          [0.55, 0.12],
        ] as const)
          g.ellipse(x, y, rx * k, ry * k).fill({ color: c, alpha: a });
      }
      // Bas du mur un peu plus soutenu, comme une couche de couleur posée à la brosse.
      g.rect(X0, 430, X1 - X0, WALL_BOTTOM - 430).fill({ color: accent, alpha: 0.55 });
      g.moveTo(X0, 432);
      for (let x = X0; x < X1; x += 60) g.quadraticCurveTo(x + 30, 426 + (blot(x) - 0.5) * 8, x + 60, 432);
      g.stroke(line(lighten(accent, 0.4), 3, 0.9));
      break;
    }
    case 'hearts': {
      const step = 84;
      for (let row = 0, y = BLEED_TOP + 30; y < WALL_BOTTOM - 20; y += step * 0.7, row++) {
        for (let x = X0 + (row % 2 ? step / 2 : 0); x < X1; x += step) heart(g, x, y, 20);
      }
      g.fill(accent);
      break;
    }
    default: {
      // Uni : soubassement plus soutenu et cimaise blanche pour éviter un mur vide.
      g.rect(X0, 400, X1 - X0, WALL_BOTTOM - 400).fill(accent);
      g.rect(X0, 392, X1 - X0, 12).fill(0xfffbf6);
      g.moveTo(X0, 404)
        .lineTo(X1, 404)
        .stroke(line(outlineOf(accent), 2, 0.5));
      for (let x = X0 + 40; x < X1; x += 160) g.roundRect(x, 430, 120, 140, 14);
      g.stroke(line(lighten(accent, 0.45), 3, 0.8));
    }
  }
  g.rect(X0, WALL_BOTTOM - 26, X1 - X0, 26).fill({ color: INK, alpha: 0.04 });
}

/** Plinthe crème entre le mur et le sol. */
export function drawBaseboard(g: Graphics, wallAccent: number): void {
  g.rect(X0, WALL_BOTTOM, X1 - X0, FLOOR_TOP - WALL_BOTTOM).fill(0xfffbf6);
  g.moveTo(X0, WALL_BOTTOM)
    .lineTo(X1, WALL_BOTTOM)
    .stroke(line(mix(wallAccent, INK, 0.3), 2.4, 0.7));
  g.moveTo(X0, FLOOR_TOP)
    .lineTo(X1, FLOOR_TOP)
    .stroke(line(0xe6dccf, 2, 0.9));
}

export function drawFloor(g: Graphics, key: string): void {
  const { base, accent } = floorColors(key);
  const h = BLEED_BOTTOM - FLOOR_TOP;
  g.rect(X0, FLOOR_TOP, X1 - X0, h).fill(base);
  if (key.startsWith('wood') || key === 'painted_boards') {
    const plank = 36;
    for (let row = 0, y = FLOOR_TOP + plank; y < BLEED_BOTTOM; y += plank, row++) {
      g.moveTo(X0, y).lineTo(X1, y);
      for (let x = X0 + ((row * 97) % 240); x < X1; x += 240) g.moveTo(x, y - plank + 4).lineTo(x, y - 4);
    }
    g.stroke(line(accent, 2.4, 1));
    for (let y = FLOOR_TOP + plank + 3; y < BLEED_BOTTOM; y += plank) g.moveTo(X0, y).lineTo(X1, y);
    g.stroke(line(0xffffff, 1.4, 0.35));
    if (key === 'painted_boards') {
      // Taches de peinture tombées du pinceau (positions fixes, couleurs de la palette).
      const colors = [0xf6b9c9, 0xa9cdeb, 0xfbe3a1, 0xbfe5d2, 0xd8ccf0];
      for (let i = 0; i < 40; i++) {
        const u = Math.sin(i * 78.233) * 43758.5453;
        const v = Math.sin(i * 39.425) * 24634.6345;
        const x = X0 + (u - Math.floor(u)) * (X1 - X0);
        const y = FLOOR_TOP + 30 + (v - Math.floor(v)) * 300;
        const r = 3 + (i % 4) * 2;
        g.ellipse(x, y, r * 1.5, r * 0.7).fill({ color: colors[i % colors.length] ?? 0xf6b9c9, alpha: 0.75 });
        if (i % 3 === 0) g.circle(x + r * 2.2, y - 2, r * 0.35).fill({ color: colors[i % colors.length] ?? 0xf6b9c9, alpha: 0.7 });
      }
    }
  } else if (key.startsWith('checker')) {
    const s = 64;
    const sh = 42;
    for (let row = 0, y = FLOOR_TOP; y < BLEED_BOTTOM; y += sh, row++) {
      for (let col = 0, x = X0; x < X1; x += s, col++) if ((row + col) % 2 === 0) g.rect(x, y, s, sh);
    }
    g.fill(accent);
  } else {
    // Moquette : petits points doux.
    for (let row = 0, y = FLOOR_TOP + 14; y < BLEED_BOTTOM; y += 22, row++) {
      for (let x = X0 + (row % 2 ? 14 : 0); x < X1; x += 28) g.circle(x, y, 2.2);
    }
    g.fill({ color: accent, alpha: 0.9 });
  }
  g.rect(X0, FLOOR_TOP, X1 - X0, 26).fill({ color: INK, alpha: 0.05 });
}

/** Tapis ovale décoratif posé au sol (dessiné avec le sol, sous le personnage). */
export function drawOvalRug(g: Graphics, x: number, y: number, rx: number, ry: number, fill: number, border: number): void {
  g.ellipse(x, y, rx, ry)
    .fill(border)
    .stroke(line(outlineOf(border), 2.4, 0.7));
  g.ellipse(x, y, rx - 12, ry - 7).fill(fill);
  g.ellipse(x, y, rx - 22, ry - 12).stroke(line(border, 2, 0.6));
}
