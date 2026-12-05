import { STARTER_PLACEMENTS, getItem, ROOMS, type RoomId, type Traits } from '@kokoro/shared';
import { baselineEmotions } from '../../src/AI/EmotionEngine.ts';
import { emptyFlags, type SimObject, type SimState } from '../../src/simulation/types.ts';

export const TRAITS_BALANCED: Traits = {
  shyness: 0.5,
  curiosity: 0.6,
  kindness: 0.6,
  humor: 0.5,
  energy: 0.5,
  sociability: 0.5,
  creativity: 0.6,
  sensitivity: 0.5,
};

export function starterObjects(): SimObject[] {
  return STARTER_PLACEMENTS.map((p, i) => {
    const roomId = (Object.values(ROOMS).find((r) => r.slots.some((s) => s.id === p.slotId))?.id ?? 'bedroom') as RoomId;
    return { id: `obj-${i}-${p.itemId}`, itemId: p.itemId, roomId, slotId: p.slotId, usesLeft: getItem(p.itemId).uses, timesUsed: 0, giftedAt: null };
  });
}

/** 2026-06-01 10:00 à Paris (UTC+2). */
export const T0 = Date.parse('2026-06-01T08:00:00Z');

export function makeState(overrides: Partial<SimState> = {}): SimState {
  const traits = overrides.traits ?? TRAITS_BALANCED;
  return {
    seed: 42,
    rngCounter: 0,
    pronoun: 'elle',
    timezone: 'Europe/Paris',
    traits,
    baselineTraits: traits,
    emotions: baselineEmotions(traits),
    needs: { hunger: 80, thirst: 80, energy: 80, fun: 70, social: 60 },
    interests: { reading: 0.4, drawing: 0.5, nature: 0.4, music: 0.3, cooking: 0.3, games: 0.3, stars: 0.3 },
    habits: {},
    flags: emptyFlags(),
    activity: { id: null, kind: 'idle', roomId: 'bedroom', objectId: null, x: 0.5, travel: null, startedAt: T0, endsAt: T0 },
    lastSimulatedAt: T0,
    anchorAt: T0,
    objects: starterObjects(),
    userPresent: false,
    affection: 10,
    ...overrides,
  };
}
