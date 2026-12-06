import {
  ACTIVITIES,
  type ActivityView,
  type Appearance,
  type ArtworkSubject,
  type ArtworkView,
  type CharacterView,
  creationFor,
  type Identity,
  RELATIONSHIP_TITLES,
  ROOM_LIST,
  type RoomView,
  relationshipLevel,
  type WorldView,
} from '@kokoro/shared';
import { computeMood } from '../AI/EmotionEngine.ts';
import type { Artwork, Relationship, Room } from '../generated/prisma/client.ts';
import { dayPhaseAt, localHour } from '../lib/clock.ts';
import { agree, resolveInclusive } from '../lib/grammar.ts';
import { snapshot } from '../simulation/SimulationEngine.ts';
import type { SimActivity, SimState } from '../simulation/types.ts';
import type { LoadedCharacter } from './CharacterStore.ts';

/** Conversion de l'état interne vers les vues envoyées au client (aucune donnée technique). */

export function toActivityView(a: SimActivity, state: Pick<SimState, 'pronoun' | 'seed'>): ActivityView {
  const def = ACTIVITIES[a.kind];
  const { pronoun } = state;
  return {
    id: a.id ?? 'pending',
    kind: a.kind,
    label: resolveInclusive(def.label, pronoun),
    roomId: a.roomId,
    objectId: a.objectId,
    x: a.x,
    animation: def.animation,
    startedAt: new Date(a.startedAt).toISOString(),
    endsAt: new Date(a.endsAt).toISOString(),
    travel: a.travel
      ? {
          fromRoom: a.travel.fromRoom,
          fromX: a.travel.fromX,
          departAt: new Date(a.travel.departAt).toISOString(),
          arriveAt: new Date(a.travel.arriveAt).toISOString(),
          mode: a.travel.mode,
        }
      : null,
    // Le dessin en cours : la toile peut se remplir au fil de l'activité, avec le dessin qui sera enregistré.
    creation: a.kind === 'draw' ? creationFor(state.seed, a.startedAt) : null,
  };
}

export function toArtworkView(a: Artwork): ArtworkView {
  return { id: a.id, subject: a.subject as ArtworkSubject, seed: a.seed, title: a.title, itemId: a.itemId, createdAt: a.createdAt.toISOString() };
}

export function relationshipView(rel: Relationship | null, now: number) {
  const affection = rel?.affection ?? 5;
  const familiarity = rel?.familiarity ?? 0;
  const level = relationshipLevel(affection, familiarity);
  return {
    affection: round1(affection),
    trust: round1(rel?.trust ?? 5),
    familiarity: round1(familiarity),
    level,
    title: RELATIONSHIP_TITLES[level] ?? RELATIONSHIP_TITLES[0],
    daysTogether: rel ? Math.floor((now - rel.firstMetAt.getTime()) / 86_400_000) + 1 : 1,
    streakDays: rel?.streakDays ?? 0,
  };
}

export function toCharacterView(loaded: LoadedCharacter, now: number): CharacterView {
  const { character, state } = loaded;
  const current = snapshot(state, now);
  const mood = computeMood(current.emotions, state.pronoun);
  const activity = toActivityView(state.activity, state);
  const sleeping = (state.activity.kind === 'sleep' || state.activity.kind === 'nap') && now >= state.activity.startedAt;
  return {
    id: character.id,
    name: character.name,
    status: character.status === 'alive' ? 'alive' : 'egg',
    appearance: character.appearance as unknown as Appearance,
    identity: character.identity as unknown as Identity,
    traits: roundAll(state.traits),
    interests: roundAll(state.interests),
    emotions: roundAll(current.emotions),
    needs: roundAll(current.needs, 1),
    mood: sleeping ? { ...mood, expression: 'asleep', label: agree(state.pronoun, 'endormi', 'endormie', 'endormi·e') } : mood,
    activity,
    relationship: relationshipView(character.relationship, now),
    dayPhase: dayPhaseAt(localHour(now, state.timezone)),
    createdAt: character.createdAt.toISOString(),
    serverTime: new Date(now).toISOString(),
  };
}

export function toWorldView(
  rooms: (Room & { objects: { id: string; itemId: string; slotId: string | null; usesLeft: number | null; giftedAt: Date | null }[] })[],
  artworks: Artwork[],
): WorldView {
  const byKey = new Map(rooms.map((r) => [r.key, r]));
  return {
    rooms: ROOM_LIST.map((def) => {
      const room = byKey.get(def.id);
      const objects = room?.objects ?? [];
      return {
        id: def.id,
        name: def.name,
        wallpaper: room?.wallpaper ?? def.defaultWallpaper,
        floor: room?.floor ?? def.defaultFloor,
        objects: objects
          .filter((o): o is typeof o & { slotId: string } => o.slotId !== null)
          .map((o) => ({ id: o.id, itemId: o.itemId, roomId: def.id, slotId: o.slotId, usesLeft: o.usesLeft, gifted: o.giftedAt !== null })),
        stored: objects
          .filter((o) => o.slotId === null)
          .map((o) => ({ id: o.id, itemId: o.itemId, roomId: def.id, usesLeft: o.usesLeft, gifted: o.giftedAt !== null })),
      } satisfies RoomView;
    }),
    artworks: artworks.map(toArtworkView),
  };
}

function roundAll<T extends object>(values: T, digits = 3): T {
  const out = {} as Record<string, number>;
  for (const [k, v] of Object.entries(values)) out[k] = Math.round((v as number) * 10 ** digits) / 10 ** digits;
  return out as T;
}

const round1 = (v: number) => Math.round(v * 10) / 10;
