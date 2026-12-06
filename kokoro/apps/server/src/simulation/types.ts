import type { ActivityKind, CreationInProgress, Emotions, Interests, InterestTag, Needs, RoomId, Traits } from '@kokoro/shared';
import type { Pronoun } from '../lib/grammar.ts';

export interface SimObject {
  id: string;
  itemId: string;
  roomId: RoomId;
  /** null = rangé (dans le coffre de la pièce), toujours utilisable par le personnage. */
  slotId: string | null;
  usesLeft: number | null;
  timesUsed: number;
  giftedAt: number | null;
}

export interface SimTravel {
  fromRoom: RoomId;
  fromX: number;
  departAt: number;
  arriveAt: number;
  mode: 'walk' | 'run';
}

export interface SimActivity {
  /** Identifiant en base ; null tant que l'activité n'est pas persistée. */
  id: string | null;
  kind: ActivityKind;
  roomId: RoomId;
  objectId: string | null;
  x: number;
  travel: SimTravel | null;
  /** Début de la phase « en train de faire » (fin du trajet), en ms epoch. */
  startedAt: number;
  endsAt: number;
}

/** Fréquence des activités par phase de la journée (matin, après-midi, soir, nuit). */
export type Habits = Partial<Record<ActivityKind, [number, number, number, number]>>;

export interface SimFlags {
  passions: InterestTag[];
  recentKinds: ActivityKind[];
  cooldowns: Record<string, number>;
  lastConsolidationAt: number | null;
  lastGreetAt: number | null;
  /** Créations récentes (dessins, découvertes) que le personnage aimerait partager. */
  shareables: Shareable[];
}

export interface Shareable {
  kind: 'artwork' | 'discovery' | 'story' | 'passion' | 'cooking';
  text: string;
  at: number;
  /** Pour une création : début du dessin, qui identifie l'œuvre enregistrée. */
  artworkStartedAt?: number;
}

export interface SimState {
  seed: number;
  rngCounter: number;
  pronoun: Pronoun;
  timezone: string;
  traits: Traits;
  baselineTraits: Traits;
  emotions: Emotions;
  needs: Needs;
  interests: Interests;
  habits: Habits;
  flags: SimFlags;
  activity: SimActivity;
  /** Instant auquel `needs` et `emotions` sont figés (frontière d'activité ou événement). */
  anchorAt: number;
  /** Instant jusqu'auquel les décisions ont été calculées. */
  lastSimulatedAt: number;
  objects: SimObject[];
  /** L'utilisateur est-il actuellement connecté (influence le besoin social et les salutations). */
  userPresent: boolean;
  /** Niveau d'affection (0..100), utile pour certaines décisions. */
  affection: number;
}

export type SimEvent =
  | { type: 'activity_started'; activity: SimActivity; at: number }
  | {
      type: 'activity_completed';
      activity: SimActivity;
      itemId: string | null;
      minutes: number;
      at: number;
      memory: string | null;
      importance: number;
      /** Création réellement terminée (dessin mené à son terme), sinon null. */
      artwork: CreationInProgress | null;
    }
  | { type: 'object_depleted'; objectId: string; itemId: string; at: number }
  | { type: 'passion_discovered'; interest: InterestTag; at: number }
  | { type: 'shareable'; shareable: Shareable };

export const emptyFlags = (): SimFlags => ({
  passions: [],
  recentKinds: [],
  cooldowns: {},
  lastConsolidationAt: null,
  lastGreetAt: null,
  shareables: [],
});
