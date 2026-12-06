import { type ActivityKind, ARTWORK_INFO, type CreationInProgress } from '@kokoro/shared';
import type { SeededRandom } from '../lib/rng.ts';

/**
 * Contenu écrit (non généré par IA) qui donne de la matière aux souvenirs personnels :
 * sujets de dessins, découvertes, anecdotes. L'IA peut ensuite s'en servir comme base.
 */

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
export function activityMemory(
  kind: ActivityKind,
  pastLabel: string,
  itemName: string | null,
  rng: SeededRandom,
  creation: Pick<CreationInProgress, 'subject'> | null = null,
): ActivityMemory {
  switch (kind) {
    case 'draw':
      // Le souvenir décrit le dessin réellement enregistré (même sujet que l'œuvre de la galerie).
      return { text: `J'ai dessiné ${creation ? ARTWORK_INFO[creation.subject].phrase : 'un petit croquis'}.`, shareKind: creation ? 'artwork' : null };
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
