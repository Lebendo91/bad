import {
  type Accessory,
  type Appearance,
  type HairStyle,
  type Identity,
  INTEREST_TAGS,
  type Interests,
  type InterestTag,
  TRAIT_KEYS,
  type TraitKey,
  type Traits,
} from '@kokoro/shared';
import { agree, type Pronoun, resolveInclusive } from '../lib/grammar.ts';
import { clamp, SeededRandom } from '../lib/rng.ts';

/**
 * Système de personnalité : les traits sont des valeurs numériques (0..1) générées à la
 * naissance à partir d'archétypes mélangés, puis qui dérivent lentement avec l'expérience,
 * dans des bornes autour des valeurs de naissance (le personnage évolue sans devenir un autre).
 */

const ARCHETYPES: Record<string, Partial<Traits>> = {
  reveur: { creativity: 0.8, sensitivity: 0.75, energy: 0.35, shyness: 0.55, curiosity: 0.6 },
  explorateur: { curiosity: 0.9, energy: 0.8, shyness: 0.25, sociability: 0.6 },
  timide: { shyness: 0.85, sensitivity: 0.7, sociability: 0.3, kindness: 0.75, energy: 0.4 },
  pitre: { humor: 0.9, energy: 0.8, sociability: 0.8, shyness: 0.15 },
  artiste: { creativity: 0.9, sensitivity: 0.6, curiosity: 0.65, sociability: 0.45 },
  calin: { kindness: 0.9, sociability: 0.75, sensitivity: 0.65, humor: 0.55 },
  studieux: { curiosity: 0.85, energy: 0.4, shyness: 0.5, creativity: 0.5, humor: 0.35 },
};

export const MAX_TRAIT_DRIFT = 0.25;

export function generateTraits(rng: SeededRandom): Traits {
  const names = Object.keys(ARCHETYPES);
  const first = rng.pick(names);
  let second = rng.pick(names);
  if (second === first) second = rng.pick(names.filter((n) => n !== first));
  const mix = rng.range(0.55, 0.8);
  const traits = {} as Traits;
  for (const key of TRAIT_KEYS) {
    const a = ARCHETYPES[first]?.[key] ?? 0.5;
    const b = ARCHETYPES[second]?.[key] ?? 0.5;
    const value = a * mix + b * (1 - mix) + rng.range(-0.12, 0.12);
    traits[key] = round(clamp(value, 0.05, 0.95));
  }
  return traits;
}

export function generateInterests(traits: Traits, rng: SeededRandom): Interests {
  const affinity: Record<InterestTag, number> = {
    reading: traits.curiosity * 0.5 + traits.shyness * 0.3,
    drawing: traits.creativity * 0.7,
    nature: traits.sensitivity * 0.4 + traits.curiosity * 0.3,
    music: traits.sensitivity * 0.4 + traits.creativity * 0.3,
    cooking: traits.kindness * 0.4 + traits.creativity * 0.2,
    games: traits.energy * 0.5 + traits.humor * 0.3,
    stars: traits.curiosity * 0.4 + traits.sensitivity * 0.2,
  };
  const interests = {} as Interests;
  for (const tag of INTEREST_TAGS) interests[tag] = round(clamp(affinity[tag] * 0.6 + rng.range(0, 0.25), 0.05, 0.75));
  return interests;
}

const HAIR_COLORS = ['#F4B6C2', '#B9A5E3', '#A9D6E5', '#F9C6A8', '#F3E3B5', '#8D6E63', '#B5E0C8', '#5D4E6D'];
const EYE_COLORS = ['#7E57C2', '#4FA3D9', '#C98A3D', '#E26D8F', '#4CAF8E', '#6B5B95'];
const SKIN_TONES = ['#FFE8D9', '#F9D9C4', '#EEC3A3', '#D7A47F', '#B98260'];
const OUTFIT_COLORS = ['#F8C9D8', '#D8CCF0', '#C9E4F6', '#FDE7DC', '#FFFFFF', '#CDEBDD'];
const ACCENT_COLORS = ['#F4A98A', '#EE93AA', '#8A72C4', '#7FB8D8', '#F7D774'];
const HAIR_STYLES: HairStyle[] = ['bob', 'twintails', 'fluffy', 'spiky'];
const ACCESSORIES: Accessory[] = ['none', 'ribbon', 'beret', 'flower', 'cat_ears', 'star_clip'];

export function generateAppearance(rng: SeededRandom): Appearance {
  const outfitColor = rng.pick(OUTFIT_COLORS);
  return {
    hairStyle: rng.pick(HAIR_STYLES),
    hairColor: rng.pick(HAIR_COLORS),
    eyeColor: rng.pick(EYE_COLORS),
    skinTone: rng.pick(SKIN_TONES),
    outfitColor,
    accentColor: rng.pick(ACCENT_COLORS),
    accessory: rng.pick(ACCESSORIES),
  };
}

const INTEREST_LIKES: Record<InterestTag, string[]> = {
  reading: ['les histoires de dragons', 'lire sous la couette', "l'odeur des vieux livres"],
  drawing: ['dessiner des nuages', 'les crayons de couleur', 'gribouiller des chats'],
  nature: ['les fleurs qui sentent bon', "l'herbe mouillée le matin", 'les coccinelles'],
  music: ['les mélodies douces', 'fredonner en marchant', 'le bruit de la pluie'],
  cooking: ['les gâteaux aux fraises', "l'odeur des crêpes", 'goûter la pâte crue'],
  games: ['les jeux de ballon', 'les devinettes', 'gagner (un peu trop)'],
  stars: ['les étoiles filantes', 'la lune toute ronde', 'inventer des constellations'],
};

const DISLIKES = [
  'le bruit de l’orage',
  'les épinards',
  'se réveiller trop tôt',
  'les araignées',
  'attendre',
  'avoir froid aux pieds',
  'les chaussettes mouillées',
];
const DREAMS = [
  'voir une aurore boréale',
  'écrire son propre livre d’histoires',
  'avoir un jardin rempli de tournesols',
  'compter toutes les étoiles du ciel',
  'ouvrir un petit salon de thé',
  'apprendre à jouer une vraie chanson',
  'dessiner le portrait de chaque nuage',
];
const COLORS = ['rose pastel', 'lavande', 'bleu ciel', 'pêche', 'vert menthe', 'jaune beurre'];
const ORIGINS = [
  'est né·e d’une graine de cœur tombée d’une étoile filante',
  'a éclos un matin de printemps, entre deux pétales de cerisier',
  'est apparu·e dans un rayon de lune, en serrant un petit caillou brillant',
  'a poussé tout doucement dans un œuf couleur pastel, bercé·e par la pluie',
];

export function generateIdentity(traits: Traits, interests: Interests, rng: SeededRandom, pronounChoice?: Pronoun, name?: string): Identity {
  // Le tirage est toujours consommé : choisir un pronom ne change pas le reste de l'identité.
  const drawn: Pronoun = rng.pick(['il', 'elle', 'elle', 'il', 'iel'] as const);
  const pronoun = pronounChoice ?? drawn;
  const topInterests = (Object.entries(interests) as [InterestTag, number][]).sort((a, b) => b[1] - a[1]).slice(0, 2);
  const likes = topInterests.map(([tag]) => rng.pick(INTEREST_LIKES[tag]));
  likes.push(rng.pick(['les câlins', 'le thé à la vanille', 'les chaussettes à pois', 'les bulles de savon']));
  const dislikes = [rng.pick(DISLIKES)];
  const temperament = describeTemperament(traits, pronoun);
  return {
    ageLabel: `${rng.int(5, 9)} printemps`,
    pronoun,
    bio: `${name ?? subjectPronoun(pronoun)} ${resolveInclusive(rng.pick(ORIGINS), pronoun)}. ${temperament}`,
    likes,
    dislikes,
    dream: rng.pick(DREAMS),
    favoriteColor: rng.pick(COLORS),
    catchphrase: pickCatchphrase(traits, rng),
  };
}

function pickCatchphrase(traits: Traits, rng: SeededRandom): string {
  if (traits.shyness > 0.65) return rng.pick(['Euh… d’accord…', 'C’est… c’est gentil…', 'Hihi… *se cache*']);
  if (traits.humor > 0.65) return rng.pick(['MDR !', 'Hihihi, trop drôle !', 'Je suis un génie, non ?']);
  if (traits.energy > 0.65) return rng.pick(['Youpiii !', 'On y va, on y va !', 'Trop bien !!']);
  if (traits.curiosity > 0.65) return rng.pick(['Oh ! C’est quoi, ça ?', 'Dis, dis, tu savais que… ?', 'Intéressant…']);
  return rng.pick(['Coucouuu !', 'Mmh, c’est doux…', 'Tout va bien !']);
}

/** Phrase courte décrivant le tempérament dominant (utilisée dans la bio et le profil). */
export function describeTemperament(traits: Traits, pronoun: Pronoun): string {
  const ranked = (Object.entries(traits) as [TraitKey, number][]).sort((a, b) => Math.abs(b[1] - 0.5) - Math.abs(a[1] - 0.5)).slice(0, 2);
  const parts = ranked.map(([key, value]) => traitAdjective(key, value, pronoun));
  return `${subjectPronoun(pronoun)} est ${parts.join(' et ')}.`;
}

const subjectPronoun = (pronoun: Pronoun): string => (pronoun === 'il' ? 'Il' : pronoun === 'elle' ? 'Elle' : 'Iel');

export function traitAdjective(key: TraitKey, value: number, pronoun: Pronoun): string {
  const high = value >= 0.5;
  const g = (m: string, f: string) => agree(pronoun, m, f);
  switch (key) {
    case 'shyness':
      return high ? g('plutôt timide', 'plutôt timide') : g('très à l’aise', 'très à l’aise');
    case 'curiosity':
      return high ? g('curieux de tout', 'curieuse de tout') : g('casanier', 'casanière');
    case 'kindness':
      return high ? g('très attentionné', 'très attentionnée') : g('un peu boudeur', 'un peu boudeuse');
    case 'humor':
      return high ? g('plein d’humour', 'pleine d’humour') : g('sérieux', 'sérieuse');
    case 'energy':
      return high ? g('pétillant d’énergie', 'pétillante d’énergie') : g('tranquille', 'tranquille');
    case 'sociability':
      return high ? g('très sociable', 'très sociable') : g('réservé', 'réservée');
    case 'creativity':
      return high ? g('débordant d’imagination', 'débordante d’imagination') : g('pragmatique', 'pragmatique');
    case 'sensitivity':
      return high ? g('très sensible', 'très sensible') : g('imperturbable', 'imperturbable');
  }
}

export type Experience =
  | { type: 'conversation'; affection: number }
  | { type: 'gift'; appeal: number }
  | { type: 'absence'; days: number }
  | { type: 'activity'; interest: InterestTag | null; minutes: number }
  | { type: 'reunion' };

/**
 * Dérive des traits : très lente, bornée à ±MAX_TRAIT_DRIFT autour des valeurs de naissance.
 * Renvoie de nouveaux traits (immutabilité : facilite les tests et le verrou optimiste).
 */
export function applyExperience(traits: Traits, baseline: Traits, exp: Experience): Traits {
  const delta: Partial<Traits> = {};
  switch (exp.type) {
    case 'conversation': {
      const warm = exp.affection > 30 ? 1 : 0.4;
      delta.sociability = 0.003 * warm;
      delta.shyness = -0.002 * warm;
      break;
    }
    case 'gift':
      delta.kindness = 0.002 * exp.appeal;
      delta.shyness = -0.001 * exp.appeal;
      break;
    case 'absence': {
      const days = Math.min(exp.days, 14);
      delta.shyness = 0.002 * days;
      delta.sociability = -0.0015 * days;
      delta.sensitivity = 0.001 * days;
      break;
    }
    case 'reunion':
      delta.sociability = 0.002;
      break;
    case 'activity': {
      const k = Math.min(exp.minutes, 60) / 60;
      if (exp.interest === 'drawing' || exp.interest === 'music') delta.creativity = 0.0015 * k;
      if (exp.interest === 'reading' || exp.interest === 'stars') delta.curiosity = 0.0012 * k;
      if (exp.interest === 'games') delta.energy = 0.001 * k;
      if (exp.interest === 'nature') delta.sensitivity = 0.0008 * k;
      if (exp.interest === 'cooking') delta.kindness = 0.0008 * k;
      break;
    }
  }
  const next = { ...traits };
  for (const key of TRAIT_KEYS) {
    const d = delta[key];
    if (!d) continue;
    const lo = Math.max(0.02, baseline[key] - MAX_TRAIT_DRIFT);
    const hi = Math.min(0.98, baseline[key] + MAX_TRAIT_DRIFT);
    next[key] = round(clamp(traits[key] + d, lo, hi), 4);
  }
  return next;
}

/** Description riche de la personnalité pour le modèle de langage (consigne de jeu de rôle). */
export function speechStyle(traits: Traits): string[] {
  const rules: string[] = [];
  if (traits.shyness > 0.62) rules.push('Tu es timide : tu hésites parfois (« euh… »), tu utilises des points de suspension et tu rougis facilement.');
  else if (traits.shyness < 0.35) rules.push('Tu es spontané·e et à l’aise, tu dis ce que tu penses avec enthousiasme.');
  if (traits.humor > 0.6) rules.push('Tu adores plaisanter : petites blagues, jeux de mots, « hihi », « MDR ».');
  if (traits.energy > 0.62) rules.push('Tu es pétillant·e : points d’exclamation, onomatopées (« youpi ! », « hop ! »).');
  else if (traits.energy < 0.38) rules.push('Tu es calme et doux·ce, tu parles tranquillement, sans t’exciter.');
  if (traits.curiosity > 0.62) rules.push('Tu es curieux·se : tu poses souvent une petite question en retour.');
  if (traits.kindness > 0.62) rules.push('Tu es attentionné·e : tu prends des nouvelles et tu remarques les émotions de l’autre.');
  else if (traits.kindness < 0.38) rules.push('Tu peux être un peu boudeur·se ou taquin·e, sans jamais être méchant·e.');
  if (traits.sensitivity > 0.62) rules.push('Tu es sensible : les petites choses te touchent et tu exprimes tes émotions.');
  if (traits.creativity > 0.62) rules.push('Tu as beaucoup d’imagination : comparaisons rigolotes, idées farfelues.');
  if (traits.sociability < 0.38) rules.push('Tu es réservé·e : tes réponses sont plutôt courtes.');
  else if (traits.sociability > 0.62) rules.push('Tu aimes papoter et tu partages volontiers ce que tu as fait.');
  return rules;
}

const round = (v: number, digits = 3): number => Math.round(v * 10 ** digits) / 10 ** digits;

export interface GeneratedCharacter {
  traits: Traits;
  interests: Interests;
  appearance: Appearance;
  identity: Identity;
  /** Position du générateur après la création : la simulation repart de là. */
  rngCounter: number;
}

/** Création complète et reproductible d'un personnage à partir de sa graine. */
export function generateCharacter(seed: number, pronounChoice?: Pronoun, name?: string): GeneratedCharacter {
  const rng = new SeededRandom(seed, 0);
  const traits = generateTraits(rng);
  const interests = generateInterests(traits, rng);
  const appearance = generateAppearance(rng);
  const identity = generateIdentity(traits, interests, rng, pronounChoice, name);
  return { traits, interests, appearance, identity, rngCounter: rng.counter };
}
