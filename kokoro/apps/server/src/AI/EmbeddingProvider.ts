/**
 * Vectorisation des souvenirs pour la recherche contextuelle (pgvector).
 *
 * GroqCloud ne propose pas d'API d'embeddings. Plutôt que d'ajouter un service payant
 * sans validation, on utilise par défaut un embedding LOCAL par hachage (« feature hashing ») :
 * mots normalisés + trigrammes de caractères, projetés dans 256 dimensions signées.
 *
 * Limite assumée : c'est une similarité LEXICALE (mots et fragments communs, tolérante
 * aux accents, pluriels et fautes légères), pas une compréhension sémantique profonde.
 * « chat » ne rapproche pas « félin ». Le rappel final combine ce score avec l'importance,
 * la récence et les étiquettes (voir MemoryEngine). L'interface permet de brancher plus tard
 * un vrai modèle d'embeddings sans toucher au reste.
 */

export interface EmbeddingProvider {
  /** Identifiant stocké avec chaque vecteur : permet de recalculer si le modèle change. */
  readonly model: string;
  readonly dimensions: number;
  embed(text: string): Promise<number[]>;
}

export const EMBEDDING_DIMENSIONS = 256;

const STOPWORDS = new Set(
  (
    'le la les un une des de du d l au aux et ou mais donc or ni car a à ce cet cette ces ' +
    'je tu il elle iel on nous vous ils elles me te se moi toi lui leur leurs mon ma mes ton ta tes son sa ses ' +
    'notre nos votre vos qui que quoi dont où en y ne pas plus très trop bien aussi est es suis sont été être ' +
    'ai as avons avez ont avoir fait faire pour par sur sous dans avec sans chez comme si tout tous toute toutes ' +
    'c s n m t j qu ça cela ceci vraiment alors oui non'
  ).split(' '),
);

export function normalizeText(text: string): string {
  return text
    .toLowerCase()
    .normalize('NFD')
    .replace(/\p{Diacritic}/gu, '')
    .replace(/[^a-z0-9]+/g, ' ')
    .trim();
}

/** Mots significatifs, ramenés à une racine grossière (pluriels, féminins simples). */
export function keywords(text: string): string[] {
  return normalizeText(text)
    .split(' ')
    .filter((w) => w.length > 1 && !STOPWORDS.has(w))
    .map(stem);
}

function stem(word: string): string {
  if (word.length > 4 && word.endsWith('es')) return word.slice(0, -2);
  if (word.length > 3 && (word.endsWith('s') || word.endsWith('x'))) return word.slice(0, -1);
  if (word.length > 4 && word.endsWith('e')) return word.slice(0, -1);
  return word;
}

/** FNV-1a 32 bits. */
function hash(value: string): number {
  let h = 0x811c9dc5;
  for (let i = 0; i < value.length; i++) {
    h ^= value.charCodeAt(i);
    h = Math.imul(h, 0x01000193);
  }
  return h >>> 0;
}

export class HashingEmbeddingProvider implements EmbeddingProvider {
  readonly model = 'local-hash-v1';
  readonly dimensions = EMBEDDING_DIMENSIONS;

  async embed(text: string): Promise<number[]> {
    return this.embedSync(text);
  }

  embedSync(text: string): number[] {
    const vector = new Array<number>(this.dimensions).fill(0);
    const add = (feature: string, weight: number) => {
      const h = hash(feature);
      const index = h % this.dimensions;
      // Le bit de poids fort donne le signe : limite le biais des collisions.
      vector[index] = (vector[index] ?? 0) + ((h & 0x80000000) === 0 ? weight : -weight);
    };
    for (const word of keywords(text)) {
      add(`w:${word}`, 1);
      const padded = `_${word}_`;
      for (let i = 0; i + 3 <= padded.length; i++) add(`g:${padded.slice(i, i + 3)}`, 0.35);
    }
    const norm = Math.hypot(...vector);
    return norm === 0 ? vector : vector.map((v) => v / norm);
  }
}

export function cosineSimilarity(a: number[], b: number[]): number {
  let dot = 0;
  for (let i = 0; i < a.length; i++) dot += (a[i] ?? 0) * (b[i] ?? 0);
  return dot;
}

/** Format littéral attendu par pgvector (`'[0.1,0.2,…]'::vector`). */
export function toPgVector(vector: number[]): string {
  if (vector.some((v) => !Number.isFinite(v))) throw new Error('Vecteur invalide');
  return `[${vector.map((v) => v.toFixed(6)).join(',')}]`;
}
