/**
 * Géométrie du rig chibi, en unités du monde, origine entre les pieds.
 * La tête occupe environ 55 % de la hauteur totale.
 */
export const RIG = {
  height: 286,
  headY: -196,
  headRx: 80,
  headRy: 74,
  neckY: -124,
  shoulderX: 26,
  shoulderY: -110,
  armLength: 40,
  armWidth: 17,
  handR: 10.5,
  hipX: 14,
  hipY: -44,
  legLength: 34,
  legWidth: 19,
  hemY: -38,
  /** Hauteur des hanches au-dessus du sol en posture debout. */
  sitDrop: 38,
} as const;

/** Position de la main au bout d'un bras tourné de `rot` et raccourci de `stretch`. */
export function handPosition(side: -1 | 1, rot: number, stretch: number): { x: number; y: number } {
  const len = RIG.armLength * stretch;
  return {
    x: side * RIG.shoulderX - Math.sin(rot) * len,
    y: RIG.shoulderY + Math.cos(rot) * len,
  };
}
