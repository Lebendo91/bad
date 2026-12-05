import type { Identity } from '@kokoro/shared';

export type Pronoun = Identity['pronoun'];

/** Accord en genre selon le pronom choisi pour le personnage (forme inclusive pour « iel »). */
export function agree(pronoun: Pronoun, masculine: string, feminine: string, inclusive?: string): string {
  if (pronoun === 'il') return masculine;
  if (pronoun === 'elle') return feminine;
  return inclusive ?? inclusiveForm(masculine, feminine);
}

/**
 * Forme inclusive construite mot à mot : « curieux de tout » / « curieuse de tout » donne
 * « curieux·se de tout », « débordant d’imagination » / « débordante… » donne « débordant·e d’imagination ».
 */
export function inclusiveForm(masculine: string, feminine: string): string {
  if (masculine === feminine) return masculine;
  const mWords = masculine.split(' ');
  const fWords = feminine.split(' ');
  if (mWords.length !== fWords.length) return `${masculine} / ${feminine}`;
  return mWords
    .map((m, i) => {
      const f = fWords[i] ?? m;
      if (m === f) return m;
      let common = 0;
      while (common < m.length && common < f.length && m[common] === f[common]) common++;
      return `${m}·${f.slice(common)}`;
    })
    .join(' ');
}

const IRREGULAR_FEMININE: Record<string, string> = { 'copain·ine': 'copine', 'doux·ce': 'douce' };

/** Remplace les formes inclusives « ·e », « ·se », etc. d'un texte de catalogue selon le pronom. */
export function resolveInclusive(text: string, pronoun: Pronoun): string {
  if (pronoun === 'iel') return text;
  return text.replace(/(\p{L}+)·(\p{L}+)/gu, (match: string, base: string, suffix: string) => {
    if (pronoun === 'il') return base;
    const irregular = IRREGULAR_FEMININE[match.toLowerCase()];
    if (irregular) return match[0] === match[0]?.toUpperCase() ? irregular[0]?.toUpperCase() + irregular.slice(1) : irregular;
    // « heureux·se » → « heureuse », « boudeur·se » → « boudeuse », « prélassé·e » → « prélassée »
    if (base.endsWith('x') && suffix === 'se') return `${base.slice(0, -1)}se`;
    if (base.endsWith('eur') && suffix === 'se') return `${base.slice(0, -1)}se`;
    return `${base}${suffix}`;
  });
}
