import { describe, expect, it } from 'vitest';
import { cosineSimilarity, HashingEmbeddingProvider, keywords, toPgVector } from '../src/AI/EmbeddingProvider.ts';

const provider = new HashingEmbeddingProvider();

describe('Embeddings locaux (similarité lexicale)', () => {
  it('produit des vecteurs normalisés de 256 dimensions, déterministes', () => {
    const a = provider.embedSync('Tu adores les fraises');
    expect(a).toHaveLength(256);
    expect(Math.hypot(...a)).toBeCloseTo(1, 5);
    expect(provider.embedSync('Tu adores les fraises')).toEqual(a);
  });

  it('rapproche des textes qui partagent des mots, malgré accents et pluriels', () => {
    const memory = provider.embedSync("L'utilisateur adore les fraises et le thé vert");
    const close = provider.embedSync('tu aimes la fraise ?');
    const far = provider.embedSync('J’ai regardé les étoiles dans le jardin');
    expect(cosineSimilarity(memory, close)).toBeGreaterThan(cosineSimilarity(memory, far) + 0.1);
    const accents = cosineSimilarity(provider.embedSync('étoile filante'), provider.embedSync('etoiles filantes'));
    expect(accents).toBeGreaterThan(0.6);
  });

  it('ignore les mots vides', () => {
    expect(keywords('Je suis dans la cuisine avec mon chat')).toEqual(['cuisin', 'chat']);
  });

  it('sérialise au format pgvector et refuse les valeurs invalides', () => {
    expect(toPgVector([0.5, -0.25])).toBe('[0.500000,-0.250000]');
    expect(() => toPgVector([Number.NaN])).toThrow();
  });
});
