import { randomUUID } from 'node:crypto';
import { ACTIVITIES, type ActivityKind, type BubbleView, ITEMS, type ItemDef, ROOMS, type RoomId, slotAccepts } from '@kokoro/shared';
import { buildCandidates, isSleepTime } from '../AI/DecisionEngine.ts';
import { applyEmotionDeltas, appraiseGift, type GiftAppraisal } from '../AI/EmotionEngine.ts';
import type { MemoryEngine } from '../AI/MemoryEngine.ts';
import { applyExperience } from '../AI/PersonalityEngine.ts';
import type { Db } from '../db.ts';
import type { User } from '../generated/prisma/client.ts';
import { HttpError } from '../http/errors.ts';
import { agree, type Pronoun } from '../lib/grammar.ts';
import { clamp, clamp01, SeededRandom } from '../lib/rng.ts';
import { giftBark, patBark, suggestionBark } from '../simulation/barks.ts';
import { interrupt, isAsleep, reanchor } from '../simulation/SimulationEngine.ts';
import type { SimEvent, SimObject, SimState } from '../simulation/types.ts';
import type { CharacterService } from './CharacterService.ts';
import type { LoadedCharacter } from './CharacterStore.ts';
import { consumeInventory } from './WorldService.ts';

export interface GiftOutcome {
  item: ItemDef;
  appraisal: GiftAppraisal;
  /** Réaction réflexe écrite : remplacée par une réplique générée si l'IA répond à temps. */
  bubble: BubbleView;
  sleeping: boolean;
  loaded: LoadedCharacter;
}

const PAT_COOLDOWN_MS = 90_000;

/**
 * Interactions directes de l'utilisateur. Chaque interaction suit le même chemin :
 * événement → évaluation selon la personnalité → émotions → conséquences dans le monde → réaction.
 */
export class InteractionService {
  constructor(
    private readonly db: Db,
    private readonly characters: CharacterService,
    private readonly memory: MemoryEngine,
  ) {}

  async gift(user: User, characterId: string, itemId: string): Promise<GiftOutcome> {
    const item = ITEMS[itemId];
    if (!item) throw new HttpError(404, 'unknown_item', 'Objet inconnu.');
    const owned = await this.db.inventoryItem.findUnique({ where: { userId_itemId: { userId: user.id, itemId } } });
    if (!owned || owned.quantity < 1) throw new HttpError(409, 'not_owned', "Tu n'as pas cet objet dans ton inventaire.");

    const { loaded, result } = await this.characters.mutate(characterId, async (current, now) => {
      let state = reanchor(current.state, now);
      const giftsToday = await this.db.event.count({ where: { characterId, type: 'gift', occurredAt: { gte: new Date(now - 86_400_000) } } });
      const appraisal = appraiseGift(item, {
        traits: state.traits,
        interests: state.interests,
        familiarity: current.character.relationship?.familiarity ?? 0,
        alreadyOwned: state.objects.filter((o) => o.itemId === itemId).length,
        giftsToday,
      });
      const sleeping = isAsleep(state, now);

      state.emotions = applyEmotionDeltas(state.emotions, appraisal.deltas, state.traits, sleeping ? 0.4 : 1);
      const interests = { ...state.interests };
      for (const [tag, gain] of Object.entries(appraisal.interestGain)) {
        const key = tag as keyof typeof interests;
        interests[key] = Math.round(clamp01(interests[key] + (gain ?? 0)) * 10_000) / 10_000;
      }
      state.interests = interests;
      state.traits = applyExperience(state.traits, state.baselineTraits, { type: 'gift', appeal: appraisal.appeal });
      state.affection = clamp(state.affection + appraisal.affectionGain, 0, 100);

      const object: SimObject = { id: randomUUID(), itemId, ...placementFor(state, item), usesLeft: item.uses, timesUsed: 0, giftedAt: now };
      state.objects = [...state.objects, object];

      // Le cadeau est essayé tout de suite (s'il est bien reçu et que le personnage est éveillé).
      let events: SimEvent[] = [];
      const firstUse = !sleeping && appraisal.category !== 'lukewarm' ? firstActivityFor(item) : null;
      if (firstUse) ({ state, events } = interrupt(state, now, { kind: firstUse, objectId: object.id }));

      const rng = new SeededRandom(state.seed, state.rngCounter);
      const bubble = sleeping
        ? patBark(state.traits, true, false, rng)
        : giftBark(item, appraisal.category, state.traits, state.pronoun, rng, appraisal.expression, appraisal.reaction);
      state.rngCounter = rng.counter;

      const valence = appraisal.category === 'lukewarm' ? 0.1 : appraisal.category === 'delighted' ? 0.8 : 0.5;
      return {
        state,
        events,
        result: { appraisal, bubble, sleeping },
        extra: async (tx) => {
          await consumeInventory(tx, user.id, itemId);
          await tx.relationship.update({
            where: { characterId },
            data: { affection: state.affection, trust: { increment: 0.3 }, familiarity: { increment: 0.5 }, giftsReceived: { increment: 1 } },
          });
          await tx.event.create({
            data: {
              characterId,
              type: 'gift',
              payload: { itemId, category: appraisal.category, appeal: appraisal.appeal },
              importance: 0.4 + appraisal.appeal * 0.4,
              occurredAt: new Date(now),
            },
          });
          await this.memory.store(
            characterId,
            {
              type: 'episodic',
              kind: 'gift',
              content: giftMemory(user.displayName, item, appraisal.category, state.pronoun),
              importance: 0.45 + appraisal.appeal * 0.4,
              valence,
              tags: ['cadeau', itemId, ...Object.keys(item.interests)],
              occurredAt: new Date(now),
            },
            tx,
          );
        },
      };
    });
    return { item, ...result, loaded };
  }

  async pat(characterId: string): Promise<{ bubble: BubbleView; loaded: LoadedCharacter }> {
    const { loaded, result } = await this.characters.mutate(characterId, async (current, now) => {
      const state = reanchor(current.state, now);
      const sleeping = isAsleep(state, now);
      const last = state.flags.cooldowns.pat ?? 0;
      const tooMuch = now - last < PAT_COOLDOWN_MS;
      if (sleeping) state.emotions = applyEmotionDeltas(state.emotions, { serenity: 0.03 }, state.traits);
      else if (tooMuch)
        state.emotions = applyEmotionDeltas(state.emotions, state.traits.sociability < 0.45 ? { frustration: 0.05 } : { joy: 0.01 }, state.traits);
      else state.emotions = applyEmotionDeltas(state.emotions, { joy: 0.05, loneliness: -0.07, serenity: 0.03 }, state.traits);
      const affectionGain = sleeping || tooMuch ? 0 : 0.2;
      state.affection = clamp(state.affection + affectionGain, 0, 100);
      state.flags.cooldowns = { ...state.flags.cooldowns, pat: now };
      const rng = new SeededRandom(state.seed, state.rngCounter);
      const bubble = patBark(state.traits, sleeping, tooMuch, rng);
      state.rngCounter = rng.counter;
      return {
        state,
        events: [],
        result: bubble,
        extra:
          affectionGain > 0 ? async (tx) => void (await tx.relationship.update({ where: { characterId }, data: { affection: state.affection } })) : undefined,
      };
    });
    return { bubble: result, loaded };
  }

  /**
   * Proposer une activité : le personnage accepte si l'idée lui plaît assez au regard de ses
   * besoins, de son humeur et de sa personnalité (et de son envie de faire plaisir). Avec
   * `objectId`, l'activité se fait avec cet objet-là (touché dans la scène).
   */
  async suggest(characterId: string, kind: ActivityKind, objectId?: string): Promise<{ bubble: BubbleView; accepted: boolean; loaded: LoadedCharacter }> {
    if (kind === 'idle' || kind === 'greet_user') throw new HttpError(400, 'invalid_activity', 'Activité impossible à proposer.');
    const { loaded, result } = await this.characters.mutate(characterId, async (current, now) => {
      if (objectId !== undefined) {
        const target = current.state.objects.find((o) => o.id === objectId);
        if (!target || !ITEMS[target.itemId]?.affords.includes(kind)) throw new HttpError(400, 'invalid_object', 'Cet objet ne permet pas cette activité.');
      }
      let state = reanchor(current.state, now);
      const rng = new SeededRandom(state.seed, state.rngCounter);
      let accepted = false;
      let events: SimEvent[] = [];
      if (!isAsleep(state, now) && !(kind === 'sleep' && !isSleepTime(state, now) && state.needs.energy > 25)) {
        const candidates = buildCandidates(state, now, rng);
        const best = Math.max(...candidates.map((c) => c.score), 0);
        const option = candidates.filter((c) => c.kind === kind && (objectId === undefined || c.objectId === objectId)).sort((a, b) => b.score - a.score)[0];
        const goodwill = 0.5 + state.traits.kindness * 0.6 + state.traits.sociability * 0.3 + (state.affection / 100) * 0.8;
        accepted = option !== undefined && option.score >= best - goodwill;
        if (accepted && option) {
          state.rngCounter = rng.counter;
          ({ state, events } = interrupt(state, now, { kind, objectId: option.objectId }));
        }
      }
      const barkRng = new SeededRandom(state.seed, Math.max(state.rngCounter, rng.counter));
      const bubble = isAsleep(current.state, now)
        ? patBark(state.traits, true, false, barkRng)
        : suggestionBark(accepted, state.traits, state.pronoun, barkRng);
      state.rngCounter = barkRng.counter;
      return { state, events, result: { bubble, accepted } };
    });
    return { ...result, loaded };
  }
}

/** Activité déclenchée par la découverte d'un cadeau. */
function firstActivityFor(item: ItemDef): ActivityKind | null {
  if (item.category === 'food' && item.affords.includes('eat')) return 'eat';
  if (item.category === 'drink' && item.affords.includes('drink')) return 'drink';
  return item.affords.find((k) => k !== 'explore' && ACTIVITIES[k].needsObject) ?? null;
}

/** Où ranger un cadeau : de préférence là où se trouve le personnage, sur un emplacement libre. */
function placementFor(state: SimState, item: ItemDef): { roomId: RoomId; slotId: string | null } {
  const rooms = [...item.rooms].sort((a, b) => Number(b === state.activity.roomId) - Number(a === state.activity.roomId));
  // Les consommables restent rangés : pas besoin d'encombrer un emplacement visible.
  if (item.uses === null) {
    for (const roomId of rooms) {
      const taken = new Set(state.objects.filter((o) => o.roomId === roomId && o.slotId).map((o) => o.slotId));
      const free = ROOMS[roomId].slots.find((slot) => !taken.has(slot.id) && slotAccepts(slot, item, roomId));
      if (free) return { roomId, slotId: free.id };
    }
  }
  return { roomId: rooms[0] ?? state.activity.roomId, slotId: null };
}

function giftMemory(displayName: string, item: ItemDef, category: GiftAppraisal['category'], pronoun: Pronoun): string {
  const g = (m: string, f: string) => agree(pronoun, m, f);
  const feeling = {
    delighted: `J'étais ${g('fou', 'folle')} de joie !`,
    happy: "Ça m'a fait très plaisir.",
    shy: `J'étais ${g('tout intimidé', 'toute intimidée')}, mais ${g('tellement content', 'tellement contente')}.`,
    lukewarm: 'Je ne sais pas trop quoi en penser.',
  }[category];
  return `${displayName} m'a offert « ${item.name} ». ${feeling}`;
}
