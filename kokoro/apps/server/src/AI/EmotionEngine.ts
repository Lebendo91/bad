import {
  type AnimationKey,
  EMOTION_KEYS,
  type EmotionKey,
  type Emotions,
  type Expression,
  type Interests,
  type ItemDef,
  type MoodView,
  type Needs,
  type Traits,
} from '@kokoro/shared';
import { agree, type Pronoun } from '../lib/grammar.ts';
import { clamp01 } from '../lib/rng.ts';

/**
 * Moteur émotionnel déterministe. Les émotions ne sont pas « inventées » par l'IA :
 * elles résultent des événements du monde (cadeaux, besoins, absences, activités),
 * modulés par la personnalité. L'IA reçoit ensuite cet état pour réagir de façon cohérente.
 */

/** État émotionnel « au repos » propre à chaque tempérament. */
export function baselineEmotions(traits: Traits): Emotions {
  return {
    joy: clamp01(0.42 + (traits.energy - 0.5) * 0.15 + (traits.humor - 0.5) * 0.15),
    sadness: clamp01(0.08 + (traits.sensitivity - 0.5) * 0.08),
    loneliness: clamp01(0.1 + (traits.sociability - 0.5) * 0.1),
    excitement: clamp01(0.2 + (traits.energy - 0.5) * 0.25),
    fatigue: 0.15,
    curiosity: clamp01(0.3 + (traits.curiosity - 0.5) * 0.35),
    frustration: 0.06,
    serenity: clamp01(0.5 - (traits.sensitivity - 0.5) * 0.15 - (traits.energy - 0.5) * 0.1),
  };
}

/** Demi-vie (heures) du retour vers l'état de base : les êtres sensibles « ruminent » plus longtemps. */
export const emotionHalfLifeHours = (traits: Traits): number => 1.5 + traits.sensitivity * 2.5;

/**
 * Fait évoluer les émotions sur `hours` heures : retour exponentiel vers la base,
 * puis pression des besoins insatisfaits (faim → frustration, social → solitude…).
 */
export function evolveEmotions(emotions: Emotions, traits: Traits, needs: Needs, hours: number): Emotions {
  if (hours <= 0) return emotions;
  const base = baselineEmotions(traits);
  const k = 1 - 0.5 ** (hours / emotionHalfLifeHours(traits));
  const next = {} as Emotions;
  for (const key of EMOTION_KEYS) next[key] = emotions[key] + (base[key] - emotions[key]) * k;

  // Pression des besoins : cibles vers lesquelles l'émotion tend, plus fortes quand le besoin est criant.
  const pressure = Math.min(1, hours / 1.5);
  const lack = (v: number) => clamp01((50 - v) / 50);
  next.fatigue += (clamp01(1 - needs.energy / 100) - next.fatigue) * pressure * 0.6;
  next.loneliness += lack(needs.social) * 0.35 * pressure * (0.6 + traits.sociability * 0.6);
  next.frustration += (lack(needs.hunger) * 0.25 + lack(needs.thirst) * 0.2 + lack(needs.fun) * 0.2) * pressure;
  next.joy -= (lack(needs.fun) * 0.15 + lack(needs.hunger) * 0.1) * pressure;
  for (const key of EMOTION_KEYS) next[key] = round(clamp01(next[key]));
  return next;
}

/** Applique des variations d'émotions, amplifiées par la sensibilité. */
export function applyEmotionDeltas(emotions: Emotions, deltas: Partial<Emotions>, traits: Traits, scale = 1): Emotions {
  const amplitude = (0.75 + traits.sensitivity * 0.5) * scale;
  const next = { ...emotions };
  for (const key of EMOTION_KEYS) {
    const d = deltas[key];
    if (d) next[key] = round(clamp01(next[key] + d * amplitude));
  }
  return next;
}

export function computeMood(emotions: Emotions, pronoun: Pronoun): MoodView {
  const valence = Math.max(
    -1,
    Math.min(
      1,
      emotions.joy * 1.1 +
        emotions.serenity * 0.5 +
        emotions.excitement * 0.3 +
        emotions.curiosity * 0.15 -
        emotions.sadness * 1.1 -
        emotions.loneliness * 0.7 -
        emotions.frustration * 0.9 -
        emotions.fatigue * 0.3 -
        0.35,
    ),
  );
  const arousal = clamp01(emotions.excitement * 0.5 + emotions.frustration * 0.3 + emotions.curiosity * 0.2 + emotions.joy * 0.2 - emotions.fatigue * 0.3);
  const dominant = dominantEmotion(emotions);
  return {
    valence: round(valence),
    arousal: round(arousal),
    dominant,
    expression: expressionFor(emotions, dominant),
    label: moodLabel(dominant, emotions, pronoun),
  };
}

function dominantEmotion(emotions: Emotions): EmotionKey {
  // La sérénité et la curiosité de base ne doivent pas écraser les émotions vives.
  const salience: Record<EmotionKey, number> = {
    joy: emotions.joy * 1.0,
    sadness: emotions.sadness * 1.6,
    loneliness: emotions.loneliness * 1.4,
    excitement: emotions.excitement * 1.2,
    fatigue: emotions.fatigue * 1.1,
    curiosity: emotions.curiosity * 0.9,
    frustration: emotions.frustration * 1.5,
    serenity: emotions.serenity * 0.8,
  };
  return (Object.entries(salience) as [EmotionKey, number][]).sort((a, b) => b[1] - a[1])[0]?.[0] ?? 'serenity';
}

function expressionFor(emotions: Emotions, dominant: EmotionKey): Expression {
  switch (dominant) {
    case 'joy':
      return emotions.joy > 0.75 ? 'joyful' : 'happy';
    case 'excitement':
      return 'joyful';
    case 'sadness':
      return 'sad';
    case 'loneliness':
      return emotions.loneliness > 0.55 ? 'sad' : 'bored';
    case 'fatigue':
      return 'sleepy';
    case 'curiosity':
      return 'curious';
    case 'frustration':
      return emotions.frustration > 0.55 ? 'angry' : 'bored';
    case 'serenity':
      return 'content';
  }
}

function moodLabel(dominant: EmotionKey, emotions: Emotions, pronoun: Pronoun): string {
  const g = (m: string, f: string) => agree(pronoun, m, f);
  switch (dominant) {
    case 'joy':
      return emotions.joy > 0.75 ? g('Rayonnant', 'Rayonnante') : g('Joyeux', 'Joyeuse');
    case 'excitement':
      return g('Tout excité', 'Toute excitée');
    case 'sadness':
      return g('Un peu triste', 'Un peu triste');
    case 'loneliness':
      return g('Un peu seul', 'Un peu seule');
    case 'fatigue':
      return g('Fatigué', 'Fatiguée');
    case 'curiosity':
      return g('Curieux', 'Curieuse');
    case 'frustration':
      return emotions.frustration > 0.55 ? g('Grognon', 'Grognonne') : g('Un peu ennuyé', 'Un peu ennuyée');
    case 'serenity':
      return g('Serein', 'Sereine');
  }
}

export type GiftReactionCategory = 'delighted' | 'happy' | 'shy' | 'lukewarm';

export interface GiftAppraisal {
  appeal: number;
  category: GiftReactionCategory;
  deltas: Partial<Emotions>;
  expression: Expression;
  reaction: AnimationKey;
  affectionGain: number;
  interestGain: Partial<Interests>;
}

export interface GiftContext {
  traits: Traits;
  interests: Interests;
  familiarity: number;
  alreadyOwned: number;
  giftsToday: number;
}

/**
 * Évaluation d'un cadeau : attrait de l'objet × centres d'intérêt, puis réaction façonnée
 * par la personnalité (un être timide et peu familier sera gêné, un extraverti exultera).
 */
export function appraiseGift(item: ItemDef, ctx: GiftContext): GiftAppraisal {
  const interestMatch = Object.entries(item.interests).reduce((s, [tag, w]) => s + (w ?? 0) * (ctx.interests[tag as keyof Interests] ?? 0), 0);
  const novelty = ctx.alreadyOwned === 0 ? 0.15 : -0.1 * Math.min(3, ctx.alreadyOwned);
  // Au-delà de trois cadeaux par jour, l'effet s'émousse : cela évite de « farmer » l'affection.
  const fatigue = Math.max(0, ctx.giftsToday - 2) * 0.12;
  const appeal = round(clamp01(item.giftAppeal * 0.6 + interestMatch * 0.5 + novelty - fatigue));

  const shy = ctx.traits.shyness > 0.6 && ctx.familiarity < 45;
  const exuberant = ctx.traits.sociability > 0.55 && ctx.traits.shyness < 0.45;
  let category: GiftReactionCategory;
  if (appeal < 0.3) category = 'lukewarm';
  else if (shy) category = 'shy';
  else if (appeal > 0.62 || exuberant) category = 'delighted';
  else category = 'happy';

  const deltas: Partial<Emotions> = { loneliness: -0.12, frustration: -0.05 };
  let expression: Expression = 'happy';
  let reaction: AnimationKey = 'joy';
  switch (category) {
    case 'delighted':
      Object.assign(deltas, { joy: 0.18 + appeal * 0.25, excitement: 0.15 + appeal * 0.2, curiosity: 0.05 });
      expression = 'joyful';
      break;
    case 'happy':
      Object.assign(deltas, { joy: 0.12 + appeal * 0.15, serenity: 0.05 });
      break;
    case 'shy':
      Object.assign(deltas, { joy: 0.1 + appeal * 0.15, excitement: 0.05 });
      expression = 'shy';
      reaction = 'surprise';
      break;
    case 'lukewarm':
      Object.assign(deltas, { joy: 0.04, curiosity: 0.04 });
      expression = 'thinking';
      reaction = 'think';
      break;
  }
  const interestGain: Partial<Interests> = {};
  for (const [tag, w] of Object.entries(item.interests)) {
    interestGain[tag as keyof Interests] = round((w ?? 0) * 0.08 * (0.5 + appeal));
  }
  const affectionGain = round((1.5 + appeal * 3) * (ctx.giftsToday >= 3 ? 0.4 : 1));
  return { appeal, category, deltas, expression, reaction, affectionGain, interestGain };
}

/** Réaction au retour de l'utilisateur après une absence. */
export function appraiseReturn(awayHours: number, traits: Traits, affection: number): { deltas: Partial<Emotions>; sulky: boolean } {
  const missed = clamp01(awayHours / 48) * (0.4 + traits.sociability * 0.6) * (0.5 + affection / 100);
  // Les êtres sensibles boudent un tout petit peu après une longue absence, puis fondent.
  const sulky = awayHours > 36 && traits.sensitivity > 0.65 && traits.kindness < 0.7;
  return {
    deltas: { joy: 0.12 + missed * 0.3, loneliness: -0.3 - missed * 0.3, excitement: 0.08 + missed * 0.15, sadness: sulky ? 0.05 : -0.05 },
    sulky,
  };
}

const round = (v: number): number => Math.round(v * 1000) / 1000;
