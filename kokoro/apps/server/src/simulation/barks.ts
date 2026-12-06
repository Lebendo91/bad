import type { AnimationKey, BubbleView, Expression, ItemDef, Traits } from '@kokoro/shared';
import type { GiftReactionCategory } from '../AI/EmotionEngine.ts';
import { agree, type Pronoun } from '../lib/grammar.ts';
import type { SeededRandom } from '../lib/rng.ts';

/**
 * Répliques ÉCRITES À L'AVANCE (source « script »). Elles servent de réaction réflexe immédiate
 * et de repli quand l'IA est absente ou indisponible. Elles sont toujours étiquetées comme
 * telles : l'interface ne les fait jamais passer pour une réponse générée.
 */

const script = (text: string, expression: Expression, reaction: AnimationKey | null): BubbleView => ({ text, expression, reaction, source: 'script' });

export function giftBark(
  item: ItemDef,
  category: GiftReactionCategory,
  traits: Traits,
  pronoun: Pronoun,
  rng: SeededRandom,
  expression: Expression,
  reaction: AnimationKey,
): BubbleView {
  const name = item.name.toLowerCase();
  const lines: Record<GiftReactionCategory, string[]> = {
    delighted: [
      `Waaah ! ${capitalize(article(item))} ${name} ?! C'est trop bien, merci !!`,
      `Non ?! Pour moi ? Je suis trop ${agree(pronoun, 'content', 'contente', 'content·e')} !`,
      `Kyaa ! J'en rêvais ! Merci, merci, merci !`,
    ],
    happy: [`Oh, ${article(item)} ${name} ! C'est gentil, merci.`, `Merci beaucoup ! Je vais en prendre soin.`, `C'est pour moi ? Ça me fait plaisir !`],
    shy: [`Euh… c'est… pour moi ? M-merci…`, `Oh… *rougit* … c'est vraiment gentil…`, `Je… je sais pas quoi dire… merci…`],
    lukewarm: [
      `Oh. ${capitalize(article(item))} ${name}. Merci… je crois ?`,
      `Hmm… c'est curieux, ça. Je vais voir ce que je peux en faire.`,
      `Ah… merci. C'est… original !`,
    ],
  };
  let pool = lines[category];
  if (category === 'delighted' && traits.humor > 0.65) pool = [...pool, `Attends, tu lis dans mes pensées ou quoi ?! Merci !`];
  return script(rng.pick(pool), expression, reaction);
}

export function patBark(traits: Traits, sleeping: boolean, tooMuch: boolean, rng: SeededRandom): BubbleView {
  if (sleeping) return script(rng.pick(['Zzz… *sourit dans son sommeil*', 'Mmh… zzz…']), 'asleep', null);
  if (tooMuch) {
    return traits.sociability < 0.45
      ? script(rng.pick(['Hé… ça suffit un peu, là…', 'Mmh, laisse-moi respirer…']), 'bored', null)
      : script(rng.pick(['Hihi, tu ne t’arrêtes jamais ?', 'Encore ? Bon, d’accord…']), 'happy', 'joy');
  }
  if (traits.shyness > 0.62) return script(rng.pick(['Oh… *rougit* …', 'Hihi… ça chatouille…']), 'shy', 'joy');
  return script(rng.pick(['Hihi ! Ça fait du bien !', 'Mmh, c’est tout doux !', 'Encore, encore !']), 'joyful', 'joy');
}

export function suggestionBark(accepted: boolean, traits: Traits, pronoun: Pronoun, rng: SeededRandom): BubbleView {
  if (accepted) {
    return traits.energy > 0.6
      ? script(rng.pick([`Oh oui, bonne idée ! J'y vais !`, `Trop bien ! C'est parti !`]), 'joyful', 'joy')
      : script(rng.pick([`D'accord, pourquoi pas…`, `Mmh, oui, ça me dit bien.`]), 'content', null);
  }
  return traits.kindness > 0.6
    ? script(
        rng.pick([`Pas maintenant… plus tard, peut-être ?`, `Mmh, je n'en ai pas trop envie là, ${agree(pronoun, 'désolé', 'désolée', 'désolé·e')}…`]),
        'thinking',
        'think',
      )
    : script(rng.pick([`Nan, pas envie.`, `Bof… une autre fois.`]), 'bored', null);
}

/**
 * Accueil au retour de l'utilisateur (repli écrit). Le genre de l'utilisateur n'est pas connu : les
 * formulations qui le concernent restent neutres ; le personnage s'accorde selon son propre pronom.
 */
export function greetBark(traits: Traits, awayHours: number, sulky: boolean, pronoun: Pronoun, rng: SeededRandom): BubbleView {
  if (sulky) {
    return script(
      rng.pick([
        `Hmpf… tu en as mis, du temps. …Bon, je suis ${agree(pronoun, 'content', 'contente', 'content·e')} de te voir quand même.`,
        `Ah, te revoilà… *boude un peu* … Bon, d'accord : tu m'as manqué.`,
      ]),
      'bored',
      null,
    );
  }
  if (traits.shyness > 0.62) return script(rng.pick(['Oh… te revoilà… *sourit timidement*', 'C-coucou… ça me fait plaisir que tu sois là.']), 'shy', 'joy');
  if (awayHours >= 24) return script(rng.pick(['Te voilà enfin ! Tu m’as manqué !', 'Waaah, te revoilà ! Il s’en est passé, des choses !']), 'joyful', 'joy');
  return script(rng.pick(['Coucou ! Te revoilà !', 'Ah, c’est toi ! Coucou !', 'Re-coucou ! J’avais hâte que tu reviennes.']), 'happy', 'joy');
}

/** Article indéfini (l'indéfini ne s'élide jamais : « un onigiri », « une horloge »). */
function article(item: ItemDef): string {
  return FEMININE_ITEMS.has(item.id) ? 'une' : 'un';
}

const FEMININE_ITEMS = new Set(['radio', 'house_plant', 'music_box', 'mushroom_lamp', 'fairy_lights', 'cat_poster', 'moon_clock', 'watercolor_set']);

const capitalize = (s: string): string => (s ? s[0]?.toUpperCase() + s.slice(1) : s);
