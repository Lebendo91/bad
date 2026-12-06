import type { ActivityKind, Interests } from '@kokoro/shared';
import type { SeededRandom } from '../lib/rng.ts';

/**
 * Contenu écrit (non généré par IA) qui donne de la matière aux souvenirs personnels :
 * sujets de dessins, découvertes, anecdotes. L'IA peut ensuite s'en servir comme base.
 */

const ARTWORK_SUBJECTS = [
  'un nuage en forme de lapin',
  'le jardin sous une pluie d’étoiles',
  'un chat qui fait de la balançoire',
  'une maison dans une tasse de thé',
  'la lune qui mange une crêpe',
  'un dragon tout doux qui fait la sieste',
  'mon reflet dans une goutte de rosée',
  'une baleine qui vole au-dessus des toits',
];

const DISCOVERIES: Partial<Record<ActivityKind, string[]>> = {
  explore: [
    'une coccinelle à sept points sur le rebord de la fenêtre',
    'un caillou qui brille comme une petite étoile',
    'une plume toute douce sous le canapé',
    'une chaussette perdue depuis des siècles',
    'un trèfle à quatre feuilles près de la barrière',
  ],
  watch_clouds: [
    'un nuage en forme de baleine',
    'un nuage qui ressemblait exactement à une part de gâteau',
    'deux nuages qui avaient l’air de se faire un câlin',
    'un arc-en-ciel tout timide',
  ],
  stargaze: ['une étoile filante', 'une constellation en forme de théière', 'la lune presque pleine', 'une étoile qui clignotait comme pour dire bonjour'],
  water_plants: ['une nouvelle fleur qui a éclos', 'un petit escargot qui faisait la sieste sur une feuille', 'des bourgeons tout neufs'],
};

const STORIES = [
  'un chevalier qui avait peur du noir',
  'une sorcière qui faisait des tartes au lieu de potions',
  'un phare qui collectionnait les bateaux en papier',
  'un renard qui voulait toucher la lune',
];

const DISHES = ['des crêpes au miel', 'une soupe aux carottes en forme de cœur', 'des cookies un peu trop cuits', 'un pudding à la vanille'];

export interface ActivityMemory {
  text: string;
  shareKind: 'artwork' | 'discovery' | 'story' | 'cooking' | null;
}

/** Texte d'un souvenir personnel à la première personne pour une activité marquante. */
export function activityMemory(kind: ActivityKind, pastLabel: string, itemName: string | null, interests: Interests, rng: SeededRandom): ActivityMemory {
  switch (kind) {
    case 'draw': {
      const subject = interests.stars > 0.5 && rng.chance(0.4) ? 'une constellation inventée' : rng.pick(ARTWORK_SUBJECTS);
      return { text: `J'ai dessiné ${subject}.`, shareKind: 'artwork' };
    }
    case 'read':
      return {
        text: itemName ? `J'ai lu « ${itemName} » : l'histoire d'${rng.pick(STORIES)}.` : `J'ai lu l'histoire d'${rng.pick(STORIES)}.`,
        shareKind: 'story',
      };
    case 'cook':
      return { text: `J'ai cuisiné ${rng.pick(DISHES)}.`, shareKind: 'cooking' };
    case 'explore':
    case 'watch_clouds':
    case 'stargaze':
    case 'water_plants': {
      const list = DISCOVERIES[kind] ?? [];
      return { text: `${capitalize(pastLabel)} et j'ai vu ${rng.pick(list)}.`, shareKind: 'discovery' };
    }
    default:
      return { text: `${capitalize(pastLabel)} un bon moment.`, shareKind: null };
  }
}

const capitalize = (s: string): string => (s.length > 0 ? s[0]?.toUpperCase() + s.slice(1) : s);
