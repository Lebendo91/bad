import type { Graphics } from 'pixi.js';
import { line } from '../util/shapes';
import { RIG } from './geometry';
import type { RigPalette } from './palette';

/** Robe trapèze avec col claudine et petit nœud, en coordonnées du rig. */
export function drawTorso(g: Graphics, p: RigPalette): void {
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

/** Bras : manche bouffante + avant-bras ; la main est un objet séparé pour ne pas être écrasée. */
export function drawArm(g: Graphics, p: RigPalette): void {
  const w = RIG.armWidth;
  g.roundRect(-w / 2, 2, w, RIG.armLength - 2, w / 2)
    .fill(p.skin)
    .stroke(line(p.skinLine, 2.4, 0.8));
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
