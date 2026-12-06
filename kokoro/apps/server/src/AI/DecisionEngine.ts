import {
  ACTIVITIES,
  type ActivityDef,
  type ActivityKind,
  BASE_NEED_RATES,
  type DayPhase,
  getItem,
  NEED_KEYS,
  type NeedKey,
  planTravel,
  ROOMS,
  type RoomId,
} from '@kokoro/shared';
import { dayPhaseAt, localHour, msUntilLocalHour } from '../lib/clock.ts';
import { clamp, type SeededRandom } from '../lib/rng.ts';
import type { SimActivity, SimObject, SimState } from '../simulation/types.ts';

/**
 * Moteur de décision « utilitaire », déterministe (graine + compteur) et sans appel IA :
 * le personnage choisit son activité selon ses besoins, sa personnalité, ses passions,
 * ses habitudes, ses émotions, l'heure et les objets de son monde.
 */

const PHASE_INDEX: Record<DayPhase, number> = { morning: 0, afternoon: 1, evening: 2, night: 3 };

/** Durée (minutes) pendant laquelle une activité récemment faite perd de son attrait. */
const SATIATION_MINUTES: Partial<Record<ActivityKind, number>> = {
  water_plants: 300,
  eat: 150,
  drink: 40,
  cook: 240,
  nap: 240,
  stargaze: 180,
  watch_clouds: 120,
  explore: 60,
  play: 75,
  read: 60,
  draw: 75,
  listen_music: 75,
  relax: 60,
  daydream: 50,
};

export interface Candidate {
  kind: ActivityKind;
  roomId: RoomId;
  objectId: string | null;
  x: number;
  score: number;
}

export interface DecisionContext {
  at: number;
  /** Activité imposée par un événement extérieur (cadeau à manger…), prioritaire. */
  forced?: { kind: ActivityKind; objectId: string | null } | undefined;
}

/** Heures de coucher/lever propres au tempérament (les énergiques se couchent plus tard). */
export function sleepWindow(state: SimState): { bedtime: number; wake: number } {
  const bedtime = 21.5 + state.traits.energy * 1.5;
  const wake = 7 + (1 - state.traits.energy) * 1.2;
  return { bedtime, wake };
}

export function isSleepTime(state: SimState, at: number): boolean {
  const hour = localHour(at, state.timezone);
  const { bedtime, wake } = sleepWindow(state);
  return hour >= bedtime || hour < wake;
}

export function chooseNextActivity(state: SimState, ctx: DecisionContext, rng: SeededRandom): SimActivity {
  const candidates = ctx.forced ? forcedCandidates(state, ctx.forced) : buildCandidates(state, ctx.at, rng);
  const pool = candidates.length > 0 ? candidates : [idleCandidate(state, rng)];
  // Softmax : la meilleure option domine, mais la curiosité laisse place à l'imprévu.
  const temperature = 0.35 + state.traits.curiosity * 0.35;
  const maxScore = Math.max(...pool.map((c) => c.score));
  const weights = pool.map((c) => Math.exp((c.score - maxScore) / temperature));
  const chosen = pool[rng.weighted(weights)] ?? pool[0];
  if (!chosen) throw new Error('Aucune activité candidate');
  return materialize(state, chosen, ctx.at, rng);
}

function forcedCandidates(state: SimState, forced: { kind: ActivityKind; objectId: string | null }): Candidate[] {
  const def = ACTIVITIES[forced.kind];
  const obj = forced.objectId ? state.objects.find((o) => o.id === forced.objectId) : undefined;
  if (obj) return [{ kind: forced.kind, roomId: obj.roomId, objectId: obj.id, x: standingX(obj, forced.kind), score: 10 }];
  const roomId = def.rooms.includes(state.activity.roomId) ? state.activity.roomId : (def.rooms[0] ?? 'living');
  return [{ kind: forced.kind, roomId, objectId: null, x: 0.5, score: 10 }];
}

export function buildCandidates(state: SimState, at: number, rng: SeededRandom): Candidate[] {
  const hour = localHour(at, state.timezone);
  const phase = dayPhaseAt(hour);
  const sleepTime = isSleepTime(state, at);
  const candidates: Candidate[] = [];
  for (const def of Object.values(ACTIVITIES)) {
    if (def.kind === 'idle') continue;
    if (def.kind === 'greet_user' && !canGreet(state, at, sleepTime)) continue;
    // La nuit, seul le sommeil a du sens (sauf observer les étoiles pour les grands curieux).
    if (sleepTime && def.kind !== 'sleep' && !(def.kind === 'stargaze' && state.traits.curiosity > 0.7 && hour < 23.5 && hour > 12)) continue;
    if (!sleepTime && def.kind === 'sleep' && state.needs.energy > 12) continue;
    // Une sieste n'a de sens que si l'on est un peu fatigué (sinon un tempérament calme ferait la sieste au réveil).
    if (def.kind === 'nap' && state.needs.energy > 65 && state.emotions.fatigue < 0.45) continue;
    if (def.forbiddenPhases.includes(phase) && !(def.kind === 'nap' && state.needs.energy < 20)) continue;

    const targets = targetsFor(state, def, rng);
    for (const target of targets) {
      const score = scoreActivity(state, def, target, phase, sleepTime);
      if (Number.isFinite(score)) candidates.push({ ...target, kind: def.kind, score });
    }
  }
  return candidates;
}

function canGreet(state: SimState, at: number, sleepTime: boolean): boolean {
  if (!state.userPresent || sleepTime) return false;
  if (state.flags.lastGreetAt && at - state.flags.lastGreetAt < 3 * 3_600_000) return false;
  return state.needs.social < 75;
}

type Target = Omit<Candidate, 'kind' | 'score'>;

function targetsFor(state: SimState, def: ActivityDef, rng: SeededRandom): Target[] {
  if (def.needsObject) {
    const usable = state.objects.filter((o) => o.usesLeft !== 0 && getItem(o.itemId).affords.includes(def.kind) && def.rooms.includes(o.roomId));
    // Pour limiter le coût, on ne garde que les 3 objets les plus attirants pour cette activité.
    return usable
      .map((o) => ({ o, appeal: objectAppeal(state, o) }))
      .sort((a, b) => b.appeal - a.appeal)
      .slice(0, 3)
      .map(({ o }) => ({ roomId: o.roomId, objectId: o.id, x: standingX(o, def.kind) }));
  }
  if (def.kind === 'greet_user') return [{ roomId: state.activity.roomId, objectId: null, x: 0.5 }];
  const rooms = def.rooms.includes(state.activity.roomId) ? [state.activity.roomId] : def.rooms;
  const roomId = rng.pick(rooms);
  return [{ roomId, objectId: null, x: rng.pick(ROOMS[roomId].idleSpots) }];
}

function objectAppeal(state: SimState, o: SimObject): number {
  const item = getItem(o.itemId);
  const interest = Object.entries(item.interests).reduce((s, [tag, w]) => s + (w ?? 0) * (state.interests[tag as keyof typeof state.interests] ?? 0), 0);
  const recentGift = o.giftedAt !== null && state.anchorAt - o.giftedAt < 3 * 86_400_000 ? 0.6 : 0;
  const novelty = o.timesUsed === 0 ? 0.3 * state.traits.curiosity : 0;
  return interest + recentGift + novelty + item.giftAppeal * 0.2;
}

/** Où se place le personnage pour utiliser un objet. */
export function standingX(o: SimObject, kind: ActivityKind): number {
  const slot = o.slotId
    ? Object.values(ROOMS)
        .flatMap((r) => r.slots)
        .find((s) => s.id === o.slotId)
    : undefined;
  if (!slot) return ROOMS[o.roomId].idleSpots[0] ?? 0.5;
  if (kind === 'sleep' || (kind === 'nap' && o.itemId === 'bed') || o.itemId === 'sofa') return slot.x;
  if (o.itemId === 'kitchen_table') return slot.x - 0.06;
  // Au chevalet, un peu plus de recul : la toile qui se remplit reste visible à côté du personnage.
  const gap = o.itemId === 'easel' ? 0.12 : 0.08;
  const offset = slot.x > 0.82 ? -gap : gap;
  return clamp(slot.x + offset, 0.06, 0.94);
}

export function scoreActivity(state: SimState, def: ActivityDef, target: Target, phase: DayPhase, sleepTime: boolean): number {
  const hours = (def.duration[0] + def.duration[1]) / 2 / 60;
  let score = 0;

  // 1. Besoins : gain attendu pondéré par l'urgence (quadratique).
  for (const need of NEED_KEYS) {
    const rate = (def.needRates[need] ?? 0) + BASE_NEED_RATES[need];
    const current = state.needs[need];
    const gain = clamp(rate * hours, -current, 100 - current);
    score += (gain / 100) * urgency(need, current) * 4;
  }

  // 2. Personnalité.
  for (const [trait, weight] of Object.entries(def.traitAffinity)) {
    score += ((state.traits[trait as keyof typeof state.traits] ?? 0.5) - 0.5) * (weight ?? 0) * 1.4;
  }

  // 3. Passions et centres d'intérêt.
  if (def.interest) score += state.interests[def.interest] * 1.1 + (state.flags.passions.includes(def.interest) ? 0.4 : 0);

  // 4. Moment de la journée.
  if (def.preferredPhases.includes(phase)) score += 0.45;
  if (def.kind === 'sleep' && sleepTime) score += 6;

  // 5. Habitudes : les routines émergent de la répétition.
  const habit = state.habits[def.kind]?.[PHASE_INDEX[phase]] ?? 0;
  score += Math.min(0.8, Math.log1p(habit) * 0.22);

  // 6. Émotions.
  const e = state.emotions;
  if (def.kind === 'listen_music' || def.kind === 'relax') score += e.sadness * 0.8 + e.frustration * 0.4;
  if (def.kind === 'play' || def.kind === 'explore') score += e.excitement * 0.6 + e.frustration * 0.3;
  if (def.kind === 'read' || def.kind === 'explore' || def.kind === 'stargaze') score += e.curiosity * 0.6;
  if (def.kind === 'greet_user') score += e.loneliness * 2.2 + state.traits.sociability * 0.8 + state.affection / 100;
  if (def.kind === 'daydream') score += e.loneliness * 0.3 + e.serenity * 0.2;

  // 7. Objet : nouveauté et cadeaux récents attirent.
  if (target.objectId) {
    const obj = state.objects.find((o) => o.id === target.objectId);
    if (obj) score += objectAppeal(state, obj) * 0.5;
  }

  // 8. Variété et satiété : on n'arrose pas les plantes dix fois par jour.
  const recent = state.flags.recentKinds;
  if (recent[recent.length - 1] === def.kind) score -= 0.9;
  else if (recent.includes(def.kind)) score -= 0.25;
  const lastDone = state.flags.cooldowns[def.kind];
  const satiation = SATIATION_MINUTES[def.kind];
  if (lastDone !== undefined && satiation) {
    const elapsedMin = (state.anchorAt - lastDone) / 60_000;
    score -= 1.6 * Math.max(0, 1 - elapsedMin / satiation);
  }

  // 9. Coût du trajet.
  const distance = planTravel(state.activity.roomId, state.activity.x, target.roomId, target.x, 'walk').distance;
  score -= distance * 0.12;

  return score;
}

function urgency(need: NeedKey, value: number): number {
  const lack = (100 - value) / 100;
  const weight = need === 'hunger' || need === 'thirst' ? 1.3 : need === 'energy' ? 1.15 : 1;
  return weight * (0.4 + lack * lack * 4);
}

function idleCandidate(state: SimState, rng: SeededRandom): Candidate {
  const roomId = state.activity.roomId;
  return { kind: 'idle', roomId, objectId: null, x: rng.pick(ROOMS[roomId].idleSpots), score: 0 };
}

/** Transforme un choix en activité datée, trajet compris. */
export function materialize(state: SimState, c: Candidate, at: number, rng: SeededRandom): SimActivity {
  const def = ACTIVITIES[c.kind];
  const urgent = NEED_KEYS.some((n) => state.needs[n] < 15) || state.emotions.excitement > 0.7;
  const fromRoom = state.activity.roomId;
  const fromX = currentRestX(state);
  const sameSpot = fromRoom === c.roomId && Math.abs(fromX - c.x) < 0.01;
  const mode: 'walk' | 'run' = urgent || (def.kind === 'greet_user' && state.traits.energy > 0.55) ? 'run' : 'walk';
  const plan = planTravel(fromRoom, fromX, c.roomId, c.x, mode);
  const arriveAt = sameSpot ? at : at + plan.durationMs;
  let minutes = rng.range(def.duration[0], def.duration[1]);
  if (def.kind === 'sleep') {
    const { wake } = sleepWindow(state);
    const untilWake = msUntilLocalHour(arriveAt, state.timezone, wake + rng.range(-0.25, 0.4)) / 60_000;
    minutes = clamp(untilWake, 60, 11 * 60);
  }
  return {
    id: null,
    kind: c.kind,
    roomId: c.roomId,
    objectId: c.objectId,
    x: c.x,
    travel: sameSpot ? null : { fromRoom, fromX, departAt: at, arriveAt, mode },
    startedAt: arriveAt,
    endsAt: arriveAt + Math.round(minutes * 60_000),
  };
}

/** Position où se trouve le personnage à la fin de son activité courante. */
function currentRestX(state: SimState): number {
  return state.activity.x;
}
