import type { Appearance } from '@kokoro/shared';
import { deepen, hex, lighten, mix, outlineOf, shade } from '../util/color';

/** Couleurs dérivées de l'apparence, calculées une fois par changement. */
export interface RigPalette {
  skin: number;
  skinShade: number;
  skinLine: number;
  hair: number;
  hairShade: number;
  hairLight: number;
  hairLine: number;
  brow: number;
  eye: number;
  eyeDark: number;
  eyeLight: number;
  lash: number;
  outfit: number;
  outfitShade: number;
  outfitLine: number;
  accent: number;
  accentLine: number;
  shoe: number;
  blush: number;
  mouth: number;
  mouthInside: number;
  tongue: number;
}

export function rigPalette(a: Appearance): RigPalette {
  const skin = hex(a.skinTone, 0xfde3d3);
  const hair = hex(a.hairColor, 0x8a6f9e);
  const eye = hex(a.eyeColor, 0x7a6bc4);
  const outfit = hex(a.outfitColor, 0xf4b6c2);
  const accent = hex(a.accentColor, 0xb9a5e3);
  return {
    skin,
    skinShade: mix(skin, 0xf2a7b5, 0.35),
    skinLine: mix(skin, 0x9a6f7f, 0.55),
    hair,
    hairShade: deepen(hair, 0.16),
    hairLight: lighten(hair, 0.42),
    hairLine: mix(deepen(hair, 0.18), 0x5b4b6b, 0.4),
    brow: mix(hair, 0x4a3a5a, 0.45),
    eye,
    eyeDark: mix(eye, 0x2e2440, 0.62),
    eyeLight: lighten(eye, 0.45),
    lash: 0x4a3a5a,
    outfit,
    outfitShade: shade(outfit, 0.14),
    outfitLine: outlineOf(outfit),
    accent,
    accentLine: outlineOf(accent),
    shoe: mix(accent, 0x6b5878, 0.25),
    blush: 0xf4a0b6,
    mouth: 0x8a4a62,
    mouthInside: 0xd9708f,
    tongue: 0xf6a5b5,
  };
}
