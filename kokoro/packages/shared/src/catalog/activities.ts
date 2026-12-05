import type { ActivityKind, AnimationKey, DayPhase, EmotionKey, InterestTag, NeedKey, RoomId, TraitKey } from '../types.ts';

export interface ActivityDef {
  kind: ActivityKind;
  /** Libellé à la 3e personne, ex. « lit un livre ». */
  label: string;
  /** Libellé au passé à la 1re personne pour les souvenirs, ex. « j'ai lu ». */
  pastLabel: string;
  animation: AnimationKey;
  /** Pièces possibles quand l'activité ne dépend pas d'un objet. */
  rooms: RoomId[];
  /** L'activité exige un objet qui la permet (catalogue ITEMS.affords). */
  needsObject: boolean;
  /** Durée en minutes [min, max]. */
  duration: [number, number];
  /** Variation horaire des besoins, ajoutée à la décroissance de base. */
  needRates: Partial<Record<NeedKey, number>>;
  /** Variation d'émotions appliquée à la fin de l'activité (proportionnelle au temps réalisé). */
  emotionEffects: Partial<Record<EmotionKey, number>>;
  /** Affinité de la personnalité : poids appliqué à (trait - 0.5). */
  traitAffinity: Partial<Record<TraitKey, number>>;
  interest: InterestTag | null;
  preferredPhases: DayPhase[];
  forbiddenPhases: DayPhase[];
  /** Probabilité de laisser un souvenir personnel. */
  memorability: number;
}

const a = (d: ActivityDef): ActivityDef => d;

export const ACTIVITIES: Record<ActivityKind, ActivityDef> = {
  idle: a({ kind: 'idle', label: 'se repose un instant', pastLabel: 'je me suis posé·e un instant', animation: 'idle', rooms: ['bedroom', 'living', 'kitchen', 'garden'], needsObject: false, duration: [1, 4], needRates: {}, emotionEffects: {}, traitAffinity: {}, interest: null, preferredPhases: [], forbiddenPhases: [], memorability: 0 }),
  sleep: a({ kind: 'sleep', label: 'dort profondément', pastLabel: "j'ai dormi", animation: 'sleep', rooms: ['bedroom'], needsObject: true, duration: [360, 540], needRates: { hunger: 4, thirst: 7, energy: 22, fun: 9, social: 4 }, emotionEffects: { fatigue: -0.6, serenity: 0.2, frustration: -0.2 }, traitAffinity: {}, interest: null, preferredPhases: ['night'], forbiddenPhases: ['morning', 'afternoon'], memorability: 0.05 }),
  nap: a({ kind: 'nap', label: 'fait une petite sieste', pastLabel: "j'ai fait une sieste", animation: 'sleep', rooms: ['bedroom', 'living'], needsObject: true, duration: [20, 50], needRates: { energy: 30, fun: 5 }, emotionEffects: { fatigue: -0.3, serenity: 0.15 }, traitAffinity: { energy: -0.6 }, interest: null, preferredPhases: ['afternoon'], forbiddenPhases: ['night'], memorability: 0.03 }),
  eat: a({ kind: 'eat', label: 'mange quelque chose', pastLabel: "j'ai mangé", animation: 'eat', rooms: ['kitchen'], needsObject: true, duration: [10, 20], needRates: { hunger: 260, thirst: 10 }, emotionEffects: { joy: 0.12, frustration: -0.1 }, traitAffinity: {}, interest: 'cooking', preferredPhases: [], forbiddenPhases: [], memorability: 0.05 }),
  drink: a({ kind: 'drink', label: 'boit un verre', pastLabel: "j'ai bu quelque chose", animation: 'drink', rooms: ['kitchen', 'living'], needsObject: true, duration: [3, 8], needRates: { thirst: 650 }, emotionEffects: { serenity: 0.05 }, traitAffinity: {}, interest: null, preferredPhases: [], forbiddenPhases: [], memorability: 0.02 }),
  read: a({ kind: 'read', label: 'lit un livre', pastLabel: "j'ai lu", animation: 'read', rooms: ['bedroom', 'living', 'garden'], needsObject: true, duration: [15, 45], needRates: { fun: 38, energy: 2 }, emotionEffects: { curiosity: 0.12, serenity: 0.12, loneliness: -0.03 }, traitAffinity: { curiosity: 0.5, shyness: 0.3, energy: -0.2 }, interest: 'reading', preferredPhases: ['evening', 'afternoon'], forbiddenPhases: ['night'], memorability: 0.25 }),
  draw: a({ kind: 'draw', label: 'dessine', pastLabel: "j'ai dessiné", animation: 'draw', rooms: ['bedroom', 'living', 'kitchen', 'garden'], needsObject: true, duration: [15, 40], needRates: { fun: 44 }, emotionEffects: { joy: 0.12, serenity: 0.08, frustration: -0.05 }, traitAffinity: { creativity: 0.9, sensitivity: 0.2 }, interest: 'drawing', preferredPhases: ['afternoon', 'morning'], forbiddenPhases: ['night'], memorability: 0.5 }),
  play: a({ kind: 'play', label: 'joue', pastLabel: "j'ai joué", animation: 'play', rooms: ['garden', 'living', 'bedroom'], needsObject: true, duration: [10, 25], needRates: { fun: 75, energy: -14, thirst: -6, social: 4 }, emotionEffects: { joy: 0.2, excitement: 0.15, frustration: -0.1 }, traitAffinity: { energy: 0.7, humor: 0.3 }, interest: 'games', preferredPhases: ['afternoon', 'morning'], forbiddenPhases: ['night'], memorability: 0.2 }),
  listen_music: a({ kind: 'listen_music', label: 'écoute de la musique', pastLabel: "j'ai écouté de la musique", animation: 'sit', rooms: ['living', 'bedroom', 'kitchen'], needsObject: true, duration: [10, 30], needRates: { fun: 34, energy: 3 }, emotionEffects: { serenity: 0.15, joy: 0.06, sadness: -0.08 }, traitAffinity: { sensitivity: 0.5, creativity: 0.2 }, interest: 'music', preferredPhases: ['evening'], forbiddenPhases: ['night'], memorability: 0.12 }),
  relax: a({ kind: 'relax', label: 'se prélasse', pastLabel: 'je me suis prélassé·e', animation: 'sit', rooms: ['living'], needsObject: true, duration: [10, 30], needRates: { energy: 10, fun: 8 }, emotionEffects: { serenity: 0.15, fatigue: -0.1, frustration: -0.08 }, traitAffinity: { energy: -0.5 }, interest: null, preferredPhases: ['evening'], forbiddenPhases: [], memorability: 0.03 }),
  watch_clouds: a({ kind: 'watch_clouds', label: 'regarde les nuages', pastLabel: "j'ai regardé les nuages", animation: 'sit', rooms: ['garden'], needsObject: false, duration: [10, 20], needRates: { fun: 22, energy: 4 }, emotionEffects: { serenity: 0.2, curiosity: 0.08 }, traitAffinity: { sensitivity: 0.4, curiosity: 0.3, creativity: 0.2 }, interest: 'nature', preferredPhases: ['afternoon', 'morning'], forbiddenPhases: ['night', 'evening'], memorability: 0.3 }),
  stargaze: a({ kind: 'stargaze', label: 'observe les étoiles', pastLabel: "j'ai observé les étoiles", animation: 'think', rooms: ['garden'], needsObject: true, duration: [15, 35], needRates: { fun: 40 }, emotionEffects: { curiosity: 0.2, serenity: 0.15, excitement: 0.08 }, traitAffinity: { curiosity: 0.7, sensitivity: 0.3 }, interest: 'stars', preferredPhases: ['night', 'evening'], forbiddenPhases: ['morning', 'afternoon'], memorability: 0.45 }),
  water_plants: a({ kind: 'water_plants', label: 'arrose les plantes', pastLabel: "j'ai arrosé les plantes", animation: 'water', rooms: ['garden', 'living', 'kitchen', 'bedroom'], needsObject: true, duration: [5, 12], needRates: { fun: 18, social: 6 }, emotionEffects: { serenity: 0.12, joy: 0.06 }, traitAffinity: { kindness: 0.6, sensitivity: 0.2 }, interest: 'nature', preferredPhases: ['morning', 'evening'], forbiddenPhases: ['night'], memorability: 0.12 }),
  cook: a({ kind: 'cook', label: 'cuisine', pastLabel: "j'ai cuisiné", animation: 'eat', rooms: ['kitchen'], needsObject: true, duration: [20, 40], needRates: { fun: 30, hunger: 40 }, emotionEffects: { joy: 0.12, excitement: 0.06 }, traitAffinity: { creativity: 0.4, kindness: 0.3 }, interest: 'cooking', preferredPhases: ['evening', 'morning'], forbiddenPhases: ['night'], memorability: 0.35 }),
  explore: a({ kind: 'explore', label: 'explore les alentours', pastLabel: "j'ai exploré", animation: 'walk', rooms: ['garden', 'living', 'bedroom', 'kitchen'], needsObject: false, duration: [5, 15], needRates: { fun: 20, energy: -4 }, emotionEffects: { curiosity: -0.15, excitement: 0.1, joy: 0.04 }, traitAffinity: { curiosity: 0.8, energy: 0.3 }, interest: 'nature', preferredPhases: ['morning', 'afternoon'], forbiddenPhases: ['night'], memorability: 0.3 }),
  daydream: a({ kind: 'daydream', label: 'rêvasse', pastLabel: "j'ai rêvassé", animation: 'think', rooms: ['bedroom', 'living', 'garden'], needsObject: false, duration: [5, 15], needRates: { fun: 12, energy: 4 }, emotionEffects: { serenity: 0.1, curiosity: 0.04 }, traitAffinity: { creativity: 0.4, sensitivity: 0.3, shyness: 0.2 }, interest: null, preferredPhases: ['evening'], forbiddenPhases: [], memorability: 0.1 }),
  greet_user: a({ kind: 'greet_user', label: "vient te dire bonjour", pastLabel: "je suis venu·e te dire bonjour", animation: 'joy', rooms: ['living', 'bedroom', 'kitchen', 'garden'], needsObject: false, duration: [1, 2], needRates: { social: 120 }, emotionEffects: { joy: 0.15, loneliness: -0.25 }, traitAffinity: { sociability: 0.6, shyness: -0.4 }, interest: null, preferredPhases: [], forbiddenPhases: ['night'], memorability: 0 }),
};

/** Décroissance horaire de base des besoins quand le personnage est éveillé. */
export const BASE_NEED_RATES: Record<NeedKey, number> = {
  hunger: -7,
  thirst: -10,
  energy: -6,
  fun: -9,
  social: -2.5,
};
