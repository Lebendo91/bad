import type { AnimationKey } from '@kokoro/shared';
import type { ClipContext, Pose, PropPlacement } from '../rig/types';
import { clamp, easeInOut, easeOutBack, hop, lerp, osc, TAU } from '../util/math';
import { type AnimationClip, pose } from './clip';

/** Atténuation des amplitudes en mode « mouvement réduit ». */
const amp = (ctx: ClipContext, full = 1, reduced = 0.4): number => (ctx.reduced ? reduced : full);

/** Cycle aller-retour vers la bouche : 0 = au repos, 1 = à la bouche. */
function toMouth(t: number, period: number): number {
  const u = (t % period) / period;
  if (u < 0.22) return easeInOut(u / 0.22);
  if (u < 0.55) return 1;
  if (u < 0.75) return 1 - easeInOut((u - 0.55) / 0.2);
  return 0;
}

const idle: AnimationClip = {
  key: 'idle',
  pose: (t, ctx) => {
    const a = amp(ctx, 1, 0.5);
    return pose({
      breathe: 1 + 0.014 * osc(t, 3.2) * a,
      lean: 0.025 * osc(t, 5.5) * a,
      headTilt: 0.045 * osc(t, 5.5, 0.15) * a,
      armL: 0.1 + 0.03 * osc(t, 3.2) * a,
      armR: -0.1 - 0.03 * osc(t, 3.2) * a,
    });
  },
};

function locomotion(t: number, ctx: ClipContext, run: boolean): Pose {
  const period = run ? 0.4 : 0.64;
  const p = (t / period) * TAU;
  const s = Math.sin(p);
  const a = amp(ctx, 1, 0.45);
  const legSwing = run ? 0.45 : 0.26;
  const lift = run ? 12 : 7;
  return pose({
    y: ctx.reduced ? 0 : -(run ? 9 : 4.5) * Math.abs(Math.cos(p)),
    lean: run ? 0.13 : 0.05,
    turn: run ? 0.75 : 0.6,
    legL: legSwing * s * a,
    legR: -legSwing * s * a,
    legLiftL: Math.max(0, s) * lift * a,
    legLiftR: Math.max(0, -s) * lift * a,
    armL: (run ? 0.55 : 0.14) - (run ? 0.55 : 0.3) * s * a,
    armR: -(run ? 0.55 : 0.14) - (run ? 0.55 : 0.3) * s * a,
    armStretchL: run ? 0.82 : 1,
    armStretchR: run ? 0.82 : 1,
    headTilt: 0.03 * s * a,
    effects: run && !ctx.reduced ? ['dust'] : [],
  });
}

const walk: AnimationClip = { key: 'walk', pose: (t, ctx) => locomotion(t, ctx, false) };
const run: AnimationClip = { key: 'run', pose: (t, ctx) => locomotion(t, ctx, true) };

const sleep: AnimationClip = {
  key: 'sleep',
  pose: (t, ctx) => {
    const b = osc(t, 4.2) * amp(ctx, 1, 0.5);
    if (ctx.seat === 'bed') {
      return pose({ posture: 'lie', headTilt: -0.28 + 0.02 * b, eyes: 'closed', effects: ['zzz'] });
    }
    if (ctx.seat === 'sofa') {
      return pose({
        posture: 'slump',
        lean: 0.2,
        headTilt: 0.42 + 0.03 * b,
        headY: 5,
        breathe: 1 + 0.02 * b,
        armL: -0.3,
        armR: 0.42,
        armStretchL: 0.82,
        armStretchR: 0.82,
        eyes: 'closed',
        effects: ['zzz'],
      });
    }
    return pose({
      posture: 'sitFloor',
      lean: 0.12,
      headTilt: 0.36 + 0.03 * b,
      headY: 4,
      breathe: 1 + 0.02 * b,
      armL: -0.38,
      armR: 0.38,
      armStretchL: 0.8,
      armStretchR: 0.8,
      eyes: 'closed',
      effects: ['zzz'],
    });
  },
};

const wake: AnimationClip = {
  key: 'wake',
  pose: (t, ctx) => {
    const c = t % 3.4;
    const k = c < 0.8 ? easeInOut(c / 0.8) : c < 2.4 ? 1 : c < 3.1 ? 1 - easeInOut((c - 2.4) / 0.7) : 0;
    const shiver = c > 0.8 && c < 2.4 && !ctx.reduced ? 0.04 * osc(t, 0.25) : 0;
    return pose({
      armL: lerp(0.1, 2.25, k) + shiver,
      armR: lerp(-0.1, -2.25, k) - shiver,
      armStretchL: lerp(1, 1.18, k),
      armStretchR: lerp(1, 1.18, k),
      breathe: 1 + 0.06 * k,
      squash: ctx.reduced ? 1 : 1 + 0.04 * k,
      headTilt: -0.1 * k,
      legLiftL: 0,
      eyes: k > 0.35 ? 'closed' : 'auto',
      mouth: k > 0.35 ? 'yawn' : 'auto',
    });
  },
};

const joy: AnimationClip = {
  key: 'joy',
  pose: (t, ctx) => {
    const h = ctx.reduced ? 0 : hop(t, 0.56);
    const wave = osc(t, 0.56) * amp(ctx, 0.25, 0.1);
    return pose({
      y: -26 * h,
      squash: ctx.reduced ? 1 : 0.94 + 0.11 * h,
      armL: 2.15 + wave,
      armR: -2.15 - wave,
      armStretchL: 1.12,
      armStretchR: 1.12,
      legLiftL: 5 * h,
      legLiftR: 5 * h,
      headTilt: 0.07 * osc(t, 1.12) * amp(ctx),
      effects: ['sparkles'],
    });
  },
};

const sad: AnimationClip = {
  key: 'sad',
  pose: (t, ctx) =>
    pose({
      headTilt: 0.1 + 0.025 * osc(t, 6) * amp(ctx),
      headY: 8,
      lean: 0.035,
      breathe: 0.97 + 0.012 * osc(t, 4.6),
      armL: -0.14,
      armR: 0.14,
      armStretchL: 0.95,
      armStretchR: 0.95,
      lookY: 2.5,
      effects: ['gloom'],
    }),
};

const angry: AnimationClip = {
  key: 'angry',
  pose: (t, ctx) => {
    const st = ctx.reduced ? 0 : Math.max(0, Math.sin((t / 0.72) * TAU));
    return pose({
      legLiftR: 13 * st,
      x: ctx.reduced ? 0 : 1.4 * Math.sin(t * 46) * (1 - st),
      armL: 0.5 + 0.05 * osc(t, 0.36) * amp(ctx),
      armR: -0.5 - 0.05 * osc(t, 0.36) * amp(ctx),
      armStretchL: 0.85,
      armStretchR: 0.85,
      lean: -0.02,
      headTilt: -0.05,
      squash: 1 - 0.025 * st,
      effects: ['steam'],
    });
  },
};

const surprise: AnimationClip = {
  key: 'surprise',
  pose: (t, ctx) => {
    const c = t % 2.8;
    const j = ctx.reduced ? 0 : c < 0.34 ? Math.sin((c / 0.34) * Math.PI) : 0;
    const k = ctx.reduced ? 1 : clamp(easeOutBack(c / 0.28), 0, 1.15);
    return pose({
      y: -24 * j,
      lean: -0.06,
      armL: 1.25 * k,
      armR: -1.25 * k,
      armStretchL: 1.05,
      armStretchR: 1.05,
      legLiftL: 6 * j,
      legLiftR: 6 * j,
      headY: -3,
      effects: ['exclaim'],
    });
  },
};

const think: AnimationClip = {
  key: 'think',
  pose: (t, ctx) =>
    pose({
      armR: 2.35,
      armStretchR: 0.62,
      armL: -0.45,
      armStretchL: 0.8,
      headTilt: -0.1 + 0.035 * osc(t, 4.5) * amp(ctx),
      lookX: 3,
      lookY: -3.5,
      breathe: 1 + 0.01 * osc(t, 3.4),
      effects: ['thinkBubble'],
    }),
};

const talk: AnimationClip = {
  key: 'talk',
  pose: (t, ctx) => {
    const g = amp(ctx, 1, 0.45);
    return pose({
      armR: -0.3 - 0.5 * Math.max(0, osc(t, 1.7)) * g,
      armStretchR: 0.9,
      armL: 0.14 + 0.22 * Math.max(0, osc(t, 2.4, 0.4)) * g,
      headTilt: 0.05 * osc(t, 2.2) * g,
      headY: -1.5 * Math.abs(osc(t, 0.8)) * g,
      breathe: 1 + 0.01 * osc(t, 3),
      mouth: 'talk',
    });
  },
};

const eat: AnimationClip = {
  key: 'eat',
  pose: (t, ctx) => {
    if (ctx.activityKind === 'cook') {
      const s = ctx.reduced ? 0 : t * 5;
      return pose({
        armL: -0.75,
        armStretchL: 0.85,
        armR: 0.92 + 0.14 * Math.sin(s),
        armStretchR: 0.74 + 0.06 * Math.cos(s),
        headTilt: 0.06,
        lookY: 3,
        props: [
          { key: 'bowl', attach: 'handL', x: 2, y: 2 },
          { key: 'spoon', attach: 'handR', rot: 2.75 },
        ],
        effects: ['hearts'],
      });
    }
    const k = ctx.reduced ? 0.5 * (1 + osc(t, 4)) : toMouth(t, 2.6);
    const chewing = k < 0.2;
    if (ctx.itemId === 'onigiri') {
      return pose({
        armL: 0.12,
        armR: lerp(0.6, 2.45, k),
        armStretchR: lerp(0.82, 0.72, k),
        headTilt: 0.04 * k,
        mouth: chewing ? 'chew' : 'auto',
        props: [{ key: 'onigiri', attach: 'handR', y: -12, rot: lerp(0, -0.25, k) }],
      });
    }
    const plate: PropPlacement =
      ctx.itemId === 'strawberry_cake' ? { key: 'cakePlate', attach: 'handL', x: 2, y: -2 } : { key: 'bowl', attach: 'handL', x: 2, y: 2 };
    return pose({
      armL: -0.75,
      armStretchL: 0.85,
      armR: lerp(0.95, 2.5, k),
      armStretchR: lerp(0.75, 0.74, k),
      headTilt: 0.05 * k,
      lookY: lerp(3, 0, k),
      mouth: chewing ? 'chew' : 'auto',
      props: [plate, { key: ctx.itemId === 'strawberry_cake' ? 'fork' : 'spoon', attach: 'handR', rot: lerp(2.75, -0.25, k) }],
    });
  },
};

const drink: AnimationClip = {
  key: 'drink',
  pose: (t, ctx) => {
    const k = ctx.reduced ? 0.5 * (1 + osc(t, 4)) : toMouth(t, 3.2);
    if (ctx.itemId === 'bubble_tea') {
      return pose({
        armR: lerp(0.62, 1.0, k),
        armStretchR: lerp(0.85, 0.94, k),
        armL: lerp(-0.4, -0.72, k),
        armStretchL: 0.86,
        headTilt: 0.05 * k,
        props: [{ key: 'bubbleTea', attach: 'handR', x: -7, y: lerp(4, -6, k) }],
      });
    }
    const cup = ctx.itemId === 'tea_set' ? 'teacup' : 'mug';
    return pose({
      armR: lerp(0.62, 2.35, k),
      armStretchR: lerp(0.85, 0.68, k),
      armL: 0.14,
      headTilt: -0.06 * k,
      props: [{ key: cup, attach: 'handR', x: lerp(-2, -10, k), y: lerp(-6, -10, k), rot: lerp(0, -0.55, k) }],
    });
  },
};

const read: AnimationClip = {
  key: 'read',
  pose: (t, ctx) =>
    pose({
      armL: 0.25,
      armR: -0.25,
      armStretchL: 0.62,
      armStretchR: 0.62,
      headTilt: 0.04 * osc(t, 5) * amp(ctx),
      headY: 4,
      lookY: 3.5,
      breathe: 1 + 0.01 * osc(t, 3.4),
      props: [{ key: 'book', attach: 'chest', y: -5 + osc(t, 3) * amp(ctx, 1, 0), rot: 0.03 * osc(t, 7) }],
    }),
};

/**
 * Au chevalet, debout : la main droite tient le pinceau à hauteur de toile et trace de petites
 * touches, la gauche reste repliée ; le regard va de la toile au modèle imaginaire.
 */
function paintAtEasel(t: number, ctx: ClipContext): Pose {
  const s = ctx.reduced ? 0 : t;
  // Petites touches régulières, avec un temps de recul toutes les 6 secondes.
  const stepBack = !ctx.reduced && t % 6 > 5 ? 1 : 0;
  // Bras levé vers la toile et tendu au maximum : les bras du chibi sont courts, et la toile est
  // plus haute que l'épaule. Le pinceau prolonge le geste jusqu'à la toile.
  return pose({
    turn: 0.55,
    armR: -2.0 + 0.14 * Math.sin(s * 7) + 0.3 * stepBack,
    armStretchR: 1.15 + 0.05 * Math.cos(s * 9),
    armL: 0.55,
    armStretchL: 0.7,
    lean: 0.08 - 0.08 * stepBack,
    headTilt: 0.04 + 0.05 * stepBack,
    lookX: 4,
    lookY: -3 + 2 * stepBack,
    breathe: 1 + 0.01 * osc(t, 3.2),
    props: [{ key: 'brush', attach: 'handR', rot: -1.5 }],
  });
}

const draw: AnimationClip = {
  key: 'draw',
  pose: (t, ctx) => {
    if (ctx.itemId === 'easel') return paintAtEasel(t, ctx);
    const s = ctx.reduced ? 0 : t * 9;
    const tool = ctx.itemId === 'watercolor_set' ? 'brush' : 'pencil';
    return pose({
      armL: 0.34,
      armStretchL: 0.62,
      armR: 0.66 + 0.07 * Math.sin(s),
      armStretchR: 0.76 + 0.05 * Math.cos(s * 1.3),
      headTilt: 0.07,
      headY: 3,
      lookY: 3.5,
      props: [
        { key: 'sketchbook', attach: 'chest', x: -4, y: 4, rot: -0.1, phase: (t % 10) / 10 },
        { key: tool, attach: 'handR', rot: 0.55 },
      ],
    });
  },
};

/**
 * Observer de près : mains dans le dos, buste penché vers l'objet, la tête qui s'incline d'un
 * côté puis de l'autre ; de temps en temps, un petit hochement émerveillé.
 */
const observe: AnimationClip = {
  key: 'observe',
  pose: (t, ctx) => {
    const a = amp(ctx, 1, 0.35);
    const wonder = !ctx.reduced && t % 7 > 6.2;
    return pose({
      armL: -0.42,
      armR: 0.42,
      armStretchL: 0.82,
      armStretchR: 0.82,
      lean: 0.08 + 0.02 * osc(t, 4) * a,
      headTilt: 0.12 * osc(t, 6.5) * a,
      headY: 2 + (wonder ? -3 : 0),
      lookX: 3 + osc(t, 6.5, 0.2) * a,
      lookY: 1.5,
      breathe: 1 + 0.012 * osc(t, 3.4),
      effects: wonder ? ['sparkles'] : [],
    });
  },
};

const play: AnimationClip = {
  key: 'play',
  pose: (t, ctx) => {
    switch (ctx.itemId) {
      case 'ukulele':
        return strum(t, ctx, 'stand');
      case 'plush_bunny':
        return pose({
          armL: -0.55,
          armR: 0.55,
          armStretchL: 0.75,
          armStretchR: 0.75,
          lean: 0.06 * osc(t, 2.4) * amp(ctx),
          headTilt: 0.12 * osc(t, 2.4) * amp(ctx),
          props: [{ key: 'plush', attach: 'chest', y: 8 }],
          effects: ['hearts'],
        });
      case 'kite':
        return pose({
          armR: -2.0,
          armStretchR: 1.05,
          armL: 0.3 + 0.15 * osc(t, 1.6) * amp(ctx),
          headTilt: -0.08,
          lookX: 3,
          lookY: -4,
          turn: 0.3,
          props: [{ key: 'kite', attach: 'handR' }],
        });
      case 'puzzle': {
        const k = ctx.reduced ? 0.5 : 0.5 + 0.5 * osc(t, 2.2);
        return pose({
          posture: 'sitFloor',
          armR: lerp(0.5, 0.95, k),
          armStretchR: 0.85,
          armL: -0.3,
          armStretchL: 0.8,
          headTilt: 0.1,
          lookY: 4,
          props: [
            { key: 'puzzleBoard', attach: 'ground', y: 8 },
            { key: 'puzzlePiece', attach: 'handR', y: 6 },
          ],
        });
      }
      default: {
        if (ctx.reduced) {
          return pose({ armR: -0.32, armStretchR: 0.9, props: [{ key: 'ball', attach: 'handR', y: 20 }] });
        }
        const u = (t % 0.8) / 0.8;
        const height = Math.abs(Math.cos(Math.PI * u));
        return pose({
          y: -3 * height,
          armR: -0.3 - 0.1 * height,
          armStretchR: 0.86 + 0.1 * (1 - height),
          armL: 0.2,
          lookX: 2.5,
          lookY: lerp(3.5, 1, height),
          turn: 0.2,
          props: [{ key: 'ball', attach: 'ground', x: 40, y: lerp(-18, -58, height), rot: t * 3 }],
        });
      }
    }
  },
};

function strum(t: number, ctx: ClipContext, posture: Pose['posture']): Pose {
  return pose({
    posture,
    armL: 1.15,
    armStretchL: 0.55,
    armR: 0.4 + 0.12 * Math.sin(ctx.reduced ? 0 : t * 12),
    armStretchR: 0.92,
    headTilt: 0.1 * osc(t, 1.3) * amp(ctx),
    props: [{ key: 'ukulele', attach: 'chest', x: 4, y: 10, rot: -0.95 }],
    effects: ['notes'],
  });
}

const sit: AnimationClip = {
  key: 'sit',
  pose: (t, ctx) => {
    const posture = ctx.seat === 'sofa' ? 'sitSeat' : 'sitFloor';
    const music = ctx.activityKind === 'listen_music';
    if (music && ctx.itemId === 'ukulele') return strum(t, ctx, posture);
    const swing = posture === 'sitSeat' ? 0.16 * osc(t, 1.5) * amp(ctx) : 0;
    return pose({
      posture,
      armL: -0.42,
      armR: 0.42,
      armStretchL: 0.8,
      armStretchR: 0.8,
      headTilt: music ? 0.12 * osc(t, 1.25) * amp(ctx) : 0.03 * osc(t, 5) * amp(ctx),
      breathe: 1 + 0.012 * osc(t, 3.6),
      legL: swing,
      legR: -swing,
      effects: music ? ['notes'] : [],
    });
  },
};

const water: AnimationClip = {
  key: 'water',
  pose: (t, ctx) => {
    const u = (t % 4.2) / 4.2;
    const pouring = ctx.reduced || u < 0.78;
    return pose({
      armR: -1.05 + 0.06 * osc(t, 2.1) * amp(ctx),
      armStretchR: 1,
      armL: 0.16,
      turn: 0.35,
      lookX: 3,
      lookY: 2,
      lean: 0.03,
      props: [{ key: 'wateringCan', attach: 'handR', x: -6, y: 2, rot: pouring ? 0.32 : 0.04, phase: pouring ? 1 : 0 }],
    });
  },
};

/**
 * Registre des clips. Le type `Record<AnimationKey, …>` garantit à la compilation
 * que chaque animation du contrat partagé est implémentée.
 */
export const CLIPS: Record<AnimationKey, AnimationClip> = {
  idle,
  walk,
  run,
  sleep,
  wake,
  joy,
  sad,
  angry,
  surprise,
  think,
  talk,
  eat,
  drink,
  read,
  draw,
  observe,
  play,
  sit,
  water,
};

export function clipFor(key: AnimationKey): AnimationClip {
  return CLIPS[key] ?? CLIPS.idle;
}
