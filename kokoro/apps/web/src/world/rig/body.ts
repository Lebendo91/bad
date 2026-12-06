import type { OutfitStyle } from '@kokoro/shared';
import type { Graphics } from 'pixi.js';
import { line, softStar } from '../util/shapes';
import { RIG } from './geometry';
import type { RigPalette } from './palette';

/** Tenue selon sa coupe ; les personnages anciens n'ont pas de coupe : robe. */
export function drawTorso(g: Graphics, p: RigPalette, style: OutfitStyle = 'dress'): void {
  if (style === 'witch') drawWitchRobe(g, p);
  else if (style === 'smock') drawSmock(g, p);
  else drawDress(g, p);
}

/** Robe trapèze avec col claudine et petit nœud, en coordonnées du rig. */
function drawDress(g: Graphics, p: RigPalette): void {
  g.moveTo(-19, -127)
    .quadraticCurveTo(-30, -123, -31, -106)
    .bezierCurveTo(-36, -84, -48, -62, -51, -44)
    .quadraticCurveTo(0, -27, 51, -44)
    .bezierCurveTo(48, -62, 36, -84, 31, -106)
    .quadraticCurveTo(30, -123, 19, -127)
    .closePath()
    .fill(p.outfit)
    .stroke(line(p.outfitLine, 3));
  // Ombre douce sur un côté pour donner du volume.
  g.moveTo(30, -100)
    .bezierCurveTo(34, -80, 44, -62, 46, -48)
    .quadraticCurveTo(38, -42, 30, -41)
    .bezierCurveTo(34, -60, 30, -84, 30, -100)
    .closePath()
    .fill({ color: p.outfitShade, alpha: 0.55 });
  g.moveTo(-47, -48)
    .quadraticCurveTo(0, -33, 47, -48)
    .stroke(line(p.accent, 5, 0.9));
  for (const x of [-30, -15, 0, 15, 30]) g.circle(x, -36 - Math.abs(x) * 0.12, 2.2).fill({ color: 0xffffff, alpha: 0.7 });

  for (const s of [-1, 1]) {
    g.moveTo(0, -125)
      .quadraticCurveTo(s * 20, -129, s * 22, -114)
      .quadraticCurveTo(s * 12, -104, 0, -114)
      .closePath()
      .fill(0xfffbf6)
      .stroke(line(p.outfitLine, 2.2, 0.8));
  }
  for (const s of [-1, 1]) {
    g.moveTo(0, -113)
      .quadraticCurveTo(s * 9, -122, s * 12, -112)
      .quadraticCurveTo(s * 9, -103, 0, -113)
      .closePath();
  }
  g.fill(p.accent).stroke(line(p.accentLine, 1.8));
  g.circle(0, -113, 3.2).fill(p.accent).stroke(line(p.accentLine, 1.6));
}

/**
 * Petite robe de sorcière : longue robe évasée, col pointu en pèlerine, boutons étoiles
 * et ourlet festonné. La couleur reste celle de la tenue (violette pour la sorcière de départ).
 */
function drawWitchRobe(g: Graphics, p: RigPalette): void {
  // Robe évasée, un peu plus longue que la robe simple, ourlet en vagues douces.
  g.moveTo(-18, -127).quadraticCurveTo(-29, -122, -30, -104).bezierCurveTo(-36, -80, -52, -60, -56, -40);
  for (let i = 0; i < 4; i++) {
    const x0 = -56 + i * 28;
    g.quadraticCurveTo(x0 + 14, -30 + (i % 2) * 3, x0 + 28, -40);
  }
  g.bezierCurveTo(52, -60, 36, -80, 30, -104).quadraticCurveTo(29, -122, 18, -127).closePath().fill(p.outfit).stroke(line(p.outfitLine, 3));
  g.moveTo(31, -98)
    .bezierCurveTo(36, -78, 48, -60, 52, -44)
    .quadraticCurveTo(42, -38, 32, -38)
    .bezierCurveTo(36, -58, 31, -80, 31, -98)
    .closePath()
    .fill({ color: p.outfitShade, alpha: 0.6 });
  // Liseré de l'ourlet.
  g.moveTo(-53, -44);
  for (let i = 0; i < 4; i++) {
    const x0 = -53 + i * 26.5;
    g.quadraticCurveTo(x0 + 13, -35 + (i % 2) * 3, x0 + 26.5, -44);
  }
  g.stroke(line(p.accent, 3.2, 0.85));
  // Boutons étoiles au milieu.
  for (const y of [-98, -82, -66]) softStar(g, 0, y, 4.2, 0).fill(0xffe9a8).stroke(line(0xd9b45f, 1.4));
  // Pèlerine : col à deux pointes, d'une teinte plus soutenue.
  for (const s of [-1, 1]) {
    g.moveTo(0, -128)
      .quadraticCurveTo(s * 26, -131, s * 33, -116)
      .quadraticCurveTo(s * 26, -104, s * 11, -97)
      .quadraticCurveTo(s * 6, -108, 0, -112)
      .closePath()
      .fill(p.outfitShade)
      .stroke(line(p.outfitLine, 2.4));
    g.moveTo(s * 6, -122)
      .quadraticCurveTo(s * 18, -124, s * 24, -116)
      .stroke(line(0xffffff, 2, 0.35));
  }
  // Petite broche lune au col.
  g.circle(0, -113, 5.2).fill(0xffe9a8).stroke(line(0xd9b45f, 1.6));
  g.circle(2.2, -114.5, 4.2).fill(p.outfitShade);
}

/** Blouse de peintre ample avec poche et quelques taches de couleur. */
function drawSmock(g: Graphics, p: RigPalette): void {
  g.moveTo(-20, -127)
    .quadraticCurveTo(-32, -122, -33, -104)
    .bezierCurveTo(-38, -82, -48, -62, -50, -42)
    .quadraticCurveTo(0, -32, 50, -42)
    .bezierCurveTo(48, -62, 38, -82, 33, -104)
    .quadraticCurveTo(32, -122, 20, -127)
    .closePath()
    .fill(p.outfit)
    .stroke(line(p.outfitLine, 3));
  g.moveTo(31, -98)
    .bezierCurveTo(35, -78, 44, -60, 46, -46)
    .quadraticCurveTo(38, -40, 30, -40)
    .bezierCurveTo(34, -58, 30, -80, 31, -98)
    .closePath()
    .fill({ color: p.outfitShade, alpha: 0.55 });
  // Poche et col rond.
  g.roundRect(-24, -76, 20, 17, 5).fill(p.outfitShade).stroke(line(p.outfitLine, 2));
  g.moveTo(-20, -127).quadraticCurveTo(0, -112, 20, -127).stroke(line(p.outfitLine, 2.6));
  // Taches de peinture (déterministes).
  const spots: [number, number, number, number][] = [
    [18, -88, 4.2, 0xf6b9c9],
    [24, -70, 3, 0xa9cdeb],
    [-10, -56, 3.6, 0xfbe3a1],
    [8, -50, 2.6, 0xbfe5d2],
  ];
  for (const [x, y, r, c] of spots) g.ellipse(x, y, r * 1.2, r).fill({ color: c, alpha: 0.95 });
  g.circle(-14, -71, 3).fill(p.accent).stroke(line(p.accentLine, 1.2));
}

/** Bras : manche bouffante + avant-bras ; la main est un objet séparé pour ne pas être écrasée. */
export function drawArm(g: Graphics, p: RigPalette, style: OutfitStyle = 'dress'): void {
  const w = RIG.armWidth;
  g.roundRect(-w / 2, 2, w, RIG.armLength - 2, w / 2)
    .fill(p.skin)
    .stroke(line(p.skinLine, 2.4, 0.8));
  if (style === 'witch') {
    // Manche évasée qui retombe en cloche jusqu'au poignet.
    g.moveTo(-9, 0)
      .quadraticCurveTo(-12, 18, -15, RIG.armLength - 6)
      .quadraticCurveTo(0, RIG.armLength, 15, RIG.armLength - 6)
      .quadraticCurveTo(12, 18, 9, 0)
      .closePath()
      .fill(p.outfit)
      .stroke(line(p.outfitLine, 2.6));
    g.moveTo(-14, RIG.armLength - 8)
      .quadraticCurveTo(0, RIG.armLength - 2, 14, RIG.armLength - 8)
      .stroke(line(p.accent, 2.6, 0.9));
    return;
  }
  if (style === 'smock') {
    // Manche retroussée au-dessus du coude.
    g.roundRect(-11, -2, 22, 20, 9).fill(p.outfit).stroke(line(p.outfitLine, 2.4));
    g.roundRect(-11.5, 14, 23, 6, 3).fill(p.outfitShade).stroke(line(p.outfitLine, 1.8));
    return;
  }
  g.ellipse(0, 8, 13, 12).fill(p.outfit).stroke(line(p.outfitLine, 2.6));
  g.moveTo(-10, 15)
    .quadraticCurveTo(0, 19, 10, 15)
    .stroke(line(p.accent, 2.6, 0.9));
}

export function drawHand(g: Graphics, p: RigPalette): void {
  g.circle(0, 0, RIG.handR)
    .fill(p.skin)
    .stroke(line(p.skinLine, 2.4, 0.85));
  g.ellipse(-3, -3, 3, 2).fill({ color: 0xffffff, alpha: 0.35 });
}

export function drawLeg(g: Graphics, p: RigPalette): void {
  const w = RIG.legWidth;
  const len = RIG.legLength;
  g.roundRect(-w / 2, -2, w, len - 4, w / 2)
    .fill(p.skin)
    .stroke(line(p.skinLine, 2.4, 0.8));
  g.roundRect(-w / 2 + 0.5, len - 16, w - 1, 9, 4)
    .fill(0xfffbf6)
    .stroke(line(0xd9cfe0, 1.8, 0.9));
  g.ellipse(0, len - 4, 14.5, 9.5)
    .fill(p.shoe)
    .stroke(line(p.accentLine, 2.4));
  g.ellipse(-4, len - 7, 4.5, 2.4).fill({ color: 0xffffff, alpha: 0.45 });
}

export function drawSkull(g: Graphics, p: RigPalette): void {
  g.ellipse(0, 0, RIG.headRx, RIG.headRy)
    .fill(p.skin)
    .stroke(line(p.skinLine, 3, 0.8));
  g.ellipse(0, RIG.headRy - 18, RIG.headRx * 0.55, 12).fill({ color: p.skinShade, alpha: 0.12 });
}
