import { ACTIVITIES, type ActivityKind, BASE_NEED_RATES, creationFor, getItem, INTEREST_TAGS, NEED_KEYS, type Needs } from '@kokoro/shared';
import { chooseNextActivity } from '../AI/DecisionEngine.ts';
import { applyEmotionDeltas, evolveEmotions } from '../AI/EmotionEngine.ts';
import { applyExperience } from '../AI/PersonalityEngine.ts';
import { dayPhaseAt, localHour } from '../lib/clock.ts';
import { clamp, SeededRandom } from '../lib/rng.ts';
import { activityMemory } from './content.ts';
import type { Habits, Shareable, SimActivity, SimEvent, SimState } from './types.ts';

/**
 * Simulation événementielle : au lieu de « tiquer » chaque seconde, on saute d'une fin
 * d'activité à la suivante. Les besoins évoluent de façon linéaire par morceaux, les émotions
 * de façon exponentielle. Le rattrapage après une absence de plusieurs jours coûte donc
 * quelques centaines d'itérations, sans aucun appel IA.
 */

export const PASSION_THRESHOLD = 0.7;
/** Au-delà, l'absence n'est pas détaillée activité par activité (seule la dernière semaine l'est). */
export const MAX_DETAILED_CATCHUP_MS = 7 * 86_400_000;
const MAX_STEPS = 6000;
const PHASE_INDEX = { morning: 0, afternoon: 1, evening: 2, night: 3 } as const;

export interface AdvanceResult {
  state: SimState;
  events: SimEvent[];
  /** Durée réellement non détaillée lors d'une très longue absence (ms). */
  skippedMs: number;
}

export function advance(input: SimState, to: number): AdvanceResult {
  let state = structuredClone(input);
  const events: SimEvent[] = [];
  let skippedMs = 0;
  if (to <= state.lastSimulatedAt) return { state, events, skippedMs };

  if (to - state.anchorAt > MAX_DETAILED_CATCHUP_MS) {
    skippedMs = to - MAX_DETAILED_CATCHUP_MS - state.anchorAt;
    state = fastForward(state, to - MAX_DETAILED_CATCHUP_MS);
  }

  const rng = new SeededRandom(state.seed, state.rngCounter);
  let steps = 0;
  while (state.activity.endsAt <= to && steps < MAX_STEPS) {
    integrate(state, state.activity.endsAt);
    completeActivity(state, state.activity.endsAt, rng, events);
    startNext(state, state.activity.endsAt, rng, events);
    steps++;
  }
  // Pas d'intégration partielle ici : besoins et émotions ne sont « figés » qu'aux frontières
  // d'activités ou lors d'événements. Le résultat ne dépend donc pas de la fréquence d'appel.
  state.lastSimulatedAt = to;
  state.rngCounter = rng.counter;
  return { state, events, skippedMs };
}

/**
 * Interrompt l'activité courante (cadeau à déguster, réveil par l'utilisateur…) et en démarre
 * une nouvelle, éventuellement imposée.
 */
export function interrupt(input: SimState, at: number, forced?: { kind: ActivityKind; objectId: string | null }): AdvanceResult {
  const { state, events, skippedMs } = advance(input, at);
  integrate(state, at);
  const rng = new SeededRandom(state.seed, state.rngCounter);
  // L'activité interrompue compte au prorata du temps réalisé.
  if (at > state.activity.startedAt) completeActivity(state, at, rng, events, true);
  startNext(state, at, rng, events, forced);
  state.rngCounter = rng.counter;
  return { state, events, skippedMs };
}

/** Fige besoins et émotions à l'instant `at` (avant d'appliquer l'effet d'un événement). */
export function reanchor(input: SimState, at: number): SimState {
  const { state } = advance(input, at);
  integrate(state, at);
  return state;
}

/** Le personnage dort-il (nuit ou sieste) à cet instant ? Le trajet vers le lit n'est pas du sommeil. */
export function isAsleep(state: SimState, at: number): boolean {
  return (state.activity.kind === 'sleep' || state.activity.kind === 'nap') && at >= state.activity.startedAt;
}

/** Besoins et émotions « courants » à l'instant `at`, sans modifier l'état. */
export function snapshot(state: SimState, at: number): Pick<SimState, 'needs' | 'emotions'> {
  const copy: SimState = { ...state, needs: { ...state.needs }, emotions: { ...state.emotions } };
  integrate(copy, Math.max(at, state.anchorAt));
  return { needs: copy.needs, emotions: copy.emotions };
}

/** Variation des besoins et des émotions depuis l'ancre jusqu'à `to`, pour l'activité courante. */
export function integrate(state: SimState, to: number): void {
  const from = state.anchorAt;
  if (to <= from) return;
  const act = state.activity;
  const doingFrom = Math.max(from, act.startedAt);
  const doingHours = Math.max(0, to - doingFrom) / 3_600_000;
  const totalHours = (to - from) / 3_600_000;
  const def = ACTIVITIES[act.kind];
  const sleeping = act.kind === 'sleep' || act.kind === 'nap';
  const needs: Needs = { ...state.needs };
  for (const need of NEED_KEYS) {
    let base = BASE_NEED_RATES[need];
    // Le besoin social ne baisse pas pendant que l'utilisateur est là.
    if (need === 'social' && state.userPresent) base = 2;
    needs[need] = clamp(needs[need] + base * totalHours + (def.needRates[need] ?? 0) * doingHours, 0, 100);
  }
  state.needs = roundNeeds(needs);
  state.emotions = evolveEmotions(state.emotions, state.traits, state.needs, totalHours);
  if (sleeping) state.emotions = { ...state.emotions, excitement: Math.min(state.emotions.excitement, 0.2) };
  state.anchorAt = to;
  if (state.lastSimulatedAt < to) state.lastSimulatedAt = to;
}

function completeActivity(state: SimState, at: number, rng: SeededRandom, events: SimEvent[], interrupted = false): void {
  const act = state.activity;
  const def = ACTIVITIES[act.kind];
  const plannedMinutes = Math.max(1, (act.endsAt - act.startedAt) / 60_000);
  const minutes = Math.max(0, (Math.min(at, act.endsAt) - act.startedAt) / 60_000);
  const fraction = clamp(minutes / plannedMinutes, 0, 1);
  state.emotions = applyEmotionDeltas(state.emotions, def.emotionEffects, state.traits, fraction);

  // Passions : faire ce qu'on aime nourrit l'intérêt, d'autant plus si on y prend plaisir.
  if (def.interest && minutes > 0) {
    const before = state.interests[def.interest];
    // Rendements décroissants : plus la passion est forte, plus elle progresse lentement.
    const gain = ((0.012 * Math.min(minutes, 60)) / 30) * (0.6 + state.emotions.joy) * (1 - before) * 1.6;
    state.interests = { ...state.interests, [def.interest]: round(clamp(before + gain, 0, 1)) };
    if (before < PASSION_THRESHOLD && state.interests[def.interest] >= PASSION_THRESHOLD && !state.flags.passions.includes(def.interest)) {
      state.flags.passions = [...state.flags.passions, def.interest];
      events.push({ type: 'passion_discovered', interest: def.interest, at });
    }
  }
  decayInterests(state, minutes);

  // Habitudes : comptage par phase de la journée, avec un lent oubli des vieilles routines.
  const phase = dayPhaseAt(localHour(act.startedAt, state.timezone));
  state.habits = bumpHabit(state.habits, act.kind, PHASE_INDEX[phase]);
  state.flags.recentKinds = [...state.flags.recentKinds, act.kind].slice(-4);
  if (minutes > 0) state.flags.cooldowns = { ...state.flags.cooldowns, [act.kind]: at };
  state.traits = applyExperience(state.traits, state.baselineTraits, { type: 'activity', interest: def.interest, minutes });

  let itemId: string | null = null;
  const obj = act.objectId ? state.objects.find((o) => o.id === act.objectId) : undefined;
  if (obj) {
    itemId = obj.itemId;
    obj.timesUsed += 1;
    if (obj.usesLeft !== null && minutes > 0) {
      obj.usesLeft = Math.max(0, obj.usesLeft - 1);
      if (obj.usesLeft === 0) {
        state.objects = state.objects.filter((o) => o.id !== obj.id);
        events.push({ type: 'object_depleted', objectId: obj.id, itemId: obj.itemId, at });
      }
    }
  }
  if (act.kind === 'greet_user') state.flags.lastGreetAt = at;

  // Une création n'existe que si le dessin a été mené à son terme : une interruption ne produit rien.
  const artwork = !interrupted && act.kind === 'draw' && minutes > 0 ? creationFor(state.seed, act.startedAt) : null;

  // Souvenir personnel : seulement pour les activités marquantes, avec une part de hasard.
  // Une création terminée laisse toujours un souvenir (et l'envie de la montrer).
  let memory: string | null = null;
  let importance = 0;
  const interestBoost = def.interest ? state.interests[def.interest] : 0;
  const remembered = !interrupted && def.memorability > 0 && rng.chance(Math.min(0.9, def.memorability * (0.7 + interestBoost)));
  if (remembered || artwork) {
    const item = itemId ? getItem(itemId) : null;
    const m = activityMemory(act.kind, def.pastLabel, item && !item.fixed ? item.name : null, rng, artwork);
    memory = m.text;
    importance = round(clamp(0.25 + def.memorability * 0.5 + interestBoost * 0.2, 0, 1));
    if (m.shareKind) {
      const shareable: Shareable = { kind: m.shareKind, text: m.text, at, ...(artwork ? { artworkStartedAt: act.startedAt } : {}) };
      state.flags.shareables = [...state.flags.shareables, shareable].slice(-5);
      events.push({ type: 'shareable', shareable });
    }
  }
  events.push({
    type: 'activity_completed',
    activity: { ...act, endsAt: Math.min(at, act.endsAt) },
    itemId,
    minutes: round(minutes),
    at,
    memory,
    importance,
    artwork,
  });
}

function startNext(state: SimState, at: number, rng: SeededRandom, events: SimEvent[], forced?: { kind: ActivityKind; objectId: string | null }): void {
  const next: SimActivity = chooseNextActivity(state, { at, forced }, rng);
  state.activity = next;
  events.push({ type: 'activity_started', activity: next, at });
}

/** Très longue absence : on ramène l'état à un équilibre plausible sans détailler chaque activité. */
function fastForward(state: SimState, to: number): SimState {
  const next = structuredClone(state);
  const days = (to - state.anchorAt) / 86_400_000;
  next.needs = { hunger: 70, thirst: 70, energy: 75, fun: 45, social: 20 };
  next.emotions = { ...next.emotions, loneliness: Math.min(1, next.emotions.loneliness + 0.4), joy: Math.max(0, next.emotions.joy - 0.15) };
  next.traits = applyExperience(next.traits, next.baselineTraits, { type: 'absence', days });
  // Nouvelle activité (id null) : l'ancienne ligne d'historique sera clôturée à la sauvegarde.
  next.activity = { ...next.activity, id: null, travel: null, startedAt: to, endsAt: to, kind: 'idle', objectId: null };
  next.lastSimulatedAt = to;
  next.anchorAt = to;
  return next;
}

function bumpHabit(habits: Habits, kind: ActivityKind, phase: number): Habits {
  const next: Habits = {};
  for (const [k, counts] of Object.entries(habits) as [ActivityKind, [number, number, number, number]][]) {
    next[k] = counts.map((c) => round(c * 0.995)) as [number, number, number, number];
  }
  const current = next[kind] ?? [0, 0, 0, 0];
  current[phase] = round((current[phase] ?? 0) + 1);
  next[kind] = current;
  return next;
}

/** Les intérêts non pratiqués s'estompent très lentement (sans jamais disparaître). */
function decayInterests(state: SimState, minutes: number): void {
  const k = 1 - (0.0004 * Math.min(minutes, 120)) / 30;
  const interests = { ...state.interests };
  for (const tag of INTEREST_TAGS) interests[tag] = round(Math.max(0.05, interests[tag] * k));
  state.interests = interests;
}

const roundNeeds = (n: Needs): Needs => ({
  hunger: round(n.hunger, 2),
  thirst: round(n.thirst, 2),
  energy: round(n.energy, 2),
  fun: round(n.fun, 2),
  social: round(n.social, 2),
});
const round = (v: number, digits = 4): number => Math.round(v * 10 ** digits) / 10 ** digits;
