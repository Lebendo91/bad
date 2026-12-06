import type { AnimationKey } from '@kokoro/shared';
import type { ClipContext, Pose } from '../rig/types';
import { lerp } from '../util/math';

/** Un clip : fonction pure du temps écoulé depuis son début et du contexte reçu. */
export interface AnimationClip {
  key: AnimationKey;
  pose(t: number, ctx: ClipContext): Pose;
}

export const neutralPose = (): Pose => ({
  posture: 'stand',
  x: 0,
  y: 0,
  lean: 0,
  breathe: 1,
  squash: 1,
  headTilt: 0,
  headY: 0,
  turn: 0,
  armL: 0.08,
  armR: -0.08,
  armStretchL: 1,
  armStretchR: 1,
  legL: 0,
  legR: 0,
  legLiftL: 0,
  legLiftR: 0,
  lookX: 0,
  lookY: 0,
  mouth: 'auto',
  eyes: 'auto',
  props: [],
  effects: [],
});

export const pose = (patch: Partial<Pose>): Pose => ({ ...neutralPose(), ...patch });

const NUMERIC_KEYS = [
  'x',
  'y',
  'lean',
  'breathe',
  'squash',
  'headTilt',
  'headY',
  'turn',
  'armL',
  'armR',
  'armStretchL',
  'armStretchR',
  'legL',
  'legR',
  'legLiftL',
  'legLiftR',
  'lookX',
  'lookY',
] as const satisfies readonly (keyof Pose)[];

/**
 * Fondu entre deux poses pour éviter les sauts au changement d'animation.
 * Posture, accessoires et effets basculent d'un coup : ils ne s'interpolent pas.
 */
export function blendPose(from: Pose, to: Pose, k: number): Pose {
  if (k >= 1 || from.posture !== to.posture) return to;
  const out: Pose = { ...to };
  for (const key of NUMERIC_KEYS) out[key] = lerp(from[key], to[key], k);
  return out;
}
