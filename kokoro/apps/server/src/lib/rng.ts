/**
 * Générateur pseudo-aléatoire déterministe et sans état caché : la valeur dépend uniquement
 * de (graine, compteur). La simulation est ainsi reproductible et le rattrapage après une
 * absence donne le même résultat quel que soit le moment où il est calculé.
 */
export function randomAt(seed: number, counter: number): number {
  let h = (seed ^ Math.imul(counter + 0x9e3779b9, 0x85ebca6b)) >>> 0;
  h = Math.imul(h ^ (h >>> 16), 0x7feb352d);
  h = Math.imul(h ^ (h >>> 15), 0x846ca68b);
  h ^= h >>> 16;
  return (h >>> 0) / 4294967296;
}

/** Curseur pratique au-dessus de randomAt, qui avance un compteur persistable. */
export class SeededRandom {
  constructor(
    private readonly seed: number,
    public counter = 0,
  ) {}

  next(): number {
    const value = randomAt(this.seed, this.counter);
    this.counter += 1;
    return value;
  }

  range(min: number, max: number): number {
    return min + (max - min) * this.next();
  }

  int(min: number, maxInclusive: number): number {
    return Math.floor(this.range(min, maxInclusive + 1));
  }

  pick<T>(items: readonly T[]): T {
    if (items.length === 0) throw new Error('pick() sur une liste vide');
    return items[Math.min(items.length - 1, Math.floor(this.next() * items.length))] as T;
  }

  chance(probability: number): boolean {
    return this.next() < probability;
  }

  /** Tirage pondéré : renvoie l'index choisi. */
  weighted(weights: readonly number[]): number {
    const total = weights.reduce((s, w) => s + Math.max(0, w), 0);
    if (total <= 0) return 0;
    let r = this.next() * total;
    for (let i = 0; i < weights.length; i++) {
      r -= Math.max(0, weights[i] ?? 0);
      if (r <= 0) return i;
    }
    return weights.length - 1;
  }
}

export const clamp = (v: number, min: number, max: number): number => Math.min(max, Math.max(min, v));
export const clamp01 = (v: number): number => clamp(v, 0, 1);
