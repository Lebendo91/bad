import type { Accessory } from '@kokoro/shared';
import { Graphics } from 'pixi.js';
import { flower, line, softStar } from '../util/shapes';
import type { RigPalette } from './palette';

/**
 * Accessoires en coordonnées locales de la tête. `back` passe derrière la frange
 * (oreilles de chat), `front` par-dessus la coiffure.
 */
export interface AccessoryParts {
  back: Graphics | null;
  front: Graphics | null;
}

function ribbon(p: RigPalette): Graphics {
  const g = new Graphics();
  const c = p.accent;
  const o = p.accentLine;
  for (const s of [-1, 1]) {
    g.moveTo(0, 0)
      .bezierCurveTo(s * 10, -24, s * 36, -22, s * 32, 0)
      .bezierCurveTo(s * 36, 20, s * 10, 22, 0, 0)
      .closePath()
      .fill(c)
      .stroke(line(o, 2.6));
    g.moveTo(s * 8, -6)
      .quadraticCurveTo(s * 18, -12, s * 24, -6)
      .stroke(line(0xffffff, 2.2, 0.55));
    g.moveTo(s * 4, 6)
      .lineTo(s * 14, 30)
      .lineTo(s * 20, 24)
      .lineTo(s * 9, 4)
      .closePath()
      .fill(c)
      .stroke(line(o, 2.2));
  }
  g.roundRect(-7, -8, 14, 16, 6).fill(c).stroke(line(o, 2.4));
  g.position.set(60, -70);
  g.rotation = 0.38;
  return g;
}

function beret(p: RigPalette): Graphics {
  const g = new Graphics();
  const c = p.accent;
  const o = p.accentLine;
  // Béret posé de biais sur le sommet du crâne : dôme bouffant, bandeau assorti à la tenue.
  g.moveTo(-74, 6)
    .bezierCurveTo(-78, -30, -30, -54, 14, -52)
    .bezierCurveTo(56, -50, 84, -26, 76, 4)
    .quadraticCurveTo(0, 18, -74, 6)
    .closePath()
    .fill(c)
    .stroke(line(o, 2.8));
  g.moveTo(-70, 4)
    .quadraticCurveTo(0, 17, 72, 3)
    .stroke(line(p.outfit, 7, 1));
  g.moveTo(-70, 4)
    .quadraticCurveTo(0, 17, 72, 3)
    .stroke(line(p.outfitLine, 1.6, 0.5));
  g.roundRect(6, -62, 9, 13, 4).fill(c).stroke(line(o, 2.2));
  g.moveTo(-44, -26)
    .quadraticCurveTo(-24, -42, 2, -44)
    .stroke(line(0xffffff, 4.5, 0.55));
  g.position.set(14, -70);
  g.rotation = 0.2;
  return g;
}

function flowerPin(): Graphics {
  const g = new Graphics();
  for (const s of [-1, 1]) {
    g.ellipse(s * 15, 12, 10, 5)
      .fill(0xa9d69c)
      .stroke(line(0x7fae74, 1.8));
  }
  flower(g, 0, 0, 19, 0xfde2ea, 0xffd77a);
  g.circle(-2, -2, 2.4).fill({ color: 0xffffff, alpha: 0.85 });
  g.position.set(-64, -64);
  g.rotation = -0.3;
  return g;
}

function catEars(p: RigPalette): Graphics {
  const g = new Graphics();
  for (const s of [-1, 1]) {
    g.moveTo(s * 34, -60)
      .quadraticCurveTo(s * 46, -110, s * 66, -118)
      .quadraticCurveTo(s * 84, -96, s * 82, -52)
      .closePath()
      .fill(p.hair)
      .stroke(line(p.hairLine, 3));
    g.moveTo(s * 46, -66)
      .quadraticCurveTo(s * 54, -98, s * 66, -104)
      .quadraticCurveTo(s * 75, -88, s * 73, -62)
      .closePath()
      .fill(0xf8c9d8);
  }
  return g;
}

function starClip(): Graphics {
  const g = new Graphics();
  softStar(g, 0, 0, 14, 0.15).fill(0xffe08a).stroke(line(0xe0b04f, 2.4));
  g.circle(-3.5, -3.5, 2.6).fill({ color: 0xffffff, alpha: 0.8 });
  softStar(g, 20, 12, 7, -0.2).fill(0xfff1c2).stroke(line(0xe0b04f, 1.8));
  g.position.set(-50, -40);
  return g;
}

export function buildAccessory(kind: Accessory, p: RigPalette): AccessoryParts {
  switch (kind) {
    case 'none':
      return { back: null, front: null };
    case 'ribbon':
      return { back: null, front: ribbon(p) };
    case 'beret':
      return { back: null, front: beret(p) };
    case 'flower':
      return { back: null, front: flowerPin() };
    case 'cat_ears':
      return { back: catEars(p), front: null };
    case 'star_clip':
      return { back: null, front: starClip() };
  }
}
