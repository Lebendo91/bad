import { normalizeText } from './EmbeddingProvider.ts';

/**
 * Extraction LOCALE (sans IA) des faits les plus évidents qu'un utilisateur dit de lui-même.
 * Elle sert de filet de sécurité quand l'IA est absente, et de mémoire immédiate pour les faits
 * importants. Volontairement prudente : en cas de doute, on ne retient rien.
 */

export interface ExtractedFact {
  kind: 'user_fact' | 'preference';
  content: string;
  importance: number;
  tags: string[];
  dedupeKey: string;
}

/** Clé de déduplication stable (snake_case ASCII, 40 caractères max). */
export function factKey(text: string): string {
  return normalizeText(text).replace(/\s+/g, '_').slice(0, 40) || 'divers';
}

/** Données à ne jamais mémoriser (coordonnées, identifiants, numéros). */
const SENSITIVE = /@|\d{5,}|mot de passe|password|iban|carte bancaire|adresse|t[ée]l[ée]phone|num[ée]ro/i;
const CLAUSE = '([^.,;!?\\n]{2,40})';
const ARTICLE = "((?:les |le |la |l'|un |une |des )?)";

export function extractFactsLocally(text: string, displayName: string): ExtractedFact[] {
  if (SENSITIVE.test(text)) return [];
  const facts: ExtractedFact[] = [];
  const subject = displayName;

  const pet = /\bmon (chat|chien|lapin|hamster|poisson|oiseau|cochon d'inde)\s+s'appelle\s+(\p{Lu}?[\p{L}-]{1,19})/iu.exec(text);
  if (pet?.[1] && pet[2]) {
    const animal = pet[1].toLowerCase();
    facts.push({
      kind: 'user_fact',
      content: `${subject} a un ${animal} qui s'appelle ${capitalize(pet[2].trim())}.`,
      importance: 0.75,
      tags: ['animal', animal],
      dedupeKey: `user:pet_${factKey(animal)}`,
    });
  }

  const likes = new RegExp(`\\bj(?:'|e )(?:adore|aime(?: beaucoup| bien| trop)?)\\s+${ARTICLE}${CLAUSE}`, 'iu').exec(text);
  if (likes?.[2] && !/\bpas\b/i.test(likes[0])) {
    const what = trimClause(likes[2]);
    if (what)
      facts.push({
        kind: 'preference',
        content: `${subject} aime ${(likes[1] ?? '').toLowerCase()}${what}.`,
        importance: 0.6,
        tags: ['gout', ...tagsOf(what)],
        dedupeKey: `user:likes_${factKey(what)}`,
      });
  }

  const dislikes = new RegExp(`\\bje (?:d[ée]teste|n'aime pas|n'aime vraiment pas|supporte pas|ne supporte pas)\\s+${ARTICLE}${CLAUSE}`, 'iu').exec(text);
  if (dislikes?.[2]) {
    const what = trimClause(dislikes[2]);
    if (what)
      facts.push({
        kind: 'preference',
        content: `${subject} n'aime pas ${(dislikes[1] ?? '').toLowerCase()}${what}.`,
        importance: 0.55,
        tags: ['gout', ...tagsOf(what)],
        dedupeKey: `user:dislikes_${factKey(what)}`,
      });
  }

  const job =
    /\bje (?:suis|travaille comme|bosse comme)\s+(?:un |une )?(étudiant(?:e)?|lycéen(?:ne)?|collégien(?:ne)?|infirmi(?:er|ère)|professeur(?:e)?|prof|développeu(?:r|se)|ingénieur(?:e)?|cuisini(?:er|ère)|vendeu(?:r|se)|graphiste|médecin|artiste|musicien(?:ne)?)\b/iu.exec(
      text,
    );
  if (job?.[1])
    facts.push({ kind: 'user_fact', content: `${subject} est ${job[1].toLowerCase()}.`, importance: 0.65, tags: ['occupation'], dedupeKey: 'user:occupation' });

  return facts;
}

function trimClause(raw: string): string {
  const cleaned = raw.replace(/\s+(?:et|mais|car|parce que|quand)\b.*$/i, '').trim();
  return cleaned.length >= 2 ? cleaned.toLowerCase() : '';
}

const tagsOf = (what: string): string[] =>
  normalizeText(what)
    .split(' ')
    .filter((w) => w.length > 3)
    .slice(0, 2);
const capitalize = (s: string): string => s.charAt(0).toUpperCase() + s.slice(1);
