import { ACTIVITIES, ACTIVITY_KINDS, type ActivityKind, getItem, ITEMS, type RoomId } from '@kokoro/shared';
import { isSleepTime } from '../AI/DecisionEngine.ts';
import { dayPhaseAt, localHour } from '../lib/clock.ts';
import { interrupt, isAsleep } from './SimulationEngine.ts';
import type { SimEvent, SimState } from './types.ts';

/**
 * Intentions transmises par l'IA pendant une conversation (`<act:activité[:objet]>`).
 * L'IA choisit ; la simulation vérifie et exécute. Une intention n'est exécutée que si elle fait
 * partie de ce que le personnage peut réellement faire à cet instant ; sinon rien ne se passe et
 * la réponse le signale (jamais d'action présentée comme faite sans l'avoir été).
 */

export interface Intent {
  kind: ActivityKind;
  /** Identifiant d'objet du catalogue (« easel »), pas l'identifiant d'une instance. */
  itemId: string | null;
}

export interface PossibleAction {
  kind: ActivityKind;
  itemId: string | null;
  objectId: string | null;
  roomId: RoomId;
}

/** Activités que le personnage ne choisit pas en conversation (attente, salut à l'arrivée). */
const NOT_INTENDABLE = new Set<ActivityKind>(['idle', 'greet_user']);
const KIND_SET = new Set<string>(ACTIVITY_KINDS);
const INTENT_TAG = /^<act:([a-z_]+)(?::([a-z0-9_]+))?>$/;

/** Lit une balise d'intention ; renvoie null si elle ne désigne pas une activité ou un objet connus. */
export function parseIntentTag(tag: string): Intent | null {
  const match = INTENT_TAG.exec(tag);
  if (!match?.[1] || !KIND_SET.has(match[1])) return null;
  const itemId = match[2] ?? null;
  if (itemId !== null && !ITEMS[itemId]) return null;
  return { kind: match[1] as ActivityKind, itemId };
}

/**
 * Ce que le personnage peut faire maintenant, objet par objet. Mêmes règles de faisabilité que le
 * moteur de décision (heure, phase de la journée, fatigue, objets utilisables), sans préférence :
 * le choix revient à l'IA, qui joue le personnage.
 */
export function possibleActions(state: SimState, at: number): PossibleAction[] {
  if (isAsleep(state, at)) return [];
  const phase = dayPhaseAt(localHour(at, state.timezone));
  const sleepTime = isSleepTime(state, at);
  const here = state.activity.roomId;
  const actions: PossibleAction[] = [];
  for (const def of Object.values(ACTIVITIES)) {
    if (NOT_INTENDABLE.has(def.kind)) continue;
    // La nuit : dormir, ou regarder les étoiles.
    if (sleepTime && def.kind !== 'sleep' && def.kind !== 'stargaze') continue;
    if (def.kind === 'sleep' && !sleepTime && state.needs.energy > 25) continue;
    if (def.kind === 'nap' && state.needs.energy > 65 && state.emotions.fatigue < 0.45) continue;
    if (def.forbiddenPhases.includes(phase) && !(def.kind === 'nap' && state.needs.energy < 20) && !(sleepTime && def.kind === 'sleep')) continue;
    if (!def.needsObject) {
      actions.push({ kind: def.kind, itemId: null, objectId: null, roomId: def.rooms.includes(here) ? here : (def.rooms[0] ?? here) });
      continue;
    }
    const byItem = new Map<string, PossibleAction>();
    const usable = state.objects.filter((o) => o.usesLeft !== 0 && def.rooms.includes(o.roomId) && getItem(o.itemId).affords.includes(def.kind));
    // Un seul exemplaire par sorte d'objet, de préférence dans la pièce où se trouve le personnage.
    for (const o of [...usable].sort((a, b) => Number(b.roomId === here) - Number(a.roomId === here))) {
      if (!byItem.has(o.itemId)) byItem.set(o.itemId, { kind: def.kind, itemId: o.itemId, objectId: o.id, roomId: o.roomId });
    }
    actions.push(...byItem.values());
  }
  return actions;
}

/** Exécute l'intention si elle est faisable. Déjà en train de la faire : rien ne change, c'est fait. */
export function applyIntent(state: SimState, at: number, intent: Intent): { state: SimState; events: SimEvent[]; executed: boolean } {
  const current = state.activity;
  const currentItem = current.objectId ? state.objects.find((o) => o.id === current.objectId)?.itemId : null;
  if (current.kind === intent.kind && at < current.endsAt && (intent.itemId === null || intent.itemId === currentItem)) {
    return { state, events: [], executed: true };
  }
  const action = possibleActions(state, at).find((a) => a.kind === intent.kind && (intent.itemId === null || a.itemId === intent.itemId));
  if (!action) return { state, events: [], executed: false };
  const { state: next, events } = interrupt(state, at, { kind: action.kind, objectId: action.objectId });
  return { state: next, events, executed: true };
}
