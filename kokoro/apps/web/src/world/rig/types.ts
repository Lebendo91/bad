import type { ActivityKind, Appearance, Expression } from '@kokoro/shared';
import type { Container } from 'pixi.js';

/** Objets tenus en main par le personnage pendant une animation. */
export type PropKey =
  | 'bowl'
  | 'spoon'
  | 'onigiri'
  | 'cakePlate'
  | 'fork'
  | 'mug'
  | 'teacup'
  | 'bubbleTea'
  | 'book'
  | 'sketchbook'
  | 'pencil'
  | 'brush'
  | 'ball'
  | 'wateringCan'
  | 'ukulele'
  | 'plush'
  | 'kite'
  | 'puzzlePiece'
  | 'puzzleBoard';

/** Effets flottants autour du personnage (non retournés avec lui). */
export type EffectKey = 'zzz' | 'sparkles' | 'exclaim' | 'thinkBubble' | 'notes' | 'steam' | 'gloom' | 'hearts' | 'dust';

export type Posture = 'stand' | 'sitFloor' | 'sitSeat' | 'lie' | 'slump';

export interface PropPlacement {
  key: PropKey;
  /** Point d'attache : main gauche/droite (à l'écran, regard vers la droite), torse ou sol (pieds). */
  attach: 'handL' | 'handR' | 'chest' | 'ground';
  x?: number;
  y?: number;
  rot?: number;
  scale?: number;
  /** Paramètre libre transmis à l'animation interne de l'objet (0..1). */
  phase?: number;
}

/**
 * Pose déclarative produite par un clip d'animation. Les angles sont en radians,
 * les distances en unités du monde, pour un personnage regardant vers la droite.
 */
export interface Pose {
  posture: Posture;
  x: number;
  /** Décalage vertical de tout le corps (négatif = vers le haut). */
  y: number;
  /** Inclinaison du haut du corps autour des hanches. */
  lean: number;
  /** Respiration : étirement vertical du torse. */
  breathe: number;
  /** Écrasement / étirement de tout le corps (1 = neutre). */
  squash: number;
  headTilt: number;
  headY: number;
  /** Rotation du visage vers la direction du regard (-1..1). */
  turn: number;
  /** Rotation des bras à l'épaule (0 = le long du corps). */
  armL: number;
  armR: number;
  /** Raccourcissement des bras (bras plié vers l'avant). */
  armStretchL: number;
  armStretchR: number;
  legL: number;
  legR: number;
  legLiftL: number;
  legLiftR: number;
  /** Décalage des pupilles. */
  lookX: number;
  lookY: number;
  mouth: 'auto' | 'talk' | 'chew' | 'yawn';
  eyes: 'auto' | 'closed';
  props: PropPlacement[];
  effects: EffectKey[];
}

/** Contexte fourni aux clips : tout ce qui dépend de l'état reçu, rien d'aléatoire. */
export interface ClipContext {
  reduced: boolean;
  activityKind: ActivityKind | null;
  /** Objet du catalogue utilisé par l'activité (ex. 'bed', 'onigiri'), null sinon. */
  itemId: string | null;
  /** Mobilier sur lequel s'installer, résolu depuis l'objet de l'activité. */
  seat: 'bed' | 'sofa' | null;
  /** Palette de l'objet utilisé, pour colorer les accessoires tenus. */
  itemPalette: [number, number] | null;
}

/**
 * Contrat d'un rig de personnage : ajouter un nouveau personnage revient à implémenter
 * cette interface ; les clips d'animation restent réutilisables.
 */
export interface CharacterRig {
  readonly view: Container;
  /** Repère au sommet de la tête, suivi par les bulles et les effets. */
  readonly headTop: Container;
  setAppearance(appearance: Appearance): void;
  setExpression(expression: Expression): void;
  setItemPalette(palette: [number, number] | null): void;
  applyPose(pose: Pose, timeSec: number, dtSec: number): void;
  setReducedMotion(reduced: boolean): void;
  destroy(): void;
}
